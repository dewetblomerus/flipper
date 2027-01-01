defmodule Flipper.TitlesTest do
  use Flipper.DataCase, async: true
  use Oban.Testing, repo: Flipper.Repo

  alias Flipper.Drafts.Draft
  alias Flipper.Drafts.Titles
  alias Flipper.Photos.Photo
  alias Flipper.Workers.WriteTitle

  setup do
    draft = Repo.insert!(%Draft{state: "grouped", folder: Ecto.UUID.generate(version: 7)})
    dir = Flipper.Photos.draft_dir(draft)
    File.mkdir_p!(dir)
    on_exit(fn -> File.rm_rf(dir) end)

    for {position, fields} <- [
          {1, [has_note: false]},
          {2, [has_note: false]},
          {3, [has_note: true, note_text: "Chip on base", note_sku: "A-1"]}
        ] do
      path = Path.join(dir, "#{position}.jpg")
      File.write!(path, "jpeg-#{position}")

      photo = %Photo{
        draft_id: draft.id,
        position: position,
        original_path: path,
        original_content_type: "image/jpeg"
      }

      Repo.insert!(struct!(photo, fields))
    end

    %{draft: draft}
  end

  defp claude_answers(title) do
    test = self()

    Req.Test.stub(Flipper.Ai, fn conn ->
      {:ok, body, conn} = Plug.Conn.read_body(conn)
      send(test, {:asked, Jason.decode!(body)})

      Req.Test.json(conn, %{
        "stop_reason" => "end_turn",
        "content" => [%{"type" => "text", "text" => Jason.encode!(%{title: title})}]
      })
    end)
  end

  defp write(draft, opts \\ []) do
    result = perform_job(WriteTitle, %{draft_id: draft.id}, opts)
    {result, Repo.reload!(draft)}
  end

  test "titles the draft from its item photos and note text", %{draft: draft} do
    claude_answers("Vintage lamp")

    assert {:ok, %{title: "Vintage lamp", state: "titled"}} = write(draft)
    assert_enqueued(worker: Flipper.Workers.ChooseDescription, args: %{draft_id: draft.id})

    assert_received {:asked, %{"messages" => [%{"content" => content}], "system" => system}}
    assert system =~ "Trust the note"
    assert [first, second, %{"type" => "text", "text" => text}] = content

    assert Enum.map([first, second], &Base.decode64!(&1["source"]["data"])) ==
             ["jpeg-1", "jpeg-2"]

    assert text == "The human listing expert wrote this note: \"Chip on base\""
  end

  test "cuts a long title at a word", %{draft: draft} do
    claude_answers(String.duplicate("word ", 20))

    assert {:ok, %{title: title}} = write(draft)
    assert title == String.trim(String.duplicate("word ", 16))
  end

  test "records a failure on the last attempt, and retries it", %{draft: draft} do
    claude_answers(" ")

    assert {{:error, _reason}, %{title_error: nil}} = write(draft)

    assert {{:error, _reason}, %{title_error: "Claude wrote no title", state: "grouped"}} =
             write(draft, attempt: 3)

    assert :ok = Titles.retry(draft.id)
    assert Repo.reload!(draft).title_error == nil
    assert_enqueued(worker: WriteTitle, args: %{draft_id: draft.id})
  end

  test "records an error on an untitled draft with no job", %{draft: draft} do
    Titles.record_lost()
    assert Repo.reload!(draft).title_error == "Writing stopped before it finished"
  end
end
