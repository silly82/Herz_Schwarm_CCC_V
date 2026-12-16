defmodule HerzSchwarm.PiUpdateTest do
  use ExUnit.Case, async: true
  alias HerzSchwarm.PiUpdate

  test "nur neuere App-Versionen anbieten" do
    status = %{"item" => %{"version" => "0.10.0"}}
    assert PiUpdate.available?(status, "0.9.0")
    refute PiUpdate.available?(status, "0.10.0")
    refute PiUpdate.available?(status, "1.0.0")
    refute PiUpdate.available?(%{}, "0.5.0")
    assert PiUpdate.request("install", status, false) =~ "freigegebenen"
  end
end
