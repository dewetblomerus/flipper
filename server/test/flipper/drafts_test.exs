defmodule Flipper.DraftsTest do
  use Flipper.DataCase, async: true

  alias Flipper.Drafts
  alias Flipper.Drafts.Draft

  defp draft(state) do
    Repo.insert!(%Draft{folder: Ecto.UUID.generate(), state: state})
  end

  test "list_drafts leaves out sent drafts: furthest along first, then oldest" do
    older = draft("grouped")
    sending = draft("sending")
    newer = draft("grouped")
    titled = draft("titled")
    draft("sent")

    assert Enum.map(Drafts.list_drafts(), & &1.id) ==
             Enum.map([sending, titled, older, newer], & &1.id)
  end
end
