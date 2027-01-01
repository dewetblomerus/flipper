defmodule Flipper.DescriptionsTest do
  use Flipper.DataCase, async: true
  use Oban.Testing, repo: Flipper.Repo

  alias Flipper.Descriptions
  alias Flipper.Drafts.Draft
  alias Flipper.Fixtures
  alias Flipper.Photos
  alias Flipper.Photos.Photo
  alias Flipper.Workers.DescribeDraft
  alias Flipper.Workers.PersonalizeDescription

  @goal "# Overall Goal & Directions\nThe personalization prompt."
  @rules "# System Rules\nWrite in plain text, with no HTML, markdown, or emoji."

  setup do
    {:ok, towels} = Descriptions.create_canned(%{title: "Vintage towels", body: "Soft."})

    draft =
      Repo.insert!(%Draft{state: "titled", title: "Vintage lamp", folder: Ecto.UUID.generate()})

    on_exit(fn -> File.rm_rf(Photos.path(Photos.draft_path(draft))) end)

    # The note comes first, so sending the first item photo has to skip it.
    Fixtures.photo(draft, 1, has_note: true)
    Fixtures.photo(draft, 2, has_note: false)

    %{draft: draft, towels: towels}
  end

  defp note(draft, fields) do
    Photo
    |> Repo.get_by!(draft_id: draft.id, has_note: true)
    |> Ecto.Changeset.change(fields)
    |> Repo.update!()
  end

  defp claude_answers(answer) do
    test = self()

    Req.Test.stub(Flipper.Ai, fn conn ->
      {:ok, body, conn} = Plug.Conn.read_body(conn)
      %{"messages" => [%{"content" => [image, text]}], "system" => system} = Jason.decode!(body)
      send(test, {:system, system})
      send(test, {:asked, Base.decode64!(image["source"]["data"]), text["text"]})

      Req.Test.json(conn, %{
        "stop_reason" => "end_turn",
        "content" => [%{"type" => "text", "text" => Jason.encode!(answer)}]
      })
    end)
  end

  @answer %{
    title: "Vintage towels",
    personalization: "Warm glow.",
    ebay_category: "Home > Lamps",
    poshmark_category: "Home > Decor"
  }

  defp run_describe(draft, answer \\ %{}) do
    claude_answers(Map.merge(@answer, answer))
    perform_job(DescribeDraft, %{draft_id: draft.id})
  end

  defp personalize(draft, canned, blurb, opts \\ []) do
    claude_answers(%{personalization: blurb})
    args = %{draft_id: draft.id, canned_description_id: canned.id}
    perform_job(PersonalizeDescription, args, opts)
  end

  test "one call chooses, personalizes, and guesses categories", context do
    %{draft: draft, towels: towels} = context
    {:ok, _canned} = Descriptions.update_canned(towels, %{personalize_prompt: "Name the colors."})
    note(draft, note_text: "Chip on base", note_condition: "Used", note_sku: "A-1")

    assert :ok = run_describe(draft)

    assert_received {:asked, "jpeg-2", facts}

    assert facts ==
             "Title: Vintage lamp\nThe human listing expert wrote this note: \"Chip on base\"\nCondition: Used\nCanned descriptions: \n\n## Vintage towels\nSoft.\n\n### Product Category Information, use only what can apply to this specific product\nName the colors."

    assert_received {:system, system}
    assert system =~ "# Choosing the Description\nThe classification prompt."
    assert system =~ @goal
    assert system =~ "# Categories\n"
    assert system =~ "Trust the note"

    assert %Draft{
             state: "titled",
             description: "Soft.\n\nWarm glow.",
             ebay_category_guess: "Home > Lamps",
             poshmark_category_guess: "Home > Decor"
           } = saved = Repo.reload!(draft)

    assert saved.canned_description_id == towels.id
    refute_enqueued(worker: PersonalizeDescription)
  end

  test "a note without a condition sends none", %{draft: draft} do
    note(draft, note_text: "Box 4")

    assert :ok = run_describe(draft)

    assert_received {:asked, _image, facts}

    assert facts =~
             "Title: Vintage lamp\nThe human listing expert wrote this note: \"Box 4\"\nCanned"
  end

  test "the blurb is told to trust the note", %{draft: draft, towels: towels} do
    note(draft, note_text: "Category: towels")
    {:ok, _draft} = Descriptions.pick(draft, towels.id)

    :ok = personalize(draft, towels, "Warm glow.")

    assert_received {:system, system}
    assert system =~ "Trust the note"
  end

  test "a changed choice clears the description until its blurb", %{draft: draft} do
    {:ok, lamps} = Descriptions.create_canned(%{title: "Lamps", body: "Lit."})
    :ok = run_describe(draft)

    {:ok, changed} = Descriptions.pick(Repo.reload!(draft), lamps.id)
    assert changed.description == nil

    :ok = personalize(draft, lamps, "Brass.")
    assert Repo.reload!(draft).description == "Lit.\n\nBrass."
  end

  test "a failed request records the error, and retry queues it again", %{draft: draft} do
    Req.Test.stub(Flipper.Ai, &Plug.Conn.send_resp(&1, 500, ""))

    assert {:error, reason} =
             perform_job(DescribeDraft, %{draft_id: draft.id}, attempt: 3)

    assert %Draft{description_error: ^reason} = failed = Repo.reload!(draft)
    assert {:ok, %Draft{description_error: nil}} = Descriptions.retry(failed)
    assert_enqueued(worker: DescribeDraft, args: %{draft_id: draft.id})
  end

  test "a description over 1,500 characters is an error", %{draft: draft, towels: towels} do
    {:ok, _draft} = Descriptions.pick(draft, towels.id)
    # "Soft." and the blank line take 7.
    blurb = String.duplicate("a", 1494)

    assert {:error, reason} = personalize(draft, towels, blurb, attempt: 3)
    assert reason == "the description is 1501 characters, over the limit of 1500"

    assert %Draft{personalization_error: ^reason, description: nil} = Repo.reload!(draft)
  end

  test "a canned body over the limit asks Claude nothing", %{draft: draft, towels: towels} do
    {:ok, _draft} = Descriptions.pick(draft, towels.id)
    {:ok, _canned} = Descriptions.update_canned(towels, %{body: String.duplicate("a", 1501)})

    assert {:error, _reason} = personalize(draft, towels, "Warm glow.")
    refute_received {:asked, _image, _facts}
  end

  test "a described description over the limit keeps the choice", context do
    %{draft: draft, towels: towels} = context

    assert :ok = run_describe(draft, %{personalization: String.duplicate("a", 1494)})

    saved = Repo.reload!(draft)
    assert saved.canned_description_id == towels.id
    assert saved.personalization_error =~ "over the limit"
    assert saved.description == nil
  end

  test "a person's pick stays, and categories are still guessed", %{draft: draft} do
    {:ok, lamps} = Descriptions.create_canned(%{title: "Lamps", body: "Lit."})
    {:ok, _draft} = Descriptions.pick(draft, lamps.id)

    assert :ok = run_describe(draft)

    saved = Repo.reload!(draft)
    assert saved.canned_description_id == lamps.id
    assert saved.personalization == nil
    assert saved.ebay_category_guess == "Home > Lamps"
  end

  test "a personalization for a replaced description is dropped", context do
    %{draft: draft, towels: towels} = context
    {:ok, lamps} = Descriptions.create_canned(%{title: "Lamps", body: "Lit."})
    {:ok, _draft} = Descriptions.pick(draft, towels.id)
    {:ok, _draft} = Descriptions.pick(draft, lamps.id)

    assert :ok = personalize(draft, towels, "Soft glow.")
    assert %Draft{personalization: nil} = Repo.reload!(draft)
  end

  test "the description's own prompt gets its own heading", context do
    %{draft: draft, towels: towels} = context
    {:ok, _canned} = Descriptions.update_canned(towels, %{personalize_prompt: "Name the colors."})
    {:ok, _draft} = Descriptions.pick(draft, towels.id)

    :ok = personalize(draft, towels, "Blue cotton.")

    assert_received {:system, system}

    assert system ==
             @goal <>
               "\n\n# Product Category Information, use only what can apply to this specific product\nName the colors.\n\n" <>
               @rules
  end

  test "personalization without its own prompt skips that heading", context do
    %{draft: draft, towels: towels} = context
    {:ok, _draft} = Descriptions.pick(draft, towels.id)

    :ok = personalize(draft, towels, "Blue cotton.")

    assert_received {:system, system}
    assert system == @goal <> "\n\n" <> @rules
  end

  test "a failed personalization records its error, and retry queues it again", context do
    %{draft: draft, towels: towels} = context
    {:ok, _draft} = Descriptions.pick(draft, towels.id)
    Req.Test.stub(Flipper.Ai, &Req.Test.json(&1, %{"stop_reason" => "refusal", "content" => []}))

    args = %{draft_id: draft.id, canned_description_id: towels.id}
    assert {:error, "Claude refused"} = perform_job(PersonalizeDescription, args, attempt: 3)

    failed = Repo.reload!(draft)
    assert failed.personalization_error == "Claude refused"

    Repo.update_all(Oban.Job, set: [state: "discarded"])
    assert {:ok, %Draft{personalization_error: nil}} = Descriptions.retry(failed)
    assert_enqueued(worker: PersonalizeDescription, args: args)
  end

  @tag prompts: false
  test "choosing without the classification prompt fails", %{draft: draft} do
    assert {:error, "the classification prompt is missing"} =
             perform_job(DescribeDraft, %{draft_id: draft.id})
  end

  test "the description is fixed once the draft is being sent", context do
    %{draft: draft, towels: towels} = context
    draft |> Ecto.Changeset.change(state: "sending") |> Repo.update!()

    assert {:error, :invalid_transition} = Descriptions.pick(draft, towels.id)
  end

  test "titles are unique" do
    assert {:error, changeset} = Descriptions.create_canned(%{title: "Vintage towels", body: "x"})
    assert "has already been taken" in errors_on(changeset).title
  end
end
