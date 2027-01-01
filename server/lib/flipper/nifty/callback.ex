defmodule Flipper.Nifty.Callback do
  @moduledoc "Receives the browser's return from Nifty and hands its params to `pid`."
  @behaviour Plug

  @impl Plug
  def init(pid), do: pid

  @impl Plug
  def call(%{path_info: ["callback"]} = conn, pid) do
    conn = Plug.Conn.fetch_query_params(conn)
    send(pid, {:callback, conn.query_params})
    Plug.Conn.send_resp(conn, 200, "Done. Return to the terminal.")
  end

  def call(conn, _pid), do: Plug.Conn.send_resp(conn, 404, "")
end
