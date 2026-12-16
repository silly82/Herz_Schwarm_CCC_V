# Temporäres Update-WLAN

Voraussetzungen wie auf blinki001: Raspberry Pi OS, eth0 verbunden, wlan0 ohne
automatisch startende Profile, WLAN-Radio aus, korrektes WLAN-Land, NetworkManager,
dnsmasq, nftables, systemd und Pi-App ab 0.8.1 auf Port 4000. Die App verwendet
die für Pi-Updates freigegebenen Bedienrechner und benötigt sudo für die feste Unit.
Nur im vertrauenswürdigen Netz betreiben. Die IP-Freigabe ersetzt keine Anmeldung.

## Einmalige Einrichtung

Lokale ota_secret.h neben dem Badge-Sketch (ignoriert) mit HERZ_PRIVATE_AP 1,
OTA_WIFI_SSID "Herz-Schwarm-OTA", OTA_WIFI_PASS (32 zufällige kleine Hexzeichen)
und OTA_KEY (64 andere zufällige kleine Hexzeichen). Alle Werte außer dem Schalter
als C-Strings definieren. Privat sichern. Keinen Schlüssel der Basisstation verwenden.
Die Datei und private Firmware niemals veröffentlichen.

Auf dem Pi im Verzeichnis ops die geprüften Systemdateien installieren:

    sudo install -D -m 755 herz-ota /usr/local/libexec/herz-ota
    sudo install -m 644 herz-ota.service /etc/systemd/system/
    sudo install -m 700 setup_ota.py /usr/local/libexec/herz-ota-setup.py

Einmalig vom Build-Rechner (Bash, im Projektordner) über SSH konfigurieren:

    ssh herz-blink sudo -n python3 -B /usr/local/libexec/herz-ota-setup.py < ota_secret.h
    ssh herz-blink sudo -n systemctl restart herz-schwarm

Das Skript legt das nicht automatisch startende WLAN-Profil und eine geschützte
Environment-Datei an. Die Hotspot-Unit nicht beim Booten aktivieren.
Die Pi-App speichert private Images unter ~/.local/share/herz-schwarm/private/badge.bin.
Für die unverschlüsselte Weboberfläche nur ein vertrauenswürdiges LAN verwenden.
Alternativ das Image über SSH in diesem Verzeichnis mit Modus 600 ablegen und die App neu starten.

## Betrieb

1. Privates Release mit CLI und ota_secret.h bauen. Erst zwei Badges per USB testen.
2. Eine höhere Version mit derselben Konfiguration bauen. Nur die .ino.bin benutzen.
3. Im Dashboard Badge-Update öffnen und die Datei ablegen. Ab Pi-App 0.8.2 wählt
   „Testlauf“ höchstens zwei geeignete MACs mit dem stärksten Signal aus. Danach stoppt
   der Lauf. Der zweite Knopf startet die Aktualisierung aller übrigen geeigneten Geräte.
4. Die App berücksichtigt frisch gemeldete Geräte ab 1.12.0 mit älterer Version.
   Der Versionsbericht unterscheidet USB-only nicht von OTA. Diese Geräte zuerst
   per USB vorbereiten. Es werden maximal zehn direkt erreichbare Badges zugleich adressiert.
   Die Gruppen verwenden keine Funkweiterleitung. Gruppen werden nicht automatisch wiederholt.
5. Erst nach Versionsbestätigung aller Gruppenmitglieder geht es weiter. Nach 90 Sekunden
   ohne vollständige Bestätigung stoppt der Lauf. Bei grossen Schwärmen weitere Läufe starten.
   Die App stoppt vor zehn Minuten, systemd begrenzt den Dienst unabhängig auf 600 Sekunden.
   Abbruch beendet Downloads. Bereits gestartete Flash-Vorgänge können noch abschließen.

WLAN auf Kanal 1, Pi 10.42.0.1/24, kein Routing, DHCP ohne DNS und Gateway.
ESP-NOW bleibt auf der USB-Bridge auf Kanal 13. GRP1 im beatCounter kennzeichnet
die 54-Byte-Auslöser. Die MAC ist Teil des HMAC-Eingangs. Der Download benötigt
einen aus dem Trigger-Tag abgeleiteten Nachweis und eine WLAN-Quelladresse.
Die Bridge 0.7.0 bleibt unverändert. Firmware enthält gemeinsame Zugangsdaten.
Bei Verlust eines Badges oder Builds Schlüssel wechseln und die Badges neu provisionieren.

Status: systemctl status herz-ota.service · Notstopp: sudo systemctl stop herz-ota.service

## Praxistest 1.12.1

Am 16. Dezember 2026 liefen neun Badges mit dem privaten USB-Build 1.12.0.
Der Raspberry Pi war über Ethernet verbunden. Pi-App 0.8.2, USB-Bridge
ESP32-C3 und Ethernet-Basis (je 0.7.0) verwendeten Funkprotokoll 1.

1. Im Dashboard unter **Badge-Update** den privaten Build 1.12.1 bereitstellen
   und **Testlauf** starten. Beide ausgewählten Badges (MAC-Endungen 29:64 und
   62:EC) bestätigten 1.12.1. Die übrigen sieben meldeten weiterhin 1.12.0.
2. Mit **WLAN starten und Badges aktualisieren** die übrigen sieben aktualisieren.
   Die Ethernet-Basis bestätigte anschließend 1.12.1 für alle neun MAC-Adressen.
3. Nach beiden Läufen war das WLAN-Radio deaktiviert, der Dienst herz-ota
   inaktiv und die Pi-App weiterhin aktiv.

Das [Geräteprotokoll](../../firmware_update_log.md) nennt bei OTA den Zeitpunkt
der gemeinsamen Versionskontrolle. Getestet wurden maximal sieben Updates in
einem Lauf. Größere Gruppen und ein Schwarm mit 512 Geräten bleiben ungetestet.

Der öffentliche USB-Build im Web-Flasher enthält keine privaten OTA-Zugangsdaten.
Für weitere Funk-Updates den privaten Build beibehalten.

## Praxistest 1.13.0

Am 16. Dezember 2026 bestätigten Pi-App und Ethernet-Basis alle neun Badges
auf 1.13.0 ohne Debug-Ausgabe. Acht Geräte erhielten den privaten Build
gemeinsam per OTA von 1.12.1. Das USB-Testgerät mit MAC-Endung 29:64
wechselte von 1.13.0+debug.02 direkt per USB, weil OTA eine höhere
Versionsnummer verlangt. Der Hotspot schaltete sich automatisch ab.

Die automatische Ausrichtung wurde am USB-Badge in vier Lagen geprüft.
Der Dashboard-Schalter zeigt den Sollwert für den Schwarm an.
Eine Empfangsbestätigung für die Ausrichtung pro Gerät gibt es nicht.
