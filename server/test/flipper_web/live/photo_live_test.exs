defmodule FlipperWeb.PhotoLiveTest do
  use FlipperWeb.ConnCase, async: true

  import Phoenix.LiveViewTest

  alias Flipper.Drafts.Draft
  alias Flipper.Photos
  alias Flipper.Photos.Photo
  alias Flipper.Repo

  defp photo(fields) do
    Repo.insert!(
      struct!(%Photo{original_path: "a.jpg", original_content_type: "image/jpeg"}, fields)
    )
  end

  test "hides photos in drafts until the switch is on", %{conn: conn} do
    draft = Repo.insert!(%Draft{folder: Ecto.UUID.generate(), state: "grouped", title: "Lamp"})
    drafted = photo(draft_id: draft.id, position: 1)
    loose = photo([])

    {:ok, view, _html} = live(conn, ~p"/photos")
    assert has_element?(view, "#photos-#{loose.id}")
    refute has_element?(view, "#photos-#{drafted.id}")

    view |> form("#photo-filter", drafted: "true") |> render_change()
    assert_patch(view, ~p"/photos?drafted=true")
    assert has_element?(view, "#photos-#{drafted.id} a", "Lamp")

    view |> form("#photo-filter", drafted: "false") |> render_change()
    assert_patch(view, ~p"/photos")
    refute has_element?(view, "#photos-#{drafted.id}")
  end

  test "says when no photo is waiting for a draft", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/photos")
    assert has_element?(view, "#no-photos", "No photos waiting for a draft.")
  end

  test "shows what each photo was read as", %{conn: conn} do
    photo(has_note: true, note_text: "Box 4", note_sku: "A-12", note_price: Decimal.new("5"))

    {:ok, view, _html} = live(conn, ~p"/photos")

    assert has_element?(view, "#photos", "Box 4")
    assert has_element?(view, "#photos", "A-12")
    assert has_element?(view, "#photos", "$5.00")
  end

  test "follows a failure, and retries it", %{conn: conn} do
    photo = photo([])
    {:ok, view, _html} = live(conn, ~p"/photos")
    assert has_element?(view, "#photos", "Reading")

    Photos.record_classification_error(photo.id, "Claude refused")
    assert has_element?(view, "#photos", "Claude refused")

    view |> element("#retry-#{photo.id}") |> render_click()
    assert has_element?(view, "#photos", "Reading")
  end

  defp drafted_photo do
    draft = Repo.insert!(%Draft{folder: Ecto.UUID.generate(), state: "grouped"})
    photo(draft_id: draft.id, position: 1)
  end

  defp file_photo do
    dir = Path.join(Application.fetch_env!(:flipper, :photo_dir), "inbox")
    File.mkdir_p!(dir)
    path = Path.join(dir, Ecto.UUID.generate() <> ".jpg")
    File.write!(path, "jpg")
    photo(original_path: path)
  end

  test "deletes a photo and its file from its page", %{conn: conn} do
    photo = file_photo()
    {:ok, view, _html} = live(conn, ~p"/photos/#{photo}")

    view |> element("#delete-photo") |> render_click()

    assert_redirect(view, ~p"/photos")
    refute Repo.get(Photo, photo.id)
    refute File.exists?(photo.original_path)
  end

  test "offers no delete for a photo in a draft", %{conn: conn} do
    photo = drafted_photo()
    {:ok, view, _html} = live(conn, ~p"/photos/#{photo}")

    assert has_element?(view, "#photo-draft")
    refute has_element?(view, "#delete-photo")

    render_click(view, "delete")
    assert Repo.get(Photo, photo.id)
  end

  test "leaves the page of a photo deleted elsewhere", %{conn: conn} do
    photo = photo([])
    {:ok, view, _html} = live(conn, ~p"/photos/#{photo}")

    Photos.delete_inbox_photos([photo.id])

    assert_redirect(view, ~p"/photos")
  end

  test "deletes the selected photos", %{conn: conn} do
    [first, second, kept] = [file_photo(), file_photo(), file_photo()]
    {:ok, view, _html} = live(conn, ~p"/photos")
    refute has_element?(view, "#delete-selected")

    view |> element("#select-#{first.id}") |> render_click()
    view |> element("#select-#{second.id}") |> render_click()
    assert has_element?(view, "#delete-selected", "Delete 2 photos")

    view |> element("#delete-selected") |> render_click()

    refute has_element?(view, "#photos-#{first.id}")
    refute has_element?(view, "#photos-#{second.id}")
    assert has_element?(view, "#photos-#{kept.id}")
    refute has_element?(view, "#delete-selected")
    refute File.exists?(first.original_path)
    assert File.exists?(kept.original_path)
  end

  test "keeps a photo that joins a draft after it is selected", %{conn: conn} do
    photo = photo([])
    {:ok, view, _html} = live(conn, ~p"/photos?drafted=true")
    view |> element("#select-#{photo.id}") |> render_click()

    draft = Repo.insert!(%Draft{folder: Ecto.UUID.generate(), state: "grouped"})
    {:ok, _photo} = Photos.update_photo(photo, draft_id: draft.id, position: 1)

    render_click(view, "delete_selected")

    assert Repo.get(Photo, photo.id)
    refute has_element?(view, "#select-#{photo.id}")
  end

  test "ignores the classification of a deleted photo" do
    photo = photo([])
    Photos.delete_inbox_photos([photo.id])

    assert Photos.classify(photo.id) == :ok
  end
end
