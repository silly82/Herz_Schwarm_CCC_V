"""Windows companion for a single Herz badge. All widget access stays on Tk's thread."""
import asyncio
import queue
import time
import math
import sys
from pathlib import Path
import threading
import tkinter as tk
from tkinter import colorchooser
from tkinter import ttk

import companion

BG, CARD, INK, SUB, ACCENT = "#f2f4f8", "#ffffff", "#182236", "#48566e", "#bc2649"
HEART = ("01100110", "11111111", "11111111", "11111111", "01111110", "00111100", "00011000", "00000000")


class App:
    def __init__(self, root):
        self.root = root
        root.title("Herz • Companion")
        icon = Path(__file__).with_name("herz.ico")
        if sys.platform == "win32" and icon.exists():
            root.iconbitmap(str(icon))
        root.configure(bg=BG)
        root.resizable(False, False)
        root.protocol("WM_DELETE_WINDOW", self.close)
        self.deadline = None
        self.events = queue.Queue()
        self.busy = self.closing = self.active = False
        self.controls = []
        self.color = "#ff506d"
        outer = tk.Frame(root, bg=BG, padx=22, pady=12)
        outer.pack()

        def label(parent, text, size=10, color=INK, weight="normal", **kwargs):
            return tk.Label(parent, text=text, font=("Segoe UI", size, weight), bg=parent["bg"],
                            fg=color, anchor="w", **kwargs)

        def button(parent, text, command, primary=False):
            b = tk.Button(parent, text=text, command=command, relief="flat", bd=0,
                          padx=13, pady=7, cursor="hand2", font=("Segoe UI", 10, "bold"),
                          bg=ACCENT if primary else "#edf1f7", fg="white" if primary else INK,
                          activebackground="#dbe2ee", disabledforeground="#65748a")
            if not primary:
                self.controls.append(b)
            return b

        def row(parent):
            r = tk.Frame(parent, bg=parent["bg"])
            r.pack(fill="x", pady=4)
            return r

        top = row(outer)
        label(top, "Herz Companion", 18, INK, "bold").pack(side="left")
        self.connect = button(top, "Verbinden", self.toggle, True)
        self.connect.pack(side="right")
        card = tk.Frame(outer, bg="#121d32", padx=18, pady=16)
        card.pack(fill="x", pady=9)
        self.matrix = tk.Canvas(card, width=120, height=120, bg="#121d32", highlightthickness=0)
        self.matrix.pack(side="left", padx=(0, 16))
        side = tk.Frame(card, bg=card["bg"])
        side.pack(side="left", fill="both", expand=True)
        self.title = label(side, "Badge verbinden", 13, "#ffffff", "bold")
        self.title.pack(fill="x")
        self.note = label(side, "", 10, "#d7e1f2", wraplength=286, justify="left", width=34)
        self.note.pack(fill="x", pady=4)
        self.note.bind("<Configure>", self.wrap_note)
        meta = tk.Frame(side, bg=card["bg"])
        meta.pack(fill="x")
        self.version = label(meta, "", 9, "#afc0d9")
        self.version.pack(side="left")
        self.clock = label(meta, "", 9, "#6fefca", "bold")
        self.clock.pack(side="right")
        settings = tk.Frame(outer, bg=CARD, padx=16, pady=11)
        settings.pack(fill="x")
        line = row(settings)
        label(line, "Helligkeitslimit", 11, INK, "bold").pack(side="left")
        self.percent = label(line, "–", 11, ACCENT, "bold")
        self.percent.pack(side="right")
        self.limit = tk.IntVar(value=100)
        self.slider = ttk.Scale(settings, from_=5, to=100, command=self.preview)
        self.slider.set(100)
        self.slider.pack(fill="x", pady=3)
        self.controls.append(self.slider)
        line = row(settings)
        self.effective = label(line, "Wirksam  –", 10, SUB)
        self.effective.pack(side="left")
        button(line, "Übernehmen", lambda: self.send(f"limit {self.limit.get()}")).pack(side="right")
        tk.Frame(settings, bg="#e4eaf1", height=1).pack(fill="x", pady=6)
        line = row(settings)
        label(line, "Herzfarbe", 11, INK, "bold").pack(side="left")
        self.choose = button(line, "Farbe wählen", self.pick)
        self.choose.pack(side="right")
        for rgb in ("7956EA", "2480E5", "119B79", "FA9B29", "EA3558"):
            swatch = tk.Button(line, bg="#"+rgb, activebackground="#"+rgb, width=2,
                               cursor="hand2", relief="flat", bd=0, takefocus=True,
                               command=lambda value=rgb: self.send("farbe "+value))
            swatch.pack(side="right", padx=3)
            self.controls.append(swatch)
        line = row(settings)
        self.rotation = label(line, "Ausrichtung", 11, INK, "bold")
        self.rotation.pack(side="left")
        button(line, "Fest", lambda: self.send("fest")).pack(side="right")
        button(line, "Auto", lambda: self.send("auto")).pack(side="right", padx=6)
        line = row(outer)
        for text, cmd in [("Finden", "finden"), ("Status lesen", "status"), ("Zurücksetzen", "reset")]:
            control = button(line, text, lambda c=cmd: self.send(c))
            control.pack(side="left", expand=True, fill="x", padx=2)
            if cmd == "reset":
                self.reset_button = control
        label(outer, "Bluetooth LE   •   Änderungen bleiben bis zum Badge-Neustart aktiv.", 9, SUB).pack(anchor="w")
        self.idle()
        self.timer = root.after(50, self.drain)

    def wrap_note(self, event):
        width = max(100, event.width - 8)
        if int(self.note.cget("wraplength")) != width:
            self.note.config(wraplength=width)

    def preview(self, raw):
        val = round(float(raw)/5)*5
        self.limit.set(val)
        self.percent.config(text=f"{val} %")

    def draw(self, code=None):
        self.matrix.delete("all")
        for y in range(8):
            for x in range(8):
                lit = HEART[y][x] == "1" if code is None else code & (1 << (y//2*4+x//2))
                color = self.color if code is None else "#38bbff"
                a, b = x*14+6, y*14+6
                self.matrix.create_oval(a, b, a+10, b+10, fill=color if lit else "#29364b", outline="")

    def enable(self, yes):
        for widget in self.controls:
            widget.config(state="normal" if yes else "disabled")

    def idle(self, reason=""):
        self.busy = self.active = False
        self.current = self.deadline = None
        self.disarm_reset()
        self.clock.config(text="")
        self.slider.set(100)
        self.connect.config(text="Verbinden", state="normal")
        self.title.config(text="Nicht verbunden" if not reason else "Getrennt")
        self.note.config(text=reason or "BOOT 3 Sekunden halten, dann loslassen. Bei zwei blauen LEDs auf Verbinden klicken.")
        self.version.config(text="")
        self.color = "#ff506d"
        self.draw()
        self.choose.config(text="Farbe wählen")
        self.rotation.config(text="Ausrichtung")
        self.effective.config(text="Wirksam  –")
        self.percent.config(text="–")
        self.enable(False)

    def disarm_reset(self):
        self.reset_until = 0
        self.reset_button.config(text="Zurücksetzen")

    def send(self, cmd):
        if self.active and self.commands.empty():
            now = time.monotonic()
            if cmd == "reset" and now >= self.reset_until:
                self.reset_until = now + 4
                self.reset_button.config(text="Bestätigen (4 s)")
                return
            self.disarm_reset()
            self.enable(False)
            self.commands.put(cmd)

    def pick(self):
        color = colorchooser.askcolor(self.color, parent=self.root, title="Herzfarbe")[1]
        if color:
            self.send("farbe "+color[1:])

    def toggle(self):
        if self.busy:
            self.connect.config(state="disabled")
            self.stop.set()
            self.enable(False)
            return
        self.busy = True
        self.commands = queue.Queue()
        self.stop = threading.Event()
        self.connect.config(text="Abbrechen")
        self.title.config(text="Suche Badge …")
        self.note.config(text="Bluetooth wird gestartet.")
        threading.Thread(target=self.worker, daemon=True).start()

    def worker(self):
        def emit(key, value):
            self.events.put((key, value))

        async def next_command():
            await asyncio.sleep(.05)
            return None if self.commands.empty() else self.commands.get_nowait()

        async def session():
            task = asyncio.create_task(companion.run(emit, next_command))
            while not task.done():
                if self.stop.is_set():
                    task.cancel()
                    break
                await asyncio.sleep(.05)
            await task

        reason = "Verbindung beendet. Für eine neue Sitzung BOOT erneut 3 Sekunden halten."
        try:
            asyncio.run(session())
        except asyncio.CancelledError:
            pass
        except Exception as exc:
            reason = companion.failure(exc)
        finally:
            emit("done", reason)

    def drain(self):
        while not self.events.empty():
            key, value = self.events.get_nowait()
            if key == "done":
                if self.closing:
                    self.root.destroy()
                    return
                self.idle(value)
            elif key == "version":
                self.version.config(text="Firmware "+value)
            elif key == "message":
                self.note.config(text=value)
            elif key == "pattern":
                self.draw(value)
                self.title.config(text="Muster vergleichen")
                self.note.config(text="Nur bei gleichem Muster BOOT kurz drücken. Bei Abweichung abbrechen.")
            elif key == "state":
                data, result = value
                # Status reads do not extend the firmware's inactivity timer.
                if not self.active or result == "OK":
                    self.deadline = time.monotonic() + 120
                self.active = True
                self.current = data
                self.title.config(text="Verbunden")
                self.connect.config(text="Trennen")
                self.note.config(text=("Controller-Timeout" if data[10] else "Kein Controller-Timeout")
                                 + ("  •  "+result if result else ""))
                self.slider.set(data[2])
                self.preview(data[2])
                self.effective.config(text=f"Wirksam  {data[3]} %")
                self.rotation.config(text="Ausrichtung  ·  "+("Auto" if data[5] else "Fest"))
                self.color = "#"+data[7:10].hex() if data[6] else "#ff506d"
                self.choose.config(text=self.color.upper() if data[6] else "Standard")
                self.draw()
                self.enable(True)
        if self.reset_until:
            seconds = math.ceil(self.reset_until - time.monotonic())
            if seconds <= 0:
                self.disarm_reset()
            else:
                self.reset_button.config(text=f"Bestätigen ({seconds} s)")
        if self.deadline is not None:
            remaining = max(0, math.ceil(self.deadline-time.monotonic()))
            self.clock.config(text=f"≈ {remaining//60}:{remaining%60:02d} übrig",
                              fg="#ffc16c" if remaining <= 20 else "#6fefca")
        self.timer = self.root.after(50, self.drain)

    def close(self):
        if not self.busy:
            self.root.after_cancel(self.timer)
            self.root.destroy()
        else:
            self.closing = True
            self.stop.set()
            self.root.after(5000, self.root.destroy)


if __name__ == "__main__":
    if sys.platform == "win32":
        import ctypes
        ctypes.windll.shell32.SetCurrentProcessExplicitAppUserModelID("Herz.Schwarm.Companion")
    if sys.argv[1:] == ["--scan-test"]:
        # Packaging smoke test. No pairing, device identifiers or writes.
        from bleak import BleakScanner
        asyncio.run(BleakScanner.discover(timeout=4, service_uuids=[companion.SERVICE]))
        sys.exit(0)
    window = tk.Tk()
    App(window)
    window.mainloop()
