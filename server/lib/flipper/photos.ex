defmodule Flipper.Photos do
  @moduledoc """
  Keeps uploaded photos in the inbox, edits a draft's first photo, and records the person's
  pick of the edit or the original.
  """

  import Ecto.Query

  alias Flipper.Descriptions
  alias Flipper.Drafts
  alias Flipper.Drafts.Draft
  alias Flipper.Photos.Exif
  alias Flipper.Photos.Photo
  alias Flipper.Repo
  alias Flipper.Workers.EditPhoto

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

  def first_photo(draft_id) do
    Repo.one(from p in Photo, where: p.draft_id == ^draft_id, order_by: p.position, limit: 1)
  end

  def has_photos?(%Draft{id: id}) do
    Repo.exists?(from p in Photo, where: p.draft_id == ^id)
  end

  @doc """
  The image types the inbox accepts.
  """
  def upload_types, do: @upload_extensions |> Map.keys() |> Enum.sort()

  @doc """
  Saves each accepted upload's original to the inbox, and returns the saved photos.
  """
  def save_uploads(uploads) do
    # Photos without a capture time keep their file name order.
    uploads
    |> Enum.filter(&is_map_key(@upload_extensions, &1.content_type))
    |> Enum.sort_by(& &1.filename)
    |> Enum.map(&save_upload/1)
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
  def draft_dir(%Draft{id: id}) do
    Path.join([photo_dir(), "drafts", to_string(id)])
  end

  @doc """
  Queues the first photo's edit, inside the caller's transaction.
  """
  def enqueue_edits(%Draft{id: id}) do
    case first_photo(id) do
      %Photo{id: photo_id} -> Drafts.insert_job(EditPhoto.new(%{photo_id: photo_id}))
      nil -> :ok
    end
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
  The photo pick. It also approves the chosen description and every drafted removal.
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

  defp save_upload(%{path: upload, content_type: type}) do
    dir = Path.join(photo_dir(), "inbox")
    File.mkdir_p!(dir)
    path = Path.join(dir, Ecto.UUID.generate() <> @upload_extensions[type])
    File.cp!(upload, path)

    %Photo{}
    |> Photo.upload_changeset(%{
      original_path: path,
      original_content_type: type,
      captured_at: Exif.captured_at(path)
    })
    |> Repo.insert!()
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
