# Herz Companion für Garmin · 0.1.2

[Bedienung und Fehlercodes · User guide and error codes](../docs/Companion-Guide.md)

Native Connect-IQ-Geräte-App in Monkey C für fēnix 8 (Beta), fēnix 7 und Forerunner 970. Der Prototyp verbindet sich direkt per BLE mit einem Badge, das [Profil 1](../docs/Companion.md) bereitstellt. Das lokale Connect-IQ-SDK 9.3.1 nennt beide Geräte für Device.requestBond() ab API 4.2.5. Die Venu 3 fehlt in dieser Liste und ist deshalb kein Ziel dieses Builds.

## Bedienung

1. BOOT am Badge drei Sekunden halten und loslassen. Die beiden blauen LEDs markieren das Verbindungsfenster.
2. App öffnen, Start drücken oder tippen. Die Suche dauert etwa fünf Sekunden. Nur ein offenes Badge zulassen.
3. BLE-Kopplung bestätigen, falls die Uhr fragt. Bei gleicher blauer 4×4-Matrix BOOT am Badge kurz antippen und sofort loslassen (höchstens 250 ms). Bei Abweichung mit Zurück abbrechen. Erst die bestätigte und verschlüsselte Sitzung erlaubt Steuerbefehle.
4. Mit Hoch und Runter oder Wischen durch die Aktionen wechseln. Mit Start oder Tippen ausführen. Status, Finden, drei Helligkeitslimits, fünf Farben, Automatik, feste Ausrichtung und Zurücksetzen stehen zur Wahl. Reset innerhalb von vier Sekunden zweimal bestätigen. Die Restzeit ist geschätzt. Offline zeigt den Controller-Ausfall beim letzten Statusabruf an.
5. Zurück trennt die Verbindung. Das Badge beendet die Sitzung nach zwei Minuten ohne erfolgreiche Änderung oder Finden-Befehl.

## Lokaler Build

Die PRGs sind modellspezifisch. Im Ordner garmin mit einem eigenen Connect-IQ-Entwicklerschlüssel ausserhalb des Repositorys ausführen.

```powershell
$sdk = (Get-Content "$env:APPDATA/Garmin/ConnectIQ/current-sdk.cfg").Trim()
foreach ($model in "fenix7","fr970") {
    & "$sdk/bin/monkeyc.bat" -f monkey.jungle -d $model -y "$HOME/developer_key.der" -l 1 -o "$env:TEMP/Herz-$model.prg"
}
```

Beide Ziele wurden kompiliert. Funkverbindung, Bildschirmdarstellung, Tasten, Verschlüsselung und erneutes Koppeln mit wechselnder BLE-Adresse sind noch auf echten Uhren zu testen. Bei fehlender Verschlüsselung wird der Vorgang abgebrochen.

## Private fēnix-8-Beta

Die [installierte Beta 0.1.0](https://apps.garmin.com/apps/2f556e3d-9c4f-4fe9-98ab-0acceafbcec1) hat eine eigene App-ID. Für Updates das Manifest aus beta.jungle und denselben privaten Schlüssel verwenden. 0.1.2 ist ein lokaler Testbuild für AMOLED 47/51 mm, Solar 51 mm und Pro. Der Quellcode ist für beide Manifeste identisch.

Im Ordner garmin mit laufendem Connect-IQ-Simulator ausführen. Den Pfad zum privaten Schlüssel bei Bedarf lokal anpassen.

```powershell
$sdk = (Get-Content "$env:APPDATA/Garmin/ConnectIQ/current-sdk.cfg").Trim()
$key = "$HOME/.garmin-herz/beta.der"
& "$sdk/bin/monkeyc.bat" -f beta.jungle -d fenix847mm -t -l 1 -y $key -o "$env:TEMP/Herz-test.prg"
& "$sdk/bin/monkeydo.bat" "$env:TEMP/Herz-test.prg" fenix847mm /t
& "$sdk/bin/monkeyc.bat" -f beta.jungle -r -e -l 1 -y $key -o "$env:TEMP/Herz-Beta-Fenix8-0.1.2.iq"
```

Die sechs Simulatortests prüfen Restzeit, Reset-Bestätigung, Statusantworten und Befehlsbytes. Für den Vergleich mit 0.1.2 die installierte Version als Referenz verwenden. Zuerst mit einem offenen Badge koppeln, Muster vergleichen und Finden testen. Danach Limit, Ausrichtung und Farbe prüfen. Zum Schluss trennen, neu koppeln und zwei Minuten ohne Schreibbefehl warten. Mit zwei gleichzeitig geöffneten Badges muss die App die Auswahl abbrechen.

## Gerätetest am 19.12.2026

Für die fēnix 8 mit Beta 0.1.0 und Badge 1.16.0 BLE hat der Nutzer alle Uhrfunktionen als funktionierend bestätigt. Beim ersten Versuch blieb das blaue Muster wegen eines zu langen Tastendrucks sichtbar. Ein kurzer Tipp bestätigte die Kopplung. Die Grenze bleibt bei 250 ms. Mehrfachsuche und automatischer Sitzungsablauf sind separat zu prüfen.
