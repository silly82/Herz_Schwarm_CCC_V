"""Build a portable Windows GUI without any firmware or local credentials."""
import argparse
from pathlib import Path
import subprocess
import sys

parser = argparse.ArgumentParser()
parser.add_argument("--out", type=Path, required=True)
out = parser.parse_args().out.resolve()
out.mkdir(parents=True, exist_ok=True)
src = Path(__file__).resolve().parent
icon = src / "herz.ico"
subprocess.run([sys.executable, "-m", "PyInstaller", "--noconfirm", "--clean",
                "--windowed", "--onefile", "--name", "Herz-Companion",
                "--distpath", str(out), "--specpath", str(out / "spec"),
                "--workpath", str(out / "work"), "--log-level", "WARN",
                "--icon", str(icon), "--add-data", f"{icon};.",
                "--collect-submodules", "winrt", "--collect-submodules", "bleak.backends.winrt",
                str(src / "companion_gui.py")], check=True)
