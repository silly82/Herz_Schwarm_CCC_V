defmodule HerzSchwarmWeb.OtaAccessTest do
  use ExUnit.Case, async: false
  import Phoenix.ConnTest
  @endpoint HerzSchwarmWeb.Endpoint

  test "privater Ablagepfad gilt auch bei konfiguriertem Basisverzeichnis" do
    dir = Application.get_env(:herz_schwarm, :badge_ota_dir)
    old = System.get_env("HERZ_OTA_AP")

    on_exit(fn ->
      Application.put_env(:herz_schwarm, :badge_ota_dir, dir)
      if old, do: System.put_env("HERZ_OTA_AP", old), else: System.delete_env("HERZ_OTA_AP")
    end)

    Application.put_env(:herz_schwarm, :badge_ota_dir, "~/.local/share/herz-schwarm")
    System.put_env("HERZ_OTA_AP", "1")
    assert HerzSchwarm.BadgeOta.store_dir() == Path.expand("~/.local/share/herz-schwarm/private")
    System.delete_env("HERZ_OTA_AP")
    assert HerzSchwarm.BadgeOta.store_dir() == Path.expand("~/.local/share/herz-schwarm")
  end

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
