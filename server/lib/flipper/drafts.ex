defmodule Flipper.Drafts do
  @moduledoc """
  Lists drafts, creates them from a pasted eBay draft URL, and moves them through their
  states.
  """

  import Ecto.Query

  alias Flipper.Descriptions
  alias Flipper.Drafts.Draft
  alias Flipper.Drafts.Snapshot
  alias Flipper.Ebay.Priority
  alias Flipper.Ebay.SellerHub.OptionalFields
  alias Flipper.Ebay.Sync
  alias Flipper.Photos
  alias Flipper.Photos.Photo
  alias Flipper.Repo
  alias Flipper.Workers.UpdateEbayDraft

  @doc """
  Subscribes to every draft's messages.
  """
  def subscribe, do: Phoenix.PubSub.subscribe(Flipper.PubSub, "drafts")

  @doc """
  Lists unfinished drafts: furthest along first, then the oldest eBay listing.
  """
  def list_drafts do
    photos = from p in Photo, order_by: p.position

    Repo.all(
      from d in Draft,
        where: d.state != "finished",
        order_by: [
          desc: fragment("array_position(?::text[], ?::text)", ^Draft.states(), d.state),
          asc_nulls_last: d.listed_at,
          asc: d.id
        ],
        preload: [photos: ^photos]
    )
  end

  def get_draft!(id) do
    photos = from p in Photo, order_by: p.position

    Draft
    |> Repo.get!(id)
    |> Repo.preload([:canned_description, photos: photos])
  end

  def paste_url(url) when is_binary(url) do
    case ebay_draft_id(String.trim(url)) do
      {:ok, ebay_draft_id} -> insert_draft(ebay_draft_id)
      :error -> {:error, url_changeset(url)}
    end
  end

  def change_url(url) when is_binary(url) do
    url = String.trim(url)

    case ebay_draft_id(url) do
      {:ok, _ebay_draft_id} ->
        {%{}, %{url: :string}}
        |> Ecto.Changeset.cast(%{"url" => url}, [:url])

      :error ->
        url_changeset(url)
    end
  end

  # Photo work starts only once the draft has both photos and a SKU.
  def transition(%Draft{state: state} = draft, :photos_taken)
      when state in ["started", "awaiting_sku"] do
    if is_binary(draft.sku) and Photos.has_photos?(draft) do
      start_photo_work(draft)
    else
      {:error, :invalid_transition}
    end
  end

  def transition(%Draft{state: "started"} = draft, :awaiting_sku) do
    update_state(draft, "awaiting_sku")
  end

  def transition(%Draft{state: "grouped"} = draft, :titled) do
    update_state(draft, "titled")
  end

  def transition(%Draft{state: "photos_taken"} = draft, :photo_edits_drafted) do
    update_state(draft, "photo_edits_drafted")
  end

  def transition(%Draft{state: "photo_edits_drafted"} = draft, :photos_taken) do
    update_state(draft, "photos_taken")
  end

  def transition(%Draft{state: "photo_edits_drafted"} = draft, :photo_edits_approved) do
    update_state(draft, "photo_edits_approved")
  end

  def transition(%Draft{state: "photo_edits_approved"} = draft, :field_removals_drafted) do
    update_state(draft, "field_removals_drafted")
  end

  def transition(%Draft{state: "field_removals_drafted"} = draft, :field_removals_approved) do
    update_state(draft, "field_removals_approved")
  end

  def transition(%Draft{state: "field_removals_approved"} = draft, :finished) do
    update_state(draft, "finished")
  end

  def transition(%Draft{}, _to), do: {:error, :invalid_transition}

  @doc """
  Moves the draft to review once the first photo has an edit and its description is chosen
  and personalized.
  """
  def advance(draft_id) do
    draft_id
    |> lock_and_advance()
    |> case do
      {:ok, :ok} -> :ok
      {:error, reason} -> {:error, reason}
    end
  end

  @doc """
  Approves the chosen description and every drafted removal, and queues the eBay update.
  The photo pick calls it inside its transaction.
  """
  def approve(draft_id) do
    with {:ok, draft} <- described(lock_draft(draft_id)),
         {:ok, draft} <- transition(draft, :photo_edits_approved),
         {:ok, removals} <- drafted_removals(draft),
         {:ok, draft} <- transition(draft, :field_removals_drafted) do
      approve_field_removals(draft, Enum.map(removals, & &1.name))
    end
  end

  @doc """
  Lists the fields the draft's snapshot offers for removal.
  """
  def proposed_removals(%Draft{} = draft) do
    case drafted_removals(draft) do
      {:ok, removals} -> removals
      {:error, :removals_not_drafted} -> []
    end
  end

  @doc """
  Tells every page showing the draft that it changed.
  """
  def broadcast_changed(draft_id) do
    broadcast(draft_id, {:draft_changed, draft_id})
  end

  @doc false
  def broadcast(id, message) do
    Phoenix.PubSub.broadcast(Flipper.PubSub, "draft:#{id}", message)
    Phoenix.PubSub.broadcast(Flipper.PubSub, "drafts", message)
  end

  @doc false
  def lock_draft(id) do
    Repo.one!(from d in Draft, where: d.id == ^id, lock: "FOR UPDATE")
  end

  @doc false
  def update_draft(draft, changes) do
    draft
    |> Ecto.Changeset.change(changes)
    |> Repo.update()
  end

  @doc false
  # Inside a transaction: a failed insert rolls it back.
  def insert_job(changeset) do
    case Oban.insert(changeset) do
      {:ok, _job} -> :ok
      {:error, reason} -> Repo.rollback(reason)
    end
  end

  defp update_state(draft, state), do: update_draft(draft, state: state)

  defp start_photo_work(draft) do
    Repo.transaction(fn ->
      case update_state(draft, "photos_taken") do
        {:ok, draft} ->
          Photos.enqueue_edits(draft)
          {:ok, _job} = Descriptions.enqueue(draft)
          draft

        {:error, reason} ->
          Repo.rollback(reason)
      end
    end)
  end

  defp lock_and_advance(draft_id) do
    Repo.transaction(fn ->
      draft = lock_draft(draft_id)

      if edits_pending?(draft_id) or not described?(draft) do
        :ok
      else
        finish_transition(draft)
      end
    end)
  end

  defp described?(%Draft{canned_description_id: id, personalization: text}),
    do: not is_nil(id) and is_binary(text)

  defp edits_pending?(draft_id) do
    case Photos.first_photo(draft_id) do
      %Photo{edited_path: nil} -> true
      _photo -> false
    end
  end

  defp finish_transition(draft) do
    case transition(draft, :photo_edits_drafted) do
      {:ok, _draft} -> :ok
      {:error, :invalid_transition} -> :ok
      {:error, reason} -> Repo.rollback(reason)
    end
  end

  defp described(%Draft{canned_description_id: nil}), do: {:error, :no_description}
  defp described(%Draft{personalization: nil}), do: {:error, :personalizing}

  defp described(draft) do
    draft = Repo.preload(draft, :canned_description)
    update_draft(draft, description: Descriptions.compose(draft))
  end

  defp drafted_removals(%Draft{id: id}) do
    with %Snapshot{modules: modules} <- Repo.get_by(Snapshot, draft_id: id),
         {:ok, filled} <- OptionalFields.filled(modules) do
      {:ok, filled}
    else
      _ -> {:error, :removals_not_drafted}
    end
  end

  defp approve_field_removals(draft, names) do
    with {:ok, draft} <- transition(draft, :field_removals_approved),
         {:ok, draft} <- update_draft(draft, approved_removals: names),
         :ok <- insert_job(UpdateEbayDraft.new(%{draft_id: draft.id})) do
      {:ok, draft}
    end
  end

  defp insert_draft(ebay_draft_id) do
    %Draft{}
    |> Draft.create_changeset(ebay_draft_id)
    |> Repo.insert()
    |> case do
      {:ok, draft} ->
        Sync.enqueue_fetch(draft, Priority.person_read())

      {:error, changeset} ->
        if unique_ebay_draft_id?(changeset) do
          draft = Repo.get_by!(Draft, ebay_draft_id: ebay_draft_id)
          Sync.enqueue_fetch(draft, Priority.person_read())
        else
          {:error, changeset}
        end
    end
  end

  defp unique_ebay_draft_id?(changeset) do
    Enum.any?(changeset.errors, fn
      {:ebay_draft_id, {_message, opts}} -> opts[:constraint] == :unique
      _ -> false
    end)
  end

  defp ebay_draft_id(url) do
    uri = URI.parse(url)
    host = uri.host && String.downcase(uri.host)

    with true <- uri.scheme in ["http", "https"],
         true <- host in ["ebay.com", "www.ebay.com"],
         query when is_binary(query) <- uri.query,
         draft_id when is_binary(draft_id) <- draft_id_param(URI.decode_query(query)) do
      {:ok, draft_id}
    else
      _ -> :error
    end
  end

  defp draft_id_param(query) do
    ["draft_id", "draftId"]
    |> Enum.map(&Map.get(query, &1))
    |> Enum.find_value(&digit_id/1)
  end

  defp digit_id(id) when is_binary(id) do
    if id =~ ~r/^\d+$/, do: id
  end

  defp digit_id(_id), do: nil

  defp url_changeset(url) do
    {%{}, %{url: :string}}
    |> Ecto.Changeset.cast(%{"url" => url}, [:url])
    |> Ecto.Changeset.add_error(:url, "is not an eBay draft URL")
    |> Map.put(:action, :insert)
  end
end
