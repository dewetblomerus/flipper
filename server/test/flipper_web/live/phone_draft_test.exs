defmodule FlipperWeb.PhoneDraftTest do
  use FlipperWeb.ConnCase, async: true

  import Phoenix.LiveViewTest

  alias Flipper.Descriptions
  alias Flipper.Drafts.Draft
  alias Flipper.Drafts.Titles
  alias Flipper.Photos.Photo
  alias Flipper.Repo

  setup do
    draft =
      Repo.insert!(%Draft{state: "grouped", sku: "A-1", folder: Ecto.UUID.generate(version: 7)})

    photo = fn fields ->
      Repo.insert!(
        struct!(%Photo{original_path: "a.jpg", original_content_type: "image/jpeg"}, fields)
      )
    end

    item = photo.(draft_id: draft.id, position: 1, has_note: false)
    note = photo.(draft_id: draft.id, position: 2, has_note: true, note_text: "Box 4")
    %{draft: draft, item: item, note: note}
  end

  test "shows the note apart from the item photos", %{conn: conn, draft: draft} = context do
    {:ok, view, _html} = live(conn, ~p"/drafts/#{draft}")

    assert has_element?(view, "#note", "Box 4")
    assert has_element?(view, "#listing-details", "A-1")
    assert has_element?(view, "#item-photos #photo-#{context.item.id}")
    refute has_element?(view, "#item-photos #photo-#{context.note.id}")
    refute has_element?(view, "#description")
  end

  test "follows a failed title, and retries it", %{conn: conn, draft: draft} do
    {:ok, view, _html} = live(conn, ~p"/drafts/#{draft}")
    assert has_element?(view, "#title-status")

    Titles.record_error(draft.id, "Claude refused")
    assert has_element?(view, "#title-error", "Claude refused")

    view |> element("#retry-title") |> render_click()
    assert has_element?(view, "#title-status")
  end

  test "shows the description and its progress, errors, and choice", context do
    %{conn: conn, draft: draft} = context
    {:ok, canned} = Descriptions.create_canned(%{title: "Lamps", body: "Lit."})
    draft |> Ecto.Changeset.change(state: "titled", title: "Lamp") |> Repo.update!()
    {:ok, view, _html} = live(conn, ~p"/drafts/#{draft}")
    assert has_element?(view, "#description-status", "Choosing description")

    Descriptions.record_error(draft.id, "Claude refused")
    assert has_element?(view, "#description-error", "Claude refused")

    view |> element("#retry-description") |> render_click()
    assert has_element?(view, "#description-status", "Choosing description")

    view
    |> form("#description-form", draft: %{canned_description_id: canned.id})
    |> render_change()

    assert has_element?(view, "#description-status", "Personalizing")
    assert has_element?(view, "#description-body", "Lit.")
  end

  test "the photos page links grouped photos to their draft", %{conn: conn, draft: draft} do
    {:ok, view, _html} = live(conn, ~p"/photos?drafted=true")

    assert has_element?(view, ~s(#photos a[href="/drafts/#{draft.id}"]))
  end
end
