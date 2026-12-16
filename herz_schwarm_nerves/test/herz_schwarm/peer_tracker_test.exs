defmodule HerzSchwarm.PeerTrackerMonitoringTest do
  use ExUnit.Case, async: false

  alias HerzSchwarm.{Bridge, EventLog, Metrics, PeerTracker}

  @mac "A0:F2:62:EC:3B:B4"

  setup do
    send(PeerTracker, {:bridge, :disconnected})
    send(PeerTracker, {:bridge, :connected})
    PeerTracker.get_status()
    Metrics.reset()
    EventLog.clear()
    :ok
  end

  defp peer(mac, rssi, age),
    do:
      send(
        PeerTracker,
        {:bridge, %{"evt" => "peer", "mac" => mac, "rssi" => rssi, "fw" => "1.3.0", "age" => age}}
      )

  defp sweep do
    send(PeerTracker, :sweep)
    PeerTracker.get_status()
  end

  defp messages, do: Enum.map(EventLog.entries(), &{&1.level, &1.message})

  test "peer-Events fuettern Metrics (RSSI, FW)" do
    peer(@mac, -70, 100)
    peer(@mac, -74, 100)
    PeerTracker.get_status()

    b = Metrics.snapshot().badges[@mac]
    assert b.samples == [-70, -74]
    assert b.fw == "1.3.0"
    assert b.online
  end

  test "Debug-Build behält die Patchversion und ist vom Release unterscheidbar" do
    info = %{
      "evt" => "peer",
      "mac" => @mac,
      "fw" => "1.9.0",
      "debug" => 1,
      "rssi" => -60,
      "age" => 10
    }

    send(PeerTracker, {:bridge, info})
    send(PeerTracker, {:bridge, %{"evt" => "peers"}})
    assert [%{fw: "1.9.0+debug.01"}] = PeerTracker.get_status().peers
    assert Metrics.snapshot().badges[@mac].fw == "1.9.0+debug.01"
  end

  test "Peer-Liste wird weiterhin erst nach dem peers-Marker uebernommen" do
    peer(@mac, -70, 100)
    assert PeerTracker.get_status().peers == []
    send(PeerTracker, {:bridge, %{"evt" => "peers"}})
    assert [%{mac: @mac, rssi: -70, fw: "1.3.0", age_ms: 100}] = PeerTracker.get_status().peers
  end

  test "get_status enthaelt keine internen Monitoring-Felder" do
    refute Map.has_key?(PeerTracker.get_status(), :offline)
  end

  test "Verschwinden wird einmal als :warn, Wiederkehr als :info protokolliert" do
    peer(@mac, -70, 60_000)
    sweep()
    sweep()

    assert [{:warn, msg}] = messages()
    assert msg =~ @mac and msg =~ "nicht mehr erreichbar"

    peer(@mac, -66, 0)
    sweep()

    assert {:info, "Badge #{@mac} wieder online"} in messages()
    assert length(messages()) == 2

    # stabil online -> kein weiterer Eintrag
    sweep()
    assert length(messages()) == 2
  end

  test "bei getrennter Bridge wird nicht gesweept" do
    peer(@mac, -70, 60_000)
    send(PeerTracker, {:bridge, :disconnected})
    sweep()
    assert messages() == []
  end

  defp mac_n(i),
    do: "00:00:00:00:" <> Base.encode16(<<div(i, 256)>>) <> ":" <> Base.encode16(<<rem(i, 256)>>)

  test "kompakte Gruppen werden nur vollständig übernommen" do
    row = ["A0F262EC3BB4", -60, "1.10.0", 1, 123]
    part = %{"evt" => "peer_batch", "at" => 0, "seq" => 7, "rows" => [row]}
    finish = %{"evt" => "peers", "seq" => 7, "batch" => 1, "n" => 1}
    send(PeerTracker, {:bridge, part})
    assert PeerTracker.get_status().peers == []
    assert Metrics.snapshot().badges == %{}
    send(PeerTracker, {:bridge, finish})
    assert [%{mac: @mac, fw: "1.10.0+debug.01"}] = peers = PeerTracker.get_status().peers

    for bad <- [
          %{part | "at" => 4},
          %{part | "rows" => [row, row]},
          %{part | "rows" => [[]]},
          %{part | "seq" => 8}
        ] do
      send(PeerTracker, {:bridge, bad})
      send(PeerTracker, {:bridge, finish})
      assert PeerTracker.get_status().peers == peers
    end

    send(PeerTracker, {:bridge, %{finish | "n" => 0}})
    assert PeerTracker.get_status().peers == []
  end

  defp pong, do: send(PeerTracker, {:bridge, %{"evt" => "pong", "peers" => 0}})
  defp peers_marker, do: send(PeerTracker, {:bridge, %{"evt" => "peers"}})

  test "verlorener peers-Marker: Batch bleibt auf 1000 begrenzt, neueste bleiben" do
    for n <- 1..1001, do: peer(mac_n(n), -70, 100)
    PeerTracker.get_status()

    peers_marker()
    peers = PeerTracker.get_status().peers

    assert length(peers) == 1000
    macs = Enum.map(peers, & &1.mac)
    assert mac_n(1001) in macs
    refute mac_n(1) in macs
  end

  test "doppelte MACs im Batch werden dedupliziert (letzter Wert gewinnt)" do
    peer(@mac, -70, 100)
    peer(@mac, -80, 200)
    peer(@mac, -90, 300)
    peers_marker()

    assert [%{mac: @mac, rssi: -90, age_ms: 300}] = PeerTracker.get_status().peers
  end

  test "pong beginnt einen neuen Batch: Rest eines frueheren Polls wird verworfen" do
    peer(mac_n(1), -70, 100)
    pong()
    peer(mac_n(2), -70, 100)
    peers_marker()

    assert [%{mac: mac}] = PeerTracker.get_status().peers
    assert mac == mac_n(2)
  end

  test "identify bei getrennter Bridge gibt den Fehler zurueck" do
    orig = :sys.get_state(Bridge)
    :sys.replace_state(Bridge, fn st -> %{st | connected: false} end)
    on_exit(fn -> :sys.replace_state(Bridge, fn st -> %{st | connected: orig.connected} end) end)

    assert {:error, :not_connected} = PeerTracker.identify(@mac)
  end
end
