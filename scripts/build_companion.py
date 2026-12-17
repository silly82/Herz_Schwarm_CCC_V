"""Build the BLE badge with RAM-only NimBLE storage in C and C++."""
import argparse
from pathlib import Path
import subprocess

parser = argparse.ArgumentParser()
parser.add_argument("--library", type=Path, help="Local NimBLE-Arduino 2.5.2 directory")
parser.add_argument("--build-path", type=Path, required=True)
args = parser.parse_args()
cmd = ["arduino-cli", "compile", "--jobs", "6", "--fqbn", "esp32:esp32:esp32s3",
       "--build-path", str(args.build_path.resolve())]
if args.library:
    cmd += ["--library", str(args.library.resolve())]
for lang in ("c", "cpp"):
    cmd += ["--build-property", f"compiler.{lang}.extra_flags=-DENABLE_COMPANION=1 -DMYNEWT_VAL_BLE_STORE_CONFIG_PERSIST=0"]
subprocess.run(cmd + [str(Path(__file__).resolve().parents[1])], check=True)
