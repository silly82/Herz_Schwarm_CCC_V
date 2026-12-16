"""Pi application updates. Run as the service user, never as root."""
import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile
import time
from datetime import datetime, timezone
from urllib.request import Request, urlopen

REPO = "silly82/Herz_Schwarm_CCC_V"
API = "https://api.github.com/repos/" + REPO + "/releases"
HOME = Path.home()
LIVE = HOME / "herz_schwarm_nerves"
STORE = HOME / ".local/share/herz-schwarm/updates"
STATE = STORE / "status.json"
VERSION = r"(?:0|[1-9]\d{0,5})(?:\.(?:0|[1-9]\d{0,5})){2}"


def number(version):
    if not re.fullmatch(VERSION, version):
        raise ValueError("version")
    return tuple(map(int, version.split(".")))


def installed(folder):
    return re.search(r'^\s*@version "([^"]+)"', (folder / "mix.exs").read_text(), re.M)[1]


def latest(releases):
    found = []
    for release in releases:
        tag = release["tag_name"]
        if release["draft"] or release["prerelease"] or not re.fullmatch(r"(?:pi-)?v"+VERSION, tag):
            continue
        for asset in release["assets"]:
            match = re.fullmatch(r"pi-app-("+VERSION+r")\.tar\.gz", asset["name"])
            if not match or asset["state"] != "uploaded":
                continue
            digest = asset.get("digest") or ""
            if not re.fullmatch("sha256:[0-9a-f]{64}", digest):
                continue
            found.append(dict(version=match[1], tag=tag, digest=digest[7:], name=asset["name"]))
    return max(found, key=lambda item: number(item["version"]), default=None)


def get(url, limit):
    with urlopen(Request(url, headers={"User-Agent": "Herz-Schwarm-Pi"}), timeout=30) as response:
        data = response.read(limit+1)
        if len(data) > limit:
            raise ValueError("size")
        return data


def save(status):
    tmp = STATE.with_suffix(".tmp")
    tmp.write_text(json.dumps(status))
    tmp.replace(STATE)


def command(*args, cwd=HOME, timeout=600):
    subprocess.run(args, cwd=cwd, check=True, timeout=timeout, stdin=subprocess.DEVNULL,
                   env={**os.environ, "MIX_ENV": "prod", "MIX_TARGET": "host"})


def restart(version):
    command("sudo", "-n", "systemctl", "restart", "herz-schwarm")
    for _ in range(30):
        time.sleep(2)
        try:
            with urlopen("http://127.0.0.1:4000/", timeout=3) as response:
                if ("Controller v"+version+" ").encode() in response.read(2_000_000):
                    return
        except OSError:
            pass
    raise RuntimeError("health")


def switch(stage, old, new, backup):
    LIVE.rename(backup)
    try:
        stage.rename(LIVE)
        restart(new)
    except BaseException:
        if LIVE.exists():
            LIVE.rename(stage)
        backup.rename(LIVE)
        restart(old)
        raise


def install(item, old, status):
    new = item["version"]
    url = "https://github.com/"+REPO+"/releases/download/"+item["tag"]+"/"+item["name"]
    data = get(url, 32_000_000)
    if hashlib.sha256(data).hexdigest() != item["digest"]:
        raise ValueError("checksum")
    with tempfile.TemporaryDirectory(dir=HOME, prefix=".herz-build-") as tmp:
        archive = Path(tmp)/"app.tar.gz"
        archive.write_bytes(data)
        stage = Path(tmp)/"app"
        stage.mkdir()
        with tarfile.open(archive) as package:
            if any(not (f.isfile() or f.isdir()) for f in package) or sum(f.size for f in package) > 128_000_000:
                raise ValueError("archive")
            package.extractall(stage, filter="data")
        if installed(stage) != new:
            raise ValueError("version mismatch")
        save({**status, "message": "App wird gebaut", "busy": True})
        for folder in ("deps", "_build"):
            shutil.copytree(LIVE/folder, stage/folder, symlinks=True)
        if (stage/"mix.lock").read_bytes() != (LIVE/"mix.lock").read_bytes():
            command("mix", "deps.get", "--only", "prod", "--check-locked", cwd=stage)
        command("mix", "compile", "--force", cwd=stage)
        command("mix", "assets.deploy", cwd=stage)
        backup = HOME/("herz-backup-"+old+"-"+str(int(time.time())))
        save({**status, "message": "Neustart und Funktionsprüfung", "busy": True})
        switch(stage, old, new, backup)


def run(action):
    old = installed(LIVE)
    state = json.loads(STATE.read_text()) if STATE.exists() else {}
    try:
        if action == "check":
            state.update(busy=False, message="GitHub wird geprüft …")
            save(state)
            item = latest(json.loads(get(API+"?per_page=50", 8_000_000)))
            state.update(item=item, checked=datetime.now(timezone.utc).strftime("%d.%m.%Y %H:%M UTC"),
                         message="Prüfung erfolgreich" if item else "Kein stabiles Pi-Paket gefunden")
        elif action == "install":
            item = state.get("item")
            request = json.loads((STORE/"request.json").read_text())
            if not item or item != request or number(item["version"]) <= number(old):
                raise ValueError("stale request")
            state.update(busy=True, message="Download und SHA-256-Prüfung")
            save(state)
            if latest(json.loads(get(API+"?per_page=50", 8_000_000))) != item:
                raise ValueError("release changed")
            install(item, old, state)
            state.update(busy=False, message="Installation erfolgreich")
        else:
            raise ValueError("action")
    except Exception:
        state.update(busy=False, message=("GitHub nicht erreichbar oder Antwort ungültig" if action == "check"
                     else "Update fehlgeschlagen. Dienstprotokoll prüfen."))
        raise
    finally:
        save(state)


if __name__ == "__main__":
    os.umask(0o077)
    STORE.mkdir(parents=True, exist_ok=True)
    with (STORE/"lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        run(sys.argv[1])
