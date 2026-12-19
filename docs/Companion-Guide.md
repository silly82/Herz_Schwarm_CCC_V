# Herz Companion · Deutsch / English

[Deutsch](#deutsch) · [English](#english) · [GATT](#gatt)

## Deutsch

Mit dem Companion steuerst du ein Herz-Schwarm-Badge direkt über Bluetooth LE. Du brauchst einen BLE-Build der Firmware 1.16.0 mit Profil 1. Der normale Sketch hat BLE standardmässig ausgeschaltet. Für die Steuerung brauchst du weder Internet noch einen Pi.

### Verbinden

1. Öffne nur ein Badge. Halte BOOT am laufenden Badge drei Sekunden und lass los. Zwei blaue LEDs zeigen das Verbindungsfenster an.
2. Wähle **Verbinden**. Auf der Garmin drückst du START oder tippst auf das Display. Bestätige gegebenenfalls die Bluetooth-Kopplung im Betriebssystem.
3. Vergleiche die 16 blauen Felder. Nur bei identischem Muster BOOT kurz antippen (höchstens 250 ms). Bei einer Abweichung trennen. Die 60 Sekunden bis zur Bestätigung laufen ab dem Öffnen des Badges.
4. Kontrolliere mit **Finden** das richtige Badge. Auf der Uhr mit Hoch und Runter auswählen, mit START ausführen und mit Zurück trennen.

### Bedienen

| Funktion | Verhalten |
|---|---|
| Helligkeit | 5 bis 100 % in 5er-Schritten. Garmin bietet 30, 50 und 100 %. Bei persönlichem Limit 100 % und Controller-Limit 50 % meldet das Badge 50 % wirksam. |
| Farbe | Rot, Orange, Grün, Blau und Violett. Windows und Android erlauben zusätzlich eigene Farben. Show-Effekte haben Vorrang. |
| Ausrichtung | Auto oder fest. Der tatsächliche Zustand hängt auch vom Controller und dem Offline-Modus ab. |
| Status lesen | Aktualisiert die letzte Rückmeldung. „Offline“ betrifft das Signal der Basisstation. Die BLE-Verbindung kann weiter bestehen. |
| Zurücksetzen | Innerhalb von vier Sekunden bestätigen. Setzt persönliche Einstellungen auf 100 %, Standardfarbe und automatische Ausrichtung zurück. |
| Restzeit | Schätzwert. Das Badge beendet die Sitzung nach 120 Sekunden ohne neuen erfolgreichen Schreibbefehl. Finden verlängert die Sitzung, Lesen nicht. |

Die Einstellungen bleiben beim Trennen erhalten und gehen beim Badge-Neustart verloren. Für eine neue Sitzung BOOT erneut halten. Bei mehreren Treffern die anderen Fenster schliessen. Bei unerwartetem Verbindungsabbruch wieder verbinden und den Status prüfen, bevor du einen Befehl wiederholst. Das Muster hilft bei der Zuordnung und bietet keinen kryptografischen Schutz vor aktiven Vermittlern.

## English

Control one Herz-Schwarm badge directly over Bluetooth LE. Use firmware 1.16.0 built with BLE and Companion Profile 1. The default sketch has BLE disabled. No internet connection or Raspberry Pi is needed for control. The current interfaces use German labels.

### Connect

1. Open the pairing window on one powered badge only. Hold BOOT for three seconds and release. Look for two blue LEDs.
2. Select **Verbinden** (connect). On Garmin press START or tap the display. Accept the Bluetooth pairing prompt if one appears.
3. Compare all 16 blue cells. Tap BOOT briefly (250 ms or less) only if the patterns match. Disconnect if they differ. The 60-second window starts when you open pairing on the badge.
4. Select **Finden** (find) to identify the badge. On the watch use Up and Down to select an action, START to run it and Back to disconnect.

### Controls

| German label | What it does |
|---|---|
| Helligkeit / Limit | Set a personal cap from 5 to 100% in steps of five. Garmin offers 30, 50 and 100%. If your limit is 100% and the controller caps brightness at 50%, the badge reports 50% effective. |
| Farbe | Choose red, orange, green, blue or purple. Windows and Android also support custom colours. Show effects take priority. |
| Ausrichtung | Choose automatic rotation or a fixed position. The controller and offline mode also affect the actual orientation. |
| Status lesen | Refresh the last reported state. Offline means the badge lost the base station signal. BLE may still be connected. |
| Zurücksetzen / Reset | Confirm within four seconds to restore the personal cap to 100%, default colour and automatic orientation. |
| Restzeit | Estimated session time. The badge disconnects after 120 seconds without a new successful write. Find extends the session. Reading status does not. |

Settings survive disconnection until the badge reboots. Hold BOOT again for each new session. Close other pairing windows if the app finds several badges. After a lost connection, reconnect and check the status before repeating a command. The pattern helps identify the badge but provides no cryptographic protection against an active intermediary.

## GATT

Profil / Profile 1 · UUID `f46d200N-8196-4d47-a562-014f83b920a1` · N = 0 Dienst / service.

| N | Bytes | Inhalt / payload |
|---|---|---|
| 1 Info | 5 | 01, major, minor, patch, capabilities (mask 0x1F) |
| 2 Session | 3 | Phase 1–4, pattern low byte, high byte |
| 3 Control | 3–6 | 01, sequence 1–255, opcode, optional payload |
| 4 State | 11 | sequence, result, personal %, effective %, fixed requested, auto active, custom colour, R, G, B, controller offline |

| Hex | Deutsch | English |
|---|---|---|
| 10 | Limit in Prozent | Cap in percent |
| 11 | 00 Auto, 01 fest | 00 auto, 01 fixed |
| 12 | Drei RGB-Bytes | Three RGB bytes |
| 13 | Finden | Find |
| 14 | Zurücksetzen | Reset |

| Ergebnis / result | Deutsch | English |
|---|---|---|
| 0 | Bestätigt | Applied or duplicate acknowledged |
| 1 | Gesperrt. Neu verbinden und Muster prüfen. | Locked. Reconnect and compare the pattern. |
| 2 | Ungültig. Wert und Profil prüfen. | Invalid. Check the value and profile. |
| 3 | Zu schnell. Mindestens 200 ms zwischen Änderungen lassen. | Too fast. Leave at least 200 ms between changes. |
| 4 | Sequenzkonflikt. Status prüfen und neu verbinden. | Sequence conflict. Check status and reconnect. |

Ergebnisse nur für die passende ausstehende Sequenz auswerten. Vor dem ersten Befehl ist die Kombination Sequenz 0 und Ergebnis 1 normal. Beispiel für 30 % mit Sequenz 42 in Hex: `01 2A 10 1E`. Eine identische Wiederholung des letzten erfolgreichen Befehls verlängert die Sitzung nicht.

Only interpret a result as an acknowledgement when its sequence matches the pending write. Sequence 0 and result 1 are normal before the first command. Example for 30% with sequence 42 in hex: `01 2A 10 1E`. An exact replay of the last successful command does not extend the session.

## Gerätetest / Device test

- [ ] Ein Badge verbinden, Muster prüfen und Finden auslösen. / Connect one badge, compare the pattern and run Find.
- [ ] 30 % setzen, Status lesen, Farbe und Drehung prüfen. / Set 30%, read status and verify colour and rotation.
- [ ] Reset ablaufen lassen, dann zweimal bestätigen. / Let reset expire, then repeat and confirm within four seconds.
- [ ] Nach 120 Sekunden ohne Schreiben neu koppeln. / Pair again after 120 seconds without writes.
- [ ] Zwei offene Badges müssen die Auswahl verhindern. / Two open badges must prevent automatic selection.
- [ ] Controller ausschalten und Status aktualisieren. / Turn off the controller and refresh status.

## Builds

| Plattform / platform | Teststand / test build | Prüfung / coverage |
|---|---|---|
| Windows | Herz-Companion.exe | BLE simulation, Tk GUI, packaged scan |
| Android | 0.1.1 | Debug APK, lint |
| Sailfish OS | 0.1.4 | aarch64, armv7hl, i486 RPM, i486 headless UI check |
| Garmin | 0.1.2 | fēnix 8 simulator, signed IQ packages |

Diese Builds wurden noch nicht mit echter Hardware getestet. Am 19.12.2026 bestätigte der Nutzer alle Uhrfunktionen der Beta 0.1.0 auf der fēnix 8 mit Badge 1.16.0 BLE. Auf dem Jolla mit 0.1.3 wurde am 19.12.2026 zusätzlich zweimal der Abbruch bei zwei offenen Badges bestätigt.

These builds still need physical device tests. On 19 December 2026 the user confirmed that all watch controls worked on a fēnix 8 running beta 0.1.0 with badge firmware 1.16.0 BLE. On 19 December 2026 the Jolla running 0.1.3 also detected two open badges twice and stopped before pairing both times.
