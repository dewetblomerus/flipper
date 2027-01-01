defmodule FlipperWeb.AutoLiveTest do
  use FlipperWeb.ConnCase, async: true

  import Phoenix.LiveViewTest

  alias Flipper.Drafts
  alias Flipper.Fixtures
  alias Flipper.Repo

  test "has nothing to decide while no draft is waiting on a person", %{conn: conn} do
    draft = Fixtures.draft()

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

  test "keeps the shown draft when an older one starts waiting", %{conn: conn} do
    older = Fixtures.draft()
    newer = Fixtures.draft(description: "Soft.")
    {:ok, view, _html} = live(conn, ~p"/")
    assert shown?(view, newer)

    describe(older)

    assert shown?(view, newer)
    refute shown?(view, older)
  end

  defp describe(draft) do
    draft |> Ecto.Changeset.change(description: "Soft.") |> Repo.update!()
    Drafts.broadcast_changed(draft.id)
  end

  defp shown?(view, draft), do: has_element?(view, "#auto-send-#{draft.id}")
end
