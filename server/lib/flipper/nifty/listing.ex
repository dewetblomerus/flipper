defmodule Flipper.Nifty.Listing do
  @moduledoc """
  Makes a Nifty draft item, with eBay and Poshmark drafts and their details, from a draft.
  It saves the
  item's id as soon as Nifty answers, so sending again continues with the same item. It
  never publishes, and applies edits only to an item whose listings are all drafts.
  """

  alias Flipper.Drafts
  alias Flipper.Drafts.Draft
  alias Flipper.Listings.Attributes
  alias Flipper.Nifty
  alias Flipper.Photos
  alias Flipper.Repo
  alias Vix.Vips.Image

  @marketplaces ["eBay", "Poshmark"]
  @category_fields %{"ebay" => :ebay_category_id, "poshmark" => :poshmark_category_id}
  @unfilled "Fill the category's fields in Nifty. "
  # The types Nifty takes as they are. Any other is sent as a JPEG.
  @extensions %{"image/jpeg" => "jpg", "image/png" => "png", "image/webp" => "webp"}
  @unanswered "Nifty gave no answer, so it may have the item. Check Nifty before sending again."

  @doc """
  Sends the draft, and moves it to `sent`. Returns `:ok` or `{:error, message}`.
  """
  def send_draft(draft_id) do
    case Repo.get!(Draft, draft_id) do
      %Draft{state: "sending"} = draft -> run(draft)
      %Draft{} -> :ok
    end
  end

  defp run(draft) do
    with {:ok, photos} <- files(draft),
         {:ok, client} <- Nifty.connect(),
         {:ok, draft, new?} <- ensure_item(client, draft),
         {:ok, item} <- read(client, draft),
         :ok <- all_drafts(item),
         {:ok, changes} <- changes(client, draft, item, photos, new?),
         :ok <- save(client, draft, changes),
         {:ok, note} <- save_guesses(client, draft, item),
         {:ok, item} <- read(client, draft),
         :ok <- has_photos(item) do
      mark_sent(draft, note)
    end
  end

  defp files(draft) do
    files = draft.id |> Photos.item_photos() |> Enum.map(&Photos.photo_file/1)

    if Enum.all?(files, &match?({:ok, _, _}, &1)),
      do: {:ok, Enum.map(files, fn {:ok, path, type} -> {path, type} end)},
      else: {:error, "an item photo is missing"}
  end

  defp ensure_item(_client, %Draft{nifty_item_id: id} = draft) when is_binary(id),
    do: {:ok, draft, false}

  defp ensure_item(_client, %Draft{nifty_create_started_at: at}) when not is_nil(at),
    do: {:error, @unanswered}

  defp ensure_item(client, draft) do
    # Saved first: a create is not safe to repeat.
    {:ok, draft} = Drafts.update_draft(draft, nifty_create_started_at: DateTime.utc_now())
    arguments = Map.put(fields(draft), :marketplaces, @marketplaces)

    case Nifty.call(client, "create_draft_item", arguments) do
      {:ok, %{"itemId" => id}} when is_binary(id) ->
        {:ok, draft} = Drafts.update_draft(draft, nifty_item_id: id)
        {:ok, draft, true}

      # Nifty said no, so it made nothing.
      {:error, {kind, message}} when kind in [:rejected, :refused] ->
        {:ok, _draft} = Drafts.update_draft(draft, nifty_create_started_at: nil)
        {:error, message}

      _no_answer ->
        {:error, @unanswered}
    end
  end

  defp fields(draft) do
    %{
      title: draft.title,
      description: draft.description,
      condition: draft.condition,
      price: Decimal.to_float(draft.price),
      sku: draft.sku
    }
  end

  defp read(client, draft) do
    case Nifty.call(client, "get_inventory_item", %{inventoryItemId: draft.nifty_item_id}) do
      {:ok, %{"item" => %{} = item}} -> {:ok, item}
      {:ok, _other} -> {:error, "Nifty didn't return the item"}
      error -> error
    end
  end

  defp all_drafts(%{"listings" => [_ | _] = listings}) do
    if Enum.all?(listings, &(&1["status"] == "DRAFTED")),
      do: :ok,
      else: {:error, "The item is no longer only a draft in Nifty. Finish it there."}
  end

  defp all_drafts(_item), do: {:error, "The item has no draft listings in Nifty"}

  # A new item needs only its photos. An earlier one may predate a person's edits.
  defp changes(client, draft, item, photos, new?) do
    text = if new?, do: %{}, else: fields(draft)

    with {:ok, staged?} <- photos_staged?(client, draft, new?),
         attached? = staged? or List.wrap(item["imageIds"]) != [],
         {:ok, media} <- media(client, photos, attached?),
         {:ok, listings} <- listings(draft, item) do
      {:ok, text |> Map.merge(media) |> Map.put(:listings, listings)}
    end
  end

  # Each listing's category, shipping policy, and fixed attributes.
  defp listings(draft, item) do
    entries =
      for {market, listing} <- by_market(item) do
        details = draft.listing_attributes[market]

        %{
          id: listing["id"],
          category: Map.fetch!(draft, @category_fields[market]),
          attributes: details["fixed"] ++ shipping(draft, details)
        }
      end

    if length(entries) == length(@marketplaces),
      do: {:ok, entries},
      else: {:error, "Nifty shows no eBay and Poshmark listing on the item"}
  end

  defp by_market(item) do
    for %{"marketplace" => marketplace} = listing <- item["listings"],
        marketplace in @marketplaces,
        do: {String.downcase(marketplace), listing}
  end

  defp shipping(draft, %{"shipping_id" => id}) when is_binary(id),
    do: [Attributes.shipping_entry(id, draft.shipping_policy_id, draft.shipping_policy)]

  defp shipping(_draft, _details), do: []

  # Claude's attributes go apart. One Nifty refuses leaves the rest saved, with a note.
  defp save_guesses(client, draft, item) do
    entries =
      for {market, listing} <- by_market(item),
          guessed = draft.listing_attributes[market]["guessed"],
          guessed != [],
          do: %{id: listing["id"], attributes: guessed}

    changes = if entries == [], do: %{}, else: %{listings: entries}

    case save(client, draft, changes) do
      :ok -> {:ok, nil}
      {:error, {:rejected, reason}} -> {:ok, @unfilled <> reason}
      {:error, {:unsafe, reason}} -> {:ok, @unfilled <> reason}
      error -> error
    end
  end

  defp media(_client, _photos, true), do: {:ok, %{}}

  defp media(client, photos, false) do
    with {:ok, ids} <- upload_all(client, photos), do: {:ok, %{photos: ids}}
  end

  # Nifty refuses a second photo edit while one is pending.
  defp photos_staged?(_client, _draft, true), do: {:ok, false}

  defp photos_staged?(client, draft, false) do
    with {:ok, data} <- Nifty.call(client, "get_pending_edits", %{itemId: draft.nifty_item_id}) do
      {:ok, Enum.any?(List.wrap(data["pendingEdits"]), &(&1["change"]["field"] == "MEDIA"))}
    end
  end

  defp upload_all(client, photos) do
    photos
    |> Enum.reduce_while({:ok, []}, fn {path, type}, {:ok, ids} ->
      case upload(client, path, type) do
        {:ok, id} -> {:cont, {:ok, [id | ids]}}
        error -> {:halt, error}
      end
    end)
    |> case do
      {:ok, ids} -> {:ok, Enum.reverse(ids)}
      error -> error
    end
  end

  defp upload(client, path, type) do
    with {:ok, data, extension} <- encode(path, type),
         arguments = %{extension: extension, size: byte_size(data)},
         {:ok, %{"uploadId" => id, "uploadUrl" => url, "contentType" => content_type}} <-
           Nifty.call(client, "get_photo_upload_url", arguments),
         :ok <- put(url, content_type, data) do
      {:ok, id}
    else
      {:ok, _other} -> {:error, "Nifty gave no upload address"}
      error -> error
    end
  end

  defp encode(path, type) when is_map_key(@extensions, type) do
    case File.read(path) do
      {:ok, data} -> {:ok, data, @extensions[type]}
      {:error, reason} -> {:error, "photo unreadable: #{:file.format_error(reason)}"}
    end
  end

  defp encode(path, type) do
    with {:ok, image} <- Image.new_from_file(path),
         {:ok, data} <- Image.write_to_buffer(image, ".jpg[Q=90]") do
      {:ok, data, "jpg"}
    else
      {:error, reason} -> {:error, "couldn't convert a #{type} photo: #{reason}"}
    end
  end

  defp put("https://" <> _ = url, content_type, data) do
    opts =
      [url: url, body: data, headers: [{"content-type", content_type}], retry: false]
      |> Keyword.merge(Application.get_env(:flipper, :nifty_req_options, []))

    case Req.put(opts) do
      {:ok, %{status: status}} when status in 200..299 -> :ok
      {:ok, %{status: status}} -> {:error, "The photo upload returned #{status}"}
      {:error, exception} -> {:error, "The photo upload failed: #{Exception.message(exception)}"}
    end
  end

  defp put(_url, _content_type, _data), do: {:error, "Nifty gave an upload address without HTTPS"}

  defp save(_client, _draft, changes) when changes == %{}, do: :ok

  defp save(client, draft, changes) do
    arguments = Map.put(changes, :itemId, draft.nifty_item_id)

    with {:ok, staged} <- Nifty.call(client, "edit_item", arguments),
         :ok <- safe_to_apply(staged),
         {:ok, applied} <-
           Nifty.call(client, "apply_item_edits_action", %{itemId: draft.nifty_item_id}) do
      case applied do
        %{"status" => "EXECUTED"} -> :ok
        _other -> {:error, "Nifty didn't apply the edits"}
      end
    end
  end

  defp safe_to_apply(%{"errors" => [], "marketplacesToRepublish" => []}), do: :ok

  defp safe_to_apply(staged) do
    {:error,
     {:unsafe,
      "Nifty wouldn't save the draft: #{inspect(staged["errors"])}, " <>
        "would republish #{inspect(staged["marketplacesToRepublish"])}"}}
  end

  defp has_photos(%{"imageIds" => [_ | _]}), do: :ok
  defp has_photos(_item), do: {:error, "Nifty shows no photos on the item"}

  defp mark_sent(draft, note) do
    {:ok, _draft} =
      Repo.transaction(fn ->
        {:ok, draft} = Drafts.transition(Drafts.lock_draft(draft.id), :sent)
        changes = [nifty_sent_at: DateTime.utc_now(), listing_error: note]
        {:ok, draft} = Drafts.update_draft(draft, changes)
        draft
      end)

    Drafts.broadcast_changed(draft.id)
    :ok
  end
end
