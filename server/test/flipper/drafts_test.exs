defmodule Flipper.DraftsTest do
  use Flipper.DataCase, async: true

  alias Flipper.Drafts
  alias Flipper.Drafts.Draft

  defp draft(state, sent_at \\ nil) do
    Repo.insert!(%Draft{folder: Ecto.UUID.generate(), state: state, nifty_sent_at: sent_at})
  end

  test "list_drafts: furthest along first, then oldest, then sent, latest first" do
    older = draft("grouped")
    sending = draft("sending")
    newer = draft("grouped")
    titled = draft("titled")
    sent_before = draft("sent", ~U[2026-01-01 00:00:00.000000Z])
    sent_after = draft("sent", ~U[2026-01-02 00:00:00.000000Z])

    assert Enum.map(Drafts.list_drafts(), & &1.id) ==
             Enum.map([sending, titled, older, newer, sent_after, sent_before], & &1.id)
  end
end
