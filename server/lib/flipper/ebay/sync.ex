defmodule Flipper.Ebay.Sync do
  @moduledoc """
  Imports the Seller Hub drafts list, reads each draft, saves approved changes back to
  eBay, and retries failed eBay jobs once a cookie is saved.
  """

  import Ecto.Query

  alias Flipper.Drafts
  alias Flipper.Drafts.Draft
  alias Flipper.Drafts.Snapshot
  alias Flipper.Ebay.Priority
  alias Flipper.Ebay.SellerHub
  alias Flipper.Ebay.SellerHub.OptionalFields
  alias Flipper.Ebay.Session
  alias Flipper.Photos
  alias Flipper.Photos.Photo
  alias Flipper.Repo
  alias Flipper.Workers.FetchDraft
  alias Flipper.Workers.ImportDrafts
  alias Flipper.Workers.UpdateEbayDraft

  @person_read Priority.person_read()
  @unattended_read Priority.unattended_read()

  # The job states in which a person's request can raise an unattended read.
  @waiting [available: [:priority], scheduled: [:priority], retryable: [:priority]]

  # The job states with nothing left to run.
  @ended ["completed", "cancelled", "discarded"]
  @lost_write "The eBay job ended before it finished."

  @doc """
  Subscribes to the result of each drafts list import.
  """
  def subscribe_import, do: Phoenix.PubSub.subscribe(Flipper.PubSub, "drafts_import")

  def broadcast_import(result) do
    Phoenix.PubSub.broadcast(Flipper.PubSub, "drafts_import", {:drafts_import, result})
  end

  @doc """
  Queues the import a person asked for. It takes over a waiting unattended one.
  """
  def refresh_list do
    %{}
    |> ImportDrafts.new(priority: @person_read, replace: @waiting)
    |> Oban.insert()
  end

  @doc """
  Adds each unknown draft on the Seller Hub list. A draft is read once the list shows it
  with both a SKU and a photo. Until then it waits in `awaiting_sku`.
  """
  def import_from_ebay do
    with {:ok, listed} <- SellerHub.drafts() do
      known = known_drafts(listed)
      Enum.each(listed, &import_listed(&1, known[&1.ebay_draft_id]))
    end
  end

  def fetch_from_ebay(%Draft{} = draft) do
    if Photos.has_photos?(draft) do
      :ok
    else
      with {:ok, read} <- SellerHub.fetch(draft.ebay_draft_id) do
        save_fetch(draft, read)
      end
    end
  end

  def refresh(%Draft{} = draft), do: reread(draft, @person_read)

  def record_fetch_error(%Draft{} = draft, reason) when is_binary(reason) do
    draft
    |> Ecto.Changeset.change(fetch_error: reason)
    |> Repo.update()

    broadcast_fetched(draft)
    :ok
  end

  def broadcast_fetched(%Draft{id: id}) do
    Drafts.broadcast(id, {:draft_fetched, id})
  end

  @doc """
  Queues a read of the Seller Hub draft unless it already has photos. A person's read
  takes over a waiting unattended one.
  """
  def enqueue_fetch(draft, priority, opts \\ []) do
    if Photos.has_photos?(draft) do
      {:ok, draft}
    else
      draft
      |> fetch_job(priority)
      |> Oban.insert(opts)
      |> case do
        {:ok, _job} -> {:ok, draft}
        {:error, reason} -> {:error, reason}
      end
    end
  end

  @doc """
  Saves the approved photo and field removals to eBay together, and finishes the draft.
  """
  def update_on_ebay(%Draft{state: "field_removals_approved"} = draft) do
    with {:ok, photo} <- upload_edit(draft, Photos.first_photo(draft.id)),
         changes = %{
           photo: picked_url(photo),
           remove: draft.approved_removals,
           description: draft.description
         },
         :ok <- SellerHub.update_draft(draft.ebay_draft_id, changes),
         {:ok, _draft} <- finish_update(draft.id, photo) do
      Drafts.broadcast_changed(draft.id)
      :ok
    end
  end

  def update_on_ebay(%Draft{state: "finished"}), do: :ok
  def update_on_ebay(%Draft{}), do: {:error, :invalid_transition}

  def record_ebay_error(%Draft{} = draft, reason) when is_binary(reason) do
    {:ok, _draft} = Drafts.update_draft(draft, ebay_error: reason)
    Drafts.broadcast_changed(draft.id)
    :ok
  end

  def retry_ebay(%Draft{id: id}) do
    result =
      Repo.transaction(fn ->
        with %Draft{state: "field_removals_approved", ebay_error: error} = draft
             when is_binary(error) <- Drafts.lock_draft(id),
             {:ok, draft} <- Drafts.update_draft(draft, ebay_error: nil),
             :ok <- insert_new_job(UpdateEbayDraft.new(%{draft_id: id})) do
          draft
        else
          {:error, reason} -> Repo.rollback(reason)
          _ -> Repo.rollback(:nothing_to_retry)
        end
      end)

    with {:ok, draft} <- result do
      Drafts.broadcast_changed(id)
      {:ok, draft}
    end
  end

  @doc """
  Records an error on each approved eBay write with no job left to run it.
  """
  def record_lost_ebay_writes do
    Enum.each(lost_updates(), &record_ebay_error(&1, @lost_write))
  end

  @doc """
  Saves the eBay cookie, then queues each failed eBay job again.
  """
  def save_cookie(value) do
    with :ok <- Session.set(value), do: retry_failed()
  end

  @doc """
  Queues each failed eBay job again. Reads are unattended, since there can be many.
  """
  def retry_failed do
    Enum.each(failed_fetches(), &retry_fetch/1)
    Enum.each(failed_updates(), &retry_ebay/1)
  end

  defp known_drafts(listed) do
    ids = Enum.map(listed, & &1.ebay_draft_id)

    from(d in Draft, where: d.ebay_draft_id in ^ids)
    |> Repo.all()
    |> Map.new(&{&1.ebay_draft_id, &1})
  end

  defp import_listed(listed, nil), do: add_listed(listed)

  defp import_listed(listed, %Draft{state: "awaiting_sku"} = draft) do
    {:ok, draft} = Drafts.update_draft(draft, listed_fields(listed) ++ listed_age(listed))

    if ready?(listed) do
      {:ok, _draft} = Repo.transact(fn -> queue_due_read(Drafts.lock_draft(draft.id)) end)
    end
  end

  defp import_listed(listed, draft) do
    {:ok, _draft} = Drafts.update_draft(draft, listed_age(listed))
  end

  # The draft and its read are saved together, so no imported draft is left unread.
  defp add_listed(listed) do
    changeset =
      %Draft{}
      |> Draft.create_changeset(listed.ebay_draft_id)
      |> Ecto.Changeset.change(listed_fields(listed) ++ listed_age(listed))

    {:ok, _result} =
      Repo.transact(fn ->
        case Repo.insert(changeset, on_conflict: :nothing, conflict_target: :ebay_draft_id) do
          # A paste added it first.
          {:ok, %Draft{id: nil}} -> {:ok, :already_added}
          {:ok, draft} -> start_listed(draft, listed)
          {:error, reason} -> {:error, reason}
        end
      end)
  end

  defp start_listed(draft, listed) do
    if ready?(listed) do
      queue_import_read(draft)
    else
      Drafts.transition(draft, :awaiting_sku)
    end
  end

  # Checked on the locked row, since another import can queue the read after this one
  # loads its drafts.
  defp queue_due_read(%Draft{state: "awaiting_sku"} = draft) do
    if due?(draft), do: queue_import_read(draft), else: {:ok, draft}
  end

  defp queue_due_read(draft), do: {:ok, draft}

  defp queue_import_read(draft) do
    with {:ok, draft} <- Drafts.update_draft(draft, import_read_at: DateTime.utc_now()) do
      enqueue_fetch(draft, @unattended_read, retry: false)
    end
  end

  defp listed_fields(%{title: title, sku: sku}) do
    [title: blank_to_nil(title), sku: blank_to_nil(sku)]
  end

  # A date the list didn't give leaves the one already saved.
  defp listed_age(%{listed_at: nil}), do: []
  defp listed_age(%{listed_at: listed_at}), do: [listed_at: listed_at]

  defp ready?(%{sku: sku, photo?: photo?}), do: photo? and blank_to_nil(sku) != nil

  # A failed read waits for a person. The list can show a draft as ready when its page
  # doesn't, so an import queues a draft's read at most once a day.
  defp due?(%Draft{fetch_error: nil, import_read_at: nil}), do: true

  defp due?(%Draft{fetch_error: nil, import_read_at: at}) do
    DateTime.diff(DateTime.utc_now(), at, :hour) >= 24
  end

  defp due?(_draft), do: false

  # Photos are downloaded only for a draft that also has a SKU.
  defp save_fetch(draft, %{title: title, sku: sku, photo_urls: urls, modules: modules}) do
    urls = if sku, do: urls, else: []

    fields = [title: blank_to_nil(title), sku: sku, fetch_error: nil]

    with {:ok, _removals} <- OptionalFields.filled(modules),
         {:ok, files} <- download_photos(draft, urls),
         {:ok, draft} <- persist_fetch(draft, fields, files, modules) do
      broadcast_fetched(draft)
      :ok
    else
      {:error, reason} ->
        File.rm_rf(Photos.draft_dir(draft))
        {:error, reason}
    end
  end

  defp download_photos(draft, urls) do
    dir = Photos.draft_dir(draft)
    File.mkdir_p!(dir)

    urls
    |> Enum.with_index(1)
    |> Enum.reduce_while({:ok, []}, fn {url, position}, {:ok, files} ->
      case SellerHub.download(url) do
        {:ok, body, type} ->
          path = Path.join(dir, "#{position}#{extension(type)}")
          File.write!(path, body)
          {:cont, {:ok, files ++ [{path, type}]}}

        {:error, reason} ->
          {:halt, {:error, reason}}
      end
    end)
  end

  defp persist_fetch(draft, fields, files, modules) do
    Repo.transaction(fn ->
      {:ok, draft} = Drafts.update_draft(draft, fields)
      save_snapshot(draft, modules)

      Enum.with_index(files, 1)
      |> Enum.each(fn {{path, type}, position} ->
        %Photo{}
        |> Photo.changeset(%{
          draft_id: draft.id,
          position: position,
          original_path: path,
          original_content_type: type
        })
        |> Repo.insert!()
      end)

      state = if files == [], do: :awaiting_sku, else: :photos_taken

      case Drafts.transition(draft, state) do
        {:ok, draft} -> draft
        {:error, :invalid_transition} when state == :awaiting_sku -> draft
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  # Each read replaces the snapshot, so the one that brings the photos stays.
  defp save_snapshot(%Draft{id: id}, modules) do
    Repo.insert!(%Snapshot{draft_id: id, modules: modules},
      on_conflict: {:replace, [:modules, :inserted_at]},
      conflict_target: :draft_id
    )
  end

  defp finish_update(draft_id, photo) do
    Repo.transaction(fn ->
      with {:ok, draft} <- Drafts.transition(Drafts.lock_draft(draft_id), :finished),
           {:ok, draft} <- Drafts.update_draft(draft, ebay_error: nil),
           {:ok, _photo} <- mark_replaced(photo) do
        draft
      else
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  defp mark_replaced(%Photo{use_edited: true} = photo) do
    Photos.update_photo(photo, replaced_on_ebay_at: DateTime.utc_now())
  end

  defp mark_replaced(photo), do: {:ok, photo}

  # Only a picked edit is uploaded, and a retry reuses the upload.
  defp upload_edit(draft, %Photo{use_edited: true, edited_ebay_url: nil} = photo) do
    with {:ok, path, type} <- photo |> Photos.photo_file(:edited) |> found(),
         {:ok, url} <- SellerHub.upload_photo(draft.ebay_draft_id, path, type) do
      Photos.update_photo(photo, edited_ebay_url: url)
    end
  end

  defp upload_edit(_draft, photo), do: {:ok, photo}

  defp found({:ok, path, type}), do: {:ok, path, type}
  defp found(:error), do: {:error, "edited photo is missing"}

  defp picked_url(%Photo{use_edited: true, edited_ebay_url: url}), do: url
  defp picked_url(_photo), do: nil

  # The failing job records its error before it finishes, and blocks a new one until then.
  defp insert_new_job(changeset) do
    case Oban.insert(changeset) do
      {:ok, %Oban.Job{conflict?: false}} -> :ok
      {:ok, %Oban.Job{conflict?: true}} -> {:error, :job_already_queued}
      {:error, reason} -> {:error, reason}
    end
  end

  defp failed_fetches do
    Repo.all(from d in Draft, where: not is_nil(d.fetch_error), order_by: d.id)
  end

  defp failed_updates do
    Repo.all(from d in Draft, where: not is_nil(d.ebay_error), order_by: d.id)
  end

  defp lost_updates do
    jobs =
      from j in Oban.Job,
        where: j.worker == ^Oban.Worker.to_string(UpdateEbayDraft) and j.state not in @ended,
        where: fragment("(?->>'draft_id')::bigint", j.args) == parent_as(:draft).id

    Repo.all(
      from d in Draft,
        as: :draft,
        where: d.state == "field_removals_approved" and is_nil(d.ebay_error),
        where: not exists(jobs)
    )
  end

  defp retry_fetch(draft) do
    with {:ok, draft} <- reread(draft, @unattended_read) do
      Drafts.broadcast_changed(draft.id)
    end
  end

  defp reread(draft, priority) do
    if Photos.has_photos?(draft) do
      {:ok, draft}
    else
      with {:ok, draft} <- Drafts.update_draft(draft, fetch_error: nil) do
        enqueue_fetch(draft, priority)
      end
    end
  end

  defp fetch_job(%Draft{id: id}, @person_read) do
    FetchDraft.new(%{draft_id: id}, priority: @person_read, replace: @waiting)
  end

  defp fetch_job(%Draft{id: id}, @unattended_read) do
    FetchDraft.new(%{draft_id: id}, priority: @unattended_read)
  end

  defp extension("image/jpeg"), do: ".jpg"
  defp extension("image/png"), do: ".png"
  defp extension("image/gif"), do: ".gif"
  defp extension("image/webp"), do: ".webp"
  defp extension("image/avif"), do: ".avif"
  defp extension("image/heic"), do: ".heic"

  defp blank_to_nil(text) when is_binary(text) do
    case String.trim(text) do
      "" -> nil
      text -> text
    end
  end

  defp blank_to_nil(_), do: nil
end
