defmodule FlipperWeb.DraftListingTest do
  use FlipperWeb.ConnCase, async: true
  use Oban.Testing, repo: Flipper.Repo

  import Phoenix.LiveViewTest

  alias Flipper.Drafts.Draft
  alias Flipper.Fixtures
  alias Flipper.Photos
  alias Flipper.Repo
  alias Flipper.Workers.FillListing

  defp draft(fields) do
    draft = Fixtures.draft(fields)
    on_exit(fn -> File.rm_rf(Photos.path(Photos.draft_path(draft))) end)
    draft
  end

  test "a person changes the shipping policy and a category", %{conn: conn} do
    draft =
      draft(
        ebay_category_guess: "Home > Lamps",
        listing_choices: %{
          "ebay" => [["e1", "Home > Lamps"], ["e2", "Business > Other"]],
          "shipping" => [["111", "Ground $6.99"], ["222", "Ground $8.99"]]
        }
      )

    {:ok, view, _html} = live(conn, ~p"/drafts/#{draft}")

    view
    |> form("#listing-form")
    |> render_change(%{"_target" => ["listing", "shipping"], "listing" => %{"shipping" => "222"}})

    assert Repo.get!(Draft, draft.id).shipping_policy == "Ground $8.99"

    view
    |> form("#listing-form")
    |> render_change(%{"_target" => ["listing", "ebay"], "listing" => %{"ebay" => "e2"}})

    assert Repo.get!(Draft, draft.id).ebay_category == "Business > Other"
    assert has_element?(view, "#listing-status")
    assert_enqueued(worker: FillListing, args: %{draft_id: draft.id})
  end

  test "a failure can be retried", %{conn: conn} do
    draft = draft(listing_attributes: nil, listing_error: "Nifty isn't connected")
    {:ok, view, _html} = live(conn, ~p"/drafts/#{draft}")
    assert has_element?(view, "#listing-error", "Nifty isn't connected")

    view |> element("#retry-listing") |> render_click()

    refute has_element?(view, "#listing-error")
    assert_enqueued(worker: FillListing, args: %{draft_id: draft.id})
  end
end
