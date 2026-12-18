"""Tk smoke tests with a simulated BLE session. Requires a desktop."""
import sys
import time
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import AsyncMock, patch
import tkinter as tk

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "scripts"))
from companion_gui import App
from test_companion_client import SimulatedBadge


class WindowsAppTest(unittest.TestCase):
    def setUp(self):
        self.root = tk.Tk()
        self.root.withdraw()
        self.app = App(self.root)
        self.badge = SimulatedBadge()
        self.fake = SimpleNamespace(BleakScanner=SimpleNamespace(discover=AsyncMock(return_value=[1])),
                                    BleakClient=lambda *a, **kw: self.badge)
        mock = patch.dict(sys.modules, {"bleak": self.fake,
                                      "bleak.exc": SimpleNamespace(BleakGATTProtocolError=RuntimeError)})
        mock.start()
        self.addCleanup(mock.stop)
        self.addCleanup(self.app.close)

    def wait(self, condition):
        end = time.monotonic() + 4
        while not condition():
            self.root.update()
            self.assertLess(time.monotonic(), end, self.app.note.cget("text"))
            time.sleep(.01)

    def test_reset_expiry_and_cancellation(self):
        import queue
        self.root.update_idletasks()
        app = self.app
        app.active = True
        app.commands = queue.Queue()
        with patch("time.monotonic", side_effect=[10, 14, 15, 16, 17]):
            app.send("reset")
            app.send("reset")
            self.assertTrue(app.commands.empty())
            app.send("status")
            self.assertEqual(app.commands.get_nowait(), "status")
            app.send("reset")
            self.assertTrue(app.commands.empty())
            app.send("reset")
            self.assertEqual(app.commands.get_nowait(), "reset")
        app.active = False

    def test_connect_apply_disconnect(self):
        app = self.app
        app.connect.invoke()
        self.wait(lambda: app.title.cget("text") == "Muster vergleichen")
        self.assertEqual(sum(app.matrix.itemcget(i, "fill") == "#38bbff" for i in app.matrix.find_all()), 8)
        self.assertFalse(app.active)
        self.wait(lambda: app.active)
        self.assertIn("2:00", app.clock.cget("text"))
        deadline = app.deadline
        app.send("status")
        self.wait(lambda: str(app.slider.cget("state")) == "normal")
        self.assertEqual(app.deadline, deadline)
        app.slider.set(31)
        next(w for w in app.controls if isinstance(w, tk.Button) and w.cget("text") == "Übernehmen").invoke()
        self.wait(lambda: app.current[2] == 30)
        self.assertGreater(app.deadline, deadline)
        self.assertEqual(self.badge.writes[0][2:], bytes([16, 30]))
        app.connect.invoke()
        self.wait(lambda: not app.busy)
        self.assertFalse(self.badge.is_connected)

    def test_retry_then_cancel(self):
        self.fake.BleakScanner.discover.side_effect = [[], [1]]
        self.app.connect.invoke()
        self.wait(lambda: self.app.title.cget("text") == "Muster vergleichen")
        self.app.connect.invoke()
        self.wait(lambda: not self.app.busy)
        self.assertEqual(self.fake.BleakScanner.discover.await_count, 2)
        self.assertFalse(self.badge.writes)
        self.assertFalse(self.badge.is_connected)

    def test_ambiguous(self):
        self.fake.BleakScanner.discover.return_value = [1, 2]
        self.app.connect.invoke()
        self.wait(lambda: not self.app.busy)
        self.assertIn("2 Herzen", self.app.note.cget("text"))
        self.assertFalse(self.badge.writes)


if __name__ == "__main__":
    unittest.main()
