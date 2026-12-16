"""Package public ESP32-S3 firmware for ESP Web Tools and GitHub Releases."""
import hashlib
import json
from pathlib import Path
import re
import sys

tag, badge, bridge, output = sys.argv[1:]
release = json.loads(Path("release.json").read_text())
version = "v" + release["release"]
if not re.fullmatch(re.escape(version) + r"(-rc\.[1-9]\d*)?", tag):
    sys.exit("Tag passt nicht zu release.json")
if release["status"] == "development" and tag == version:
    sys.exit("Entwicklungsstand nur als Vorabversion veröffentlichen")
out = Path(output)
if badge == bridge == "-":
    for role in ("badge", "bridge"):
        if json.loads((out / (role + ".json")).read_text())["version"] != release["components"][role]:
            sys.exit("Release und Website haben unterschiedliche Versionen")
else:
    out.mkdir()
    checks = []
    for role, folder, sketch, label in [
        ("badge", Path(badge), "Herz_Schwarm_CCC_V", "Herz-Badge"),
        ("bridge", Path(bridge), "esp32_bridge", "USB-Bridge"),
    ]:
        fw = release["components"][role]
        parts = []
        for name, suffix, offset in [
            ("bootloader", ".bootloader", 0),
            ("partitions", ".partitions", 0x8000),
            ("boot_app0", None, 0xe000),
            ("app", "", 0x10000),
        ]:
            source = folder / (sketch + ".ino" + suffix + ".bin" if suffix is not None else "boot_app0.bin")
            data = source.read_bytes()
            if name == "app":
                if data[0] != 0xe9 or int.from_bytes(data[12:14], "little") != 9:
                    sys.exit("Kein ESP32-S3-Image")
                if role == "badge" and (f"HERZFW:{fw};HERZCAP:BADGE:1:USB:RELEASE;".encode() not in data
                                        or b"HERZCAP:BADGE:1:OTA:" in data):
                    sys.exit("Nur öffentliche USB-Badge-Builds zulässig")
            path = role + "-" + name + ".bin"
            (out / path).write_bytes(data)
            parts.append(dict(path=path, offset=offset))
            checks.append(hashlib.sha256(data).hexdigest() + "  " + path)
        manifest = dict(name=label, version=fw, builds=[dict(chipFamily="ESP32-S3", parts=parts)])
        (out / (role + ".json")).write_text(json.dumps(manifest, indent=2))
    (out / "SHA256SUMS").write_text("\n".join(checks) + "\n")
for name in ("flasher.mjs", "ledger.mjs"):
    (out / name).write_bytes((Path("web") / name).read_bytes())
html = Path("web/index.html").read_text(encoding="utf8")
for key, val in dict(tag=tag, **release["components"]).items():
    html = html.replace("{{" + key + "}}", val)
(out / "index.html").write_text(html, encoding="utf8")
