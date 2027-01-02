defmodule FlipperWeb.SentDraftTest do
  use FlipperWeb.ConnCase, async: true

  import Phoenix.LiveViewTest

  alias Flipper.Drafts
  alias Flipper.Fixtures

  defp sent_without_photos do
    draft =
      Fixtures.draft(state: "sent", nifty_sent_at: ~U[2020-01-01 00:00:00.000000Z])

    :ok = Drafts.delete_sent_photos()
    Drafts.get_draft!(draft.id)
  end

  test "a sent draft without photos shows on /drafts, after the unsent ones", %{conn: conn} do
    sent = sent_without_photos()
    unsent = Fixtures.draft()

    {:ok, view, html} = live(conn, ~p"/drafts")

    assert has_element?(view, "#drafts-#{sent.id}")
    refute has_element?(view, "#drafts-#{sent.id} img")
    assert has_element?(view, "#drafts-#{unsent.id} img")
    assert Enum.map(Drafts.list_drafts(), & &1.id) == [unsent.id, sent.id]
    assert html =~ sent.title
  end

  test "a sent draft's page loads without its photos", %{conn: conn} do
    draft = sent_without_photos()

    {:ok, view, _html} = live(conn, ~p"/drafts/#{draft}")

    assert has_element?(view, "#photos-deleted")
    assert has_element?(view, "#note")
    refute has_element?(view, "img[src*='/photos/']")
  end

  test "the photo pages say a deleted photo is gone", %{conn: conn} do
    [photo | _] = sent_without_photos().photos

    {:ok, index, _html} = live(conn, ~p"/photos?drafted=true")
    refute has_element?(index, "img[src*='/photos/']")

    {:ok, show, _html} = live(conn, ~p"/photos/#{photo}")
    assert has_element?(show, "#photo-deleted")
  end
end
