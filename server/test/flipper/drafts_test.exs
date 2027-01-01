defmodule Flipper.DraftsTest do
  use Flipper.DataCase, async: true

  alias Flipper.Drafts
  alias Flipper.Drafts.Draft

  test "list_drafts puts the furthest along first, then the oldest listing" do
    undated = listed_draft(1, "photos_taken", nil)
    newer = listed_draft(2, "photos_taken", ~U[2026-11-20 00:00:00.000000Z])
    older = listed_draft(3, "photos_taken", ~U[2026-11-10 00:00:00.000000Z])
    waiting = listed_draft(4, "awaiting_sku", ~U[2026-11-01 00:00:00.000000Z])
    listed_draft(5, "finished", ~U[2026-11-24 00:00:00.000000Z])

    assert Enum.map(Drafts.list_drafts(), & &1.id) ==
             Enum.map([older, newer, undated, waiting], & &1.id)
  end

  test "list_drafts ranks every unfinished state" do
    drafts =
      Draft.states()
      |> Enum.with_index(1)
      |> Enum.map(fn {state, number} -> listed_draft(number, state, nil) end)

    unfinished = Enum.reject(drafts, &(&1.state == "finished"))

    assert Enum.map(Drafts.list_drafts(), & &1.id) ==
             Enum.map(Enum.reverse(unfinished), & &1.id)
  end

  defp listed_draft(ebay_draft_id, state, listed_at) do
    Repo.insert!(%Draft{
      ebay_draft_id: to_string(ebay_draft_id),
      state: state,
      listed_at: listed_at
    })
  end
end
