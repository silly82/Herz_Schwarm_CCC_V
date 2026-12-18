# Herz Companion für Android

[Bedienung und Fehlercodes · User guide and error codes](../docs/Companion-Guide.md)

Native Kotlin-App mit Android Views und BluetoothGatt. Version 0.1.1 zum Testen, ab Android 8 (API 26). Kein WebView, keine Internetberechtigung und keine Abhängigkeit vom Pi. Ein Badge mit Companion-Profil 1 ist erforderlich. Firmware ohne BLE funktioniert weiterhin im Schwarm.

## Verbinden

1. Bluetooth aktivieren. Am laufenden Badge BOOT mindestens drei Sekunden halten und loslassen.
2. Bei zwei blauen LEDs **Verbinden** antippen. Unter Android 12 und neuer „Geräte in der Nähe“ erlauben. Android 8 bis 11 benötigt für die BLE-Suche die Standortberechtigung und gegebenenfalls aktivierte Standortdienste.
3. Die Android-Kopplung bestätigen. Gegebenenfalls die Benachrichtigungen öffnen.
4. Die blauen Felder am Handy und am Badge vergleichen. Nur wenn beide übereinstimmen BOOT kurz drücken. Andernfalls abbrechen. Die Musterprüfung ersetzt keine kryptografische Geräteauthentifizierung.
5. Das persönliche Limit in 5-Prozent-Schritten auswählen und übernehmen. Die wirksame Helligkeit hängt zusätzlich vom Controller ab. Bei der Farbe direkt ein Farbfeld antippen oder eigene RGB-Werte wählen.

Das Zurücksetzen braucht eine Bestätigung innerhalb von vier Sekunden. Während eines Befehls sind die Bedienelemente bis zur Statusantwort gesperrt. Die Anzeige „Controller offline“ gilt für den letzten gelesenen Status. Bei fehlender Bestätigung nach fünf Sekunden erneut verbinden und den Status prüfen, bevor du einen Befehl wiederholst.

Die App arbeitet mit einem Badge. Bei mehreren Treffern schliesse die anderen Verbindungsfenster. Nach zwei Minuten ohne bestätigten Schreibbefehl beendet das Badge die Sitzung. Status lesen verlängert sie nicht. Beim Neustart gehen persönliche Einstellungen verloren. Zur erneuten Verbindung BOOT erneut halten und Muster prüfen. Android kann alte Kopplungseinträge behalten.

## Build

In Android Studio diesen Ordner öffnen. Verwendet werden das installierte Android-SDK 36, Android Gradle Plugin 9.5.1 mit integriertem Kotlin und Gradle 9.9.1. Unter Windows im Ordner android mit gesetztem ANDROID_HOME und JAVA_HOME ausführen.

```powershell
.\gradlew.bat :app:assembleDebug :app:lintDebug
adb install -r app/build/outputs/apk/debug/app-debug.apk
```

Die Debug-APK ist lokal mit dem Android-Debugschlüssel signiert. Keine Freigabe für den Play Store.

## Prüfung

Teststand 0.1.0. Zwei Android-36-Emulatoren mit getrennten Bluetooth-Stacks. Die Gegenstelle simulierte den Dienst mit verschlüsselten GATT-Attributen und wechselte nach dem Muster selbst in die aktive Phase. Geprüft wurden Scan, Kopplung, Lesen der Firmware, Muster, Status, Limit 30 %, Farbe, feste und automatische Ausrichtung, Finden und Zurücksetzen. Die Simulation ist kein Bestandteil der APK. Offen bleiben physisches Android-Telefon mit ESP32-S3 und ältere Android-Versionen.

[BLE-Protokoll und Firmware](../docs/Companion.md)
