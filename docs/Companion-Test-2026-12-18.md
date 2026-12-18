# Badge 1.16.0 und Android 0.1.0 · 18.12.2026

## BLE unter Last

Ein ESP32-S3 mit temporärer USB-Messfirmware, Windows als BLE-Zentrale. Das Testprogramm verglich das LED-Muster digital mit der USB-Rückmeldung. Es prüfte nach jedem Schreiben Sequenz und Ergebnis und setzte die Einstellungen am Ende jedes Durchlaufs zurück.

| Sitzung | Dauer der Befehle | Bestätigte Befehle |
|---|---:|---:|
| Erste Verbindung | 15,0 s | 12 |
| Wiederverbindung | 603,6 s | 486 |
| Dritte Verbindung | 14,7 s | 12 |

Alle 510 Befehle wurden bestätigt. Die Sequenz lief in der langen Sitzung über 255 hinaus und begann wieder bei 1. Der Auftrag wechselte zwischen Helligkeit, Farbe, fester und automatischer Ausrichtung, Finden und Zurücksetzen. Das Badge lief ohne Neustart durch. Der aktive Test hält die Sitzung offen. Ein Leerlauf über 120 Sekunden war nicht Teil dieser Messung.

| Heap | Vor BLE | Bei laufenden Befehlen | Nach letzter Trennung |
|---|---:|---:|---:|
| Frei, Byte | 199720 | 135088–135300 | 199688 |
| Grösster Block, Byte | 155636 | 94196 | 122868 |

Der bisherige Tiefstwert des freien Heaps war 134744 Byte. Nach der ersten Freigabe blieb der grösste freie Block kleiner als vor der ersten Verbindung. Über die weiteren Verbindungen war er stabil. Drei Sitzungen liefern keinen Nachweis für mehrstündige Stabilität oder das Verhalten eines vollen Schwarms.

## OTA mit aktiver BLE-Sitzung

Der Pi war nicht erreichbar. Für den isolierten Test diente ein temporärer 2,4-GHz-Hotspot unter Windows mit eigenen Testzugangsdaten. Die Quellfirmware basierte auf dem Companion-Code mit lokaler Testkennung 1.15.99. Das Ziel war ein instrumentiertes 1.16.0-Image. Beide enthielten USB-Testfunktionen und sind keine Veröffentlichungen.

* Der 54-Byte-Auftrag wurde per USB in den Empfangspuffer eingeschleust. Der MAC-gebundene GRP1-HMAC und die Versionsprüfung blieben aktiv. Falsche Ziel-MAC und gleiche Version wurden abgewiesen.
* Der gültige Auftrag beendete BLE. Der direkte HTTP-Abruf vom Windows-Rechner scheiterte mit HTTPClient -1. Windows hatte eingehende Blockregeln für Python. Das Badge meldete einen Fehler und startete wieder mit der Quellversion.
* Beim zweiten Versuch lief ein temporärer HTTP-Testserver im Badge auf Loopback. Der Windows-Rechner öffnete die Datenverbindung zum Testbadge über WLAN und prüfte den weitergereichten X-Herz-OTA-Nachweis vor der Übertragung. Der Server lieferte die über WLAN empfangenen 1192896 Byte an den normalen HTTP-Updatepfad. Die Windows-Firewall blieb unverändert.
* HTTP 200, vollständige Übertragung, Update erfolgreich. Nach dem Neustart meldeten USB und BLE 1.16.0. Alle sechs Befehle waren erneut erfolgreich. Der Inhalt von Slot 1 entsprach dem Testimage.
* Die reguläre Firmware ohne USB-Testfunktionen, die vorherigen Bootdaten und der gesicherte 1.14.0-Slot wurden wiederhergestellt und verifiziert. Der Windows-Hotspot wurde abgeschaltet.

Offen bleibt der End-to-End-Test mit dem Pi, seinem Hotspot, der ESP-NOW-Bridge und dem direkten Download vom Pi. Die Laborprüfung gibt kein schwarmweites Update frei.

## Android

[Native App und Build-Anleitung](../android/README.md). Android 36 mit zwei Emulatoren, Kopplung und sechs Schreibbefehle gegen einen simulierten verschlüsselten GATT-Dienst. Ein echter Android-Client am physischen Badge bleibt zu prüfen.
