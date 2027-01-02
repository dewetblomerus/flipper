defmodule Flipper.DraftsTest do
  use Flipper.DataCase, async: true

  alias Flipper.Drafts
  alias Flipper.Drafts.Draft

  defp draft(state, sent_at \\ nil) do
    Repo.insert!(%Draft{folder: Ecto.UUID.generate(), state: state, nifty_sent_at: sent_at})
  end

  test "list_drafts: furthest along first, then oldest; sent ones on request, latest first" do
    older = draft("grouped")
    sending = draft("sending")
    newer = draft("grouped")
    titled = draft("titled")
    sent_before = draft("sent", ~U[2026-01-01 00:00:00.000000Z])
    sent_after = draft("sent", ~U[2026-01-02 00:00:00.000000Z])

    unsent = [sending, titled, older, newer]
    assert Enum.map(Drafts.list_drafts(), & &1.id) == Enum.map(unsent, & &1.id)

    assert Enum.map(Drafts.list_drafts(sent: true), & &1.id) ==
             Enum.map(unsent ++ [sent_after, sent_before], & &1.id)
  end
end
