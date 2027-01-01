defmodule Flipper.Photos do
  @moduledoc """
  Keeps uploaded photos in the inbox, deletes them on request, reads their sticky notes, edits a draft's first
  photo, and records the person's pick of the edit or the original.
  """

  import Ecto.Query

  alias Flipper.Ai
  alias Flipper.Descriptions
  alias Flipper.Drafts
  alias Flipper.Drafts.Draft
  alias Flipper.Photos.Exif
  alias Flipper.Photos.Photo
  alias Flipper.Prompts
  alias Flipper.Repo
  alias Flipper.Workers.ClassifyPhoto
  alias Flipper.Workers.EditPhoto
  alias Flipper.Workers.GroupPhotos

  @topic "photos"

  @brightness_range 50..200
  @brightness_step 10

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
    Enum.each(paths, &File.rm/1)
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
  Every uploaded photo: the inbox, then each phone draft's, newest draft first.
  """
  def uploads do
    Repo.all(
      from p in Photo,
        left_join: d in assoc(p, :draft),
        where: is_nil(p.draft_id) or not is_nil(d.folder),
        order_by: [
          desc_nulls_first: p.draft_id,
          asc: p.position,
          asc_nulls_last: p.captured_at,
          asc: p.id
        ],
        preload: [draft: d]
    )
  end

  def photo_file(%Photo{} = photo), do: photo_file(photo, :original)

  def photo_file(%Photo{} = photo, :original) do
    safe_file(photo.original_path, photo.original_content_type)
  end

  def photo_file(%Photo{} = photo, :edited) do
    safe_file(photo.edited_path, photo.edited_content_type)
  end

  @doc """
  The directory holding a draft's photo files.
  """
  def draft_dir(%Draft{id: id, folder: folder}) do
    Path.join([photo_dir(), "drafts", folder || to_string(id)])
  end

  def edit_photo(%Photo{} = photo) do
    if first_photo?(photo) do
      with :ok <- write_edit(photo),
           :ok <- Drafts.advance(photo.draft_id) do
        Drafts.broadcast_changed(photo.draft_id)
        :ok
      end
    else
      :ok
    end
  end

  def redo_edits(%Draft{} = draft) do
    case clear_and_enqueue(draft) do
      {:ok, draft} ->
        Drafts.broadcast_changed(draft.id)
        {:ok, draft}

      {:error, reason} ->
        {:error, reason}
    end
  end

  @doc """
  Turns the first photo's edit a quarter turn clockwise, 90, 180 or 270 degrees, while the pick is open.
  """
  def rotate_edit(%Draft{} = draft, degrees) when degrees in [90, 180, 270] do
    adjust_edit(draft, &[rotation: rem(&1.rotation + degrees, 360)])
  end

  @doc """
  The percentages of the original's brightness an edit can have.
  """
  def brightness_range, do: @brightness_range

  @doc """
  Brightens (1) or darkens (-1) the first photo's edit by one step, while the pick is open.
  """
  def brighten_edit(%Draft{} = draft, direction) when direction in [-1, 1] do
    adjust_edit(draft, fn photo ->
      percent = photo.brightness_percent + direction * @brightness_step
      [brightness_percent: percent |> max(@brightness_range.first) |> min(@brightness_range.last)]
    end)
  end

  @doc """
  The photo pick. It also approves the chosen description.
  """
  def choose_edit(%Photo{edited_path: nil}, _use_edited), do: {:error, :not_edited}

  def choose_edit(%Photo{} = photo, use_edited) when is_boolean(use_edited) do
    result =
      Repo.transaction(fn ->
        with {:ok, _draft} <- Drafts.approve(photo.draft_id),
             {:ok, photo} <- update_photo(photo, use_edited: use_edited) do
          photo
        else
          {:error, reason} -> Repo.rollback(reason)
        end
      end)

    with {:ok, photo} <- result do
      Drafts.broadcast_changed(photo.draft_id)
      {:ok, photo}
    end
  end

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
    dir = Path.join(photo_dir(), "inbox")
    File.mkdir_p!(dir)
    path = Path.join(dir, Ecto.UUID.generate() <> @upload_extensions[type])
    File.cp!(upload, path)

    Photo.upload_changeset(%Photo{}, %{
      original_path: path,
      original_content_type: type,
      captured_at: Exif.captured_at(path)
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
    case photo_file(photo, :original) do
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

  defp clear_and_enqueue(%Draft{id: id}) do
    Repo.transaction(fn ->
      case Drafts.lock_draft(id) do
        %Draft{state: state} = draft when state in ["photos_taken", "photo_edits_drafted"] ->
          clear_first_edit(draft, first_photo(id))

        _draft ->
          Repo.rollback(:invalid_transition)
      end
    end)
  end

  # Redo also starts every AI step again.
  defp clear_first_edit(draft, %Photo{edited_path: path} = photo) when is_binary(path) do
    clear_edit(photo)
    {:ok, draft} = Drafts.update_draft(draft, Descriptions.cleared())
    draft = return_to_photos_taken(draft)
    Drafts.insert_job(EditPhoto.new(%{photo_id: photo.id}))
    {:ok, _job} = Descriptions.enqueue(draft)
    draft
  end

  defp clear_first_edit(draft, _photo), do: draft

  defp clear_edit(photo) do
    photo
    |> Ecto.Changeset.change(%{
      edited_path: nil,
      edited_content_type: nil,
      subject_left: nil,
      subject_top: nil,
      subject_width: nil,
      subject_height: nil
    })
    |> Repo.update!()
  end

  defp return_to_photos_taken(draft) do
    case Drafts.transition(draft, :photos_taken) do
      {:ok, draft} -> draft
      {:error, :invalid_transition} -> draft
    end
  end

  defp first_photo?(photo) do
    case first_photo(photo.draft_id) do
      %Photo{id: id} -> id == photo.id
      nil -> false
    end
  end

  defp write_edit(%Photo{edited_path: path}) when is_binary(path), do: :ok

  # A new edit starts at the default brightness and rotation.
  defp write_edit(%Photo{} = photo) do
    output = Path.join(Path.dirname(photo.original_path), "#{photo.position}-edited.png")
    photo = Repo.preload(photo, :draft)
    defaults = Map.take(%Photo{}, [:brightness_percent, :rotation])

    with {:ok, box} <- editor().subject_box(photo.original_path, photo.draft.title),
         :ok <- editor().render(photo.original_path, output, Map.merge(box, defaults)) do
      attrs =
        Map.merge(defaults, %{
          edited_path: output,
          edited_content_type: "image/png",
          subject_left: box.left,
          subject_top: box.top,
          subject_width: box.width,
          subject_height: box.height
        })

      case photo |> Photo.edit_changeset(attrs) |> Repo.update() do
        {:ok, _photo} -> :ok
        {:error, reason} -> {:error, reason}
      end
    end
  end

  # The row is saved first, so a failed render rolls it back.
  defp adjust_edit(%Draft{id: id}, changes) do
    result =
      Repo.transaction(fn ->
        with %Draft{state: "photo_edits_drafted"} <- Drafts.lock_draft(id),
             %Photo{edited_path: edited} = photo when is_binary(edited) <- first_photo(id),
             {:ok, photo} <- update_photo(photo, changes.(photo)),
             :ok <- render_edit(photo) do
          :ok
        else
          {:error, reason} -> Repo.rollback(reason)
          _ -> Repo.rollback(:invalid_transition)
        end
      end)

    with {:ok, :ok} <- result do
      Drafts.broadcast_changed(id)
      :ok
    end
  end

  defp render_edit(%Photo{} = photo) do
    case photo_file(photo, :original) do
      {:ok, original, _type} ->
        editor().render(original, photo.edited_path, %{
          left: photo.subject_left,
          top: photo.subject_top,
          width: photo.subject_width,
          height: photo.subject_height,
          brightness_percent: photo.brightness_percent,
          rotation: photo.rotation
        })

      :error ->
        {:error, "original photo is missing"}
    end
  end

  defp editor, do: Application.fetch_env!(:flipper, :photo_editor)

  defp safe_file(path, type) when is_binary(path) and is_binary(type) do
    path = Path.expand(path)
    root = Path.expand(photo_dir())

    if String.starts_with?(path, root <> "/") and File.regular?(path) do
      {:ok, path, type}
    else
      :error
    end
  end

  defp safe_file(_path, _type), do: :error

  defp photo_dir, do: Application.fetch_env!(:flipper, :photo_dir)
end
