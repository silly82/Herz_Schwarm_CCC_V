"""Fingerprint the actual sketch, configuration and compiled image."""
import hashlib
from pathlib import Path
import re
import sys
from typing import Optional


def source_digest(sketch_dir: str) -> str:
    root = Path(sketch_dir)
    digest = hashlib.sha256()
    extensions = {".ino", ".pde", ".c", ".cc", ".cpp", ".cxx", ".s", ".h",
                  ".hh", ".hpp", ".hxx", ".inc", ".inl", ".ipp", ".tpp", ".a", ".ld"}
    files = [p for p in root.iterdir() if p.suffix.lower() in extensions or
             p.name in {"sketch.yaml", "partitions.csv", "bootloader.bin", "build_opt.h"}]
    files.extend((root / "src").rglob("*"))
    for path in sorted(files):
        if path.is_file():
            digest.update(path.relative_to(root).as_posix().encode() + bytes(1))
            digest.update(hashlib.sha256(path.read_bytes()).digest())
    return digest.hexdigest()


def capability(data: bytes, debug: bool) -> Optional[str]:
    match = re.search(rb"HERZCAP:BADGE:1:(OTA|USB):(RELEASE|DEBUG);", data)
    if not match or data.count(b"HERZCAP:") != 1:
        return None
    if match[2] != (b"DEBUG" if debug else b"RELEASE"):
        return None
    return match[1].decode()


def ota_label(binary: Path, debug: bool) -> str:
    try:
        cap = capability(binary.read_bytes(), debug)
    except OSError:
        cap = None
    return {"OTA": "mit Funk-Update", "USB": "nur USB"}.get(cap, "Funk-Update unbekannt")


def mark_build(build_path: str, bin_name: str, debug: bool, digest: str) -> None:
    folder = Path(build_path)
    data = (folder / bin_name).read_bytes()
    mode = "debug" if debug else "release"
    stamp = " ".join((mode, digest, hashlib.sha256(data).hexdigest()))
    (folder / ".flashlib_cache").write_text(stamp, encoding="ascii")


def build_state(build_path: str, bin_name: str, debug: bool, sketch_dir: str) -> Optional[str]:
    folder = Path(build_path)
    if not (folder / bin_name).is_file():
        return "kein Build vorhanden"
    try:
        mode, digest, image = (folder / ".flashlib_cache").read_text(encoding="ascii").split()
        if mode != ("debug" if debug else "release"):
            return "Build-Modus geändert"
        if digest != source_digest(sketch_dir):
            return "Badge-Quellen geändert"
        data = (folder / bin_name).read_bytes()
        if image != hashlib.sha256(data).hexdigest():
            return "Firmware-Datei geändert"
        if capability(data, debug) is None:
            return "Firmware-Kennung fehlt oder passt nicht"
    except (OSError, ValueError):
        return "Build nicht prüfbar"
    return None


if __name__ == "__main__":
    root, folder, name, flag, *previous = sys.argv[1:]
    debug = flag == "1"
    if previous == ["digest"]:
        print(source_digest(root))
    else:
        if previous:
            mark_build(folder, name, debug, previous[0])
        reason = build_state(folder, name, debug, root)
        if reason:
            sys.exit(reason + " – bitte neu kompilieren.")
        print(ota_label(Path(folder) / name, debug))
