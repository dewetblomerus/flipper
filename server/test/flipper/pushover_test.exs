defmodule Flipper.PushoverTest do
  use ExUnit.Case, async: true

  alias Flipper.Pushover

  defp opts(extra \\ []) do
    [token: "app-token", user: "user-key", req_options: [plug: {Req.Test, __MODULE__}] ++ extra]
  end

  test "posts the message at normal priority" do
    parent = self()

    Req.Test.stub(__MODULE__, fn conn ->
      {:ok, body, conn} = Plug.Conn.read_body(conn)
      send(parent, {:request, conn.host, conn.request_path, URI.decode_query(body)})
      Plug.Conn.send_resp(conn, 200, ~s({"status":1}))
    end)

    assert :ok = Pushover.notify("A title", "A message", opts())

    assert_received {:request, "api.pushover.net", "/1/messages.json",
                     %{
                       "token" => "app-token",
                       "user" => "user-key",
                       "title" => "A title",
                       "message" => "A message",
                       "priority" => "0"
                     }}
  end

  test "returns the status Pushover refuses with" do
    Req.Test.stub(__MODULE__, &Plug.Conn.send_resp(&1, 400, ~s({"status":0})))

    assert {:error, "Pushover returned 400"} = Pushover.notify("A title", "A message", opts())
  end

  test "returns a transport failure" do
    Req.Test.stub(__MODULE__, &Req.Test.transport_error(&1, :econnrefused))

    assert {:error, reason} = Pushover.notify("A title", "A message", opts(retry: false))
    assert is_binary(reason)
  end
end
