defmodule HerzSchwarmWeb.FirmwareController do
  @moduledoc """
  Liefert die abgelegte Badge-Firmware fuer das Funk-Update aus
  (`GET /firmware/badge.bin`, siehe `HerzSchwarm.BadgeOta`).

  Private Images enthalten Zugangsdaten. Im AP-Betrieb nur aus dem Update-Netz
  und mit einem gültigen Nachweis der aktuellen Gruppe ausliefern.
  """

  import Plug.Conn

  def init(action), do: action

  def call(conn, :badge) do
    if HerzSchwarm.OtaBatch.managed?() do
      with {10, 42, 0, _} <- conn.remote_ip,
           [token] <- get_req_header(conn, "x-herz-ota"),
           true <- HerzSchwarm.OtaBatch.authorized?(token) do
        serve(conn)
      else
        _ -> send_resp(conn, 403, "Kein aktiver Update-Auftrag")
      end
    else
      serve(conn)
    end
  end

  defp serve(conn) do
    case HerzSchwarm.BadgeOta.info() do
      %{path: path} ->
        conn
        |> put_resp_header("cache-control", "no-store")
        |> put_resp_content_type("application/octet-stream")
        |> send_file(200, path)

      nil ->
        send_resp(conn, 404, "keine Badge-Firmware abgelegt")
    end
  end
end
