# Herz Companion für Garmin · 0.1.0

Native Connect-IQ-Geräte-App in Monkey C für fēnix 7 und Forerunner 970. Der Prototyp verbindet sich direkt per BLE mit einem Badge, das [Profil 1](../docs/Companion.md) bereitstellt. Das lokale Connect-IQ-SDK 9.3.1 nennt beide Geräte für Device.requestBond() ab API 4.2.5. Die Venu 3 fehlt in dieser Liste und ist deshalb kein Ziel dieses Builds.

## Bedienung

1. BOOT am Badge drei Sekunden halten und loslassen. Die beiden blauen LEDs markieren das Verbindungsfenster.
2. App öffnen, Start drücken oder tippen. Die Suche dauert etwa fünf Sekunden. Nur ein offenes Badge zulassen.
3. BLE-Kopplung bestätigen, falls die Uhr fragt. Bei gleicher blauer 4×4-Matrix BOOT am Badge kurz drücken. Bei Abweichung mit Zurück abbrechen. Erst die bestätigte und verschlüsselte Sitzung erlaubt Steuerbefehle.
4. Mit Hoch und Runter oder Wischen durch die Aktionen wechseln. Mit Start oder Tippen ausführen. Status, Finden, drei Helligkeitslimits, drei Farben, Automatik, feste Ausrichtung und Zurücksetzen stehen zur Wahl. Reset zweimal bestätigen.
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
