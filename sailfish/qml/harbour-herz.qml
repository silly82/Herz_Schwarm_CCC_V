import QtQuick 2.2
import Sailfish.Silica 1.0

ApplicationWindow {
    id: app
    property bool session: false
    property bool activeBadge: false
    property bool pending: false
    property int code: -1
    property int secondsLeft: 0
    property double until: 0
    property string info: ""
    property string hint: "BOOT 3 Sekunden halten und loslassen. Bei zwei blauen LEDs verbinden."
    property color heart: "#ff506d"
    property int effective: 0
    property int limit: 100
    property bool fixed: false
    property bool automatic: false
    property bool offline: false
    property bool resetArmed: false
    readonly property bool ready: activeBadge && !pending
    function rejection(result) {
        switch (result) {
        case 2: return "Ungültiger Befehl (2). Einstellungen prüfen."
        case 3: return "Zu schnell (3). Kurz warten und erneut versuchen."
        case 4: return "Sequenzkonflikt (4). Status lesen und erneut versuchen."
        default: return "Befehl abgelehnt (" + result + ")."
        }
    }
    function send(op, args) {
        if (!ready) return
        resetArmed = false
        pending = true
        badge.send(op, args)
    }
    function renew() {
        until = Date.now() + 120000
        secondsLeft = 120
    }
    Timer {
        running: app.activeBadge
        repeat: true
        interval: 1000
        onTriggered: app.secondsLeft = Math.max(0, Math.ceil((app.until - Date.now()) / 1000))
    }
    Timer { id: resetTimer; interval: 4000; onTriggered: app.resetArmed = false }
    Connections {
        target: badge
        onNotice: app.hint = text
        onFirmware: app.info = version
        onVerify: {
            app.code = pattern
            app.hint = "Nur bei identischem Muster BOOT kurz drücken. Sonst abbrechen."
        }
        onStatus: {
            if (!app.activeBadge || ok) app.renew()
            app.activeBadge = true
            app.code = -1
            app.pending = false
            app.limit = data[2]
            app.effective = data[3]
            app.fixed = data[4] === 1
            app.automatic = data[5] === 1
            app.heart = data[6] ? Qt.rgba(data[7]/255,data[8]/255,data[9]/255,1) : "#ff506d"
            app.offline = data[10] === 1
            app.hint = written ? (ok ? "Befehl bestätigt." : app.rejection(data[1]))
                               : "Status vom Badge gelesen."
        }
        onEnded: {
            app.session = false
            app.activeBadge = false
            app.pending = false
            app.resetArmed = false
            app.code = -1
            app.heart = "#ff506d"
            app.info = ""
            app.hint = reason + " Zum Verbinden BOOT 3 Sekunden halten."
        }
    }
    cover: Component {
        CoverBackground {
            Label { anchors.centerIn: parent; text: app.activeBadge ? "Herz • " + app.effective + " %" : "Herz" }
        }
    }
    initialPage: Component {
        Page {
            SilicaFlickable {
                anchors.fill: parent
                contentHeight: content.height + Theme.paddingLarge
                VerticalScrollDecorator {}
                Column {
                    id: content
                    x: Theme.horizontalPageMargin
                    width: parent.width - 2*x
                    spacing: Theme.paddingMedium
                    PageHeader { title: "Herz Companion" }
                    Row {
                        width: parent.width
                        spacing: Theme.paddingLarge
                        Rectangle {
                            id: panel
                            width: Math.floor(parent.width*0.34)
                            height: width
                            radius: Theme.paddingMedium
                            color: "#121d32"
                            Grid {
                                columns: 8
                                anchors.centerIn: parent
                                spacing: Math.floor(panel.width/50)
                                Repeater {
                                    model: 64
                                    Rectangle {
                                        width: Math.floor(panel.width/11)
                                        height: width
                                        radius: width/2
                                        property bool lit: app.code < 0 ?
                                            (([102,255,255,255,126,60,24,0][index>>3] >> (index%8)) & 1) :
                                            ((app.code >> ((index>>4)*4+((index%8)>>1))) & 1)
                                        color: lit ? (app.code < 0 ? app.heart : "#38bbff") : "#29364b"
                                    }
                                }
                            }
                        }
                        Column {
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - panel.width - Theme.paddingLarge
                            Label {
                                width: parent.width
                                wrapMode: Text.Wrap
                                color: Theme.highlightColor
                                text: app.activeBadge ? "Verbunden" : app.code >= 0 ? "Muster prüfen" :
                                      app.session ? "Verbindungsaufbau" : "Nicht verbunden"
                            }
                            Label { font.pixelSize: Theme.fontSizeSmall; text: app.info ? "Firmware " + app.info : "Bluetooth LE" }
                            Label {
                                visible: app.activeBadge
                                font.pixelSize: Theme.fontSizeSmall
                                text: "≈ " + Math.floor(app.secondsLeft/60) + ":" + ("0"+app.secondsLeft%60).slice(-2) + " übrig"
                            }
                        }
                    }
                    Label { width: parent.width; text: app.hint; wrapMode: Text.Wrap; font.pixelSize: Theme.fontSizeSmall }
                    Button {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: app.activeBadge ? "Trennen" : app.session ? "Abbrechen" : "Verbinden"
                        onClicked: {
                            if (app.session) badge.cancel()
                            else { app.session = true; app.hint = "Suche Badge …"; badge.start() }
                        }
                    }
                    Column {
                        width: parent.width
                        spacing: Theme.paddingMedium
                        enabled: app.ready
                        opacity: enabled ? 1 : 0.45
                        Slider {
                            id: brightness
                            width: parent.width
                            label: "Helligkeitslimit"
                            minimumValue: 5; maximumValue: 100; stepSize: 5
                            value: app.limit
                            valueText: Math.round(value) + " %"
                        }
                        Button {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: "Limit übernehmen"
                            onClicked: app.send(16,[Math.round(brightness.value)])
                        }
                        Label {
                            width: parent.width
                            wrapMode: Text.Wrap
                            font.pixelSize: Theme.fontSizeSmall
                            text: app.activeBadge ? "Limit " + app.limit + " % · Wirksam " + app.effective + " %" +
                                                    (app.offline ? " · Controller offline" : "") : "Noch kein Status"
                        }
                        SectionHeader { text: "Herzfarbe" }
                        Row {
                            width: parent.width
                            spacing: Theme.paddingMedium
                            Repeater {
                                model: ["#ea3558","#fa9b29","#119b79","#2480e5","#7956ea"]
                                Rectangle {
                                    width: (parent.width - 4*Theme.paddingMedium)/5
                                    height: width
                                    radius: width/2
                                    color: modelData
                                    MouseArea {
                                        anchors.fill: parent
                                        onClicked: app.send(18,[parseInt(modelData.slice(1,3),16),
                                            parseInt(modelData.slice(3,5),16),parseInt(modelData.slice(5,7),16)])
                                    }
                                }
                            }
                        }
                        TextSwitch {
                            text: "Ausrichtung fest"
                            checked: app.fixed
                            automaticCheck: false
                            onClicked: app.send(17,[app.fixed ? 0 : 1])
                            description: app.activeBadge ? (app.automatic ? "Automatische Drehung aktiv" : "Drehung fest") : ""
                        }
                        Button { anchors.horizontalCenter: parent.horizontalCenter; text: "Badge finden"; onClicked: app.send(19,[]) }
                        Button { anchors.horizontalCenter: parent.horizontalCenter; text: "Status lesen"; onClicked: app.send(0,[]) }
                        Button {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: app.resetArmed ? "Reset bestätigen (4 s)" : "Zurücksetzen"
                            onClicked: {
                                if (app.resetArmed) app.send(20,[])
                                else { app.resetArmed = true; resetTimer.restart() }
                            }
                        }
                    }
                }
            }
        }
    }
}
