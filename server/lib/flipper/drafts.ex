defmodule Flipper.Drafts do
  @moduledoc """
  Lists drafts, moves them through their states, deletes them on request, and deletes sent
  drafts' old photos.
  """

  import Ecto.Query

  alias Flipper.Drafts.Draft
  alias Flipper.Photos
  alias Flipper.Photos.Photo
  alias Flipper.Repo

  # How long a sent draft keeps its photos.
  @photo_days 7

  @doc """
  Subscribes to every draft's messages.
  """
  def subscribe, do: Phoenix.PubSub.subscribe(Flipper.PubSub, "drafts")

  @doc """
  Lists unsent drafts, furthest along first, then oldest first. With `sent: true`, sent
  drafts follow, latest sent first.
  """
  def list_drafts(opts \\ []) do
    photos = from p in Photo, order_by: p.position

    query =
      from d in Draft,
        order_by: [
          asc: d.state == "sent",
          desc_nulls_last: d.nifty_sent_at,
          desc: fragment("array_position(?::text[], ?::text)", ^Draft.states(), d.state),
          asc: d.id
        ],
        preload: [photos: ^photos]

    query = if opts[:sent], do: query, else: where(query, [d], d.state != "sent")
    Repo.all(query)
  end

  def get_draft!(id), do: Draft |> Repo.get!(id) |> preload_page()

  def get_draft(id), do: Draft |> Repo.get(id) |> preload_page()

  @doc """
  Whether a person can delete the draft. One being sent to Nifty stays until the send ends.
  """
  def deletable?(%Draft{state: state}), do: state != "sending"

  @doc """
  Deletes the deletable drafts among `ids`, with their photos, files, and jobs, and returns
  how many.
  """
  def delete_drafts(ids) do
    {:ok, {drafts, photo_ids}} = Repo.transaction(fn -> delete_rows(ids) end)

    if drafts != [] do
      cancel_jobs(Enum.map(drafts, & &1.id), photo_ids)
      Enum.each(drafts, &File.rm_rf(Photos.path(Photos.draft_path(&1))))
      Enum.each(drafts, &broadcast_changed(&1.id))
      Photos.broadcast_changed()
    end

    length(drafts)
  end

  @doc """
  Deletes the photo folder of each draft sent more than #{@photo_days} days ago. The draft
  and its rows stay. Returns `:ok` or the first `{:error, reason}`.
  """
  def delete_sent_photos do
    cutoff = DateTime.add(DateTime.utc_now(), -@photo_days, :day)

    from(d in Draft, where: d.state == "sent" and d.nifty_sent_at < ^cutoff)
    |> Repo.all()
    |> Enum.map(&delete_folder/1)
    |> Enum.find(:ok, &match?({:error, _}, &1))
  end

  def transition(%Draft{state: "grouped"} = draft, :titled) do
    update_state(draft, "titled")
  end

  def transition(%Draft{state: "titled"} = draft, :sending) do
    update_state(draft, "sending")
  end

  def transition(%Draft{state: "sending"} = draft, :titled) do
    update_state(draft, "titled")
  end

  def transition(%Draft{state: "sending"} = draft, :sent) do
    update_state(draft, "sent")
  end

  def transition(%Draft{}, _to), do: {:error, :invalid_transition}

  @doc """
  Tells every page showing the draft that it changed.
  """
  def broadcast_changed(draft_id) do
    message = {:draft_changed, draft_id}
    Phoenix.PubSub.broadcast(Flipper.PubSub, "draft:#{draft_id}", message)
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

  defp preload_page(draft) do
    photos = from p in Photo, order_by: p.position
    Repo.preload(draft, [:canned_description, photos: photos])
  end

  defp delete_folder(draft) do
    case File.rm_rf(Photos.path(Photos.draft_path(draft))) do
      {:ok, []} -> :ok
      {:ok, _deleted} -> broadcast_changed(draft.id)
      {:error, reason, file} -> {:error, "#{file}: #{:file.format_error(reason)}"}
    end
  end

  # The lock keeps a send from starting on a draft being deleted.
  defp delete_rows(ids) do
    drafts =
      from(d in Draft, where: d.id in ^ids, lock: "FOR UPDATE")
      |> Repo.all()
      |> Enum.filter(&deletable?/1)

    ids = Enum.map(drafts, & &1.id)
    photo_ids = Repo.all(from p in Photo, where: p.draft_id in ^ids, select: p.id)
    Repo.delete_all(from d in Draft, where: d.id in ^ids)
    {drafts, photo_ids}
  end

  defp cancel_jobs(draft_ids, photo_ids) do
    Oban.Job
    |> where([j], fragment("(?->>'draft_id')::bigint", j.args) in ^draft_ids)
    |> or_where([j], fragment("(?->>'photo_id')::bigint", j.args) in ^photo_ids)
    |> Oban.cancel_all_jobs()
  end

  defp update_state(draft, state), do: update_draft(draft, state: state)
end
