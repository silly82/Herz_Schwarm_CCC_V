"""arduino-cli compile + upload wrappers."""

from __future__ import annotations

import os
import subprocess
import sys
import threading
from pathlib import Path
from typing import List, Optional

from .cache import build_state, mark_build, source_digest
from .cli import find_cli

DEBUG_EXTRA_FLAGS = ("-DENABLE_SERIAL_DEBUG=1",)
DEBUG_BOARD_OPTS = ("CDCOnBoot=cdc",)

UPLOAD_TIMEOUT_S = 180


def _cli() -> Optional[str]:
    """Locate arduino-cli (see flashlib.cli.find_cli)."""
    return find_cli()


def cli_path() -> Optional[str]:
    """Path of arduino-cli, or None if it is not installed."""
    return _cli()


def _compile_argv(fqbn: str, debug: bool, build_path: str, sketch_dir: str) -> List[str]:
    """Build argv (without binary path) for `arduino-cli compile`."""
    argv = ["compile", "--clean", "--fqbn", fqbn, "--build-path", build_path]
    if debug:
        argv += ["--board-options", "CDCOnBoot=cdc"]
        argv += ["--build-property", "compiler.cpp.extra_flags=-DENABLE_SERIAL_DEBUG=1"]
    argv += [sketch_dir]
    return argv


def _upload_argv(port: str, fqbn: str, debug: bool, build_path: str, sketch_dir: str) -> List[str]:
    """Build argv (without binary path) for `arduino-cli upload`."""
    argv = ["upload", "-p", port, "--fqbn", fqbn]
    if debug:
        argv += ["--board-options", "CDCOnBoot=cdc"]
    argv += ["--input-dir", build_path, sketch_dir]
    return argv


def compile(
    fqbn: str,
    debug: bool,
    build_path: str,
    sketch_dir: str,
    stream: bool = False,
) -> bool:
    """Run `arduino-cli compile`. Returns True on success."""
    cli = _cli()
    if not cli:
        return False
    argv = _compile_argv(fqbn, debug, build_path, sketch_dir)
    try:
        before = source_digest(sketch_dir)
    except OSError:
        return False
    if stream:
        ok = subprocess.run([cli] + argv).returncode == 0
    else:
        ok = subprocess.run([cli] + argv, capture_output=True).returncode == 0
    if not ok:
        return False
    binary = Path(sketch_dir).resolve().name + ".ino.bin"
    try:
        mark_build(build_path, binary, debug, before)
    except OSError:
        return False
    return build_state(build_path, binary, debug, sketch_dir) is None


def upload(
    port: str,
    fqbn: str,
    debug: bool,
    build_path: str,
    sketch_dir: str,
    stream: bool = False,
) -> bool:
    """Run `arduino-cli upload`. Returns True on success.

    Note: in stream mode, output is also written to the caller's terminal.
    Use `upload_capture` if you need the combined output as a string.
    """
    cli = _cli()
    if not cli:
        return False
    argv = _upload_argv(port, fqbn, debug, build_path, sketch_dir)
    if stream:
        return subprocess.run([cli] + argv).returncode == 0
    return subprocess.run([cli] + argv, capture_output=True).returncode == 0


def _run_capture(cmd: List[str], echo: bool = True, timeout: Optional[float] = None) -> tuple[bool, str]:
    """Run `cmd`, return (success, combined stdout+stderr).

    With `echo`, the output is passed on to the terminal while the command runs
    (not only after it has finished). After `timeout` seconds the command is killed.
    """
    try:
        proc = subprocess.Popen(
            cmd,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            stdin=subprocess.DEVNULL,
            text=True,
            encoding="utf-8",
            errors="replace",
        )
    except OSError as exc:
        return False, str(exc)
    timed_out = threading.Event()

    def _kill() -> None:
        timed_out.set()
        proc.kill()

    timer = threading.Timer(timeout, _kill) if timeout else None
    if timer:
        timer.start()
    chunks: List[str] = []
    try:
        assert proc.stdout is not None
        while True:
            ch = proc.stdout.read(1)
            if not ch:
                break
            chunks.append(ch)
            if echo:
                sys.stdout.write(ch)
                sys.stdout.flush()
        proc.wait()
    finally:
        if timer:
            timer.cancel()
    output = "".join(chunks)
    if timed_out.is_set():
        return False, output + f"\n[abgebrochen nach {timeout:.0f} s]\n"
    return proc.returncode == 0, output


def upload_capture(
    port: str,
    fqbn: str,
    debug: bool,
    build_path: str,
    sketch_dir: str,
    echo: bool = True,
    timeout: Optional[float] = UPLOAD_TIMEOUT_S,
) -> tuple[bool, str]:
    """Run `arduino-cli upload` and capture combined output (stdout+stderr).

    Returns (success, output). With `echo` the output is shown live; switch it off
    when several uploads run at the same time.
    """
    cli = _cli()
    if not cli:
        return False, ""
    argv = _upload_argv(port, fqbn, debug, build_path, sketch_dir)
    return _run_capture([cli] + argv, echo=echo, timeout=timeout)
