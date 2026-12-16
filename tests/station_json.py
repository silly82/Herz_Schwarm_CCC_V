"""Run with python3 tests/station_json.py on a host with g++."""
import json
from pathlib import Path
import subprocess
import tempfile

with tempfile.TemporaryDirectory() as folder:
    exe = Path(folder) / "station"
    source = Path(__file__).with_name("station.cpp")
    subprocess.run(["g++", "-std=c++17", "-Wall", "-Wextra", "-Werror", "-O2",
                    str(source), "-o", str(exe)], check=True)
    lines = subprocess.check_output([str(exe)]).splitlines()

empty, partial, full, mqtt, *pages = map(json.loads, lines)
assert empty["n"] == 0 and empty["peers"] == [] and empty["pages"] == 1
assert partial["n"] == 33 and partial["page"] == 2 and len(partial["peers"]) == 1
assert full["n"] == mqtt["n"] == len(full["peers"]) == 512
assert full["rejected"] == 1 and full["capacity"] == 512
assert len({p["mac"] for p in full["peers"]}) == 512
assert full["peers"][0]["fw"] is None
assert full["peers"][1]["fw"] == "255.255.255"
assert full["peers"][-1]["fw"] == "255.255.255+debug.99"
assert all(p["age_ms"] == 1000 and p["taps"] == 4294967295 for p in full["peers"])
assert mqtt["peers"] == [{k: p[k] for k in ("mac", "rssi")} for p in full["peers"]]
assert len(pages) == 16
for i, page in enumerate(pages):
    assert page["n"] == 512 and page["page"] == i + 1 and page["pages"] == 16
    assert page["best_rssi"] == -30 and len(page["peers"]) == 32
assert [p for page in pages for p in page["peers"]] == full["peers"]
print(f"512 peers: HTTP {len(lines[2])} B, MQTT {len(lines[3])} B, "
      f"largest page {max(map(len, lines[4:]))} B. JSON and table tests passed.")
