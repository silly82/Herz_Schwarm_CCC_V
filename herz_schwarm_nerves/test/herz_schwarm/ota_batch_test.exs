defmodule HerzSchwarm.OtaBatchTest do
  use ExUnit.Case, async: true
  alias HerzSchwarm.OtaBatch

  test "Pilot begrenzt auch bei vielen Zielen hart auf zwei unterschiedliche frische MACs" do
    rows = for n <- 1..25, do: %{mac: to_string(n), rssi: -30 - n, fw: "1.12.0", age_ms: 20}
    [a, b | rest] = rows
    peers = [%{a | age_ms: 30000}, %{b | fw: "1.12.1"} | Enum.reverse(rest ++ rest)]
    assert OtaBatch.plan(peers, {1, 12, 1}, :pilot) == [["3", "4"]]
    assert OtaBatch.plan(peers, {1, 12, 0}, :pilot) == []
    assert OtaBatch.plan([a], {1, 12, 1}, :pilot) == [["1"]]
    assert length(List.flatten(OtaBatch.plan(peers, {1, 12, 1}, :all))) == 23
  end

  test "frische, ältere OTA-Kandidaten in Zehnergruppen, ohne Duplikate" do
    rows = for i <- 1..23, do: %{mac: to_string(i), fw: "1.12.0", age_ms: 123}

    bad = [
      %{mac: "old", fw: "1.11.0", age_ms: 0},
      %{mac: "stale", fw: "1.12.0", age_ms: 20000},
      %{mac: "current", fw: "1.13.0", age_ms: 0}
    ]

    groups = OtaBatch.groups(rows ++ rows ++ bad, {1, 13, 0})
    assert Enum.map(groups, &length/1) == [10, 10, 3]
    assert OtaBatch.groups(rows, {1, 12, 0}) == []
  end

  test "Auslöser und Download-Nachweis sind an die Ziel-MAC gebunden" do
    image = %{size: 123, md5: :binary.copy(<<1>>, 16), version: {1, 13, 0}}
    key = String.duplicate("x", 64)
    {packet, proof} = OtaBatch.packet(image, "00:11:22:33:44:55", key, 123)

    assert <<0x421337CC::little-32, "GRP1", 123::little-32, 13, 0::32, 1, 13, 0, 10, 42, 0, 1,
             4000::little-16, 123::little-32, _::128, tag::binary-size(8)>> = packet

    assert tag ==
             binary_part(
               :crypto.mac(
                 :hmac,
                 :sha256,
                 key,
                 binary_part(packet, 0, 46) <> Base.decode16!("001122334455")
               ),
               0,
               8
             )

    assert proof == Base.encode16(:crypto.mac(:hmac, :sha256, key, tag), case: :lower)
    {other, other_proof} = OtaBatch.packet(image, "00:11:22:33:44:56", key, 123)
    refute packet == other
    refute proof == other_proof
  end
end
