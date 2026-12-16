defmodule HerzSchwarm.EffectEngine do
  @moduledoc """
  GenServer that manages effect state and dispatches commands to the Bridge.

  Supports all SyncPacket modes (1-8), BPM-driven beat engine, and
  tap-tempo for manual beat triggering.
  """

  use GenServer
  require Logger
  import Bitwise

  alias HerzSchwarm.{Bridge, EventLog, Metrics}

  @pubsub HerzSchwarm.PubSub
  @topic "effect:state"

  defstruct [
    :send_failed,
    :active_mode,
    :active_id,
    :bpm,
    :beat_active,
    :beat_timer,
    # Soll-Zeitpunkt des nächsten Beats (monotone ms); nil = keine laufende Beat-Kette
    :beat_next,
    :color,
    :controller_timeout,
    :brightness,
    :auto_rotate,
    :wave_id,
    :wave_running
  ]

  # Funk-Modus 10 = Welle stoppen (ID der Welle), Modus 12 = ALLE Effekte
  # global stoppen (SYNC_MODE_STOP_ALL). Die virusID ist dort kein Effekt-Ziel,
  # sondern die Kennung dieses Stopps (jedes Mal neu).
  @mode_wave_stop 10
  @mode_stop_all 12

  # Mode names for UI
  @mode_names %{
    0 => "Normal",
    1 => "Virus",
    2 => "Regenbogen",
    3 => "Primzahl",
    4 => "Welle",
    5 => "Beat",
    6 => "Zone",
    7 => "Ambient",
    8 => "Strobe"
  }

  # --- Public API ---

  def start_link(opts) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @doc "Trigger an effect mode (1-8). Options: wave_range (1..5) for mode 4, color for mode 7."
  def trigger_effect(mode, opts \\ []) when mode in 1..8 do
    GenServer.cast(__MODULE__, {:trigger, mode, opts})
  end

  @doc "Manuell die laufende Welle (Modus 4) stoppen (sendet Modus 10)."
  def stop_wave do
    GenServer.cast(__MODULE__, {:trigger, @mode_wave_stop, []})
  end

  @doc """
  Setzt nur den Tempo-Wert (0-300 BPM). Startet den Beat NICHT.

  - Beat inaktiv: nur der Wert wird gespeichert, kein Timer.
  - Beat aktiv: der laufende Timer wird mit dem neuen Intervall neu geplant.
  - `0`: stoppt den Beat (Wert wird auf 0 gesetzt).
  """
  def set_bpm(bpm) when bpm >= 0 and bpm <= 300 do
    GenServer.cast(__MODULE__, {:set_bpm, bpm})
  end

  @doc "Startet den Beat mit dem angegebenen Tempo (1-300 BPM)."
  def start_beat(bpm) when bpm >= 1 and bpm <= 300 do
    GenServer.cast(__MODULE__, {:start_beat, bpm})
  end

  @doc "Manual beat trigger (tap-tempo style)."
  def tap_beat do
    GenServer.cast(__MODULE__, :tap_beat)
  end

  @doc "Set RGB color for ambient mode (mode 7)."
  def set_color(r, g, b) when r in 0..255 and g in 0..255 and b in 0..255 do
    GenServer.cast(__MODULE__, {:set_color, r, g, b})
  end

  @doc """
  Alle Effekte auf den Badges stoppen (sendet immer Modus 12, auch ohne
  laufende Welle). Beendet zusätzlich Welle und Beat lokal.
  """
  def stop_all do
    GenServer.cast(__MODULE__, :stop_all)
  end

  @timeouts [30, 45, 60, 90, 120, 180, 300]
  def controller_timeouts, do: @timeouts

  def set_controller_timeout(seconds) when seconds in @timeouts do
    GenServer.cast(__MODULE__, {:controller_timeout, seconds})
  end

  def set_controller_timeout(_), do: {:error, :invalid_timeout}

  def set_brightness(pct) when is_integer(pct) and pct in 5..100 and rem(pct, 5) == 0 do
    GenServer.cast(__MODULE__, {:brightness, pct})
  end

  def set_brightness(_), do: {:error, :invalid_brightness}

  @doc "Set automatic heart rotation without stopping active effects."
  def set_rotation(enabled) when is_boolean(enabled) do
    GenServer.cast(__MODULE__, {:rotation, enabled})
  end

  @doc "Get current effect state snapshot."
  def get_state do
    GenServer.call(__MODULE__, :get_state)
  end

  @doc "Get human-readable mode name."
  def mode_name(mode), do: Map.get(@mode_names, mode, "?")

  @doc "Get all mode names."
  def mode_names, do: @mode_names

  # --- Callbacks ---

  @impl true
  def init(_opts) do
    Process.send_after(self(), :controller_refresh, 10_000)
    state = %__MODULE__{
      controller_timeout: 60,
      brightness: 50,
      auto_rotate: true,
      active_mode: 0,
      active_id: 0,
      bpm: 0,
      beat_active: false,
      beat_timer: nil,
      beat_next: nil,
      color: {100, 150, 255},
      wave_id: nil,
      wave_running: false
    }

    {:ok, state}
  end

  @impl true
  def handle_call(:get_state, _from, state) do
    {:reply, snapshot(state), state}
  end

  @impl true
  def handle_cast({:controller_timeout, seconds}, state) do
    case send_timeout(seconds, state.auto_rotate) do
      {:ok, _} ->
        next = %{state | controller_timeout: seconds, send_failed: false}
        broadcast_state(next)
        {:noreply, next}

      _ ->
        send_failed(state)
    end
  end

  def handle_cast({:brightness, pct}, state) do
    case send_brightness(pct) do
      {:ok, _} ->
        next = %{state | brightness: pct, send_failed: false}
        broadcast_state(next)
        {:noreply, next}

      _ ->
        send_failed(state)
    end
  end

  def handle_cast({:rotation, enabled}, state) do
    case send_rotation(enabled) do
      {:ok, _} ->
        next = %{state | auto_rotate: enabled, send_failed: false}
        broadcast_state(next)
        {:noreply, next}

      _ ->
        send_failed(state)
    end
  end

  def handle_cast({:trigger, mode, opts}, state) do
    # Stopp (10) nutzt die ID der laufenden Welle, sonst eine neue ID
    id = if mode == 10, do: state.wave_id || 0, else: new_id()

    beat_counter =
      case mode do
        4 ->
          # Bridge ab 0.7.0 reicht den Wert unverändert als uint32_t weiter.
          level = Keyword.get(opts, :wave_range, 3)
          0x57415600 + if(level in 1..5, do: level, else: 3)

        7 ->
          {r, g, b} = Keyword.get(opts, :color, state.color)
          r <<< 16 ||| g <<< 8 ||| b

        _ ->
          System.os_time(:millisecond)
      end

    cmd = %{
      cmd: "effect",
      mode: mode,
      virusID: id,
      beatCounter: beat_counter
    }

    case send_cmd(cmd) do
      {:ok, _} ->
        state = %{state | send_failed: false}
        count_trigger(mode)

        # Mode 10 = Welle stoppen: danach ist kein Effekt mehr aktiv.
        # wave_id bleibt erhalten, damit mehrfaches Stoppen funktioniert.
        active_mode = if mode == @mode_wave_stop, do: 0, else: mode
        wave_id = if mode == 4, do: id, else: state.wave_id
        wave_running = wave_running_after(mode, state.wave_running)

        state = %{
          state
          | active_mode: active_mode,
            active_id: id,
            wave_id: wave_id,
            wave_running: wave_running
        }

        broadcast_state(state)

        {:noreply, state}

      _ ->
        send_failed(state)
    end
  end

  # Stopp: Beat aus, Tempo auf 0.
  def handle_cast({:set_bpm, 0}, state) do
    state = cancel_beat_timer(state)
    state = %{state | bpm: 0, beat_active: false}
    broadcast_state(state)
    {:noreply, state}
  end

  # Nur Tempo: startet den Beat nie. Läuft er bereits, wird der Takt angepasst.
  def handle_cast({:set_bpm, bpm}, %{beat_active: true} = state) do
    state = cancel_beat_timer(state)
    state = schedule_beat(%{state | bpm: bpm})
    broadcast_state(state)
    {:noreply, state}
  end

  def handle_cast({:set_bpm, bpm}, state) do
    state = %{state | bpm: bpm}
    broadcast_state(state)
    {:noreply, state}
  end

  # Einziger Pfad, der den Beat startet.
  def handle_cast({:start_beat, bpm}, state) do
    state = cancel_beat_timer(state)
    state = schedule_beat(%{state | bpm: bpm, beat_active: true})
    broadcast_state(state)
    {:noreply, state}
  end

  def handle_cast(:tap_beat, state) do
    id = new_id()

    cmd = %{
      cmd: "effect",
      mode: 5,
      virusID: id,
      beatCounter: System.os_time(:millisecond)
    }

    case send_cmd(cmd) do
      {:ok, _} ->
        state = %{state | send_failed: false}
        Metrics.increment(:triggers)
        state = %{state | active_mode: 5, active_id: id}
        broadcast_state(state)
        {:noreply, state}

      _ ->
        send_failed(state)
    end
  end

  def handle_cast({:set_color, r, g, b}, state) do
    state = %{state | color: {r, g, b}}
    broadcast_state(state)
    {:noreply, state}
  end

  def handle_cast(:stop_all, state) do
    # Modus 12 immer senden: stoppt alle Effekte und die Welle auf den Badges.
    # Fehler (z. B. Bridge getrennt) werden in send_cmd/1 geloggt, nicht geworfen.
    case send_cmd(stop_all_cmd()) do
      {:ok, _} ->
        state = %{state | send_failed: false}
        if state.wave_running, do: Metrics.increment(:wave_stops)

        state = cancel_beat_timer(state)

        state = %{
          state
          | active_mode: 0,
            active_id: 0,
            beat_active: false,
            wave_running: false
        }

        broadcast_state(state)
        {:noreply, state}

      _ ->
        send_failed(%{cancel_beat_timer(state) | beat_active: false})
    end
  end

  @impl true
  def handle_info(:controller_refresh, state) do
    Process.send_after(self(), :controller_refresh, 10_000)

    if Bridge.connected?() do
      send_timeout(state.controller_timeout, state.auto_rotate)
      if !state.auto_rotate, do: send_rotation(false)
      send_brightness(state.brightness)
    end

    {:noreply, state}
  end

  def handle_info(:beat_tick, %{beat_active: true, bpm: bpm} = state) when bpm > 0 do
    id = new_id()

    cmd = %{
      cmd: "effect",
      mode: 5,
      virusID: id,
      beatCounter: System.os_time(:millisecond)
    }

    case send_cmd(cmd) do
      {:ok, _} ->
        state = %{state | send_failed: false}
        Metrics.increment(:triggers)

        state = schedule_beat(%{state | active_mode: 5, active_id: id})
        broadcast_state(state)
        {:noreply, state}

      _ ->
        send_failed(%{cancel_beat_timer(state) | beat_active: false})
    end
  end

  def handle_info(:beat_tick, state) do
    {:noreply, %{state | beat_timer: nil, beat_next: nil}}
  end

  # Plant den nächsten beat_tick gemäß state.bpm (muss > 0 sein).
  # Der Soll-Zeitpunkt läuft auf einem festen Raster weiter (voriger Soll-Zeitpunkt +
  # Intervall), statt ab "jetzt" zu rechnen: Verarbeitungszeit und Timer-Verspätung
  # summieren sich so nicht auf, das Tempo driftet nicht. Nach einem Neustart der Kette
  # (beat_next == nil) oder wenn das Raster schon in der Vergangenheit liegt, beginnt
  # es bei "jetzt".
  defp schedule_beat(%{bpm: bpm} = state) do
    interval = div(60_000, bpm)
    now = System.monotonic_time(:millisecond)

    next =
      case state.beat_next do
        prev when is_integer(prev) and prev + interval > now -> prev + interval
        _ -> now + interval
      end

    timer = Process.send_after(self(), :beat_tick, next - now)
    %{state | beat_active: true, beat_timer: timer, beat_next: next}
  end

  # Effekt-ID (virusID im SyncPacket): zufällig aus 100_001..0xFFFFFFFF.
  # - Nie 0 (0 = "keine ID"/Wildcard).
  # - Nie 1..99_999: dieser Bereich gehört dem Morse-Virus der Badges (MORSE_VIRUS_ID_MAX
  #   in der Firmware), ein Virus mit so einer ID endet dort nach 3 s von selbst.
  # - Zufällig statt Zähler: ein Zähler, der bei jedem App-Start wieder klein beginnt,
  #   könnte eine ID wiederholen, die ein Badge noch als "schon gesehen" oder als gestoppte
  #   Welle gespeichert hat — der Effekt würde dort stillschweigend ignoriert.
  @morse_virus_id_max 99_999
  defp new_id do
    :rand.uniform(0xFFFFFFFF - @morse_virus_id_max - 1) + @morse_virus_id_max + 1
  end

  # Cancel any pending beat_tick, draining any already-queued message.
  # This avoids a race where :beat_tick fires after set_bpm(0) and re-arms.
  defp cancel_beat_timer(state) do
    case state.beat_timer do
      nil ->
        %{state | beat_next: nil}

      ref ->
        Process.cancel_timer(ref)
        # Drain any :beat_tick already in the mailbox
        receive do
          :beat_tick -> :ok
        after
          0 -> :ok
        end

        %{state | beat_timer: nil, beat_next: nil}
    end
  end

  # Sendet ein Kommando und zaehlt es (nur bei erfolgreichem Versand).
  defp send_failed(state) do
    state = %{state | send_failed: true}
    broadcast_state(state)
    {:noreply, state}
  end

  # Reserved multicast targets cannot match a badge's station MAC.
  # Five-second units and the orientation override share a single byte.
  defp send_timeout(seconds, rotate) do
    code = div(seconds, 5) + if(rotate, do: 0, else: 128)
    send_cmd(%{cmd: "identify", mac: "03:48:45:52:54:" <> Base.encode16(<<code>>)})
  end

  defp send_brightness(pct) do
    send_cmd(%{cmd: "identify", mac: "03:48:45:52:42:" <> Base.encode16(<<pct>>)})
  end

  defp send_rotation(enabled) do
    mac = if enabled, do: "03:48:45:52:5A:01", else: "03:48:45:52:5A:00"
    send_cmd(%{cmd: "identify", mac: mac})
  end

  defp send_cmd(cmd) do
    case Bridge.send_command(cmd) do
      {:ok, _seq} = ok ->
        Metrics.increment(:commands_sent)
        ok

      other ->
        EventLog.log(:debug, "effect", "Kommando nicht gesendet: #{inspect(other)}")
        other
    end
  end

  defp count_trigger(mode) do
    Metrics.increment(:triggers)

    case mode do
      4 -> Metrics.increment(:wave_starts)
      10 -> Metrics.increment(:wave_stops)
      9 -> Metrics.increment(:identifies)
      _ -> :ok
    end
  end

  # Welle (4) startet sie; Stopp (10) und alle Modi, die die Welle auf den
  # Badges verdraengen ("letzter Effekt gewinnt"), beenden sie. Beat (5) und
  # Identify (9) lassen die Welle unberuehrt.
  defp wave_running_after(4, _running), do: true

  defp wave_running_after(mode, _running) when mode in [1, 2, 3, 6, 7, 8, 10, 12], do: false

  defp wave_running_after(_mode, running), do: running

  # Modus 12 = alle Effekte global stoppen. Jeder Stopp bekommt eine eigene Kennung:
  # Badges (ab FW 1.6) verarbeiten jede Kennung genau einmal, damit ein verspätetes Echo
  # keinen Effekt abschaltet, der nach dem Stopp gestartet wurde.
  defp stop_all_cmd do
    %{
      cmd: "effect",
      mode: @mode_stop_all,
      virusID: new_id(),
      beatCounter: System.os_time(:millisecond)
    }
  end

  defp snapshot(state) do
    %{
      controller_timeout: state.controller_timeout,
      brightness: state.brightness,
      auto_rotate: state.auto_rotate,
      send_failed: state.send_failed == true,
      active_mode: state.active_mode,
      active_id: state.active_id,
      bpm: state.bpm,
      beat_active: state.beat_active,
      color: state.color,
      wave_running: state.wave_running,
      mode_name: mode_name(state.active_mode)
    }
  end

  defp broadcast_state(state) do
    Phoenix.PubSub.broadcast(@pubsub, @topic, {:effect, snapshot(state)})
  end
end
