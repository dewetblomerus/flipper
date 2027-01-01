defmodule FlipperWeb.DeleteDraftTest do
  use FlipperWeb.ConnCase, async: true
  use Oban.Testing, repo: Flipper.Repo

  import Phoenix.LiveViewTest

  alias Flipper.Drafts
  alias Flipper.Drafts.Draft
  alias Flipper.Fixtures
  alias Flipper.Photos
  alias Flipper.Photos.Photo
  alias Flipper.Repo
  alias Flipper.Workers.WriteTitle

  defp draft(state \\ "titled") do
    draft =
      %Draft{
        folder: Ecto.UUID.generate(),
        state: state,
        title: "Lamp",
        description: "Soft."
      }
      |> struct!(Fixtures.listed())
      |> Repo.insert!()

    {draft, Fixtures.photo(draft, 1)}
  end

  defp assert_deleted({draft, photo}) do
    refute Repo.get(Draft, draft.id)
    refute Repo.get(Photo, photo.id)
    refute File.exists?(Photos.path(Photos.draft_path(draft)))
  end

  test "deletes a draft, its photos, and its jobs from its page", %{conn: conn} do
    {draft, _photo} = created = draft("grouped")
    Oban.insert!(WriteTitle.new(%{draft_id: draft.id}))
    {:ok, view, _html} = live(conn, ~p"/drafts/#{draft}")

    view |> element("#delete-draft") |> render_click()

    assert_redirect(view, ~p"/drafts")
    assert_deleted(created)
    refute_enqueued(worker: WriteTitle)
  end

  test "offers no delete while a draft is being sent", %{conn: conn} do
    {draft, _photo} = draft("sending")
    {:ok, view, _html} = live(conn, ~p"/drafts/#{draft}")

    refute has_element?(view, "#delete-draft")
    render_click(view, "delete")
    assert Repo.get(Draft, draft.id)

    {:ok, index, _html} = live(conn, ~p"/drafts")
    refute has_element?(index, "#select-#{draft.id}")
  end

  test "leaves the page of a draft deleted elsewhere", %{conn: conn} do
    {draft, _photo} = draft()
    {:ok, view, _html} = live(conn, ~p"/drafts/#{draft}")

    assert Drafts.delete_drafts([draft.id]) == 1

    assert_redirect(view, ~p"/drafts")
  end

  test "moves to the next decision after a delete on /", %{conn: conn} do
    {first, _photo} = created = draft()
    {second, _photo} = draft()
    {:ok, view, _html} = live(conn, ~p"/")
    child = find_live_child(view, "auto-send-#{first.id}")

    child |> element("#delete-draft") |> render_click()

    assert_deleted(created)
    assert find_live_child(view, "auto-send-#{second.id}")
  end

  test "deletes the selected drafts", %{conn: conn} do
    [{first, _} = one, {second, _} = two, {kept, _}] = [draft(), draft(), draft()]
    {:ok, view, _html} = live(conn, ~p"/drafts")
    refute has_element?(view, "#delete-selected")

    # A click beside the checkbox must not open the draft.
    assert has_element?(view, "#drafts-#{first.id} td[phx-click]")
    refute has_element?(view, "#drafts-#{first.id} td[phx-click] #select-#{first.id}")

    view |> element("#select-#{first.id}") |> render_click()
    view |> element("#select-#{second.id}") |> render_click()
    assert has_element?(view, "#delete-selected", "Delete 2 drafts")

    view |> element("#delete-selected") |> render_click()

    assert_deleted(one)
    assert_deleted(two)
    refute has_element?(view, "#drafts-#{first.id}")
    assert has_element?(view, "#drafts-#{kept.id}")
    refute has_element?(view, "#delete-selected")
  end
end
