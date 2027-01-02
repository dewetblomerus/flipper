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

  test "/drafts hides sent drafts until the switch is on", %{conn: conn} do
    sent = sent_without_photos()
    {:ok, view, _html} = live(conn, ~p"/drafts")
    refute has_element?(view, "#drafts-#{sent.id}")

    view |> form("#draft-filter") |> render_change(%{"sent" => "true"})
    assert_patch(view, ~p"/drafts?sent=true")
    assert has_element?(view, "#drafts-#{sent.id}")

    # A hidden draft leaves the selection.
    view |> element("#select-#{sent.id}") |> render_click()
    view |> form("#draft-filter") |> render_change(%{"sent" => "false"})
    assert_patch(view, ~p"/drafts")
    refute has_element?(view, "#drafts-#{sent.id}")
    refute has_element?(view, "#delete-selected")
  end

  test "a sent draft without photos shows on /drafts", %{conn: conn} do
    sent = sent_without_photos()
    unsent = Fixtures.draft()

    {:ok, view, html} = live(conn, ~p"/drafts?sent=true")

    assert has_element?(view, "#drafts-#{sent.id}")
    refute has_element?(view, "#drafts-#{sent.id} img")
    assert has_element?(view, "#drafts-#{unsent.id} img")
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
