defmodule Flipper.Ebay.CookieAlertTest do
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog
  import Req.Test, only: [set_req_test_to_shared: 1]

  alias Flipper.Ebay.CookieAlert
  alias Flipper.Ebay.Session

  setup :set_req_test_to_shared

  setup do
    # The app's own alert would race these tests for the marker.
    :ok = Supervisor.terminate_child(Flipper.Supervisor, CookieAlert)
    on_exit(fn -> Supervisor.restart_child(Flipper.Supervisor, CookieAlert) end)

    path = Application.fetch_env!(:flipper, :ebay_cookie_path)
    files = [path, path <> ".rejected", path <> ".alerted"]
    previous = Application.get_env(:flipper, :ebay_cookie)
    Enum.each(files, &File.rm/1)
    Application.put_env(:flipper, :ebay_cookie, nil)
    Session.refresh()

    on_exit(fn ->
      Enum.each(files, &File.rm/1)

      if is_binary(previous) and previous != "" do
        Application.put_env(:flipper, :ebay_cookie, previous)
      else
        Application.delete_env(:flipper, :ebay_cookie)
      end

      Session.refresh()
    end)

    answer_with(200)
    %{marker: path <> ".alerted"}
  end

  test "alerts at start while no cookie is saved", %{marker: marker} do
    alert = start_alert(:alert)

    assert_received {:pushover,
                     %{
                       "token" => "app-token",
                       "user" => "user-key",
                       "title" => "Flipper needs an eBay cookie",
                       "message" => "No eBay cookie is saved.",
                       "priority" => "0"
                     }}

    assert File.exists?(marker)
    assert sync(alert)
    refute_received {:pushover, _params}
  end

  test "waits for the extension before alerting" do
    alert = start_alert(:alert, 100)

    send(alert, :grace_over)
    assert sync(alert)
    refute_received {:pushover, _params}

    assert_receive {:pushover, %{"message" => "No eBay cookie is saved."}}, 1_000
  end

  test "stays quiet when the extension saves a cookie in time" do
    alert = start_alert(:alert, 100)

    assert :ok = Session.set("secret-value")
    assert sync(alert)

    refute_receive {:pushover, _params}, 300
  end

  test "stays quiet while a cookie works" do
    assert :ok = Session.set("secret-value")

    alert = start_alert(:alert)

    assert sync(alert)
    refute_received {:pushover, _params}
  end

  test "alerts with eBay's reason when the cookie is rejected" do
    assert :ok = Session.set("secret-value")
    alert = start_alert(:alert)

    assert :ok = Session.reject("secret-value", 429, "eBay returned 429")
    assert sync(alert)

    assert_received {:pushover, %{"message" => "eBay rejected the cookie: eBay returned 429"}}
    refute_received {:pushover, _params}
  end

  test "another server sends nothing while the first one's alert stands" do
    start_alert(:first)
    start_alert(:second)

    assert_received {:pushover, _params}
    refute_received {:pushover, _params}
  end

  test "a saved cookie lets the next need alert again", %{marker: marker} do
    alert = start_alert(:alert)
    assert_received {:pushover, %{"message" => "No eBay cookie is saved."}}

    assert :ok = Session.set("secret-value")
    assert sync(alert)
    refute File.exists?(marker)

    assert :ok = Session.reject("secret-value", 403, "eBay returned 403")
    assert sync(alert)
    assert_received {:pushover, %{"message" => "eBay rejected the cookie: eBay returned 403"}}
  end

  test "a failed send is tried again at the next change", %{marker: marker} do
    answer_with(500)
    parent = self()

    log = capture_log(fn -> send(parent, {:alert, start_alert(:alert)}) end)

    assert log =~ "Cookie alert failed: Pushover returned 500"
    assert_received {:alert, alert}
    assert_received {:pushover, _params}
    refute File.exists?(marker)

    answer_with(200)
    send(alert, :ebay_session_changed)
    assert sync(alert)

    assert_received {:pushover, _params}
    assert File.exists?(marker)
  end

  defp start_alert(name, grace_ms \\ 0) do
    sync(
      start_supervised!(
        {CookieAlert,
         name: name,
         token: "app-token",
         user: "user-key",
         req_options: [plug: {Req.Test, __MODULE__}, retry: false],
         grace_ms: grace_ms},
        id: name
      )
    )
  end

  # Waits for the alert to finish what it was told.
  defp sync(alert) do
    _ = :sys.get_state(alert)
    alert
  end

  defp answer_with(status) do
    parent = self()

    Req.Test.stub(__MODULE__, fn conn ->
      {:ok, body, conn} = Plug.Conn.read_body(conn)
      send(parent, {:pushover, URI.decode_query(body)})
      Plug.Conn.send_resp(conn, status, "")
    end)
  end
end
