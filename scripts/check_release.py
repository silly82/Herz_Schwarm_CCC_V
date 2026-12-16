"""Check the release contract without installing Arduino or Elixir."""
import argparse
import json
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
SKETCHES = {
    "badge": ("Herz_Schwarm_CCC_V.ino", "FW_VERSION"),
    "base": ("Herz_Schwarm_BaseStation/Herz_Schwarm_BaseStation.ino", "BASESTATION_FW"),
    "bridge": ("herz_schwarm_nerves/firmware/esp32_bridge/esp32_bridge.ino", "BRIDGE_FW"),
}


def read(path):
    return (ROOT / path).read_text(encoding="utf-8")


def value(text, pattern):
    matches = re.findall(pattern, text, re.MULTILINE)
    if len(matches) != 1:
        raise ValueError(f"Expected exactly one match for {pattern!r}, got {len(matches)}")
    return matches[0]


def check(sync=False):
    manifest = json.loads(read("release.json"))
    header = read("SwarmProtocol.h")
    versions = {}
    errors = []
    for role, (name, prefix) in SKETCHES.items():
        text = read(name)
        versions[role] = ".".join(
            value(text, rf"^#define\s+{prefix}_{key}\s+(\d+)\b")
            for key in ("MAJOR", "MINOR", "PATCH")
        )
        if '#include "SwarmProtocol.h"' not in text:
            errors.append(f"{role}: missing protocol include")
        if role != "badge":
            target = (ROOT / name).with_name("SwarmProtocol.h")
            if sync:
                target.write_text(header, encoding="utf-8")
            if not target.exists() or read(target) != header:
                errors.append(f"{role}: stale {target.name}, run with --sync")

    versions["app"] = value(read("herz_schwarm_nerves/mix.exs"), r'^\s*@version\s+"([^"]+)"')
    versions["flashlib"] = value(read("scripts/flashlib/__init__.py"), r"""^__version__\s*=\s*["']([^"']+)""")
    if versions != manifest["components"]:
        errors.append(f"release.json differs from {versions}")
    protocol = int(value(header, r"^#define SWARM_PROTOCOL_VERSION\s+(\d+)"))
    if protocol != manifest["protocol"]:
        errors.append("protocol version differs from release.json")
    app = read("herz_schwarm_nerves/lib/herz_schwarm/badge_ota.ex")
    for macro, attr in [("MAGIC_ID", "magic"), ("SYNC_MODE_OTA", "mode_ota"), ("OTA_PACKET_LEN", "packet_len")]:
        cpp = value(header, rf"^#define\s+{macro}\s+(\w+)")
        ex = value(app, rf"^\s*@{attr}\s+(\w+)")
        if int(cpp, 0) != int(ex, 0):
            errors.append(f"{macro} differs from Elixir @{attr}")
    print(manifest["release"], manifest["status"], versions, "protocol", protocol)
    return errors


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--sync", action="store_true", help="refresh Arduino protocol header copies")
    errors = check(parser.parse_args().sync)
    for error in errors:
        print(error, file=sys.stderr)
    sys.exit(bool(errors))
