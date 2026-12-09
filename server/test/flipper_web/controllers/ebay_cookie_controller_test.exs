defmodule FlipperWeb.EbayCookieControllerTest do
  use FlipperWeb.ConnCase, async: false

  alias Flipper.Ebay.Session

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
    conn = post_cookie(conn, "test-extension-token", %{cookie: "secret-value"})

    assert response(conn, 204)
    assert Session.cookie() == "secret-value"
  end

  test "refuses a wrong token", %{conn: conn} do
    conn = post_cookie(conn, "wrong", %{cookie: "secret-value"})

    assert response(conn, 401)
    assert is_nil(Session.cookie())
  end

  test "refuses a missing token", %{conn: conn} do
    conn = post(conn, ~p"/api/ebay_cookie", %{cookie: "secret-value"})

    assert response(conn, 401)
    assert is_nil(Session.cookie())
  end

  test "refuses every token while none is set", %{conn: conn} do
    previous = Application.fetch_env!(:flipper, :extension_token)
    Application.put_env(:flipper, :extension_token, nil)
    on_exit(fn -> Application.put_env(:flipper, :extension_token, previous) end)

    conn = post_cookie(conn, "", %{cookie: "secret-value"})

    assert response(conn, 401)
  end

  test "refuses a blank cookie", %{conn: conn} do
    conn = post_cookie(conn, "test-extension-token", %{cookie: "  "})

    assert response(conn, 422)
    assert is_nil(Session.cookie())
  end
end
