defmodule HerzSchwarmWeb.Endpoint do
  use Phoenix.Endpoint, otp_app: :herz_schwarm

  @session_options [
    store: :cookie,
    key: "_herz_schwarm_key",
    signing_salt: "hSchwarmS",
    same_site: "Lax"
  ]

  socket "/live", Phoenix.LiveView.Socket,
    websocket: [connect_info: [:peer_data, session: @session_options]],
    longpoll: [connect_info: [:peer_data, session: @session_options]]

  plug Plug.Static,
    at: "/",
    from: :herz_schwarm,
    gzip: false,
    only: HerzSchwarmWeb.static_paths()

  if code_reloading? do
    socket "/phoenix/live_reload/socket", Phoenix.LiveReloader.Socket
    plug Phoenix.LiveReloader
    plug Phoenix.CodeReloader
  end

  plug Plug.RequestId
  plug Plug.Telemetry, event_prefix: [:phoenix, :endpoint]

  plug Plug.Parsers,
    parsers: [:urlencoded, :multipart, :json],
    pass: ["*/*"],
    json_decoder: Phoenix.json_library()

  plug Plug.MethodOverride
  plug Plug.Head
  plug Plug.Session, @session_options
  plug HerzSchwarmWeb.Router
end
