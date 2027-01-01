defmodule FlipperWeb.DraftLiveTest do
  use FlipperWeb.ConnCase, async: true

  import Phoenix.LiveViewTest

  alias Flipper.Descriptions
  alias Flipper.Fixtures
  alias Flipper.Photos.Photo
  alias Flipper.Repo

  test "lists drafts with their first photo", %{conn: conn} do
    draft = Fixtures.draft()
    [first, note] = Repo.all(Ecto.assoc(draft, :photos)) |> Enum.sort_by(& &1.position)

    {:ok, _view, html} = live(conn, ~p"/drafts")

    assert html =~ "Listing Drafts"
    assert html =~ "Vintage lamp"
    assert html =~ "max-w-4xl"
    assert html =~ ~s(src="#{~p"/photos/#{first}/original"}")
    refute html =~ ~s(src="#{~p"/photos/#{note}/original"}")
  end

  test "heads an untitled draft with its number", %{conn: conn} do
    draft = Fixtures.draft(state: "grouped", title: nil)
    {:ok, view, html} = live(conn, ~p"/drafts/#{draft}")

    assert has_element?(view, "h1", "Draft #{draft.id}")
    assert html =~ "max-w-5xl"
  end

  test "a failed personalization shows the error", %{conn: conn} do
    {:ok, canned} = Descriptions.create_canned(%{title: "Lamps", body: "Lit."})

    draft =
      Fixtures.draft(canned_description_id: canned.id, personalization_error: "Claude refused")

    {:ok, view, _html} = live(conn, ~p"/drafts/#{draft}")
    assert has_element?(view, "#description-error", "Personalizing failed: Claude refused")

    view |> element("#retry-description") |> render_click()
    assert has_element?(view, "#description-status", "Personalizing")
  end

  test "serves a stored photo, and refuses a path outside the photo folder", %{conn: conn} do
    draft = Fixtures.draft()
    photo = Fixtures.photo(draft, 3)

    conn = get(conn, ~p"/photos/#{photo}/original")
    assert conn.status == 200
    assert conn.resp_body == "jpeg-3"
    assert ["image/jpeg" <> _] = get_resp_header(conn, "content-type")

    outside = Path.join(System.tmp_dir!(), "flipper-outside-#{photo.id}.jpg")
    File.write!(outside, "nope")
    on_exit(fn -> File.rm(outside) end)

    for path <- [outside, Path.relative_to(outside, Flipper.Photos.path("."), force: true)] do
      Repo.get!(Photo, photo.id) |> Ecto.Changeset.change(original_path: path) |> Repo.update!()
      assert get(build_conn(), ~p"/photos/#{photo}/original").status == 404
    end
  end
end
