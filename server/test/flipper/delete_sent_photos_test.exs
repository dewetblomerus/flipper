defmodule Flipper.DeleteSentPhotosTest do
  use Flipper.DataCase, async: true
  use Oban.Testing, repo: Flipper.Repo

  alias Flipper.Drafts
  alias Flipper.Drafts.Draft
  alias Flipper.Fixtures
  alias Flipper.Photos
  alias Flipper.Workers.DeleteSentPhotos

  defp sent(days_ago) do
    at = DateTime.add(DateTime.utc_now(), -days_ago, :day)
    Fixtures.draft(state: "sent", nifty_sent_at: at)
  end

  defp folder?(draft), do: File.dir?(Photos.path(Photos.draft_path(draft)))

  test "deletes the photos of a draft sent more than 7 days ago, and keeps the draft" do
    old = sent(8)
    recent = sent(6)
    Drafts.subscribe()

    assert :ok = perform_job(DeleteSentPhotos, %{})

    refute folder?(old)
    assert folder?(recent)
    assert Repo.get(Draft, old.id)
    assert length(Drafts.get_draft!(old.id).photos) == 2

    id = old.id
    assert_received {:draft_changed, ^id}

    # A later run finds nothing left to delete.
    assert :ok = perform_job(DeleteSentPhotos, %{})
    refute_received {:draft_changed, ^id}
  end

  test "keeps the photos of an unsent draft, however old" do
    long_ago = ~U[2020-01-01 00:00:00.000000Z]

    drafts =
      for state <- ~w(grouped titled sending) do
        Fixtures.draft(state: state, inserted_at: long_ago, nifty_create_started_at: long_ago)
      end

    assert :ok = perform_job(DeleteSentPhotos, %{})

    assert Enum.all?(drafts, &folder?/1)
  end
end
