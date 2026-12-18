defmodule HerzSchwarm.OtaBatch do
  @moduledoc "Directly reachable badges only. At most ten outstanding updates."
  use GenServer
  alias HerzSchwarm.{BadgeOta, Bridge, BridgeUpdater, PeerTracker, FirmwareCheck}

  @unit "herz-ota.service"
  @idle %{
    active: false,
    message: "Bereit",
    total: 0,
    done: 0,
    missing: [],
    confirmed: [],
    target: nil,
    downloaded: []
  }

  def managed?, do: System.get_env("HERZ_OTA_AP") == "1"
  def start_link(_), do: GenServer.start_link(__MODULE__, nil, name: __MODULE__)
  def status, do: GenServer.call(__MODULE__, :status)

  def start(info, scope) when scope in [:pilot, :all],
    do: GenServer.call(__MODULE__, {:start, info, scope}, 15_000)

  def start(info, {:one, mac} = scope) when is_binary(mac),
    do: GenServer.call(__MODULE__, {:start, info, scope}, 15_000)

  def cancel, do: GenServer.call(__MODULE__, :cancel)
  def authorized?(token), do: GenServer.call(__MODULE__, {:auth, token})
  defp now, do: System.monotonic_time(:second)

  def plan(peers, target, :all), do: groups(peers, target)

  def plan(peers, target, {:one, mac}) do
    if valid_mac?(mac) do
      groups(Enum.filter(peers, &(&1.mac == mac)), target)
    else
      []
    end
  end

  def plan(peers, target, :pilot) do
    peers
    |> Enum.filter(&is_integer(&1.rssi))
    |> Enum.sort_by(&{-&1.rssi, &1.mac})
    |> groups(target)
    |> List.flatten()
    |> Enum.take(2)
    |> Enum.chunk_every(2)
  end

  defp valid_mac?(mac),
    do: is_binary(mac) and Regex.match?(~r/^[0-9A-F]{2}(:[0-9A-F]{2}){5}\z/, mac)

  def groups(peers, target) do
    peers
    |> Enum.filter(&(FirmwareCheck.classify(&1, target) == :older))
    |> Enum.map(& &1.mac)
    |> Enum.uniq()
    |> Enum.chunk_every(10)
  end

  def packet(info, mac, key, id) do
    bytes = mac |> String.replace(":", "") |> Base.decode16!(case: :mixed)

    <<magic::binary-size(4), _::32, tail::binary-size(38), _::64>> =
      BadgeOta.build_packet(info, {10, 42, 0, 1}, 4000, key, id)

    signed = magic <> "GRP1" <> tail
    tag = :crypto.mac(:hmac, :sha256, key, signed <> bytes) |> binary_part(0, 8)
    proof = :crypto.mac(:hmac, :sha256, key, tag) |> Base.encode16(case: :lower)
    {signed <> tag, proof}
  end

  @impl true
  def init(_) do
    if managed?(), do: control("stop")
    {:ok, @idle}
  end

  @impl true
  def handle_call(:status, _, s), do: {:reply, Map.take(s, Map.keys(@idle)), s}

  def handle_call({:auth, token}, _, s) do
    mac =
      s.active && is_binary(token) &&
        Enum.find_value(s.tokens, fn {proof, mac} ->
          if Plug.Crypto.secure_compare(proof, token), do: mac
        end)

    if mac do
      {:reply, true, %{s | downloaded: Enum.uniq([mac | s.downloaded])}}
    else
      {:reply, false, s}
    end
  end

  def handle_call(:cancel, _, s) do
    {:reply, :ok, if(s.active, do: finish(s, "Abgebrochen"), else: s)}
  end

  def handle_call({:start, _, _}, _, %{active: true} = s), do: {:reply, "Update läuft bereits", s}

  def handle_call({:start, info, scope}, _, s) do
    with true <- managed?() && Bridge.connected?() && BridgeUpdater.state().state != :running,
         %{version: version, path: path} <- info,
         ^info <- BadgeOta.info(),
         key when is_binary(key) <- BadgeOta.key(),
         {:ok, image} <- File.read(path),
         true <- :erlang.md5(image) == info.md5,
         true <-
           compatible?(image, key) ||
             "Privates OTA-Image ab 1.12.0 mit passender Konfiguration nötig.",
         [_ | _] = groups <-
           plan(
             Enum.filter(FirmwareCheck.rows(PeerTracker.get_status()), &valid_mac?(&1.mac)),
             version,
             scope
           ),
         true <- control("start") || "Hotspot konnte nicht gestartet werden." do
      next =
        Map.merge(@idle, %{
          active: true,
          message: "Hotspot startet",
          groups: groups,
          total: length(List.flatten(groups)),
          info: info,
          target: BadgeOta.format_version(version),
          sent: %{},
          tokens: [],
          started: now(),
          phase: :starting,
          ref: make_ref()
        })

      {:reply, nil, later(next, 1000)}
    else
      [] ->
        {:reply, "Keine älteren Badges ab 1.12.0 in Reichweite. Erste Installation per USB.", s}

      msg when is_binary(msg) ->
        {:reply, msg, s}

      _ ->
        {:reply, "Bridge, Schlüssel und Firmware prüfen. Seite neu laden.", s}
    end
  end

  def compatible?(image, key) do
    match?({:ok, %{version: v}} when v >= {1, 12, 0}, BadgeOta.inspect_image(image)) and
      is_binary(key) and byte_size(key) >= 32 and String.contains?(image, key) and
      String.contains?(image, "Herz-Schwarm-OTA") and
      String.contains?(image, "HERZCAP:BADGE:1:OTA:RELEASE;")
  end

  defp control(action) do
    match?(
      {_, 0},
      System.cmd("sudo", ["-n", "systemctl", action, "--no-block", @unit], stderr_to_stdout: true)
    )
  rescue
    _ -> false
  end

  defp online? do
    match?({_, 0}, System.cmd("systemctl", ["is-active", "--quiet", @unit])) and
      {10, 42, 0, 1} in BadgeOta.local_ips()
  end

  defp later(s, ms) do
    Process.send_after(self(), {:tick, s.ref}, ms)
    s
  end

  defp finish(s, text) do
    stopped = control("stop")
    msg = if stopped, do: text, else: text <> " · WLAN-Stopp prüfen!"
    Map.merge(Map.take(s, Map.keys(@idle)), %{active: false, message: msg})
  end

  @impl true
  def handle_info({:tick, ref}, %{ref: ref} = s) do
    next =
      cond do
        now() - s.started >= 590 ->
          finish(s, "Zeitlimit erreicht")

        not Bridge.connected?() or BadgeOta.info() != s.info or
            BridgeUpdater.state().state == :running ->
          finish(s, "Bridge oder Firmware geändert")

        s.phase == :starting and now() - s.started < 45 and not online?() ->
          later(s, 1000)

        not online?() ->
          finish(s, "Hotspot nicht verfügbar")

        true ->
          step(s)
      end

    {:noreply, next}
  rescue
    _ -> {:noreply, finish(s, "Fehler beim Funk-Update")}
  end

  def handle_info(_, s), do: {:noreply, s}

  defp step(%{phase: :starting, groups: []} = s), do: finish(s, "Alle Zielversionen bestätigt")

  defp step(%{phase: :starting, groups: [batch | rest]} = s) do
    if now() - s.started > 490 do
      finish(s, "Kein weiteres Zeitfenster. Rest später aktualisieren.")
    else
      later(
        Map.merge(s, %{
          phase: :sending,
          groups: rest,
          queue: batch,
          missing: batch,
          tokens: [],
          message: "Gruppe mit #{length(batch)} Badges"
        }),
        1
      )
    end
  end

  defp step(%{phase: :sending, queue: [mac | rest]} = s) do
    status = PeerTracker.get_status()

    eligible =
      Enum.any?(status.peers, fn p ->
        p.mac == mac and
          FirmwareCheck.classify(
            %{
              p
              | age_ms:
                  FirmwareCheck.age(p, status.snapshot_ms, System.monotonic_time(:millisecond))
            },
            s.info.version
          ) == :older
      end)

    if not eligible or not valid_mac?(mac) do
      finish(s, "Ziel nicht mehr erreichbar oder nicht mehr geeignet: #{mac}")
    else
      send_one(s, mac, rest)
    end
  end

  defp step(%{phase: :sending, queue: []} = s) do
    later(
      Map.merge(s, %{
        phase: :waiting,
        deadline: now() + 90,
        message: "Warte auf Versionsmeldungen"
      }),
      2000
    )
  end

  defp step(%{phase: :waiting} = s) do
    confirmed = confirmations(s, PeerTracker.get_status(), System.monotonic_time(:millisecond))

    missing = s.missing -- confirmed

    s = %{
      s
      | missing: missing,
        confirmed: confirmed ++ s.confirmed,
        done: s.done + length(s.missing) - length(missing)
    }

    cond do
      missing == [] -> step(%{s | phase: :starting, tokens: []})
      now() >= s.deadline -> finish(s, "Keine Bestätigung innerhalb von 90 s")
      true -> later(s, 2000)
    end
  end

  defp send_one(s, mac, rest) do
    sent_at = System.monotonic_time(:millisecond)
    {packet, token} = packet(s.info, mac, BadgeOta.key(), :rand.uniform(0xFFFFFFFF))

    case Bridge.send_command(%{cmd: "badge_ota", pkt: Base.encode64(packet)}) do
      {:ok, _} ->
        later(
          %{
            s
            | queue: rest,
              tokens: [{token, mac} | s.tokens],
              sent: Map.put(s.sent, mac, sent_at)
          },
          500
        )

      _ ->
        finish(s, "Übertragung fehlgeschlagen")
    end
  end

  def confirmations(s, status, now_ms) do
    downloads = MapSet.new(s.downloaded)
    pending = MapSet.new(s.missing)

    for p <- status.peers,
        p.fw == s.target,
        MapSet.member?(pending, p.mac),
        MapSet.member?(downloads, p.mac),
        sent = s.sent[p.mac],
        age = FirmwareCheck.age(p, status.snapshot_ms, now_ms),
        is_integer(sent) and is_integer(age) and age <= 15_000 and now_ms - age > sent,
        uniq: true,
        do: p.mac
  end
end
