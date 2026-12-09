defmodule FlipperWeb.EbayCookieControllerTest do
  use FlipperWeb.ConnCase, async: false
  use Oban.Testing, repo: Flipper.Repo

  import ExUnit.CaptureLog

  alias Flipper.Drafts
  alias Flipper.Ebay.Session
  alias Flipper.Repo
  alias Flipper.Workers.FetchDraft

  setup do
    path = Application.fetch_env!(:flipper, :ebay_cookie_path)
    File.rm(path)
    Session.refresh()

    on_exit(fn ->
      File.rm(path)
      Session.refresh()
    end)
  end

  defp post_cookie(conn, token, body) do
    conn
    |> put_req_header("authorization", "Bearer " <> token)
    |> post(~p"/api/ebay_cookie", body)
  end

  test "saves the cookie", %{conn: conn} do
    conn = post_cookie(conn, "test-extension-token", %{ebay_cookie: "secret-value"})

    assert response(conn, 204)
    assert Session.cookie() == "secret-value"
  end

  test "keeps the cookie out of the logs", %{conn: conn} do
    level = Logger.level()
    on_exit(fn -> Logger.configure(level: level) end)

    log =
      capture_log(fn ->
        Logger.configure(level: :debug)
        post_cookie(conn, "test-extension-token", %{ebay_cookie: "secret-value"})
        Logger.configure(level: level)
      end)

    assert log =~ ~s("ebay_cookie" => "[FILTERED]")
    refute log =~ "secret-value"
  end

  test "retries a failed read", %{conn: conn} do
    {:ok, draft} = Drafts.paste_url("https://www.ebay.com/lstng?draft_id=404")
    {:error, _} = perform_job(FetchDraft, %{draft_id: draft.id}, attempt: 3)
    Repo.update_all(Oban.Job, set: [state: "discarded"])

    post_cookie(conn, "test-extension-token", %{ebay_cookie: "secret-value"})

    assert_enqueued(priority: 2, worker: FetchDraft, args: %{draft_id: draft.id})
    assert Drafts.get_draft!(draft.id).fetch_error == nil
  end

  test "refuses a wrong token", %{conn: conn} do
    conn = post_cookie(conn, "wrong", %{ebay_cookie: "secret-value"})

    assert response(conn, 401)
    assert is_nil(Session.cookie())
  end

  test "refuses a missing token", %{conn: conn} do
    conn = post(conn, ~p"/api/ebay_cookie", %{ebay_cookie: "secret-value"})

    assert response(conn, 401)
    assert is_nil(Session.cookie())
  end

  test "refuses every token while none is set", %{conn: conn} do
    previous = Application.fetch_env!(:flipper, :extension_token)
    Application.put_env(:flipper, :extension_token, nil)
    on_exit(fn -> Application.put_env(:flipper, :extension_token, previous) end)

    conn = post_cookie(conn, "", %{ebay_cookie: "secret-value"})

    assert response(conn, 401)
  end

  test "refuses a blank cookie", %{conn: conn} do
    conn = post_cookie(conn, "test-extension-token", %{ebay_cookie: "  "})

    assert response(conn, 422)
    assert is_nil(Session.cookie())
  end
end
