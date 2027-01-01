defmodule Flipper.NiftyTest do
  # Sets application env and the Mix shell.
  use ExUnit.Case, async: false

  alias Flipper.Nifty.{OAuth, Store}
  alias Mix.Tasks.Nifty

  @moduletag :tmp_dir

  setup %{tmp_dir: dir} do
    # The config's values are restored, so no later test reaches Nifty.
    config_dir = Application.fetch_env!(:flipper, :nifty_dir)
    Application.put_env(:flipper, :nifty_dir, dir)
    shell = Mix.shell()
    Mix.shell(Mix.Shell.Process)

    on_exit(fn ->
      Application.put_env(:flipper, :nifty_dir, config_dir)
      Mix.shell(shell)
    end)
  end

  defp sign_in(expires_at) do
    Store.write_session(%{
      "client_id" => "client",
      "access_token" => "old",
      "refresh_token" => "refresh",
      "expires_at" => expires_at,
      "signed_in_at" => System.os_time(:second) - 7 * 86_400
    })
  end

  # Answers the token and MCP endpoints, reporting each call to the test.
  defp stub_nifty(tool_result) do
    parent = self()

    Req.Test.stub(Flipper.Nifty, fn conn ->
      {:ok, body, conn} = Plug.Conn.read_body(conn)

      case conn.request_path do
        "/api/auth/oauth2/token" ->
          send(parent, {:token, URI.decode_query(body)})
          Req.Test.json(conn, %{access_token: "new", refresh_token: "next", expires_in: 3600})

        "/api/mcp" ->
          message = Jason.decode!(body)
          send(parent, {:mcp, message["method"], Plug.Conn.get_req_header(conn, "authorization")})
          mcp(conn, message, tool_result)
      end
    end)
  end

  defp mcp(conn, %{"method" => "initialize", "id" => id}, _tool_result) do
    conn
    |> Plug.Conn.put_resp_header("mcp-session-id", "session")
    |> Req.Test.json(%{jsonrpc: "2.0", id: id, result: %{}})
  end

  defp mcp(conn, %{"method" => "tools/call", "id" => id}, tool_result) do
    event = Jason.encode!(%{jsonrpc: "2.0", id: id, result: tool_result})

    conn
    |> Plug.Conn.put_resp_content_type("text/event-stream")
    |> Plug.Conn.send_resp(200, "event: message\ndata: #{event}\n\n")
  end

  defp mcp(conn, _notification, _tool_result), do: Plug.Conn.send_resp(conn, 202, "")

  test "check refreshes an expired token, saves the rotated one, and logs the day" do
    sign_in(0)
    stub_nifty(%{content: []})

    assert :ok = Nifty.command(["check"])

    assert_received {:token, %{"grant_type" => "refresh_token", "refresh_token" => "refresh"}}
    assert_received {:mcp, "tools/call", ["Bearer new"]}
    assert {:ok, %{"refresh_token" => "next"}} = Store.read_session()
    assert File.read!(Store.path("checks.log")) =~ "ok, 7 days after sign-in"
  end

  test "check reuses a token that is still valid" do
    sign_in(System.os_time(:second) + 3600)
    stub_nifty(%{content: []})

    assert :ok = Nifty.command(["check"])

    refute_received {:token, _}
  end

  test "a failed tool call is reported and logged" do
    sign_in(System.os_time(:second) + 3600)
    stub_nifty(%{isError: true, content: [%{type: "text", text: "Plan required"}]})

    assert {:error, message} = Nifty.command(["check"])
    assert message =~ "Plan required"
    assert File.read!(Store.path("checks.log")) =~ "failed"
  end

  test "call refuses publishing tools without any request" do
    for tool <- ~w(publish_drafts_action apply_item_edits_action delist_listings_action) do
      assert {:error, message} = Nifty.command(["call", tool])
      assert message =~ "isn't allowed"
    end
  end

  test "login serves the callback and saves the sign-in" do
    parent = self()

    Req.Test.stub(Flipper.Nifty, fn
      %{request_path: "/api/auth/oauth2/register"} = conn ->
        Req.Test.json(conn, %{client_id: "c"})

      conn ->
        send(parent, :token)
        Req.Test.json(conn, %{access_token: "a", refresh_token: "r", expires_in: 3600})
    end)

    login = Task.async(fn -> Nifty.command(["login"]) end)

    assert_receive {:mix_shell, :info, [message]}, 5000
    [url] = Regex.run(~r/https\S+/, message)
    query = URI.decode_query(URI.parse(url).query)
    callback = query["redirect_uri"] <> "?code=x&state=" <> query["state"]
    assert %{status: 200} = Req.get!(callback)

    assert :ok = Task.await(login)
    assert_received :token
    assert {:ok, %{"refresh_token" => "r"}} = Store.read_session()
  end

  test "sign-in checks the state and saves a private session" do
    stub_nifty(%{})

    pending = %{
      state: "s",
      client_id: "c",
      redirect_uri: "http://127.0.0.1/callback",
      verifier: "v"
    }

    assert {:error, _} = OAuth.finish(pending, %{"state" => "other", "code" => "x"})
    refute_received {:token, _}

    assert {:ok, _} = OAuth.finish(pending, %{"state" => "s", "code" => "x"})
    assert_received {:token, %{"code_verifier" => "v"}}
    assert Bitwise.band(File.stat!(Store.path("session.json")).mode, 0o777) == 0o600
  end
end
