defmodule Flipper.PhoneDescriptionsTest do
  use Flipper.DataCase, async: true
  use Oban.Testing, repo: Flipper.Repo

  alias Flipper.Descriptions
  alias Flipper.Drafts.Draft
  alias Flipper.Photos.Photo
  alias Flipper.Workers.ChooseDescription
  alias Flipper.Workers.PersonalizeDescription

  setup do
    {:ok, towels} = Descriptions.create_canned(%{title: "Vintage towels", body: "Soft."})

    draft =
      Repo.insert!(%Draft{
        state: "titled",
        title: "Vintage lamp",
        folder: Ecto.UUID.generate(version: 7)
      })

    dir = Flipper.Photos.draft_dir(draft)
    File.mkdir_p!(dir)
    on_exit(fn -> File.rm_rf(dir) end)

    # The note comes first, so sending the first item photo has to skip it.
    for {position, has_note} <- [{1, true}, {2, false}] do
      path = Path.join(dir, "#{position}.jpg")
      File.write!(path, "jpeg-#{position}")

      Repo.insert!(%Photo{
        draft_id: draft.id,
        position: position,
        has_note: has_note,
        original_path: path,
        original_content_type: "image/jpeg"
      })
    end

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

  defp choose(draft) do
    claude_answers(%{title: "Vintage towels"})
    perform_job(ChooseDescription, %{draft_id: draft.id})
  end

  defp personalize(draft, canned, blurb, opts \\ []) do
    claude_answers(%{personalization: blurb})
    args = %{draft_id: draft.id, canned_description_id: canned.id}
    perform_job(PersonalizeDescription, args, opts)
  end

  test "a full note describes the draft, which stays titled", %{draft: draft, towels: towels} do
    note(draft, note_text: "Chip on base", note_condition: "Used", note_sku: "A-1")

    assert :ok = choose(draft)

    assert_received {:asked, "jpeg-2",
                     "Title: Vintage lamp\nThe human listing expert wrote this note: \"Chip on base\"\nCondition: Used"}

    assert :ok = personalize(draft, towels, "Warm glow.")
    assert_received {:asked, "jpeg-2", facts}

    assert facts ==
             "Title: Vintage lamp\nThe human listing expert wrote this note: \"Chip on base\"\nCondition: Used\nCanned description: Soft."

    assert %Draft{state: "titled", description: "Soft.\n\nWarm glow."} = Repo.reload!(draft)
  end

  test "the choice and the blurb are told to trust the note", context do
    %{draft: draft, towels: towels} = context
    note(draft, note_text: "Category: towels")

    :ok = choose(draft)
    assert_received {:system, system}
    assert system =~ "Trust the note"

    :ok = personalize(draft, towels, "Warm glow.")
    assert_received {:system, system}
    assert system =~ "Trust the note"
  end

  test "a note without a condition sends none", %{draft: draft} do
    note(draft, note_text: "Box 4")

    assert :ok = choose(draft)

    assert_received {:asked, _image,
                     "Title: Vintage lamp\nThe human listing expert wrote this note: \"Box 4\""}
  end

  test "a changed choice clears the description until its blurb", context do
    %{draft: draft, towels: towels} = context
    {:ok, lamps} = Descriptions.create_canned(%{title: "Lamps", body: "Lit."})
    :ok = choose(draft)
    :ok = personalize(draft, towels, "Warm glow.")

    {:ok, changed} = Descriptions.pick(Repo.reload!(draft), lamps.id)
    assert changed.description == nil

    :ok = personalize(draft, lamps, "Brass.")
    assert Repo.reload!(draft).description == "Lit.\n\nBrass."
  end

  test "a failed request records the error, and retry queues it again", %{draft: draft} do
    Req.Test.stub(Flipper.Ai, &Plug.Conn.send_resp(&1, 500, ""))

    assert {:error, reason} =
             perform_job(ChooseDescription, %{draft_id: draft.id}, attempt: 3)

    assert %Draft{description_error: ^reason} = failed = Repo.reload!(draft)
    assert {:ok, %Draft{description_error: nil}} = Descriptions.retry(failed)
    assert_enqueued(worker: ChooseDescription, args: %{draft_id: draft.id})
  end

  test "a description over 1,500 characters is an error", %{draft: draft, towels: towels} do
    :ok = choose(draft)
    # "Soft." and the blank line take 7.
    blurb = String.duplicate("a", 1494)

    assert {:error, reason} = personalize(draft, towels, blurb, attempt: 3)
    assert reason == "the description is 1501 characters, over the limit of 1500"

    assert %Draft{personalization_error: ^reason, description: nil} = Repo.reload!(draft)
  end

  test "a canned body over the limit asks Claude nothing", %{draft: draft, towels: towels} do
    :ok = choose(draft)
    assert_received {:asked, _image, _facts}
    {:ok, _canned} = Descriptions.update_canned(towels, %{body: String.duplicate("a", 1501)})

    assert {:error, _reason} = personalize(draft, towels, "Warm glow.")
    refute_received {:asked, _image, _facts}
  end
end
