"""Run the real Python encoder against the portable firmware decoder (no BLE)."""
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "scripts"))
import companion as c


def main():
    header = (ROOT / "CompanionProtocol.h").read_text()
    for uuid in (c.SERVICE, c.INFO, c.SESSION, c.CONTROL, c.STATE):
        assert uuid in header
    with tempfile.TemporaryDirectory() as tmp:
        exe = Path(tmp) / ("check.exe" if sys.platform == "win32" else "check")
        code = """
#include "CompanionProtocol.h"
#include <cassert>
int main() {
    Companion::Link l;
    l.open(1);
    l.phase = Companion::Verify;
    assert(l.confirm(10));
"""
        for i, (cmd, check) in enumerate([
            ("limit 30", "l.prefs.cap(50) == 30"),
            ("fest", "l.prefs.fixed"),
            ("auto", "!l.prefs.fixed"),
            ("farbe 0180FF", "l.prefs.custom && l.prefs.rgb[1] == 128 && l.prefs.rgb[2] == 255"),
            ("finden", "l.finding"),
            ("reset", "!l.finding && !l.prefs.custom && l.prefs.cap(50) == 50"),
        ], 1):
            raw = ", ".join(map(str, c.packet(cmd, i)))
            code += f"""
    const uint8_t p{i}[] = {{{raw}}};
    assert(l.apply(p{i}, sizeof p{i}, true, {200*i}) == Companion::Ok);
    assert({check});
"""
        code += "}\n"
        subprocess.run([shutil.which("g++") or "clang++", "-std=c++17", "-I", str(ROOT), "-x", "c++", "-", "-o", str(exe)],
                       input=code, text=True, check=True)
        subprocess.run([str(exe)], check=True)
    print("BLE UUIDs and six client commands OK")


if __name__ == "__main__":
    main()
