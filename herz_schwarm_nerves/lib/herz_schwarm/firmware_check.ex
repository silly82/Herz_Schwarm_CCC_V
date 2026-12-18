defmodule HerzSchwarm.FirmwareCheck do
  @moduledoc "Compare live reports to the staged image without assuming optional build flags."
  def version(fw) when is_binary(fw) do
    case Version.parse(fw) do
      {:ok, %Version{major: major, minor: minor, patch: patch, pre: [], build: nil}}
      when major in 0..255 and minor in 0..255 and patch in 0..255 ->
        {major, minor, patch}

      _ ->
        nil
    end
  end

  def version(_), do: nil

  def age(%{age_ms: age}, snapshot, now)
      when is_integer(age) and age >= 0 and is_integer(snapshot),
      do: age + max(0, now - snapshot)

  def age(_, _, _), do: nil

  def rows(status) do
    now = System.monotonic_time(:millisecond)
    Enum.map(status.peers, fn p -> %{p | age_ms: age(p, status.snapshot_ms, now)} end)
  end

  def classify(p, target) do
    v = version(p.fw)

    cond do
      not is_integer(p.age_ms) or p.age_ms not in 0..15_000 -> :stale
      is_nil(v) -> :unknown
      v < {1, 12, 0} -> :legacy
      is_nil(target) -> :no_target
      v > target -> :newer
      v == target -> :current
      true -> :older
    end
  end

  def label(:stale), do: "Kein frischer Empfang"
  def label(:unknown), do: "Unbekannt / Debug"
  def label(:legacy), do: "Kein Gruppen-OTA"
  def label(:no_target), do: "Kein Ziel"
  def label(:newer), do: "Neuer · kein Downgrade"
  def label(:current), do: "Aktuell"
  def label(:older), do: "Veraltet"

  def capabilities(fw) do
    case version(fw) do
      nil -> "Unbekannt"
      v when v < {1, 7, 0} -> "Kein OTA / BLE"
      v when v < {1, 12, 0} -> "Klassisches OTA möglich"
      v when v < {1, 16, 0} -> "Gruppen-OTA möglich"
      _ -> "Gruppen-OTA und BLE möglich"
    end
  end
end
