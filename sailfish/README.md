# Herz Companion für Sailfish OS

[Bedienung und Fehlercodes · User guide and error codes](../docs/Companion-Guide.md)

Native Silica-App mit QML und C++11. Der Client nutzt den BlueZ-Systemdienst über QtDBus und benötigt die Sailjail-Berechtigung Bluetooth. Er steuert ein Badge mit [Companion-Profil 1](../docs/Companion.md). Ein Pi oder ein Konto ist dafür nicht erforderlich.

## Bedienung

1. Bluetooth am Telefon aktivieren. Am laufenden Badge BOOT drei Sekunden halten und loslassen.
2. Bei zwei blauen LEDs **Verbinden** antippen. Nur ein Badge mit geöffnetem Verbindungsfenster in der Nähe lassen. Die App sucht fünf Sekunden.
3. Die Bluetooth-Kopplung bestätigen. Das blaue Muster auf dem Telefon mit der LED-Matrix vergleichen. Nur bei Übereinstimmung kurz BOOT drücken. Andernfalls abbrechen.
4. Helligkeit wählen und übernehmen oder eine der fünf Farben antippen. Das wirksame Limit berücksichtigt die Vorgabe der Basisstation. Die Vorschau zeigt keine Live-Animation.
5. Bei Bedarf Ausrichtung festsetzen, Badge finden oder Status lesen. Zum Zurücksetzen innerhalb von vier Sekunden zweimal tippen.

Der Countdown ist eine Schätzung. Statusabfragen verlängern die Sitzung nicht. Nach dem Trennen muss das Badge erneut geöffnet werden. Der Mustervergleich bietet keine kryptografische Absicherung gegen aktive Vermittler.

## Build

Projektdatei `harbour-herz.pro` im Sailfish SDK öffnen. Alternativ im Projektverzeichnis in der SDK Build Engine je Ziel einen separaten Build-Ordner mit einer Kopie der Quellen verwenden.

```sh
mb2 -t SailfishOS-5.1.0.11-aarch64 build
```

Weitere Ziele sind `SailfishOS-5.1.0.11-armv7hl` und `SailfishOS-5.1.0.11-i486`. Die Pakete liegen danach in `RPMS`. i486 ist für den Emulator. Auf einem Telefon die zur installierten Sailfish-Architektur passende Variante verwenden.

## Änderungen in 0.1.4

Der Status zeigt persönliches Limit und wirksame Helligkeit getrennt an. „Controller offline“ bezieht sich auf die letzte Statusantwort. Die BLE-Verbindung zum Badge kann dabei bestehen bleiben. Zum Aktualisieren „Status lesen“ antippen.

Bei gesperrter Sitzung (1) erneut verbinden. Bei ungültigem Befehl (2) die Einstellung prüfen, bei zu schneller Folge (3) kurz warten und bei einem Sequenzkonflikt (4) erst den Status lesen. Die App bricht bei ungültigen Sitzungs- oder Statusdaten sowie nach fünf Sekunden ohne Befehlsantwort ab. Der Gerätetest dieser Änderungen steht aus.

## Gerätetest mit 0.1.3 am 18.12.2026

Jolla Phone (2026), Sailfish OS 5.2.0.22 aarch64, Badge 1.16.0. Das mit SDK-Ziel 5.1.0.11 gebaute RPM wurde installiert und mit Sailjail gestartet. Der direkte Aufruf von Device1.Pair scheiterte mit org.freedesktop.DBus.Error.AuthFailed. Die App verbindet sich jetzt über Device1.Connect und lässt BlueZ beim Lesen der geschützten Sitzungsdaten die Verschlüsselung aushandeln.

Geprüft wurden die Suche nach einem Badge, Kopplung, Musteranzeige, BOOT-Bestätigung, Status, Finden, Helligkeitslimit von 100 auf 50 Prozent und zurück, feste und automatische Ausrichtung, Blau, Zurücksetzen und Trennen. Die Prüfung erfolgte über die App und die Statusantworten des Badges. Die physische LED-Ausgabe wurde nicht unabhängig gemessen.

Am 19.12.2026 erkannte das Jolla mit 0.1.3 bei zwei Suchläufen jeweils zwei offene Badges und brach beide Male vor der Kopplung ab. Offen bleiben eine erneute Kopplung mit wechselnder Adresse und der automatische Sitzungsablauf. Keine Store-Freigabe.

## Oberflächentest ohne Display

Im i486-Ziel des SDK lässt sich die installierte App im Terminal prüfen.

```sh
QT_QPA_PLATFORM=minimal harbour-herz --check-ui
```

Der Test lädt das QML-Hauptfenster, simuliert Muster, Status und Verbindungsende und prüft die zugehörigen Eigenschaften. Zusätzlich prüft er ungültige Statusdaten und die Hinweise für Fehler 2 bis 4. Rückgabewert 0 bedeutet Erfolg. Darstellung, Eingaben und Bluetooth erfordern einen separaten Gerätetest.
