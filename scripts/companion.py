"""Interactive local test client for one Herz BLE session. No cloud or Pi."""
import asyncio
import argparse
import secrets
import sys
import time


def uuid(index):
    return f"f46d200{index}-8196-4d47-a562-014f83b920a1"


SERVICE, INFO, SESSION, CONTROL, STATE = map(uuid, range(5))
ERRORS = ("OK", "1 · Sitzung gesperrt. Neu verbinden.", "2 · Ungültiger Befehl.",
          "3 · Zu schnell. Kurz warten und erneut versuchen.", "4 · Sequenzkonflikt. Neu verbinden.")
GATT_TIMEOUT = 6


def packet(line, seq):
    fields = line.strip().lower().split()
    if fields == ["reset"]:
        body = [0x14]
    elif fields == ["finden"]:
        body = [0x13]
    elif fields in (["auto"], ["fest"]):
        body = [0x11, int(fields == ["fest"])]
    elif len(fields) == 2 and fields[0] == "limit" and int(fields[1]) in range(5, 101, 5):
        body = [0x10, int(fields[1])]
    elif len(fields) == 2 and fields[0] == "farbe" and len(fields[1]) == 6:
        rgb = bytes.fromhex(fields[1])
        if len(rgb) != 3:
            raise ValueError("RGB als sechs Hex-Ziffern eingeben")
        body = [0x12, *rgb]
    else:
        raise ValueError("Erlaubt sind limit 5…100 (5er-Schritte), farbe FF3388, auto, fest, finden, reset")
    return bytes([1, seq, *body])


def pattern(code):
    return "\n".join(" ".join("X" if code & (1 << (4*y+x)) else "." for x in range(4))
                     for y in range(4))


def validate_state(data):
    if (len(data) != 11 or data[1] >= len(ERRORS) or not 5 <= data[2] <= 100
            or data[2] % 5 or data[3] > data[2] or any(data[i] > 1 for i in (4, 5, 6, 10))):
        raise ValueError("Ungültiger Badge-Status. Bitte Firmware und Profil prüfen.")


def describe(data):
    validate_state(data)
    color = data[7:10].hex().upper() if data[6] else "Standard"
    return (f"Persönlich {data[2]} % | Wirksam {data[3]} % | Farbe {color} | "
            f"Ausrichtung {'automatisch' if data[5] else 'fest'} | "
            f"Controller-Timeout {'ja' if data[10] else 'nein'}")


async def read_session(client, read):
    # INFO is public. Windows may still be finishing encryption on the first protected read.
    from bleak.exc import BleakGATTProtocolError
    for attempt in range(7):
        try:
            return await read(SESSION)
        except BleakGATTProtocolError as exc:
            if exc.code not in (0x05, 0x0F) or not client.is_connected:
                raise
            if attempt == 6:
                raise RuntimeError("BLE-Verschlüsselung fehlt. BOOT 3 s halten und neu verbinden.") from exc
            await asyncio.sleep(0.4)


def failure(exc):
    detail = str(exc).strip()
    if isinstance(exc, TimeoutError):
        detail = detail or "Zeitlimit erreicht"
    elif not detail:
        detail = repr(exc)
    return f"Companion beendet ({type(exc).__name__}) – {detail}"


async def run(events=None, next_command=None):
    def message(text):
        if events:
            events("message", text)
        else:
            print(text)

    def report(data, result=None):
        text = describe(data)
        if events:
            events("state", (data, result))
        else:
            print(text if result is None else f"{result} {text}")

    from bleak import BleakClient, BleakScanner
    message("BOOT 3 s halten und loslassen. Suche ein Herz …")
    for attempt in range(3 if events else 1):
        devices = await BleakScanner.discover(timeout=5, service_uuids=[SERVICE])
        if devices:
            break
        if events and attempt < 2:
            message("Noch kein Badge gefunden. BOOT 3 Sekunden halten und loslassen. Suche läuft …")
    if not devices and events:
        raise RuntimeError("Kein Badge gefunden. BLE am Badge öffnen und erneut verbinden.")
    if len(devices) != 1:
        raise RuntimeError(f"{len(devices)} Herzen gefunden. Bitte nur ein Verbindungsfenster öffnen.")
    options = {}
    if sys.platform == "win32":
        # Start pairing before GATT discovery. The badge rotates its static random address.
        options = {"pair": True, "winrt": {"address_type": "random"}}
        message("Windows koppelt vor dem Lesen der GATT-Dienste …")
    async with BleakClient(devices[0], timeout=40, **options) as client:
        message("GATT verbunden. Lese Firmware …")
        async def read(char):
            data = bytes(await asyncio.wait_for(client.read_gatt_char(char, use_cached=False), GATT_TIMEOUT))
            if char == STATE:
                validate_state(data)
            return data

        info = await read(INFO)
        if len(info) != 5 or info[0] != 1 or info[4] & 31 != 31:
            raise RuntimeError("Nicht unterstütztes Companion-Profil")
        version = ".".join(map(str, info[1:4]))
        if events:
            events("version", version)
        else:
            print("Firmware", version)
        shown = None
        deadline = time.monotonic() + 60
        while time.monotonic() < deadline:
            status = await read_session(client, read) if shown is None else await read(SESSION)
            if len(status) != 3 or status[0] not in (1, 2, 3, 4):
                raise ValueError("Ungültige BLE-Sitzung. Neu verbinden.")
            if shown is not None and status[0]<3:
                raise RuntimeError("Sitzung unterbrochen. Neu verbinden.")
            if status[0] in (3, 4):
                code = int.from_bytes(status[1:], "little")
                if shown is not None and code != shown:
                    raise RuntimeError("Muster hat sich geändert. Neu verbinden.")
                if status[0] == 3 and shown is None:
                    if events:
                        events("pattern", code)
                    else:
                        print(pattern(code))
                        print("Nur bei gleichem Muster BOOT kurz drücken. Sonst mit Strg+C abbrechen.")
                    shown = code
                if status[0] == 4:
                    if shown != code:
                        raise RuntimeError("Muster stimmt nicht überein")
                    break
            await asyncio.sleep(0.3)
        else:
            raise RuntimeError("Keine Bestätigung")
        seq = secrets.randbelow(255) + 1
        if not events:
            print("Befehle: status, limit 30, farbe FF3388, auto, fest, finden, reset, ende")
        report(await read(STATE))
        reset_until = 0
        expires = time.monotonic() + 120
        while client.is_connected:
            if time.monotonic() >= expires:
                raise TimeoutError("Sitzung abgelaufen. BOOT 3 Sekunden halten und neu verbinden.")
            if next_command:
                line = await next_command()
                if line is None:
                    continue
            else:
                line = (await asyncio.to_thread(input, "Herz > ")).strip().lower()
                if time.monotonic() >= expires:
                    raise TimeoutError("Sitzung abgelaufen. Neu verbinden.")
                if line == "reset" and time.monotonic() >= reset_until:
                    reset_until = time.monotonic() + 4
                    print("Zur Bestätigung innerhalb von 4 Sekunden erneut reset eingeben.")
                    continue
                reset_until = 0
            if line == "ende":
                return
            if line == "status":
                report(await read(STATE))
                continue
            try:
                request = packet(line, seq)
            except ValueError as exc:
                print(exc)
                continue
            await asyncio.wait_for(client.write_gatt_char(CONTROL, request, response=True), GATT_TIMEOUT)
            ack_deadline = time.monotonic() + GATT_TIMEOUT
            for _ in range(20):
                await asyncio.sleep(0.06)
                result = await asyncio.wait_for(read(STATE), ack_deadline - time.monotonic())
                if result[0] == seq:
                    if result[1] == 1:
                        raise RuntimeError(ERRORS[1])
                    if result[1] == 0:
                        expires = time.monotonic() + 120
                    report(result, ERRORS[result[1]])
                    break
            else:
                raise RuntimeError("Keine Anwendungsbestätigung")
            seq = seq % 255 + 1
            if events:
                await asyncio.sleep(0.22)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--self-test", action="store_true", help="Offline ohne Bluetooth testen")
    if parser.parse_args().self_test:
        assert packet("limit 30", 42) == bytes.fromhex("01 2A 10 1E")
        assert packet("farbe FF3388", 3) == bytes.fromhex("01 03 12 FF 33 88")
        assert packet("fest", 9) == bytes.fromhex("01 09 11 01")
        assert packet("auto", 8)[-1] == 0
        assert pattern(0x8001).splitlines() == ["X . . .", ". . . .", ". . . .", ". . . X"]
        assert "Wirksam 30 %" in describe(bytes([42, 0, 30, 30, 0, 1, 0, 0, 0, 0, 0]))
        for bad in ("limit 0", "limit 101", "limit 14", "reset all", "farbe ZZZZZZ", "ota"):
            try:
                packet(bad, 3)
            except ValueError:
                continue
            raise AssertionError(bad)
        print("Companion offline OK")
    else:
        try:
            asyncio.run(run())
        except KeyboardInterrupt:
            pass
        except Exception as exc:
            raise SystemExit(failure(exc)) from exc
