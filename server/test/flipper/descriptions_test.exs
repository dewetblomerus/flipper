defmodule Flipper.DescriptionsTest do
  use Flipper.DataCase, async: true
  use Oban.Testing, repo: Flipper.Repo

  alias Flipper.Ai
  alias Flipper.Descriptions
  alias Flipper.Drafts
  alias Flipper.Drafts.Draft
  alias Flipper.Workers.ChooseDescription
  alias Flipper.Workers.FetchDraft

  setup do
    {:ok, towels} = Descriptions.create_canned(%{title: "Vintage towels", body: "Soft."})
    {:ok, new_item} = Descriptions.create_canned(%{title: "New item", body: "Brand new."})
    %{towels: towels, new_item: new_item}
  end

  test "photos_taken queues Claude's choice, which the job saves", %{towels: towels} do
    draft = fetched_draft()
    assert_enqueued(worker: ChooseDescription, args: %{draft_id: draft.id})

    Req.Test.stub(Ai, &Req.Test.json(&1, answer("Vintage towels")))
    assert :ok = perform_job(ChooseDescription, %{draft_id: draft.id})

    assert Repo.get!(Draft, draft.id).canned_description_id == towels.id
  end

  test "Claude gets the title and the condition eBay shows as selected" do
    draft = fetched_draft()

    condition = %{
      "_type" => "ConditionViewHelix",
      "conditionField" => %{
        "name" => "condition",
        "value" => 1000,
        "options" => [
          %{"value" => 1000, "label" => %{"textSpans" => [%{"text" => "New"}]}},
          %{"value" => 3000, "label" => %{"textSpans" => [%{"text" => "Used"}]}}
        ]
      }
    }

    snapshot = Repo.get_by!(Flipper.Drafts.Snapshot, draft_id: draft.id)

    snapshot
    |> Ecto.Changeset.change(modules: Map.put(snapshot.modules, "CONDITION", condition))
    |> Repo.update!()

    parent = self()

    Req.Test.stub(Ai, fn conn ->
      {:ok, body, conn} = Plug.Conn.read_body(conn)
      [_image, text] = hd(Jason.decode!(body)["messages"])["content"]
      send(parent, {:facts, text["text"]})
      Req.Test.json(conn, answer("New item"))
    end)

    assert :ok = perform_job(ChooseDescription, %{draft_id: draft.id})
    assert_received {:facts, "Title: Vintage lamp\nCondition: New"}
  end

  test "a person's pick stays", %{new_item: new_item} do
    draft = fetched_draft()
    {:ok, _draft} = Descriptions.pick(draft, new_item.id)

    assert :ok = perform_job(ChooseDescription, %{draft_id: draft.id})
    assert Repo.get!(Draft, draft.id).canned_description_id == new_item.id
  end

  test "the last failed attempt records the error, and retry clears it" do
    draft = fetched_draft()
    Req.Test.stub(Ai, &Req.Test.json(&1, %{"stop_reason" => "refusal", "content" => []}))

    assert {:error, "Claude refused"} =
             perform_job(ChooseDescription, %{draft_id: draft.id}, attempt: 3)

    draft = Repo.get!(Draft, draft.id)
    assert draft.description_error == "Claude refused"

    Repo.update_all(Oban.Job, set: [state: "discarded"])
    assert {:ok, %Draft{description_error: nil}} = Descriptions.retry(draft)
    assert_enqueued(worker: ChooseDescription, args: %{draft_id: draft.id})
  end

  test "the pick needs a description, and writes it", %{towels: towels} do
    draft = fetched_draft()
    [photo] = Drafts.get_draft!(draft.id).photos
    :ok = perform_job(Flipper.Workers.EditPhoto, %{photo_id: photo.id})
    photo = Drafts.get_photo!(photo.id)

    assert {:error, :no_description} = Drafts.choose_edit(photo, true)

    {:ok, _draft} = Descriptions.pick(draft, towels.id)
    assert {:ok, _photo} = Drafts.choose_edit(photo, true)

    draft = Repo.get!(Draft, draft.id)
    assert draft.description == "Soft."
    assert {:error, :invalid_transition} = Descriptions.pick(draft, towels.id)
  end

  test "html escapes the text and makes paragraphs" do
    assert Descriptions.html("Soft & <clean>\nline two\r\n\r\nShips fast.\n") ==
             "<p>Soft &amp; &lt;clean&gt;<br>line two</p><p>Ships fast.</p>"
  end

  test "titles are unique" do
    assert {:error, changeset} = Descriptions.create_canned(%{title: "New item", body: "x"})
    assert "has already been taken" in errors_on(changeset).title
  end

  defp fetched_draft do
    {:ok, draft} = Drafts.paste_url("https://www.ebay.com/lstng?draft_id=7")
    :ok = perform_job(FetchDraft, %{draft_id: draft.id})
    Repo.get!(Draft, draft.id)
  end

  defp answer(title) do
    %{
      "stop_reason" => "end_turn",
      "content" => [%{"type" => "text", "text" => Jason.encode!(%{title: title})}]
    }
  end
end
