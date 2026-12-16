defmodule HerzSchwarm.EffectEngineMetricsTest do
  use ExUnit.Case, async: false

  alias HerzSchwarm.{Bridge, EffectEngine, Metrics}

  test "rotation changes preserve the wave and use reserved group addresses" do
    EffectEngine.trigger_effect(4)
    EffectEngine.set_rotation(false)
    assert %{auto_rotate: false, wave_running: true} = EffectEngine.get_state()
    assert_receive {:wire, %{"cmd" => "identify", "mac" => "03:48:45:52:5A:00"}}
    EffectEngine.set_rotation(true)
    assert %{auto_rotate: true, wave_running: true} = EffectEngine.get_state()
    assert_receive {:wire, %{"cmd" => "identify", "mac" => "03:48:45:52:5A:01"}}
    assert {:error, :invalid_mac} = HerzSchwarm.PeerTracker.identify("03:48:45:52:5a:00")
  end

  test "brightness supports the entire range without interrupting effects" do
    EffectEngine.trigger_effect(4)

    for pct <- [5, 100, 50] do
      assert :ok = EffectEngine.set_brightness(pct)
      assert %{brightness: ^pct, wave_running: true} = EffectEngine.get_state()
      mac = "03:48:45:52:42:" <> Base.encode16(<<pct>>)
      assert_receive {:wire, %{"cmd" => "identify", "mac" => ^mac}}
      assert {:error, :invalid_mac} = HerzSchwarm.PeerTracker.identify(mac)
    end
  end

  test "invalid brightness values are rejected" do
    for pct <- [0, 4, 6, 101, -1, 5.0, nil, "50"] do
      assert {:error, :invalid_brightness} = EffectEngine.set_brightness(pct)
    end
  end

  test "initial limits are 60 seconds and half brightness" do
    assert {:ok, %{brightness: 50, controller_timeout: 60, auto_rotate: true}} =
             EffectEngine.init([])
  end

  test "timeout wire values preserve brightness and orientation" do
    EffectEngine.set_rotation(false)
    EffectEngine.set_brightness(35)

    for seconds <- EffectEngine.controller_timeouts() do
      EffectEngine.set_controller_timeout(seconds)
      assert %{controller_timeout: ^seconds, auto_rotate: false, brightness: 35} =
               EffectEngine.get_state()

      mac = "03:48:45:52:54:" <> Base.encode16(<<128 + div(seconds, 5)>>)
      assert_receive {:wire, %{"cmd" => "identify", "mac" => ^mac}}
      assert {:error, :invalid_mac} = HerzSchwarm.PeerTracker.identify(mac)
    end

    EffectEngine.set_rotation(true)
    EffectEngine.set_brightness(50)
    EffectEngine.set_controller_timeout(60)
    assert_receive {:wire, %{"mac" => "03:48:45:52:54:0C"}}
  end

  test "refresh transmits both defaults even when no effect is running" do
    {:ok, state} = EffectEngine.init([])
    assert {:noreply, ^state} = EffectEngine.handle_info(:controller_refresh, state)
    assert_receive {:wire, %{"cmd" => "identify", "mac" => "03:48:45:52:54:0C"}}
    assert_receive {:wire, %{"cmd" => "identify", "mac" => "03:48:45:52:42:32"}}
  end

  test "invalid controller timeouts are ignored" do
    for seconds <- [0, 15, 31, 301, -1, nil, "60"] do
      assert {:error, :invalid_timeout} = EffectEngine.set_controller_timeout(seconds)
    end
  end

  setup do
    o = :sys.get_state(Bridge)
    test_pid = self()

    :sys.replace_state(Bridge, fn st ->
      write = fn _pid, data ->
        send(test_pid, {:wire, Jason.decode!(data)})
        :ok
      end

      %{st | connected: true, uart_pid: :fake, write: write}
    end)

    EffectEngine.stop_all()
    EffectEngine.set_bpm(0)
    EffectEngine.get_state()
    flush_wire()
    Metrics.reset()

    on_exit(fn ->
      # Fehler-Tests lassen den Mock getrennt oder mit Schreibfehler zurück.
      :sys.replace_state(Bridge, fn st ->
        %{st | connected: true, uart_pid: :fake, write: fn _, _ -> :ok end}
      end)

      EffectEngine.stop_all()
      EffectEngine.set_bpm(0)
      EffectEngine.get_state()

      :sys.replace_state(Bridge, fn st ->
        %{st | connected: o.connected, uart_pid: o.uart_pid, write: o.write, pending: %{}}
      end)
    end)

    :ok
  end

  defp flush_wire do
    receive do
      {:wire, _} -> flush_wire()
    after
      0 -> :ok
    end
  end

  # EffectEngine.get_state/0 wartet, bis der vorige Trigger verarbeitet ist. Die
  # daraus an Metrics gesendeten Casts sind damit eingereiht; der Snapshot-Call
  # danach wird erst nach ihnen bearbeitet, so dass die Zaehler vollstaendig sind.
  defp counters do
    EffectEngine.get_state()
    Metrics.snapshot().counters
  end

  test "Effekt zaehlt triggers und commands_sent" do
    EffectEngine.trigger_effect(1)
    assert %{triggers: 1, commands_sent: 1, wave_starts: 0, wave_stops: 0} = counters()
  end

  test "Abstand wird mit Modus 4 kodiert, ungültige Werte ergeben Standard" do
    for {level, expected} <- [{1, 1}, {3, 3}, {5, 5}, {6, 3}] do
      EffectEngine.trigger_effect(4, wave_range: level)
      word = 0x57415600 + expected
      assert_receive {:wire, %{"mode" => 4, "beatCounter" => ^word}}
    end
  end

  test "Welle: Start (Modus 4) und Stopp (stop_wave / Modus 10)" do
    EffectEngine.trigger_effect(4)
    EffectEngine.stop_wave()
    assert %{triggers: 2, commands_sent: 2, wave_starts: 1, wave_stops: 1} = counters()
  end

  test "stop_all stoppt laufende Welle und zaehlt wave_stops" do
    EffectEngine.trigger_effect(4)
    EffectEngine.stop_all()
    assert %{wave_starts: 1, wave_stops: 1, commands_sent: 2} = counters()
    assert_receive {:wire, %{"mode" => 4}}
    assert_receive {:wire, %{"mode" => 12, "virusID" => stop_id}}
    # Jeder Stopp traegt eine eigene Kennung (nie 0, ausserhalb des Morse-Bereichs 1..99_999).
    assert is_integer(stop_id) and stop_id > 99_999
  end

  test "stop_all ohne Welle sendet trotzdem Modus 12" do
    EffectEngine.stop_all()
    assert %{commands_sent: 1, wave_stops: 0} = counters()
    assert_receive {:wire, %{"cmd" => "effect", "mode" => 12, "virusID" => stop_id}}
    assert is_integer(stop_id) and stop_id > 99_999
  end

  test "zwei stop_all tragen verschiedene Kennungen" do
    EffectEngine.stop_all()
    EffectEngine.stop_all()
    assert_receive {:wire, %{"mode" => 12, "virusID" => first}}
    assert_receive {:wire, %{"mode" => 12, "virusID" => second}}
    assert first != second
  end

  test "stop_all bei getrennter Bridge stoppt nur den lokalen Beat" do
    EffectEngine.trigger_effect(4)
    # Erst synchronisieren, damit der Trigger noch mit verbundener Bridge verarbeitet wird.
    EffectEngine.get_state()
    :sys.replace_state(Bridge, fn st -> %{st | connected: false} end)
    EffectEngine.stop_all()

    state = EffectEngine.get_state()
    assert state.active_mode == 4
    assert state.send_failed
    assert state.beat_active == false
    assert state.wave_running == true
    assert Process.whereis(EffectEngine) != nil
    # Nur der Welle-Start (Modus 4) ging raus; der Stopp wurde verworfen.
    assert %{commands_sent: 1} = counters()
    assert_receive {:wire, %{"mode" => 4}}
    refute_received {:wire, %{"mode" => 12}}
  end

  test "stop_wave sendet weiterhin Modus 10" do
    EffectEngine.trigger_effect(4)
    EffectEngine.stop_wave()
    assert_receive {:wire, %{"mode" => 4}}
    assert_receive {:wire, %{"mode" => 10}}
    refute_received {:wire, %{"mode" => 12}}
  end

  test "tap_beat zaehlt als Effekt" do
    EffectEngine.tap_beat()
    assert %{triggers: 1, commands_sent: 1} = counters()
  end

  describe "wave_running folgt dem letzten Effekt" do
    test "verdraengender Modus beendet die Welle, Beat (5) und Stopp-Logik wie spezifiziert" do
      EffectEngine.trigger_effect(4)
      assert EffectEngine.get_state().wave_running == true

      EffectEngine.trigger_effect(2)
      assert EffectEngine.get_state().wave_running == false

      EffectEngine.trigger_effect(4)
      EffectEngine.trigger_effect(5)
      assert EffectEngine.get_state().wave_running == true

      EffectEngine.stop_wave()
      assert EffectEngine.get_state().wave_running == false

      EffectEngine.trigger_effect(4)
      EffectEngine.stop_all()
      assert EffectEngine.get_state().wave_running == false
    end
  end

  test "nicht gesendete Kommandos (Bridge getrennt) zaehlen nicht als commands_sent" do
    :sys.replace_state(Bridge, fn st -> %{st | connected: false} end)
    EffectEngine.trigger_effect(2)
    assert %{triggers: 0, commands_sent: 0} = counters()
    assert %{active_mode: 0, send_failed: true} = EffectEngine.get_state()
  end

  test "UART-Schreibfehler lässt laufende Welle bestehen" do
    EffectEngine.trigger_effect(4)
    assert EffectEngine.get_state().wave_running
    :sys.replace_state(Bridge, fn st -> %{st | write: fn _, _ -> {:error, :io} end} end)
    EffectEngine.stop_wave()
    assert %{wave_running: true, send_failed: true} = EffectEngine.get_state()
  end
end
