defmodule FlipperWeb.PhoneFlowTest do
  # The Nifty sign-in is a file.
  use FlipperWeb.ConnCase, async: false
  use Oban.Testing, repo: Flipper.Repo

  import Phoenix.LiveViewTest

  alias Flipper.Descriptions
  alias Flipper.Drafts.Draft
  alias Flipper.Nifty.Store
  alias Flipper.Photos
  alias Flipper.Repo
  alias Flipper.Workers

  setup do
    File.rm_rf!(Store.dir())
    on_exit(fn -> File.rm_rf!(Store.dir()) end)

    Store.write_session(%{
      "access_token" => "token",
      "expires_at" => System.os_time(:second) + 3600,
      "signed_in_at" => System.os_time(:second)
    })
  end

  test "a phone draft goes from upload to sent", %{conn: conn} do
    {:ok, canned} = Descriptions.create_canned(%{title: "Towels", body: "Soft."})
    stub_claude()
    stub_nifty()

    photos =
      for {name, data} <- [{"1.jpg", "item"}, {"2.jpg", "note"}] do
        path = Path.join(System.tmp_dir!(), "flow-#{System.unique_integer([:positive])}-#{name}")
        File.write!(path, data)
        on_exit(fn -> File.rm(path) end)
        %{path: path, content_type: "image/jpeg", filename: name}
      end

    for photo <- Photos.save_uploads(photos) do
      :ok = perform_job(Workers.ClassifyPhoto, %{photo_id: photo.id})
    end

    :ok = perform_job(Workers.GroupPhotos, %{})
    draft = Repo.one!(Draft)
    on_exit(fn -> File.rm_rf(Photos.path(Photos.draft_path(draft))) end)

    args = %{draft_id: draft.id}
    :ok = perform_job(Workers.WriteTitle, args)
    :ok = perform_job(Workers.ChooseDescription, args)
    args = Map.put(args, :canned_description_id, canned.id)
    :ok = perform_job(Workers.PersonalizeDescription, args)

    {:ok, view, _html} = live(conn, ~p"/drafts/#{draft}")
    view |> element("#send-to-nifty") |> render_click()
    :ok = perform_job(Workers.SendToNifty, %{draft_id: draft.id})

    assert %{state: "sent", description: "Soft.\n\nBlue.", nifty_sent_at: %DateTime{}} =
             Repo.reload!(draft)
  end

  # One answer holds every field a job reads. The photo whose bytes are "note" is the note.
  defp stub_claude do
    Req.Test.stub(Flipper.Ai, fn conn ->
      {:ok, body, conn} = Plug.Conn.read_body(conn)
      [image | _] = hd(Jason.decode!(body)["messages"])["content"]

      answer = %{
        has_note: Base.decode64!(image["source"]["data"]) == "note",
        note_text: "A-1 $5 good",
        sku: "A-1",
        price: 5,
        condition: "good",
        title: "Towels",
        personalization: "Blue."
      }

      Req.Test.json(conn, %{
        "stop_reason" => "end_turn",
        "content" => [%{"type" => "text", "text" => Jason.encode!(answer)}]
      })
    end)
  end

  defp stub_nifty do
    item = %{item: %{listings: [%{status: "DRAFTED"}], imageIds: ["img_1"]}}
    upload = %{uploadId: "upl_1", uploadUrl: "https://upload.test/1", contentType: "image/jpeg"}

    results = %{
      "create_draft_item" => %{itemId: "item_1"},
      "get_inventory_item" => put_in(item.item.imageIds, []),
      "get_photo_upload_url" => upload,
      "edit_item" => %{errors: [], marketplacesToRepublish: []},
      "apply_item_edits_action" => %{status: "EXECUTED"}
    }

    {:ok, applied} = Agent.start_link(fn -> false end)

    Req.Test.stub(Flipper.Nifty, fn conn ->
      {:ok, body, conn} = Plug.Conn.read_body(conn)

      case conn.method do
        "PUT" -> Plug.Conn.send_resp(conn, 200, "")
        _mcp -> mcp(conn, Jason.decode!(body), results, {item, applied})
      end
    end)
  end

  defp mcp(conn, %{"method" => "tools/call", "id" => id, "params" => params}, results, applied) do
    result = %{structuredContent: result(params["name"], results, applied)}
    Req.Test.json(conn, %{jsonrpc: "2.0", id: id, result: result})
  end

  defp mcp(conn, %{"id" => id}, _results, _applied),
    do: Req.Test.json(conn, %{jsonrpc: "2.0", id: id, result: %{}})

  defp mcp(conn, _notification, _results, _applied), do: Plug.Conn.send_resp(conn, 202, "")

  # The item shows its photos once the edits are applied.
  defp result("get_inventory_item" = name, results, {item, applied}),
    do: if(Agent.get(applied, & &1), do: item, else: results[name])

  defp result(name, results, {_item, applied}) do
    if name == "apply_item_edits_action", do: Agent.update(applied, fn _ -> true end)
    results[name]
  end
end
