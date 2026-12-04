defmodule Flipper.FakePushover do
  @moduledoc """
  Answers every Pushover request with 200, so the app's own alert sends nothing.
  """

  @behaviour Plug

  @impl true
  def init(opts), do: opts

  @impl true
  def call(conn, _opts), do: Plug.Conn.send_resp(conn, 200, ~s({"status":1}))
end
