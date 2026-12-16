defmodule HerzSchwarmWeb.OtaAccessTest do
  use ExUnit.Case, async: false
  import Phoenix.ConnTest
  @endpoint HerzSchwarmWeb.Endpoint

  test "Hotspot-Modus sperrt öffentliche Downloads und den alten Sammelstart" do
    old = System.get_env("HERZ_OTA_AP")

    on_exit(fn ->
      if old, do: System.put_env("HERZ_OTA_AP", old), else: System.delete_env("HERZ_OTA_AP")
    end)

    System.put_env("HERZ_OTA_AP", "1")
    assert get(build_conn(), "/firmware/badge.bin").status == 403
    ap = %{build_conn() | remote_ip: {10, 42, 0, 11}}
    assert get(ap, "/firmware/badge.bin").status == 403
    assert get(ap, "/").status == 403
    html = build_conn() |> get("/badge-update") |> html_response(200)
    assert html =~ "Herz-Schwarm-OTA"
    refute html =~ "Update an alle Badges senden"
  end
end
