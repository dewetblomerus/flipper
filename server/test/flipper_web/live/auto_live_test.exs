defmodule FlipperWeb.AutoLiveTest do
  use FlipperWeb.ConnCase, async: true
  use Oban.Testing, repo: Flipper.Repo

  import Phoenix.LiveViewTest

  alias Flipper.Fixtures
  alias Flipper.Workers.EditPhoto

  test "has nothing to decide while no draft is waiting on a person", %{conn: conn} do
    draft = Fixtures.photo_draft()

    {:ok, view, _html} = live(conn, ~p"/")

    assert has_element?(view, "#auto-empty")
    refute shown?(view, draft)
  end

  test "the top bar links home, to drafts, and to Oban in a new tab", %{conn: conn} do
    {:ok, view, html} = live(conn, ~p"/")

    assert has_element?(view, "header a[href='/'] img")
    assert has_element?(view, "header a[href='/drafts']", "Drafts")
    assert has_element?(view, "header a[href='/oban'][target='_blank']", "Oban")
    refute html =~ "github.com"
    refute html =~ "phoenixframework.org"
    refute html =~ "hexdocs"
  end

  test "shows the oldest draft first, and a pick shows the next", %{conn: conn} do
    older = Fixtures.photo_draft()
    newer = Fixtures.photo_draft()
    edit(newer)
    edit(older)

    {:ok, view, _html} = live(conn, ~p"/")

    assert shown?(view, older)
    refute shown?(view, newer)

    pick_original(view, older)

    assert shown?(view, newer)
    refute shown?(view, older)

    pick_original(view, newer)

    assert has_element?(view, "#auto-empty")
  end

  test "shows a decision that arrives while the page is open", %{conn: conn} do
    draft = Fixtures.photo_draft()
    {:ok, view, _html} = live(conn, ~p"/")

    edit(draft)

    assert shown?(view, draft)
    [photo] = draft.photos
    assert has_element?(child(view, draft), "#photo-#{photo.id}-edited")
  end

  test "keeps the shown draft when an older one starts waiting", %{conn: conn} do
    older = Fixtures.photo_draft()
    newer = Fixtures.photo_draft()
    edit(newer)
    {:ok, view, _html} = live(conn, ~p"/")

    edit(older)

    assert shown?(view, newer)
    refute shown?(view, older)

    pick_original(view, newer)

    assert shown?(view, older)
  end

  test "redo edit moves on to the next draft", %{conn: conn} do
    first = Fixtures.photo_draft()
    second = Fixtures.photo_draft()
    edit(first)
    edit(second)
    {:ok, view, _html} = live(conn, ~p"/")

    view |> child(first) |> element("#redo-edits") |> render_click()

    assert shown?(view, second)
    refute shown?(view, first)
  end

  test "rotate keeps the shown draft", %{conn: conn} do
    first = Fixtures.photo_draft()
    second = Fixtures.photo_draft()
    edit(first)
    edit(second)
    {:ok, view, _html} = live(conn, ~p"/")

    view |> child(first) |> element("#rotate-right") |> render_click()

    assert shown?(view, first)
    refute shown?(view, second)
  end

  defp edit(%{photos: [photo]} = draft) do
    :ok = perform_job(EditPhoto, %{photo_id: photo.id})
    Flipper.Describe.describe(draft)
  end

  defp child_id(draft), do: "auto-photo_pick-#{draft.id}"

  defp child(view, draft), do: find_live_child(view, child_id(draft))

  defp shown?(view, draft), do: has_element?(view, "##{child_id(draft)}")

  defp pick_original(view, %{photos: [photo]} = draft) do
    view |> child(draft) |> element("#photo-#{photo.id}-original") |> render_click()
  end
end
