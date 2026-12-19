# Herz-Schwarm Companion

[Bedienung und Fehlercodes · User guide and error codes](Companion-Guide.md)

1.16.0 · 18.12.2026 · Entwicklungsstand

## Aktueller Prototyp

Auf dem Branch `feature/companion-ble` gibt es eine Windows-Oberfläche, eine CLI und native Test-Apps für [Android](../android/README.md), [Sailfish OS](../sailfish/README.md) und [Garmin](../garmin/README.md). Der Standard-Sketch ohne Build-Option enthält weiterhin kein BLE. Neue Clients werden nativ für die jeweilige Plattform entwickelt. [BLE-Dauertest und OTA-Prüfung](Companion-Test-2026-12-18.md)

### Build für ein einzelnes Testgerät

Aus dem Sketch-Verzeichnis mit ESP32-Arduino 3.3.12, FastLED 3.10.9 und der Zusatzbibliothek NimBLE-Arduino 2.5.2:

```powershell
arduino-cli lib install NimBLE-Arduino@2.5.2
python scripts/build_companion.py --build-path "$env:TEMP/herz-badge-ble"
```

Das Buildskript setzt `MYNEWT_VAL_BLE_STORE_CONFIG_PERSIST=0` für C und C++. Die installierte Bibliothek bleibt unverändert. Bei einer lokalen Bibliothekskopie kann `--library` auf den Ordner mit `library.properties` zeigen. Kopplungsschlüssel liegen auf dem Badge nur im RAM. Windows kann einen Eintrag für die zufällige Adresse behalten.

Mit einer privaten ota_secret.h entsteht ein vertraulicher OTA-Build. Nie diese Datei, den Build-Ordner oder das private Binary auf GitHub hochladen. Ohne die Datei bleibt das Badge nur per USB aktualisierbar. Der normale Build ohne Compiler-Flag benötigt keine NimBLE-Bibliothek. Das ESP-NOW-Protokoll, seine Modusnummern und die OTA-Partitionen bleiben gleich.

### Windows-App

`Herz-Companion.exe` läuft ohne separate Python-Installation. Der lokale Testbuild ist nicht signiert. Windows-Bluetooth einschalten, am Badge BOOT drei Sekunden halten und loslassen. Bei zwei blauen LEDs auf **Verbinden** klicken. Die App sucht bis zu dreimal je fünf Sekunden. Bei mehreren Badges mit offenem Fenster bricht sie ab. Das blaue Muster mit dem Badge vergleichen und nur bei Übereinstimmung BOOT kurz drücken.

Die Restzeit ist eine Schätzung ab der Bestätigung. Nach jedem bestätigten Schreibbefehl beginnt sie erneut bei zwei Minuten. Statusabfragen verlängern die Sitzung nicht. Nach dem Trennen ist wegen der wechselnden BLE-Adresse ein neues Kopplungsfenster samt Bestätigung nötig. Die App verbindet sich nicht unbeaufsichtigt mit einem anderen Badge.

Die fünf Farbfelder senden direkt einen Farbwert. Über die Schaltfläche daneben lässt sich ein eigener Farbton wählen. Beim Helligkeitslimit erst den Regler einstellen und dann **Übernehmen** drücken. **Wirksam** berücksichtigt auch die Obergrenze des Controllers. **Zurücksetzen** löscht die persönlichen Einstellungen im RAM des Badges.

#### Eigenständige EXE bauen

Auf Windows x64 mit Python 3.10 und Tkinter aus dem Projektordner. Der Build verwendet das eingecheckte Pixelherz als Programm- und Fenstericon.

```powershell
python -m venv "$env:TEMP/herz-client"
$python = "$env:TEMP/herz-client/Scripts/python.exe"
& $python -m pip install bleak==3.1.0 pyinstaller==6.22.3
& $python -B scripts/package_companion.py --out "$env:TEMP/herz-windows"
$exe = "$env:TEMP/herz-windows/Herz-Companion.exe"
$scan = Start-Process -FilePath $exe -ArgumentList '--scan-test' -WindowStyle Hidden -Wait -PassThru
if ($scan.ExitCode -ne 0) { throw "BLE-Scan fehlgeschlagen" }
```

Der Scan prüft die verpackte Bluetooth-Anbindung ohne eine Verbindung aufzubauen. Der Exitcode 0 bestätigt einen abgeschlossenen Scan, auch wenn kein Badge sichtbar ist. Die EXE enthält weder Firmware noch OTA-Zugangsdaten.

### Windows-App und CLI aus dem Quellcode

Python 3.10 oder neuer. Die erste Zeile testet den Encoder ohne Funk, die letzte startet die grafische Oberfläche mit Tkinter. Die virtuelle Umgebung liegt außerhalb des Git-Ordners.

```powershell
python -X utf8 -B scripts/companion.py --self-test
python -m venv "$env:TEMP/herz-client"
& "$env:TEMP/herz-client/Scripts/python.exe" -m pip install bleak==3.1.0
& "$env:TEMP/herz-client/Scripts/python.exe" -X utf8 scripts/companion_gui.py
```

Für die CLI stattdessen `scripts/companion.py` starten. Immer nur einen Client verwenden. In der App nach dem Öffnen des BLE-Fensters auf **Verbinden** klicken. **Status lesen** lädt die aktuellen Werte. Die App zeigt eine Farbvorschau, kein Livebild der Animation.

Am laufenden Testbadge **BOOT mindestens drei Sekunden halten und loslassen**, erst dann die Verbindung starten. Zwei blaue Eckpunkte markieren das Verbindungsfenster. Bei mehreren Treffern bricht der Client ab. Der 4×4-Code besteht am Badge aus 2×2-LED-Blöcken. Erst bei gleichem Muster BOOT kurz drücken. Bei einer Abweichung abbrechen. Vom Öffnen bis zur Bestätigung stehen 60 Sekunden zur Verfügung.

| Eingabe | Wirkung |
|---|---|
| `status` | Stand der Einstellungen und wirksame Obergrenze lesen |
| `limit 30` | Persönliches Limit auf 30 % setzen |
| `farbe FF3388` | Grundfarbe des Herzens als RGB |
| `fest` / `auto` | Ausrichtung wählen, soweit es die Controller-Regeln erlauben |
| `finden` | Muster für drei Sekunden anzeigen |
| `reset` | Innerhalb von vier Sekunden erneut bestätigen, um die persönlichen Einstellungen im RAM zurückzusetzen |
| `ende` | Verbindung schließen |

Während der Bestätigung zählen kurze Tastendrücke nicht als Tap. In einer bestätigten Sitzung bleiben Tap und Morse möglich. Ein erneuter langer Druck schließt BLE. Nach zwei Minuten ohne erfolgreiche Änderung oder Finden-Befehl endet die Sitzung ebenfalls. Reines Lesen verlängert die Frist nicht. Eine aktive Sitzung wird vor dem WLAN-Update beendet.

**Grenzen:** Verschlüsselung über BLE Just Works mit temporärem Bonding auf dem Badge. Die Musterprüfung mit physischer Bestätigung ist eine Bedienhürde und bietet keinen kryptografischen Schutz gegen aktive Vermittler. Keine BLE-Funktion für Zugangsdaten, Fern-Updates oder globale Schwarmbefehle. Das Badge verwendet bei jedem Öffnen eine neue zufällige BLE-Adresse. Die ESP-NOW-Adresse bleibt unverändert.

### GATT-Referenz für die weiteren Clients

UUIDs nach dem Schema `f46d200N-8196-4d47-a562-014f83b920a1`. N = 0 für den Dienst. Die Werte sind Bytefolgen, alle Zahlen außer dem Muster sind einzelne Bytes. Die Referenz ist [CompanionProtocol.h](../CompanionProtocol.h).

| N | Wert | Format |
|---|---|---|
| 1 | Info | Version 1, Firmware Major/Minor/Patch, Funktionsmaske 0x1F |
| 2 | Session | Phase (1 Werbung, 2 Verbindung, 3 bestätigen, 4 aktiv), Muster als uint16 Little Endian |
| 3 | Control | Version 1, Sequenz 1–255, Opcode, Nutzdaten |
| 4 | State | Sequenz, Ergebnis, persönliches Limit, wirksames Limit, fest gewünscht, Automatik wirksam, RGB aktiv, R, G, B, Controller-Timeout eingetreten |

Der Client wartet auf Phase 4 und sendet nur einen Befehl gleichzeitig. Ergebniswerte 0 OK, 1 gesperrt, 2 ungültig, 3 zu schnell, 4 Sequenzkonflikt. Die letzte erfolgreiche Sequenz kann mit identischen Daten erneut gesendet werden. Der Befehl wird dabei nicht wieder ausgeführt. Nach 255 beginnt der Client wieder bei 1.

### Test mit der Hardware

1. Mit dem USB-Testbadge beginnen. Beim Öffnen und Bestätigen den Tap-Zähler beobachten. Das Ablehnen eines falschen Musters und den automatischen Abbruch prüfen.
2. Am Pi 50 % setzen, dann am Client `limit 30`. Nach mindestens zwei Pi-Signalen muss das Limit weiter 30 % sein. Bei `limit 90` muss das effektive Limit 50 % betragen.
3. Farbe und Welle testen. Eine persönliche Farbe darf die Welle nicht ersetzen. Den Controller-Timeout auslösen und prüfen, dass die BLE-Sitzung die Frist nicht verlängert.
4. Sitzung schließen und erneut öffnen. Weniger als 60 Sekunden ohne Bestätigung dürfen keine Schreibrechte geben. Nach einem Neustart sollen die persönlichen Limits zurückgesetzt sein.
5. Test mit 1.13, 1.14 und 1.15 im gleichen Schwarm. Bildrate, Funkpausen, Temperatur und Stromaufnahme mit und ohne BLE vergleichen. Das WLAN-Update getrennt mit einer späteren Firmwareversion prüfen.

## Ziel

Ein Besucher kann sein eigenes Herz ohne Internet, Konto oder Raspberry Pi finden und einstellen. Die Veranstaltungsleitung behält die Kontrolle über die Show. Der erste Prototyp umfasst ein Badge, einen verbundenen Client und eine kurze Sitzung im Vordergrund.

## Bedienung

1. BOOT am laufenden Badge drei Sekunden halten. Ein Paar blauer Eckpunkte zeigt das 60-sekündige Verbindungsfenster. Beim Loslassen muss die Firmware diesen Tastendruck vor der bisherigen Morse- und Tap-Logik abfangen. Kein Zusatz-Tap, kein Morse-Strich.
2. „Herz verbinden“ zeigt nur Geräte mit der Herz-Service-UUID. Das gewählte Badge zeigt ein kurzes individuelles Pixelmuster, die App dasselbe Muster. Kurzer Tastendruck am Badge bestätigt die wartende Sitzung. Bei falschem Muster abbrechen. Das Muster dient der Zuordnung, nicht als kryptografischer Nachweis.
3. „Mein Herz“ zeigt Verbindungsstatus, Firmware, persönliche Helligkeit, wirksame Obergrenze und Ausrichtung. „Finden“ zeigt kurz das Muster. „Standard“ löscht die persönlichen Einstellungen.
4. Nach zwei Minuten Inaktivität oder bei Trennung endet die BLE-Sitzung. Das Badge beendet die Werbung. Einstellungen bleiben zunächst im RAM bis zum Neustart. Der autonome Schwarm läuft weiter.

## Wer bestimmt was?

| Einstellung | Regel |
|---|---|
| Helligkeit | Kleinerer Wert aus persönlichem Limit und Pi-Limit, danach bestehende Obergrenze des Modus. Pi startet bei 50 %, persönliches Limit bei 100 %. Pi 50 % und persönlich 30 % ergeben 30 %. |
| Ausrichtung | Persönlich „Automatisch“ oder „Fest“. Bei aktiver Show darf der Controller die feste Lage erzwingen. Beim Controller-Timeout hat die automatische Ausrichtung aus 1.15.0 Vorrang. |
| Farbe | Persönliche Farbe nur im normalen Herzmodus. Effekte haben Vorrang. Bei Rückkehr zum Normalbetrieb persönliche Farbe wiederherstellen. |
| Funkverlust | BLE verlängert den Controller-Timeout nicht. Ein lokaler Befehl erzeugt keinen ESP-NOW-Effekt und wird nicht weitergeleitet. |
| Updates | WLAN-OTA hat Vorrang. Vor dem Download BLE beenden. Keine Zugangsdaten, OTA-Schlüssel oder globalen Befehle über den Companion. |

## Schnittstelle v1

Das Badge bietet einen eigenen GATT-Service als Peripheral an. Alle Clients verwenden dieselben UUIDs und Testvektoren. UUIDs stehen im Abschnitt GATT-Referenz. Eine aktive Verbindung. Keine Kopplung über die Funk-MAC als Identität.

| Charakteristik | Zugriff | Inhalt |
|---|---|---|
| Info | Lesen | Protokollversion, Firmware, unterstützte Funktionen |
| Session | Lesen, Notify | Sitzungszustand und zufälliges Zuordnungsmuster |
| Control | Schreiben mit Antwort | Befehl, Sequenznummer, Parameter |
| State | Lesen, Notify | Bestätigte Sequenz, Ergebnis, persönliches und effektives Limit, Rotation, Farbe, Controllerstatus |

Control in Profil 1 akzeptiert je nach Opcode 3, 4 oder 6 Bytes. Version, Sequenz, Opcode, Nutzdaten. 01 2A 10 1E bedeutet Protokoll 1, Sequenz 42, persönliches Limit 30 %. Weitere Opcodes 11 Ausrichtung, 12 RGB, 13 Finden, 14 Standard. Nur absolute Einstellungen. Vor Schreibzugriff Sitzung und verschlüsselte Verbindung prüfen. Veraltete oder ungültige Werte ablehnen, Wiederholungen derselben Sequenz mit identischem Inhalt nur bestätigen. Erst nach State-Bestätigung als angewendet anzeigen. Änderungen auf höchstens fünf pro Sekunde begrenzen. Keine dauerhafte Kennung in der Werbung. Sicherheitsfunktionen auf realen Zielgeräten prüfen. Kein automatisches Herabsetzen der Anforderungen für inkompatible Clients.

## Plattformen

- iOS mit SwiftUI und Core Bluetooth als erste vollständige App. [Apple](https://developer.apple.com/documentation/corebluetooth)
- Arduino als BLE-Fernbedienung mit Drehgeber und Taster auf einem unterstützten Central-Board. Gemeinsame Protokolltests vor Entwicklung der Oberflächen. [ArduinoBLE](https://docs.arduino.cc/libraries/arduinoble/)
- [Sailfish OS 0.1.4](../sailfish/README.md) nutzt Silica, QtDBus und BlueZ. Die App bietet einen Helligkeitsregler, fünf Farben und die Wahl zwischen automatischer und fester Ausrichtung. Auf dem Jolla Phone (2026) mit Sailfish OS 5.2.0.22 wurden mit App 0.1.3 Suche, Kopplung und Musteranzeige mit Firmware 1.16.0 geprüft.
- [Garmin 0.1.2](../garmin/README.md) nutzt Monkey C und verbindet sich direkt per BLE. Die Testziele fēnix 7 und Forerunner 970 unterstützen laut SDK die Kopplung über `requestBond()`. Die fēnix-8-Beta hat eine eigene App-ID. Drei Helligkeitsstufen und fünf Farben stehen zur Auswahl. Auf der fēnix 8 wurden alle Uhrfunktionen der Beta 0.1.0 mit Badge 1.16.0 erfolgreich getestet. Der Gerätetest für 0.1.2 steht aus.
- [Android 0.1.1](../android/README.md) mit Kotlin und BluetoothGatt. [Android](https://developer.android.com/develop/connectivity/bluetooth/ble/ble-overview)

## Freigabe in Stufen

1. 1.15.0 zuerst am Gerät abnehmen. Dann separater 1.16.0-Versuchsbuild mit abschaltbarem BLE. Buildgröße gegen die bestehende OTA-Partition prüfen. Der private 1.15.0-Build belegt bereits 987939 von 1310720 Byte Programmspeicher.
2. Ein USB-Badge und ein Referenzclient. Zuordnung bei mehreren sichtbaren Herzen, Ablehnung unbestätigter Zugriffe, Trennung, Zeitablauf und erneutes Verbinden prüfen.
3. Mit neun Badges je zehn Minuten bei BLE aus, Werbung und aktiver Bedienung vergleichen. Bildpausen, Alter der Funkmeldungen, verpasste Effekte, Strom und Temperatur protokollieren. Kein ungewollter Controller-Timeout, kein Neustart, keine zusätzlichen Taps. [Espressif zur gemeinsamen Funknutzung](https://docs.espressif.com/projects/esp-idf/en/latest/esp32s3/api-guides/coexist.html)
4. Android, Sailfish und Garmin einzeln am Zielgerät prüfen. Erst nach bestandenen Tests die iOS-Beta starten. Kein flächendeckendes BLE-Advertising bei Veranstaltungen.

## Kompatibilität mit älteren Badges

Der Branch basiert auf dem lokalen Entwicklungsstand 1.15.0 (b327865). Das gemeinsame ESP-NOW-Paket bleibt unverändert. Die Datei SwarmProtocol.h ist in den geprüften Ständen 1.12.1, 1.13.0, 1.14.0 und 1.15.0 identisch. Das belegt das gemeinsame Paketformat. Das Zusammenspiel mit laufendem BLE muss noch am Gerät geprüft werden.

| Badge | Bestehende Steuerung über Pi und Bridge | Direkte BLE-Verbindung |
|---|---|---|
| 1.12.1 | Schwarm, Effekte, Finden | Nein |
| 1.13.0 | zusätzlich Herzausrichtung | Nein |
| 1.14.0 | zusätzlich Helligkeitslimit | Nein |
| 1.15.0 | zusätzlich Controller-Timeout | Nein |
| Companion-Testbuild 1.16.0 | bisherige Funktionen beibehalten | Nur bei aktivierter BLE-Funktion |

Für ältere Geräte kann der Companion das vorhandene Pi-Dashboard im lokalen Netz öffnen. Dessen Gruppenbefehle müssen als solche gekennzeichnet bleiben. Eine individuelle Einstellung über BLE erfordert ein Update des jeweiligen Badges. Unbekannte Geräte erhalten keine Schreibbefehle ohne bestätigte Fähigkeiten.

### Prüfkriterien vor dem ersten Release

- BLE abschaltbar halten. Ohne BLE bleiben ESP-NOW, Taps, Morse, IMU, OTA und der Controller-Timeout funktionsfähig.
- Keine BLE-Daten an SyncPacket anhängen. Bestehende Modusnummern, Versionsfelder und OTA-Pakete beibehalten.
- Ein neues Badge zusammen mit älteren Geräten betreiben. Effekte starten und stoppen, ältere Geräte finden und die Gruppenbefehle je Version prüfen.
- Mit und ohne BLE-Verbindung den Verlust des Pi-Signals testen. BLE darf die Controller-Frist nicht verlängern. Ältere Geräte vor 1.15.0 haben keinen automatischen Effektstopp.

### Lokaler Prüfstand vom 17.12.2026

- ESP32-S3, bestehende OTA-Partition mit 1.310.720 Byte. Der private OTA-Build mit BLE und RAM-Bonding belegt 1.186.423 Byte Programmspeicher. Das Image ist 1.186.576 Byte groß. Alle fünf GATT-UUIDs wurden im Image gefunden.
- Öffentlicher USB-Build ohne BLE und ohne WLAN-Zugangsdaten belegt 924.063 Byte Programmspeicher. Keine Companion-UUID im Image.
- Acht C++-Programme erfolgreich ausgeführt. Zusätzlich bestanden der Python-Selbsttest, die simulierten Verbindungsfälle und der Abgleich von sechs Befehlen zwischen Client und Firmware.
- Windows-Kopplung, sechs Befehle und erneute Verbindung wurden am Testbadge mit USB-Musterabgleich geprüft. Der GUI-Test prüfte die 64 Musterfelder gegen den USB-Code, die Befehlsbestätigungen, das Lesen des Status und das Trennen. Danach wurde die Firmware ohne die temporäre USB-Teststeuerung geflasht und verifiziert. Offen bleiben der visuelle Vergleich, Stromaufnahme, Koexistenz im realen Schwarm und OTA über den Pi mit aktiver BLE-Verbindung. Kein stabiler Release.

Die Offline-Tests lassen sich mit Python und einem C++17-Compiler aus dem Projektordner wiederholen.

```sh
python3 -B scripts/companion.py --self-test
python3 -B tests/test_companion_client.py
python3 -B tests/test_companion_gui.py  # Mit grafischer Sitzung und Tkinter
python3 -B tests/companion_interop.py
g++ -std=c++17 tests/companion.cpp -o /tmp/herz-companion-test && /tmp/herz-companion-test
```
