defmodule HerzSchwarm.FirmwareCheckTest do
  use ExUnit.Case, async: true
  alias HerzSchwarm.{BadgeOta, FirmwareCheck, OtaBatch}
  @mac "00:11:22:33:44:55"
  @peer %{mac: @mac, fw: "1.12.0", age_ms: 123, rssi: -40}
  @target {1, 16, 0}

  test "compare numeric releases without treating unknown or debug builds as upgrades" do
    for {fw, stand} <- [
          {"1.12.0", :older},
          {"1.16.0", :current},
          {"1.20.0", :newer},
          {"1.9.9", :legacy},
          {"1.15.0+debug.01", :unknown},
          {"1.14.0-rc.2", :unknown},
          {nil, :unknown},
          {"1.256.0", :unknown},
          {"1.2", :unknown}
        ] do
      assert FirmwareCheck.classify(%{@peer | fw: fw}, @target) == stand
    end

    assert FirmwareCheck.classify(@peer, nil) == :no_target
  end

  test "a cached radio snapshot ages even if UART stops" do
    assert FirmwareCheck.age(@peer, 100, 200) == 223
    assert FirmwareCheck.age(@peer, nil, 200) == nil

    for age <- [nil, -1, 15001] do
      assert FirmwareCheck.classify(%{@peer | age_ms: age}, @target) == :stale
    end

    assert FirmwareCheck.classify(%{@peer | age_ms: 15000}, @target) == :older
  end

  test "one never falls back to broadcast or a neighbouring badge" do
    other = %{@peer | mac: "11:22:33:44:55:66"}
    assert OtaBatch.plan([other, @peer, @peer], @target, {:one, @mac}) == [[@mac]]

    for p <- [%{@peer | age_ms: 15001}, %{@peer | fw: "1.16.0"}, %{@peer | fw: "1.11.0"}, other] do
      assert OtaBatch.plan([p, other], @target, {:one, @mac}) == []
    end

    assert OtaBatch.plan([%{@peer | mac: "all"}], @target, {:one, "all"}) == []
  end

  test "only a fresh matching MAC after dispatch and authorized download counts" do
    run = %{missing: [@mac], downloaded: [@mac], sent: %{@mac => 100}, target: "1.16.0"}
    p = %{@peer | fw: "1.16.0"}
    status = %{snapshot_ms: 225, peers: [p, p]}
    assert OtaBatch.confirmations(run, status, 230) == [@mac]
    assert OtaBatch.confirmations(run, %{status | snapshot_ms: 223}, 230) == []
    assert OtaBatch.confirmations(run, status, 16000) == []
    assert OtaBatch.confirmations(%{run | downloaded: []}, status, 230) == []
    assert OtaBatch.confirmations(%{run | missing: []}, status, 230) == []
    assert OtaBatch.confirmations(run, %{status | peers: [@peer]}, 230) == []
  end

  test "BLE image identification needs all five markers" do
    ids = for n <- 0..4, do: "f46d200#{n}-8196-4d47-a562-014f83b920a1"
    assert BadgeOta.companion_image?(<<233, 255>> <> Enum.join(ids))
    refute BadgeOta.companion_image?(Enum.join(tl(ids)))
  end

  test "only a matching proof is recorded and public status never discloses it" do
    state = %{active: true, tokens: [{"proof", @mac}], downloaded: []}
    assert {:reply, false, ^state} = OtaBatch.handle_call({:auth, "wrong"}, nil, state)
    assert {:reply, true, updated} = OtaBatch.handle_call({:auth, "proof"}, nil, state)
    assert updated.downloaded == [@mac]
    assert {:reply, true, ^updated} = OtaBatch.handle_call({:auth, "proof"}, nil, updated)
    assert {:reply, public, _} = OtaBatch.handle_call(:status, nil, updated)
    refute Map.has_key?(public, :tokens)
  end

  test "single-target selection is bound to the displayed image and admin access" do
    view = HerzSchwarmWeb.BadgeUpdateLive

    socket = %Phoenix.LiveView.Socket{
      assigns: %{__changed__: %{}, admin: false, managed: true, info: %{md5: <<0::128>>}}
    }

    request = %{"scope" => "one", "mac" => @mac, "image" => "stale"}
    assert {:noreply, ^socket} = view.handle_event("batch-start", request, socket)
    admin = put_in(socket.assigns.admin, true)
    assert {:noreply, rejected} = view.handle_event("batch-start", request, admin)
    assert rejected.assigns.trigger_error =~ "erneut prüfen"
  end
end
