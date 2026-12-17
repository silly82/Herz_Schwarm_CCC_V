# Herz-Schwarm Companion

Konzept für 1.16.0 · 17.12.2026 · Entwurf, keine Firmwareänderung

## Ziel

Ein Besucher kann sein eigenes Herz ohne Internet, Konto oder Raspberry Pi finden und einstellen. Die Veranstaltungsleitung behält die Kontrolle über die Show. Der erste Prototyp umfasst ein Badge, einen verbundenen Client und eine kurze Sitzung im Vordergrund.

## Bedienung

1. BOOT am laufenden Badge drei Sekunden halten. Ein blaues Bluetooth-Symbol zeigt das 60-sekündige Verbindungsfenster. Beim Loslassen muss die Firmware diesen Tastendruck vor der bisherigen Morse- und Tap-Logik abfangen. Kein Zusatz-Tap, kein Morse-Strich.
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

Das Badge bietet einen eigenen GATT-Service als Peripheral an. Alle Clients verwenden dieselben UUIDs und Testvektoren. UUIDs vor Implementierung einmalig erzeugen und im Repository festhalten. Eine aktive Verbindung. Keine Kopplung über die Funk-MAC als Identität.

| Charakteristik | Zugriff | Inhalt |
|---|---|---|
| Info | Lesen | Protokollversion, Firmware, unterstützte Funktionen |
| Session | Lesen, Notify | Sitzungszustand und zufälliges Zuordnungsmuster |
| Control | Schreiben mit Antwort | Befehl, Sequenznummer, Parameter |
| State | Lesen, Notify | Bestätigte Sequenz, Ergebnis, persönliches und effektives Limit, Rotation, Farbe, Controllerstatus |

Entwurf für Control in Bytes, maximal 20 Bytes pro Nachricht. Version, Sequenz, Opcode, Nutzdaten. 01 2A 10 1E bedeutet Protokoll 1, Sequenz 42, persönliches Limit 30 %. Weitere Opcodes 11 Ausrichtung, 12 RGB, 13 Finden, 14 Standard. Nur absolute Einstellungen. Vor Schreibzugriff Sitzung und verschlüsselte Verbindung prüfen. Veraltete oder ungültige Werte ablehnen, Wiederholungen derselben Sequenz mit identischem Inhalt nur bestätigen. Erst nach State-Bestätigung als angewendet anzeigen. Änderungen auf höchstens fünf pro Sekunde begrenzen. Keine dauerhafte Kennung in der Werbung. Sicherheitsfunktionen auf realen Zielgeräten prüfen. Kein automatisches Herabsetzen der Anforderungen für inkompatible Clients.

## Plattformen

- iOS mit SwiftUI und Core Bluetooth als erste vollständige App. [Apple](https://developer.apple.com/documentation/corebluetooth)
- Arduino als BLE-Fernbedienung mit Drehgeber und Taster auf einem unterstützten Central-Board. Gemeinsame Protokolltests vor Entwicklung der Oberflächen. [ArduinoBLE](https://docs.arduino.cc/libraries/arduinoble/)
- Sailfish OS mit Qt/QML und BlueZ. GATT-Zugriff und App-Berechtigungen zuerst am konkreten Telefon testen. [Sailfish OS](https://docs.sailfishos.org/Reference/Core_Areas_and_APIs/Networking/)
- Garmin Connect IQ mit Monkey C als kurze Geräte-App. Am Zielmodell zuerst Scan, Profil, Verschlüsselung, Schreiben und Benachrichtigungen prüfen. Alternativ Befehle über die gekoppelte Telefon-App vermitteln. [Garmin](https://developer.garmin.com/connect-iq/api-docs/Toybox/BluetoothLowEnergy.html)
- Android optional mit Kotlin und BluetoothGatt. [Android](https://developer.android.com/develop/connectivity/bluetooth/ble/ble-overview)

## Freigabe in Stufen

1. 1.15.0 zuerst am Gerät abnehmen. Dann separater 1.16.0-Versuchsbuild mit abschaltbarem BLE. Buildgröße gegen die bestehende OTA-Partition prüfen. Der private 1.15.0-Build belegt bereits 987939 von 1310720 Byte Programmspeicher.
2. Ein USB-Badge und ein Referenzclient. Zuordnung bei mehreren sichtbaren Herzen, Ablehnung unbestätigter Zugriffe, Trennung, Zeitablauf und erneutes Verbinden prüfen.
3. Mit neun Badges je zehn Minuten bei BLE aus, Werbung und aktiver Bedienung vergleichen. Bildpausen, Alter der Funkmeldungen, verpasste Effekte, Strom und Temperatur protokollieren. Kein ungewollter Controller-Timeout, kein Neustart, keine zusätzlichen Taps. [Espressif zur gemeinsamen Funknutzung](https://docs.espressif.com/projects/esp-idf/en/latest/esp32s3/api-guides/coexist.html)
4. Erst bei bestandenen Tests iOS-Beta, danach Sailfish- und Garmin-Prototyp am Zielgerät. Kein flächendeckendes BLE-Advertising bei Veranstaltungen.

## Kompatibilität mit älteren Badges

Der Branch basiert auf dem lokalen Entwicklungsstand 1.15.0 (b327865). Das gemeinsame ESP-NOW-Paket bleibt unverändert. Die Datei SwarmProtocol.h ist in den geprüften Ständen 1.12.1, 1.13.0, 1.14.0 und 1.15.0 identisch. Das belegt das gemeinsame Paketformat. Das Zusammenspiel mit laufendem BLE muss noch am Gerät geprüft werden.

| Badge | Bestehende Steuerung über Pi und Bridge | Direkte BLE-Verbindung |
|---|---|---|
| 1.12.1 | Schwarm, Effekte, Finden | Nein |
| 1.13.0 | zusätzlich Herzausrichtung | Nein |
| 1.14.0 | zusätzlich Helligkeitslimit | Nein |
| 1.15.0 | zusätzlich Controller-Timeout | Nein |
| Geplanter Companion-Build | bisherige Funktionen beibehalten | Nur bei aktivierter BLE-Funktion |

Für ältere Geräte kann der Companion das vorhandene Pi-Dashboard im lokalen Netz öffnen. Dessen Gruppenbefehle müssen als solche gekennzeichnet bleiben. Eine individuelle Einstellung über BLE erfordert ein Update des jeweiligen Badges. Unbekannte Geräte erhalten keine Schreibbefehle ohne bestätigte Fähigkeiten.

### Prüfkriterien vor dem ersten Release

- BLE abschaltbar halten. Ohne BLE bleiben ESP-NOW, Taps, Morse, IMU, OTA und der Controller-Timeout funktionsfähig.
- Keine BLE-Daten an SyncPacket anhängen. Bestehende Modusnummern, Versionsfelder und OTA-Pakete beibehalten.
- Ein neues Badge zusammen mit älteren Geräten betreiben. Effekte starten und stoppen, ältere Geräte finden und die Gruppenbefehle je Version prüfen.
- Mit und ohne BLE-Verbindung den Verlust des Pi-Signals testen. BLE darf die Controller-Frist nicht verlängern. Ältere Geräte vor 1.15.0 haben keinen automatischen Effektstopp.
