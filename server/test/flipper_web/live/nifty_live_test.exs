defmodule FlipperWeb.NiftyLiveTest do
  # The sign-in is a file and the alert's Pushover stub is shared.
  use FlipperWeb.ConnCase, async: false
  use Oban.Testing, repo: Flipper.Repo

  import Phoenix.LiveViewTest

  alias Flipper.Nifty
  alias Flipper.Nifty.Store
  alias Flipper.Workers.AlertNiftyReconnect
  alias Flipper.Workers.CheckNifty

  setup do
    File.rm_rf!(Store.dir())
    on_exit(fn -> File.rm_rf!(Store.dir()) end)
  end

  test "Connect sends the browser to Nifty, and its return saves the sign-in", %{conn: conn} do
    stub_nifty()
    {:ok, view, _html} = live(conn, ~p"/nifty")
    assert has_element?(view, "#nifty-state", "Not connected.")
    assert has_element?(view, "#nifty-connect button", "Connect")

    conn = post(conn, ~p"/nifty/connect")
    query = conn |> redirected_to() |> URI.parse() |> Map.fetch!(:query) |> URI.decode_query()
    assert query["redirect_uri"] == url(~p"/nifty/callback")

    conn = get(conn, ~p"/nifty/callback?#{[code: "x", state: query["state"]]}")

    assert redirected_to(conn) == ~p"/nifty"
    assert Phoenix.Flash.get(conn.assigns.flash, :info) == "Nifty connected."
    assert_received {:token, %{"grant_type" => "authorization_code"}}
    assert {:connected, _since} = Nifty.status()
  end

  test "every page says to connect until Nifty is connected", %{conn: conn} do
    assert conn |> get(~p"/drafts") |> html_response(200) =~ "Connect Nifty."

    sign_in(System.os_time(:second) + 3600)
    refute conn |> get(~p"/drafts") |> html_response(200) =~ "nifty-banner"
  end

  test "a return this browser didn't start saves nothing", %{conn: conn} do
    conn = get(conn, ~p"/nifty/callback?code=x&state=y")

    assert Phoenix.Flash.get(conn.assigns.flash, :error) =~ "Connect again"
    assert Nifty.status() == :disconnected
  end

  test "the check makes one read call and keeps a working sign-in", %{conn: conn} do
    sign_in(System.os_time(:second) + 3600)
    stub_nifty()

    assert :ok = perform_job(CheckNifty, %{})

    assert_received {:mcp, "tools/call"}
    assert {:connected, _since} = Nifty.status()
    {:ok, view, _html} = live(conn, ~p"/drafts")
    refute render(view) =~ "nifty-banner"
  end

  test "a refused refresh shows the banner, alerts once, and sends nothing more", %{conn: conn} do
    sign_in(0)
    stub_nifty(token: 400)
    Nifty.subscribe()

    assert :ok = perform_job(CheckNifty, %{})
    assert_received :nifty_changed
    assert_received {:token, _}
    assert {:refused, reason} = Nifty.status()
    assert reason =~ "invalid_grant"

    assert :ok = perform_job(CheckNifty, %{})
    refute_received {:token, _}
    assert [_] = all_enqueued(worker: AlertNiftyReconnect)

    for path <- [~p"/", ~p"/drafts", ~p"/photos", ~p"/prompts", ~p"/nifty"] do
      assert conn |> get(path) |> html_response(200) =~ "Reconnect Nifty."
    end
  end

  test "a refused access token is a refused sign-in" do
    sign_in(System.os_time(:second) + 3600)
    stub_nifty(mcp: 401)

    assert :ok = perform_job(CheckNifty, %{})

    assert {:refused, "Nifty returned 401"} = Nifty.status()
    assert [_] = all_enqueued(worker: AlertNiftyReconnect)
  end

  test "a Nifty outage is not a refusal" do
    sign_in(0)
    stub_nifty(token: 500)

    assert {:error, _reason} = perform_job(CheckNifty, %{})

    assert {:connected, _since} = Nifty.status()
    assert [] = all_enqueued(worker: AlertNiftyReconnect)
  end

  test "reconnecting clears the banner", %{conn: conn} do
    sign_in(0)
    stub_nifty(token: 400)
    assert :ok = perform_job(CheckNifty, %{})
    {:ok, view, _html} = live(conn, ~p"/nifty")
    assert has_element?(view, "#nifty-state", "Nifty refused the sign-in")

    stub_nifty()
    pending = %{state: "s", client_id: "c", redirect_uri: "u", verifier: "v"}
    assert {:ok, _session} = Nifty.finish_sign_in(pending, %{"state" => "s", "code" => "x"})

    assert has_element?(view, "#nifty-state", "Connected since")
    refute conn |> get(~p"/drafts") |> html_response(200) =~ "nifty-banner"
  end

  test "the alert links to the page, and fails so it can retry" do
    parent = self()
    sign_in(0)
    stub_nifty(token: 400)
    assert :ok = perform_job(CheckNifty, %{})

    Req.Test.stub(Flipper.Pushover, fn conn ->
      {:ok, body, conn} = Plug.Conn.read_body(conn)
      send(parent, {:pushover, URI.decode_query(body)})
      Plug.Conn.send_resp(conn, 500, "")
    end)

    assert {:error, "Pushover returned 500"} = perform_job(AlertNiftyReconnect, %{})
    assert_received {:pushover, %{"message" => message}}
    assert message =~ url(~p"/nifty")
  end

  defp sign_in(expires_at) do
    Store.write_session(%{
      "client_id" => "client",
      "access_token" => "old",
      "refresh_token" => "refresh",
      "expires_at" => expires_at,
      "signed_in_at" => System.os_time(:second)
    })
  end

  # Answers Nifty's endpoints, reporting token and MCP calls to the test.
  defp stub_nifty(statuses \\ []) do
    parent = self()

    Req.Test.stub(Flipper.Nifty, fn conn ->
      {:ok, body, conn} = Plug.Conn.read_body(conn)
      answer(conn, conn.request_path, body, statuses, parent)
    end)
  end

  defp answer(conn, "/api/auth/oauth2/register", _body, _statuses, _parent),
    do: Req.Test.json(conn, %{client_id: "client"})

  defp answer(conn, "/api/auth/oauth2/token", body, statuses, parent) do
    send(parent, {:token, URI.decode_query(body)})

    case statuses[:token] do
      nil ->
        Req.Test.json(conn, %{access_token: "new", refresh_token: "next", expires_in: 3600})

      status ->
        conn |> Plug.Conn.put_status(status) |> Req.Test.json(%{error: "invalid_grant"})
    end
  end

  defp answer(conn, "/api/mcp", body, statuses, parent) do
    message = Jason.decode!(body)
    send(parent, {:mcp, message["method"]})

    cond do
      status = statuses[:mcp] -> Plug.Conn.send_resp(conn, status, "")
      id = message["id"] -> Req.Test.json(conn, %{jsonrpc: "2.0", id: id, result: %{}})
      true -> Plug.Conn.send_resp(conn, 202, "")
    end
  end
end
