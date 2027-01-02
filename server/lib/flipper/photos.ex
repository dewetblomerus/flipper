defmodule Flipper.Photos do
  @moduledoc """
  Keeps uploaded photos in the inbox, deletes them on request, and reads their sticky notes.
  """

  import Ecto.Query

  alias Flipper.Ai
  alias Flipper.Drafts.Draft
  alias Flipper.Photos.Exif
  alias Flipper.Photos.Photo
  alias Flipper.Prompts
  alias Flipper.Repo
  alias Flipper.Workers.ClassifyPhoto
  alias Flipper.Workers.GroupPhotos

  @topic "photos"

  # The types a browser can be served. SVG can carry scripts, so it is not one.
  @upload_extensions %{
    "image/jpeg" => ".jpg",
    "image/png" => ".png",
    "image/webp" => ".webp",
    "image/heic" => ".heic",
    "image/heif" => ".heif"
  }

  def get_photo!(id), do: Repo.get!(Photo, id)

  def get_photo(id), do: Repo.get(Photo, id)

  @doc """
  Deletes the inbox photos among `ids`, with their files, and returns how many. A draft's
  photos stay.
  """
  def delete_inbox_photos(ids) do
    query = from p in Photo, where: p.id in ^ids and is_nil(p.draft_id), select: p.original_path

    {count, paths} = Repo.delete_all(query)
    Enum.each(paths, &File.rm(path(&1)))
    if count > 0, do: broadcast_changed()
    count
  end

  # A sticky note is not one of its draft's item photos.
  def first_photo(draft_id) do
    draft_id |> item_query() |> limit(1) |> Repo.one()
  end

  @doc """
  A draft's photos of its item, in order.
  """
  def item_photos(draft_id), do: draft_id |> item_query() |> Repo.all()

  @doc """
  The image types the inbox accepts.
  """
  def upload_types, do: @upload_extensions |> Map.keys() |> Enum.sort()

  @doc """
  Saves each accepted upload's original to the inbox, queues its classification, and
  returns the saved photos.
  """
  def save_uploads(uploads) do
    # Photos without a capture time keep their file name order.
    changesets =
      uploads
      |> Enum.filter(&is_map_key(@upload_extensions, &1.content_type))
      |> Enum.sort_by(& &1.filename)
      |> Enum.map(&store_upload/1)

    # Saved together, so grouping never sees part of an upload.
    {:ok, photos} = Repo.transaction(fn -> Enum.map(changesets, &insert_upload/1) end)

    broadcast_changed()
    photos
  end

  @doc """
  Sends `:photos_changed` to the caller when an inbox photo changes.
  """
  def subscribe, do: Phoenix.PubSub.subscribe(Flipper.PubSub, @topic)

  @doc """
  Asks Claude whether the photo is a sticky note, and saves the answer. A classified or
  deleted photo is left alone.
  """
  def classify(photo_id) do
    case Repo.get(Photo, photo_id) do
      %Photo{has_note: nil} = photo -> read_note(photo)
      _classified_or_deleted -> :ok
    end
  end

  def record_classification_error(photo_id, reason) when is_binary(reason) do
    Repo.update_all(from(p in Photo, where: p.id == ^photo_id),
      set: [classification_error: reason]
    )

    broadcast_changed()
  end

  @doc """
  Records an error on each inbox photo that is unread with no job left to read it, so a
  person can retry it. This covers a job that ends before its worker records an error.
  """
  def record_lost_classifications do
    queued =
      from j in Oban.Job,
        where: j.worker == ^inspect(ClassifyPhoto),
        where: j.state in ["suspended", "scheduled", "available", "executing", "retryable"],
        where: fragment("(?->>'photo_id')::bigint", j.args) == parent_as(:photo).id

    lost =
      from p in Photo,
        as: :photo,
        where: is_nil(p.draft_id) and is_nil(p.has_note) and is_nil(p.classification_error),
        where: not exists(queued)

    case Repo.update_all(lost, set: [classification_error: "Reading stopped before it finished"]) do
      {0, _} -> :ok
      {_count, _} -> broadcast_changed()
    end
  end

  @doc """
  Clears a failed classification, and asks Claude again.
  """
  def retry_classification(photo_id) do
    result =
      Repo.transaction(fn ->
        with %Photo{classification_error: error} = photo when is_binary(error) <-
               Repo.get(Photo, photo_id),
             {:ok, _photo} <- update_photo(photo, classification_error: nil),
             {:ok, %Oban.Job{conflict?: false}} <-
               Oban.insert(ClassifyPhoto.new(%{photo_id: photo_id})) do
          :ok
        else
          {:ok, %Oban.Job{conflict?: true}} -> Repo.rollback(:job_already_queued)
          {:error, reason} -> Repo.rollback(reason)
          _ -> Repo.rollback(:nothing_to_retry)
        end
      end)

    with {:ok, :ok} <- result, do: broadcast_changed()
  end

  @doc """
  The photos without a draft, in capture order. Photos without a capture time come last.
  """
  def inbox do
    Repo.all(
      from p in Photo,
        where: is_nil(p.draft_id),
        order_by: [asc_nulls_last: p.captured_at, asc: p.id]
    )
  end

  @doc """
  Every uploaded photo: the inbox, then each draft's, newest draft first.
  """
  def uploads do
    Repo.all(
      from p in Photo,
        order_by: [
          desc_nulls_first: p.draft_id,
          asc: p.position,
          asc_nulls_last: p.captured_at,
          asc: p.id
        ],
        preload: :draft
    )
  end

  @doc """
  The photo's file and content type, or `:error` when there is no file in the photo folder.
  """
  def photo_file(%Photo{original_path: relative, original_content_type: type}) do
    root = Path.expand(photo_dir())
    path = Path.expand(relative, root)

    if String.starts_with?(path, root <> "/") and File.regular?(path) do
      {:ok, path, type}
    else
      :error
    end
  end

  @doc """
  Whether the photo's file is there to show.
  """
  def stored?(%Photo{} = photo), do: match?({:ok, _, _}, photo_file(photo))

  @doc """
  Where a stored photo path is on disk. Stored paths are relative to the photo folder.
  """
  def path(relative), do: Path.join(photo_dir(), relative)

  @doc """
  The directory holding a draft's photo files, relative to the photo folder.
  """
  def draft_path(%Draft{folder: folder}), do: Path.join("drafts", folder)

  @doc false
  def update_photo(photo, changes) do
    photo
    |> Ecto.Changeset.change(changes)
    |> Repo.update()
  end

  defp item_query(draft_id) do
    from p in Photo,
      where: p.draft_id == ^draft_id and (is_nil(p.has_note) or not p.has_note),
      order_by: p.position
  end

  defp store_upload(%{path: upload, content_type: type}) do
    relative = Path.join("inbox", Ecto.UUID.generate() <> @upload_extensions[type])
    file = path(relative)
    File.mkdir_p!(Path.dirname(file))
    File.cp!(upload, file)

    Photo.upload_changeset(%Photo{}, %{
      original_path: relative,
      original_content_type: type,
      captured_at: Exif.captured_at(file)
    })
  end

  defp insert_upload(changeset) do
    photo = Repo.insert!(changeset)
    Oban.insert!(ClassifyPhoto.new(%{photo_id: photo.id}))
    photo
  end

  defp read_note(photo) do
    with {:ok, prompt} <- Prompts.body("sticky_note"),
         {:ok, path, type} <- original_file(photo),
         {:ok, answer} <- Ai.read_note(prompt, {path, type}),
         {:ok, _photo} <- save_note(photo, note_changes(answer)) do
      broadcast_changed()
    end
  end

  # Each answer can close a group. The photo can be deleted while Claude reads it.
  defp save_note(%Photo{id: id}, changes) do
    Repo.transaction(fn ->
      with %Photo{} = photo <- Repo.one(from p in Photo, where: p.id == ^id, lock: "FOR UPDATE") do
        {:ok, _photo} = update_photo(photo, changes)
        Oban.insert!(GroupPhotos.new(%{}))
      end
    end)
  end

  defp original_file(photo) do
    case photo_file(photo) do
      {:ok, path, type} -> {:ok, path, type}
      :error -> {:error, "original photo is missing"}
    end
  end

  # An item photo keeps no note details.
  defp note_changes(%{"has_note" => false}), do: note_changes(%{}, false)
  defp note_changes(%{"has_note" => true} = answer), do: note_changes(answer, true)

  defp note_changes(note, has_note) do
    [
      has_note: has_note,
      note_text: present(note["note_text"]),
      note_sku: present(note["sku"]),
      note_price: price(note["price"]),
      note_condition: present(note["condition"]),
      classification_error: nil
    ]
  end

  defp present(text) when is_binary(text) and text != "", do: text
  defp present(_missing), do: nil

  defp price(number) when is_integer(number), do: Decimal.new(number)
  defp price(number) when is_float(number), do: Decimal.from_float(number)
  defp price(nil), do: nil

  @doc false
  def broadcast_changed do
    Phoenix.PubSub.broadcast(Flipper.PubSub, @topic, :photos_changed)
  end

  defp photo_dir, do: Application.fetch_env!(:flipper, :photo_dir)
end
