defmodule FlipperWeb.DraftLiveTest do
  use FlipperWeb.ConnCase, async: true
  use Oban.Testing, repo: Flipper.Repo

  import Ecto.Query
  import Phoenix.LiveViewTest

  alias Flipper.Drafts
  alias Flipper.Drafts.Draft
  alias Flipper.Fixtures
  alias Flipper.Photos.Photo
  alias Flipper.Repo
  alias Flipper.Workers.EditPhoto

  describe "Index" do
    test "lists drafts", %{conn: conn} do
      draft = insert_draft()
      {:ok, _index_live, html} = live(conn, ~p"/drafts")

      assert html =~ "Listing Drafts"
      assert html =~ draft.ebay_draft_id
      assert html =~ "max-w-4xl"
      refute html =~ ~s(src="/photos/)
    end

    test "shows the first photo before the draft id", %{conn: conn} do
      draft = insert_draft()
      later = insert_photo(draft, 2)
      first = insert_photo(draft, 1)

      {:ok, _index_live, html} = live(conn, ~p"/drafts")

      assert html =~ ~s(src="#{~p"/photos/#{first}/original"}")
      refute html =~ ~s(src="#{~p"/photos/#{later}/original"}")

      assert html =~
               ~r/src="#{Regex.escape(~p"/photos/#{first}/original")}"[\s\S]*#{draft.ebay_draft_id}/
    end
  end

  describe "Show" do
    test "picking the edit approves it with the description, and locks both", %{conn: conn} do
      {view, draft, photo} = edited_view(conn)

      view |> element("#photo-#{photo.id}-edited") |> render_click()
      assert Repo.get!(Photo, photo.id).use_edited == true

      assert %{state: "photo_edits_approved", description: description} =
               Drafts.get_draft!(draft.id)

      assert description == Flipper.Describe.description()
      assert has_element?(view, "#photo-#{photo.id}-edited[aria-pressed='true'][disabled]")
      assert has_element?(view, "#photo-#{photo.id}-original[disabled]")
      refute has_element?(view, "#redo-edits")
      refute has_element?(view, "#brightness-down")
      refute has_element?(view, "#rotate-left")
    end

    test "displays draft", %{conn: conn} do
      draft = insert_draft()
      {:ok, view, html} = live(conn, ~p"/drafts/#{draft}")

      assert has_element?(view, "h1", "Draft #{draft.id}")
      assert html =~ "max-w-5xl"
      refute html =~ "max-w-2xl"
      refute html =~ "max-w-4xl"
    end

    test "serves a stored photo", %{conn: conn} do
      draft = Fixtures.photo_draft()

      photo = hd(Drafts.get_draft!(draft.id).photos)
      conn = get(conn, ~p"/photos/#{photo}/original")

      assert conn.status == 200
      assert ["image/jpeg" <> _] = get_resp_header(conn, "content-type")
    end

    test "shows only the first photo", %{conn: conn} do
      draft = Fixtures.photo_draft(2)
      {:ok, view, _html} = live(conn, ~p"/drafts/#{draft}")

      [first, second] = Drafts.get_draft!(draft.id).photos
      assert has_element?(view, "#photo-#{first.id}-edited", "Editing")
      refute has_element?(view, "#photo-#{second.id}")

      assert :ok = perform_job(EditPhoto, %{photo_id: first.id})
      html = render(view)
      assert html =~ "/photos/#{first.id}/edited"
      refute has_element?(view, "#photo-#{second.id}")
    end

    test "shows the original and the edit, and redo runs the edit again", %{conn: conn} do
      draft = Fixtures.photo_draft()
      {:ok, view, _html} = live(conn, ~p"/drafts/#{draft}")

      photo = hd(Drafts.get_draft!(draft.id).photos)
      assert has_element?(view, "#photo-#{photo.id}-edited", "Editing")

      assert :ok = perform_job(EditPhoto, %{photo_id: photo.id})
      html = render(view)
      assert html =~ "/photos/#{photo.id}/edited"
      refute html =~ "Editing"

      Repo.update_all(from(j in Oban.Job, where: j.state == "available"),
        set: [state: "discarded"]
      )

      html = view |> element("#redo-edits", "Redo edit") |> render_click()
      assert html =~ "Editing"
      assert [_] = all_enqueued(worker: EditPhoto, args: %{photo_id: photo.id})
    end

    test "rotating refreshes the edit's image and stays open for a pick", %{conn: conn} do
      {view, draft, photo} = edited_view(conn, 2)
      assert has_element?(view, "#rotate-left", "Rotate left")
      assert has_element?(view, "#rotate-right", "Rotate right")
      before = edited_src(view, photo)

      view |> element("#rotate-right") |> render_click()
      right = edited_src(view, photo)
      refute right == before

      view |> element("#rotate-left") |> render_click()
      refute edited_src(view, photo) == right

      assert Drafts.get_draft!(draft.id).state == "photo_edits_drafted"
      refute has_element?(view, "#photo-#{photo.id}-edited[disabled]")
    end

    test "brightness refreshes the edit's image and stops at the limits", %{conn: conn} do
      {view, _draft, photo} = edited_view(conn, 2)
      before = edited_src(view, photo)

      view |> element("#brightness-up", "Brightness") |> render_click()
      assert Repo.get!(Photo, photo.id).brightness_percent == 120
      refute edited_src(view, photo) == before

      for _ <- 1..7, do: view |> element("#brightness-down") |> render_click()
      assert has_element?(view, "#brightness-down[disabled]")
      refute has_element?(view, "#brightness-up[disabled]")

      for _ <- 1..15, do: view |> element("#brightness-up") |> render_click()
      assert has_element?(view, "#brightness-up[disabled]")
      refute has_element?(view, "#brightness-down[disabled]")
    end

    test "a person picks the description, and the pick needs one", %{conn: conn} do
      draft = Fixtures.photo_draft()
      photo = hd(Drafts.get_draft!(draft.id).photos)
      assert :ok = perform_job(EditPhoto, %{photo_id: photo.id})
      {:ok, canned} = Flipper.Descriptions.create_canned(%{title: "Towels", body: "Soft."})
      {:ok, view, _html} = live(conn, ~p"/drafts/#{draft}")

      assert has_element?(view, "#description-status", "Choosing description")

      view |> element("#photo-#{photo.id}-edited") |> render_click()
      assert render(view) =~ "Choose a description first."

      view
      |> form("#description-form", draft: %{canned_description_id: canned.id})
      |> render_change()

      assert has_element?(view, "#description-body", "Soft.")
      assert has_element?(view, "#description-status", "Personalizing")

      view |> element("#photo-#{photo.id}-edited") |> render_click()
      assert render(view) =~ "Still personalizing the description."

      Flipper.Describe.personalize(draft, canned.id)
      assert has_element?(view, "#description-body", "A test personalization.")
      refute has_element?(view, "#description-status")

      view |> element("#photo-#{photo.id}-edited") |> render_click()
      assert Repo.get!(Draft, draft.id).description == "Soft.\n\nA test personalization."
      refute has_element?(view, "#description-form")
    end

    test "a failed choice shows the error and retries", %{conn: conn} do
      {_view, draft, _photo} = edited_view(conn)

      Repo.get!(Draft, draft.id)
      |> Ecto.Changeset.change(canned_description_id: nil, description_error: "Claude refused")
      |> Repo.update!()

      Repo.update_all(Oban.Job, set: [state: "discarded"])
      {:ok, view, _html} = live(conn, ~p"/drafts/#{draft}")
      assert has_element?(view, "#description-error", "Claude refused")

      view |> element("#retry-description") |> render_click()
      refute has_element?(view, "#description-error")
      assert_enqueued(worker: Flipper.Workers.ChooseDescription, args: %{draft_id: draft.id})
    end

    test "a failed personalization shows the error and retries", %{conn: conn} do
      {_view, draft, _photo} = edited_view(conn)
      canned_id = Repo.get!(Draft, draft.id).canned_description_id

      Repo.get!(Draft, draft.id)
      |> Ecto.Changeset.change(personalization: nil, personalization_error: "Claude refused")
      |> Repo.update!()

      Repo.update_all(Oban.Job, set: [state: "discarded"])
      {:ok, view, _html} = live(conn, ~p"/drafts/#{draft}")
      assert has_element?(view, "#description-error", "Personalizing failed: Claude refused")

      view |> element("#retry-description") |> render_click()
      assert has_element?(view, "#description-status", "Personalizing")

      assert_enqueued(
        worker: Flipper.Workers.PersonalizeDescription,
        args: %{draft_id: draft.id, canned_description_id: canned_id}
      )
    end

    test "serves the edited photo and refuses a path outside the photo directory", %{conn: conn} do
      draft = Fixtures.photo_draft()
      photo = hd(Drafts.get_draft!(draft.id).photos)

      assert get(conn, ~p"/photos/#{photo}/edited").status == 404

      assert :ok = perform_job(EditPhoto, %{photo_id: photo.id})
      conn = get(build_conn(), ~p"/photos/#{photo}/edited")
      assert conn.status == 200
      assert ["image/png" <> _] = get_resp_header(conn, "content-type")
      assert conn.resp_body == "1.jpg 1 2 3 4 110 0"

      outside = Path.join(System.tmp_dir!(), "flipper-outside-#{photo.id}.png")
      File.write!(outside, "nope")

      photo
      |> Ecto.Changeset.change(edited_path: outside)
      |> Repo.update!()

      assert get(build_conn(), ~p"/photos/#{photo}/edited").status == 404
    end
  end

  defp edited_view(conn, photos \\ 1) do
    draft = Fixtures.photo_draft(photos)
    {:ok, view, _html} = live(conn, ~p"/drafts/#{draft}")
    photo = hd(draft.photos)
    assert :ok = perform_job(EditPhoto, %{photo_id: photo.id})
    Flipper.Describe.describe(draft)
    {view, draft, photo}
  end

  defp edited_src(view, photo) do
    [src] = Regex.run(~r{/photos/#{photo.id}/edited\?v=\d+}, render(view))
    src
  end

  defp insert_draft do
    Repo.insert!(%Draft{ebay_draft_id: "5345502780022", state: "photos_taken"})
  end

  defp insert_photo(draft, position) do
    %Photo{}
    |> Photo.changeset(%{
      draft_id: draft.id,
      position: position,
      original_path: "/tmp/flipper-index-#{draft.id}-#{position}.jpg",
      original_content_type: "image/jpeg"
    })
    |> Repo.insert!()
  end
end
