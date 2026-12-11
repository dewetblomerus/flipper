defmodule FlipperWeb.DraftLiveTest do
  use FlipperWeb.ConnCase, async: true
  use Oban.Testing, repo: Flipper.Repo

  import Ecto.Query
  import Phoenix.LiveViewTest

  alias Flipper.Drafts
  alias Flipper.Drafts.Draft
  alias Flipper.Photos.Photo
  alias Flipper.Repo
  alias Flipper.Workers.EditPhoto
  alias Flipper.Workers.FetchDraft
  alias Flipper.Workers.UpdateEbayDraft

  @url "https://www.ebay.com/lstng?mode=SellLikeItem&draft_id=5345502780022"

  describe "Index" do
    test "lists drafts", %{conn: conn} do
      {:ok, draft} = Drafts.paste_url(@url)
      {:ok, _index_live, html} = live(conn, ~p"/drafts")

      assert html =~ "Listing Drafts"
      assert html =~ draft.ebay_draft_id
      assert html =~ "max-w-4xl"
      refute html =~ "/photos/"
    end

    test "shows the first photo before the draft id", %{conn: conn} do
      {:ok, draft} = Drafts.paste_url(@url)
      later = insert_photo(draft, 2)
      first = insert_photo(draft, 1)

      {:ok, _index_live, html} = live(conn, ~p"/drafts")

      assert html =~ ~s(src="#{~p"/photos/#{first}"}")
      refute html =~ ~s(src="#{~p"/photos/#{later}"}")
      assert html =~ ~r/src="#{Regex.escape(~p"/photos/#{first}")}"[\s\S]*#{draft.ebay_draft_id}/
    end

    test "pasting a draft URL opens the draft, and pasting it again opens the same draft", %{
      conn: conn
    } do
      {:ok, index_live, _html} = live(conn, ~p"/drafts")

      assert {:ok, form_live, form_html} =
               index_live
               |> element("a", "Paste a URL")
               |> render_click()
               |> follow_redirect(conn, ~p"/drafts/new")

      assert form_html =~ "max-w-2xl"
      refute form_html =~ "max-w-4xl"

      assert form_live
             |> form("#draft-form", draft: %{url: "https://example.com/lstng?draft_id=123"})
             |> render_change() =~ "is not an eBay draft URL"

      submit =
        form_live
        |> form("#draft-form", draft: %{url: @url})
        |> render_submit()

      assert {:error, {:live_redirect, %{to: path}}} = submit
      assert {:ok, show_live, _html} = follow_redirect(submit, conn, path)
      assert has_element?(show_live, "h1", "Draft")

      assert {:ok, index_live, _html} =
               show_live
               |> element("main a[href='/drafts']")
               |> render_click()
               |> follow_redirect(conn, ~p"/drafts")

      assert {:ok, form_live, _} =
               index_live
               |> element("a", "Paste a URL")
               |> render_click()
               |> follow_redirect(conn, ~p"/drafts/new")

      assert {:ok, show_live, _html} =
               form_live
               |> form("#draft-form", draft: %{url: @url})
               |> render_submit()
               |> follow_redirect(conn, path)

      assert has_element?(show_live, "h1", "Draft")
    end
  end

  describe "Show" do
    test "displays draft", %{conn: conn} do
      {:ok, draft} = Drafts.paste_url(@url)
      {:ok, view, html} = live(conn, ~p"/drafts/#{draft}")

      assert has_element?(view, "h1", "Draft #{draft.id}")
      assert html =~ "max-w-5xl"
      refute html =~ "max-w-2xl"
      refute html =~ "max-w-4xl"
      assert html =~ "Fetching title and photos."
      assert html =~ "Refresh"
    end

    test "refresh clears the fetch error and tries again", %{conn: conn} do
      {:ok, draft} = Drafts.paste_url("https://www.ebay.com/lstng?draft_id=404")
      assert {:error, _} = perform_job(FetchDraft, %{draft_id: draft.id}, attempt: 3)

      Repo.update_all(
        from(j in Oban.Job, where: j.state == "available"),
        set: [state: "discarded"]
      )

      {:ok, view, html} = live(conn, ~p"/drafts/#{draft}")
      assert html =~ "eBay did not return the draft"

      html = view |> element("#refresh-draft", "Refresh") |> render_click()
      assert html =~ "Fetching title and photos."
      refute html =~ "eBay did not return the draft"
      assert [_] = all_enqueued(worker: FetchDraft, args: %{draft_id: draft.id})
    end

    test "serves a stored photo", %{conn: conn} do
      {:ok, draft} = Drafts.paste_url(@url)
      assert :ok = perform_job(FetchDraft, %{draft_id: draft.id})

      photo = hd(Drafts.get_draft!(draft.id).photos)
      conn = get(conn, ~p"/photos/#{photo}")

      assert conn.status == 200
      assert ["image/jpeg" <> _] = get_resp_header(conn, "content-type")
    end

    test "shows only the first photo", %{conn: conn} do
      {:ok, draft} = Drafts.paste_url("https://www.ebay.com/lstng?draft_id=22")
      {:ok, view, _html} = live(conn, ~p"/drafts/#{draft}")
      assert :ok = perform_job(FetchDraft, %{draft_id: draft.id})

      [first, second] = Drafts.get_draft!(draft.id).photos
      assert has_element?(view, "#photo-#{first.id}-edited", "Editing")
      refute has_element?(view, "#photo-#{second.id}")

      assert :ok = perform_job(EditPhoto, %{photo_id: first.id})
      html = render(view)
      assert html =~ "/photos/#{first.id}/edited"
      refute has_element?(view, "#photo-#{second.id}")
    end

    test "shows the title and photos when the fetch finishes", %{conn: conn} do
      {:ok, draft} = Drafts.paste_url(@url)
      {:ok, view, _html} = live(conn, ~p"/drafts/#{draft}")

      assert :ok = perform_job(FetchDraft, %{draft_id: draft.id})

      html = render(view)
      assert has_element?(view, "h1", "Vintage lamp")
      refute html =~ "photos_taken"
      refute html =~ draft.ebay_draft_id
      assert html =~ "/photos/"
      assert html =~ "Editing"
      refute html =~ "Refresh"
    end

    test "shows the original and the edit, and redo runs the edit again", %{conn: conn} do
      {:ok, draft} = Drafts.paste_url(@url)
      {:ok, view, _html} = live(conn, ~p"/drafts/#{draft}")
      assert :ok = perform_job(FetchDraft, %{draft_id: draft.id})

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
      {view, draft, photo} = edited_view(conn, "22")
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
      {view, _draft, photo} = edited_view(conn, "22")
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

    test "lists the fields to remove below the photo", %{conn: conn} do
      {:ok, draft} = Drafts.paste_url("https://www.ebay.com/lstng?draft_id=22")
      {:ok, view, _html} = live(conn, ~p"/drafts/#{draft}")
      refute has_element?(view, "#field-removals")

      assert :ok = perform_job(FetchDraft, %{draft_id: draft.id})

      first = hd(Drafts.get_draft!(draft.id).photos)
      assert has_element?(view, "#photo-#{first.id} ~ #field-removals", "Color: Black")
      assert has_element?(view, "#field-removals", "Subtitle: Works")
      assert has_element?(view, "#field-removals", "Picking a photo also removes these fields")
      refute has_element?(view, "#field-removals", "Brand")
      refute has_element?(view, "#field-removals input")
    end

    test "picking the edit updates the eBay draft and finishes it", %{conn: conn} do
      {view, draft, photo} = edited_view(conn, "22")

      view |> element("#photo-#{photo.id}-edited") |> render_click()
      assert Repo.get!(Photo, photo.id).use_edited == true
      assert Drafts.get_draft!(draft.id).state == "field_removals_approved"
      assert has_element?(view, "#photo-#{photo.id}-edited[aria-pressed='true'][disabled]")
      assert has_element?(view, "#photo-#{photo.id}-original[disabled]")
      refute has_element?(view, "#redo-edits")
      refute has_element?(view, "#brightness-down")
      refute has_element?(view, "#brightness-up")
      refute has_element?(view, "#rotate-left")
      refute has_element?(view, "#rotate-right")
      assert has_element?(view, "#ebay-status", "Updating the eBay draft")
      assert has_element?(view, "#field-removals", "Color: Black")
      refute has_element?(view, "#field-removals", "Picking a photo")

      assert :ok = perform_job(UpdateEbayDraft, %{draft_id: draft.id})
      assert has_element?(view, "#ebay-status", "eBay draft updated")
      assert has_element?(view, "#field-removals", "Removed fields")
      assert has_element?(view, "#photo-#{photo.id}-original[disabled]")
    end

    test "a person picks the description, and the pick needs one", %{conn: conn} do
      {:ok, draft} = Drafts.paste_url("https://www.ebay.com/lstng?draft_id=7")
      {:ok, _view, _html} = live(conn, ~p"/drafts/#{draft}")
      assert :ok = perform_job(FetchDraft, %{draft_id: draft.id})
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
      {_view, draft, _photo} = edited_view(conn, "7")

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
      {_view, draft, _photo} = edited_view(conn, "7")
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

    test "picking the original approves it and the removals", %{conn: conn} do
      {view, draft, photo} = edited_view(conn, "22")

      view |> element("#photo-#{photo.id}-original") |> render_click()
      assert Repo.get!(Photo, photo.id).use_edited == false
      assert has_element?(view, "#photo-#{photo.id}-original[aria-pressed='true'][disabled]")
      assert has_element?(view, "#ebay-status", "Updating the eBay draft")
      assert [_] = all_enqueued(worker: UpdateEbayDraft, args: %{draft_id: draft.id})
    end

    test "lists only the approved fields", %{conn: conn} do
      {:ok, draft} = Drafts.paste_url("https://www.ebay.com/lstng?draft_id=22")
      assert :ok = perform_job(FetchDraft, %{draft_id: draft.id})

      Repo.get!(Draft, draft.id)
      |> Ecto.Changeset.change(state: "finished", approved_removals: ["subtitle"])
      |> Repo.update!()

      {:ok, view, _html} = live(conn, ~p"/drafts/#{draft}")

      assert has_element?(view, "#field-removals", "Subtitle: Works")
      refute has_element?(view, "#field-removals", "Color")
    end

    test "a failed eBay update shows the error and retries", %{conn: conn} do
      {view, draft, photo} = edited_view(conn, "500")
      view |> element("#photo-#{photo.id}-edited") |> render_click()

      assert {:error, _} = perform_job(UpdateEbayDraft, %{draft_id: draft.id}, attempt: 3)
      assert has_element?(view, "#ebay-status", "eBay returned 500")

      Repo.update_all(from(j in Oban.Job, where: j.state == "available"),
        set: [state: "discarded"]
      )

      view |> element("#retry-ebay") |> render_click()
      assert has_element?(view, "#ebay-status", "Updating the eBay draft")
      refute has_element?(view, "#retry-ebay")
      assert [_] = all_enqueued(worker: UpdateEbayDraft, args: %{draft_id: draft.id})
    end

    test "serves the edited photo and refuses a path outside the photo directory", %{conn: conn} do
      {:ok, draft} = Drafts.paste_url(@url)
      assert :ok = perform_job(FetchDraft, %{draft_id: draft.id})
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

  defp edited_view(conn, ebay_draft_id) do
    {:ok, draft} = Drafts.paste_url("https://www.ebay.com/lstng?draft_id=#{ebay_draft_id}")
    {:ok, view, _html} = live(conn, ~p"/drafts/#{draft}")
    assert :ok = perform_job(FetchDraft, %{draft_id: draft.id})
    photo = hd(Drafts.get_draft!(draft.id).photos)
    assert :ok = perform_job(EditPhoto, %{photo_id: photo.id})
    Flipper.Describe.describe(draft)
    {view, draft, photo}
  end

  defp edited_src(view, photo) do
    [src] = Regex.run(~r{/photos/#{photo.id}/edited\?v=\d+}, render(view))
    src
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
