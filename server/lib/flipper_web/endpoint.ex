defmodule FlipperWeb.Endpoint do
  use Phoenix.Endpoint, otp_app: :flipper

  @session_options [
    store: :cookie,
    key: "_flipper_key",
    signing_salt: "ONl5KovP",
    same_site: "Lax"
  ]

  socket "/live", Phoenix.LiveView.Socket,
    websocket: [connect_info: [session: @session_options]],
    longpoll: [connect_info: [session: @session_options]]

  plug Plug.Static,
    at: "/",
    from: :flipper,
    gzip: not code_reloading?,
    only: FlipperWeb.static_paths(),
    raise_on_missing_only: code_reloading?

  if code_reloading? do
    socket "/phoenix/live_reload/socket", Phoenix.LiveReloader.Socket
    plug Phoenix.LiveReloader
    plug Phoenix.CodeReloader
    plug Phoenix.Ecto.CheckRepoStatus, otp_app: :flipper
  end

  plug Phoenix.LiveDashboard.RequestLogger,
    param_key: "request_logger",
    cookie_key: "request_logger"

  plug Plug.RequestId
  plug Plug.Telemetry, event_prefix: [:phoenix, :endpoint], log: {__MODULE__, :log_level, []}

  plug :parse_body

  plug Plug.MethodOverride
  plug Plug.Head
  plug Plug.Session, @session_options
  plug FlipperWeb.Router

  @parsers Plug.Parsers.init(
             parsers: [:urlencoded, :multipart, :json],
             pass: ["*/*"],
             json_decoder: Phoenix.json_library()
           )

  # A share is a batch of full-size photos, far over the default 8 MB.
  @share_parsers Plug.Parsers.init(
                   parsers: [{:multipart, length: 1_000_000, file_length: 500_000_000}],
                   pass: ["*/*"]
                 )

  defp parse_body(%{path_info: ["share"]} = conn, _opts),
    do: Plug.Parsers.call(conn, @share_parsers)

  defp parse_body(conn, _opts), do: Plug.Parsers.call(conn, @parsers)

  @doc false
  # The extension asks every second whether to reload eBay.
  def log_level(%{path_info: ["api", "ebay_cookie", "reload"]}), do: false
  def log_level(_conn), do: :info
end
