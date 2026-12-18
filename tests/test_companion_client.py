"""Simulate the client-side GATT flow. No radio hardware or packages required."""
import asyncio
import sys
from pathlib import Path
from types import SimpleNamespace
from unittest import TestCase, main
from unittest.mock import AsyncMock, patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "scripts"))
import companion as client


class SimulatedBadge:
    def __init__(self):
        self.session = iter([b"\x03\x01\x80", b"\x04\x01\x80"])
        self.writes = []
        self.state = bytes([0, 1, 100, 50, 0, 1, 0, 0, 0, 0, 0])
        self.is_connected = False

    async def __aenter__(self):
        self.is_connected = True
        return self

    async def __aexit__(self, *_):
        self.is_connected = False

    async def read_gatt_char(self, uuid, use_cached):
        assert not use_cached
        if uuid == client.INFO:
            return bytes([1, 1, 16, 0, 31])
        if uuid == client.SESSION:
            return next(self.session)
        assert uuid == client.STATE
        return self.state

    async def write_gatt_char(self, uuid, data, response):
        assert uuid == client.CONTROL and response
        self.writes.append(data)
        self.state = bytes([data[1], 0, data[3], min(50, data[3]), 0, 1, 0, 0, 0, 0, 0])


class GattError(Exception):
    code = 5


class SessionTest(TestCase):
    def exercise(self, badge, devices):
        def connect(device, **kwargs):
            if sys.platform == "win32":
                self.assertTrue(kwargs["pair"])
                self.assertEqual(kwargs["winrt"]["address_type"], "random")
            return badge

        fake = SimpleNamespace(BleakScanner=SimpleNamespace(discover=AsyncMock(return_value=devices)),
                               BleakClient=connect)
        with patch.dict(sys.modules, {"bleak": fake, "bleak.exc": SimpleNamespace(BleakGATTProtocolError=GattError)}), patch("builtins.print") as printed, \
                patch("builtins.input", side_effect=["limit 30", "status", "ende"]), \
                patch("asyncio.sleep", new=AsyncMock()):
            asyncio.run(client.run())
            return str(printed.call_args_list)

    def test_failure_message(self):
        self.assertIn("Zeitlimit", client.failure(TimeoutError()))
        self.assertIn("ValueError", client.failure(ValueError()))
        self.assertIn("FAILED", client.failure(RuntimeError("FAILED")))

    def test_windows_pairing(self):
        for failures in (1, 3, 7):
            badge = SimulatedBadge()
            badge.pair = AsyncMock()
            original = badge.read_gatt_char
            errors = [GattError() for _ in range(failures)]

            async def delayed(uuid, use_cached):
                if uuid == client.SESSION and errors:
                    raise errors.pop()
                return await original(uuid, use_cached)

            badge.read_gatt_char = delayed
            with patch.object(sys, "platform", "win32"):
                if failures == 7:
                    with self.assertRaisesRegex(RuntimeError, "Verschlüsselung"):
                        self.exercise(badge, [object()])
                    self.assertFalse(badge.writes)
                else:
                    self.exercise(badge, [object()])
                    self.assertEqual(len(badge.writes), 1)
            badge.pair.assert_not_awaited()

    def test_malformed_state(self):
        valid = SimulatedBadge().state
        client.validate_state(valid)
        for i, value in [(1, 5), (2, 0), (2, 51), (2, 105), (3, 101),
                         (4, 2), (5, 2), (6, 2), (10, 2)]:
            data = bytearray(valid)
            data[i] = value
            with self.subTest(index=i, value=value), self.assertRaises(ValueError):
                client.validate_state(data)
        for data in (valid[:-1], valid + bytes(1)):
            with self.assertRaises(ValueError):
                client.validate_state(data)

    def test_changed_pattern_before_confirmation(self):
        badge = SimulatedBadge()
        badge.session = iter([bytes([3, 1, 128]), bytes([3, 2, 128]), bytes([4, 2, 128])])
        with self.assertRaisesRegex(RuntimeError, "Muster"):
            self.exercise(badge, [object()])
        self.assertFalse(badge.writes)

    def test_locked_write_ends_session(self):
        badge = SimulatedBadge()
        async def reject(uuid, data, response):
            badge.state = bytes([data[1], 1]) + badge.state[2:]
        badge.write_gatt_char = reject
        with self.assertRaisesRegex(RuntimeError, "gesperrt"):
            self.exercise(badge, [object()])
        self.assertFalse(badge.is_connected)

    def test_confirm_and_apply(self):
        badge = SimulatedBadge()
        output = self.exercise(badge, [object()])
        self.assertIn("Wirksam 30 %", output)
        self.assertEqual(len(badge.writes), 1)
        self.assertEqual(badge.writes[0][2:], bytes([16, 30]))
        self.assertFalse(badge.is_connected)

    def test_ambiguous_discovery(self):
        for count in (0, 2):
            badge = SimulatedBadge()
            with self.assertRaisesRegex(RuntimeError, "Herzen gefunden"):
                self.exercise(badge, [object()] * count)
            self.assertFalse(badge.writes)

    def test_mismatched_confirmation(self):
        badge = SimulatedBadge()
        badge.session = [b"\x03\x01\x80", b"\x04\x02\x80"]
        badge.session = iter(badge.session)
        with self.assertRaisesRegex(RuntimeError, "Muster"):
            self.exercise(badge, [object()])
        self.assertFalse(badge.writes)
        self.assertFalse(badge.is_connected)


if __name__ == "__main__":
    main()
