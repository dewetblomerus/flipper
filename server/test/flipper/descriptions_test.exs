defmodule Flipper.DescriptionsTest do
  use Flipper.DataCase, async: true
  use Oban.Testing, repo: Flipper.Repo

  alias Flipper.Ai
  alias Flipper.Descriptions
  alias Flipper.Drafts
  alias Flipper.Drafts.Draft
  alias Flipper.Photos
  alias Flipper.Workers.ChooseDescription
  alias Flipper.Workers.FetchDraft
  alias Flipper.Workers.PersonalizeDescription

  @goal "# Overall Goal & Directions\nThe personalization prompt."
  @rules "# System Rules\nWrite in plain text, with no HTML, markdown, or emoji."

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

  @tag prompts: false
  test "choosing without the classification prompt fails" do
    draft = fetched_draft()

    assert {:error, "the classification prompt is missing"} =
             perform_job(ChooseDescription, %{draft_id: draft.id})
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

  test "the draft waits for its personalization, and the pick writes both", %{towels: towels} do
    draft = fetched_draft()
    [photo] = Drafts.get_draft!(draft.id).photos
    :ok = perform_job(Flipper.Workers.EditPhoto, %{photo_id: photo.id})
    photo = Photos.get_photo!(photo.id)

    assert {:error, :no_description} = Photos.choose_edit(photo, true)

    {:ok, _draft} = Descriptions.pick(draft, towels.id)
    assert_enqueued(worker: PersonalizeDescription, args: %{canned_description_id: towels.id})
    assert {:error, :personalizing} = Photos.choose_edit(photo, true)
    assert Repo.get!(Draft, draft.id).state == "photos_taken"

    Req.Test.stub(Ai, &Req.Test.json(&1, personalization("Faded blue stripes.")))

    assert :ok =
             perform_job(PersonalizeDescription, %{
               draft_id: draft.id,
               canned_description_id: towels.id
             })

    assert Repo.get!(Draft, draft.id).state == "photo_edits_drafted"
    assert {:ok, _photo} = Photos.choose_edit(photo, true)

    draft = Repo.get!(Draft, draft.id)
    assert draft.description == "Soft.\n\nFaded blue stripes."
    assert {:error, :invalid_transition} = Descriptions.pick(draft, towels.id)
  end

  test "Claude's choice queues its personalization", %{towels: towels} do
    draft = fetched_draft()
    Req.Test.stub(Ai, &Req.Test.json(&1, answer("Vintage towels")))

    assert :ok = perform_job(ChooseDescription, %{draft_id: draft.id})

    assert_enqueued(
      worker: PersonalizeDescription,
      args: %{draft_id: draft.id, canned_description_id: towels.id}
    )
  end

  test "a personalization for a replaced description is dropped", %{
    towels: towels,
    new_item: new_item
  } do
    draft = fetched_draft()
    {:ok, _draft} = Descriptions.pick(draft, towels.id)
    {:ok, _draft} = Descriptions.pick(draft, new_item.id)

    assert :ok = Descriptions.personalize(draft.id, towels.id)
    assert %Draft{personalization: nil} = Repo.get!(Draft, draft.id)
  end

  test "personalization sends the snapshot's facts and the description's own prompt", %{
    towels: towels
  } do
    draft = fetched_draft()
    {:ok, _canned} = Descriptions.update_canned(towels, %{personalize_prompt: "Name the colors."})

    put_modules(draft, %{
      "CATEGORY" => %{"primaryCategory" => %{"name" => "categoryId", "value" => "Home > Towels"}},
      "ATTRIBUTES" => %{
        "attributeList" => [
          %{"name" => "attributes.Material", "groups" => ["REQUIRED"], "value" => ["Cotton"]},
          %{"name" => "attributes.Size", "groups" => ["REQUIRED"], "value" => []},
          %{"name" => "attributes.Color", "groups" => ["RECOMMENDED"], "value" => ["Blue"]}
        ]
      }
    })

    {:ok, _draft} = Descriptions.pick(draft, towels.id)
    parent = self()

    Req.Test.stub(Ai, fn conn ->
      {:ok, body, conn} = Plug.Conn.read_body(conn)
      body = Jason.decode!(body)
      [_image, text] = hd(body["messages"])["content"]
      send(parent, {:request, body["system"], text["text"]})
      Req.Test.json(conn, personalization("Blue cotton."))
    end)

    assert :ok = Descriptions.personalize(draft.id, towels.id)

    assert_received {:request, system, facts}

    assert system ==
             @goal <>
               "\n\n# Product Category Information, use only what can apply to this specific product\nName the colors.\n\n" <>
               @rules

    assert facts ==
             "Title: Vintage lamp\nCategory: Home > Towels\nMaterial: Cotton\nCanned description: Soft."
  end

  test "a failed personalization records its error, and retry queues it again", %{
    towels: towels
  } do
    draft = fetched_draft()
    {:ok, _draft} = Descriptions.pick(draft, towels.id)
    Req.Test.stub(Ai, &Req.Test.json(&1, %{"stop_reason" => "refusal", "content" => []}))

    args = %{draft_id: draft.id, canned_description_id: towels.id}
    assert {:error, "Claude refused"} = perform_job(PersonalizeDescription, args, attempt: 3)

    draft = Repo.get!(Draft, draft.id)
    assert draft.personalization_error == "Claude refused"

    Repo.update_all(Oban.Job, set: [state: "discarded"])
    assert {:ok, %Draft{personalization_error: nil}} = Descriptions.retry(draft)
    assert_enqueued(worker: PersonalizeDescription, args: args)
  end

  test "personalization without its own prompt skips that heading and ends with the rules", %{
    towels: towels
  } do
    draft = fetched_draft()
    {:ok, _draft} = Descriptions.pick(draft, towels.id)
    parent = self()

    Req.Test.stub(Ai, fn conn ->
      {:ok, body, conn} = Plug.Conn.read_body(conn)
      send(parent, {:system, Jason.decode!(body)["system"]})
      Req.Test.json(conn, personalization("Blue cotton."))
    end)

    assert :ok = Descriptions.personalize(draft.id, towels.id)

    assert_received {:system, system}
    assert system == @goal <> "\n\n" <> @rules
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

  defp put_modules(draft, modules) do
    snapshot = Repo.get_by!(Flipper.Drafts.Snapshot, draft_id: draft.id)

    snapshot
    |> Ecto.Changeset.change(modules: Map.merge(snapshot.modules, modules))
    |> Repo.update!()
  end

  defp personalization(text) do
    %{
      "stop_reason" => "end_turn",
      "content" => [%{"type" => "text", "text" => Jason.encode!(%{personalization: text})}]
    }
  end

  defp answer(title) do
    %{
      "stop_reason" => "end_turn",
      "content" => [%{"type" => "text", "text" => Jason.encode!(%{title: title})}]
    }
  end
end
