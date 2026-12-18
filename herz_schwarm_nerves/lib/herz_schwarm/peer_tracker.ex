defmodule HerzSchwarm.PeerTracker do
  @moduledoc """
  Tracks bridge status and peer information from bridge events.
  Subscribes to bridge PubSub events and re-broadcasts peer updates.

  Peer-Liste: die Bridge (FW >= 0.2.0) antwortet auf "peers" mit je einer
  "peer"-Zeile und einer abschliessenden "peers"-Zeile; erst dann wird die
  gesammelte Liste uebernommen (keine halben Listen in der UI).

  Monitoring: jedes `peer`-Event geht (mit RSSI, FW und Alter) an
  `HerzSchwarm.Metrics`. Ein Sweep (1 s) vergleicht `Metrics.offline_badges/0`
  mit dem zuletzt bekannten Stand und protokolliert Verschwinden (`:warn`) und
  Wiederkehr (`:info`) im `HerzSchwarm.EventLog`. Waehrend die Bridge getrennt
  ist, wird nicht gesweept (sonst wuerden alle Badges als verschwunden gemeldet).
  """

  use GenServer
  require Logger

  @pubsub HerzSchwarm.PubSub
  @bridge_topic "bridge:events"
  @topic "peers:count"

  @sweep_ms 1_000

  # Obergrenze fuer einen Peer-Batch (mehr Badges gibt es im Schwarm nicht).
  @max_peers 1_000

  alias HerzSchwarm.{Bridge, EventLog, Metrics}

  defstruct [
    :bridge_connected,
    :peer_count,
    :batch,
    :last_pong,
    :snapshot_ms,
    peers: [],
    pending: [],
    offline: MapSet.new()
  ]

  # --- Public API ---

  def start_link(opts) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  def get_status do
    GenServer.call(__MODULE__, :get_status)
  end

  def topic, do: @topic

  @doc """
  "Badge finden": nur das Badge mit dieser MAC blinkt ~10 s gruen (Badge-FW >= 1.3.0,
  Bridge-FW >= 0.2.0). MAC wie in der Peer-Liste, z. B. "A0:F2:62:EC:3B:B4".
  """
  def identify(mac) when is_binary(mac) do
    mac = String.upcase(mac)

    if not String.starts_with?(mac, ["03:48:45:52:42:", "03:48:45:52:54:"]) and
         mac not in ["03:48:45:52:5A:00", "03:48:45:52:5A:01"] and
         Regex.match?(~r/\A[0-9A-F]{2}(:[0-9A-F]{2}){5}\z/, mac) do
      # Fehler (z. B. Bridge getrennt) werden durchgereicht, damit die UI sie anzeigen kann.
      with {:ok, _seq} <- Bridge.send_command(%{cmd: "identify", mac: mac}) do
        Metrics.increment(:identifies)
        Metrics.increment(:commands_sent)
        EventLog.log(:info, "peer", "Identify gesendet an #{mac}")
        :ok
      end
    else
      {:error, :invalid_mac}
    end
  end

  # --- Callbacks ---

  @impl true
  def init(_opts) do
    Phoenix.PubSub.subscribe(@pubsub, @bridge_topic)
    Process.send_after(self(), :sweep, @sweep_ms)

    state = %__MODULE__{
      bridge_connected: false,
      peer_count: 0,
      last_pong: nil
    }

    {:ok, state}
  end

  @impl true
  def handle_call(:get_status, _from, state) do
    {:reply, state |> Map.from_struct() |> Map.drop([:offline, :batch]), state}
  end

  @impl true
  def handle_info({:bridge, :connected}, state) do
    state = %{state | bridge_connected: true}
    broadcast_status(state)
    {:noreply, state}
  end

  def handle_info({:bridge, :disconnected}, state) do
    # Reset peer state on disconnect — peers are no longer reachable
    state = %{
      state
      | bridge_connected: false,
        peer_count: 0,
        last_pong: nil,
        peers: [],
        batch: nil,
        pending: [],
        offline: MapSet.new()
    }

    broadcast_status(state)
    {:noreply, state}
  end

  def handle_info({:bridge, %{"evt" => "pong"} = pong}, state) do
    # Die Bridge antwortet auf einen Poll zuerst mit pong (status), dann mit den
    # peer-Zeilen. Ein pong markiert also den Beginn eines neuen Batches: ein
    # unvollstaendiger Rest eines frueheren Polls (verlorener "peers"-Marker) wird verworfen.
    # Ein pong impliziert zudem, dass die Bridge lebt: bridge_connected setzen.
    state = %{
      state
      | bridge_connected: true,
        peer_count: pong["peers"] || 0,
        last_pong: pong,
        batch: if(pong["streaming"], do: state.batch),
        pending: if(pong["streaming"], do: state.pending, else: [])
    }

    broadcast_status(state)
    {:noreply, state}
  end

  # Ab Bridge 0.7 werden ganze Gruppen erst nach dem Abschluss sichtbar.
  def handle_info({:bridge, %{"evt" => "peer_batch"} = msg}, state) do
    batch = append_batch(state.batch, msg)
    {:noreply, %{state | batch: batch, pending: []}}
  end

  def handle_info({:bridge, %{"evt" => "peers", "batch" => 1} = msg}, state) do
    seq = msg["seq"]
    n = msg["n"]

    rows =
      case state.batch do
        {^seq, rows} when map_size(rows) == n -> Map.values(rows)
        nil when n == 0 and is_integer(seq) -> []
        _ -> nil
      end

    state = %{state | batch: nil, pending: []}

    if rows do
      for p <- rows, do: Metrics.add_rssi(p.mac, p.rssi, p.fw, p.age_ms)

      state = %{
        state
        | snapshot_ms: System.monotonic_time(:millisecond),
          peers: Enum.sort_by(rows, & &1.mac),
          peer_count: n
      }

      broadcast_status(state)
      {:noreply, state}
    else
      {:noreply, state}
    end
  end

  def handle_info({:bridge, %{"evt" => "peer", "mac" => mac} = p}, state) do
    fw =
      case {p["fw"], p["debug"]} do
        {version, debug} when is_binary(version) and debug in 1..99 ->
          version <> "+debug." <> String.pad_leading(Integer.to_string(debug), 2, "0")

        {version, _} ->
          version || "?"
      end

    peer = %{mac: mac, rssi: p["rssi"], fw: fw, age_ms: p["age"]}
    Metrics.add_rssi(mac, p["rssi"], fw, p["age"])

    # Dedup nach MAC (letzter Wert gewinnt), Batch hart auf @max_peers begrenzt (neueste bleiben).
    pending =
      [peer | Enum.reject(state.pending, &(&1.mac == mac))]
      |> Enum.take(@max_peers)

    {:noreply, %{state | pending: pending}}
  end

  def handle_info({:bridge, %{"evt" => "peers"}}, state) do
    peers = Enum.sort_by(state.pending, & &1.mac)

    state = %{
      state
      | snapshot_ms: System.monotonic_time(:millisecond),
        peers: peers,
        pending: [],
        peer_count: length(peers)
    }

    broadcast_status(state)
    {:noreply, state}
  end

  def handle_info({:bridge, _event}, state) do
    {:noreply, state}
  end

  def handle_info(:sweep, state) do
    Process.send_after(self(), :sweep, @sweep_ms)
    {:noreply, if(state.bridge_connected, do: sweep_offline(state), else: state)}
  end

  defp append_batch(batch, %{"seq" => seq, "at" => at, "rows" => rows})
       when is_integer(seq) and is_list(rows) and length(rows) in 1..4 do
    current = if at == 0 and not match?({^seq, _}, batch), do: {seq, %{}}, else: batch

    with {^seq, acc} when map_size(acc) === at and at + length(rows) <= @max_peers <- current do
      Enum.reduce_while(rows, current, fn row, {_, seen} ->
        case decode_row(row) do
          %{mac: mac} = peer when not is_map_key(seen, mac) ->
            {:cont, {seq, Map.put(seen, mac, peer)}}

          _ ->
            {:halt, :invalid}
        end
      end)
    else
      _ -> :invalid
    end
  end

  defp append_batch(_, _), do: :invalid

  defp decode_row([hex, rssi, fw, debug, age])
       when is_binary(hex) and byte_size(hex) == 12 and rssi in -128..127 and
              is_binary(fw) and debug in 0..255 and age in 0..4_294_967_295 do
    if hex =~ ~r/\A[0-9A-F]{12}\z/ do
      mac = Enum.join(for(<<pair::binary-size(2) <- hex>>, do: pair), ":")

      version =
        if debug in 1..99,
          do: fw <> "+debug." <> String.pad_leading(to_string(debug), 2, "0"),
          else: fw

      %{mac: mac, rssi: rssi, fw: version, age_ms: age}
    end
  end

  defp decode_row(_), do: nil

  # Offline-Uebergaenge protokollieren (nur Aenderungen gegenueber dem letzten Sweep).
  defp sweep_offline(state) do
    offline = MapSet.new(Metrics.offline_badges())

    for mac <- MapSet.difference(offline, state.offline) do
      EventLog.log(
        :warn,
        "peer",
        "Badge #{mac} nicht mehr erreichbar (> #{Metrics.badge_offline_after_s()} s ohne Signal)"
      )
    end

    for mac <- MapSet.difference(state.offline, offline), Metrics.badge_online?(mac) do
      EventLog.log(:info, "peer", "Badge #{mac} wieder online")
    end

    %{state | offline: offline}
  end

  defp broadcast_status(state) do
    status = %{
      bridge_connected: state.bridge_connected,
      peer_count: state.peer_count,
      last_pong: state.last_pong,
      snapshot_ms: state.snapshot_ms,
      peers: state.peers
    }

    Phoenix.PubSub.broadcast(@pubsub, @topic, {:peers, status})
  end
end
