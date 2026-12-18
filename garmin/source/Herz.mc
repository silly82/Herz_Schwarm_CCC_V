using Toybox.Application;
using Toybox.BluetoothLowEnergy as Ble;
using Toybox.Graphics as G;
using Toybox.System;
using Toybox.Timer;
using Toybox.WatchUi as Ui;

class HerzApp extends Application.AppBase {
    var session;
    function initialize() { AppBase.initialize(); }
    function getInitialView() {
        session = new Badge();
        return [new HerzView(session), new Keys(session)];
    }
    function onStop(state) {
        if (session != null) { session.finish("Ende"); }
    }
}

class Badge extends Ble.BleDelegate {
    const names = ["Status lesen","Finden","Limit 30 %","Limit 50 %","Limit 100 %",
                   "Rot","Orange","Grün","Blau","Violett","Automatik","Fest","Reset?"];
    const bodies = [null,[19],[16,30],[16,50],[16,100],[18,234,53,88],[18,250,155,41],
                    [18,17,155,121],[18,36,128,229],[18,121,86,234],[17,0],[17,1],[20]];
    var uuids = [];
    var phase = "idle";
    var message = "BOOT 3 s halten";
    var selected = 0;
    var pattern = null;
    var detail = "";
    var line = "";
    var seq = 0;
    var device;
    var candidate;
    var registered = false;
    var timer;
    var pending = 0;
    var tick = 0;
    var limit = 0;
    var nextRead = 0;
    var operationLimit = 0;
    var reset = false;
    var resetUntil = 0;
    var offline = false;
    var scanUntil = 0;
    function remaining() {
        var seconds = (limit-tick+3)/4;
        if (seconds<0) { seconds=0; }
        return (seconds/60).toString()+":"+(seconds%60).format("%02d");
    }
    var confirmed = false;

    function initialize() {
        BleDelegate.initialize();
        for (var i=0; i<5; ++i) {
            uuids.add(Ble.stringToUuid("f46d200"+i+"-8196-4d47-a562-014f83b920a1"));
        }
        Ble.setDelegate(self);
    }

    function finish(reason) {
        var scanning = phase.equals("scan");
        phase = "idle";
        if (timer != null) { timer.stop(); timer = null; }
        try {
            if (scanning) { Ble.setScanState(Ble.SCAN_STATE_OFF); }
            var old = device;
            device = null;
            if (old != null) { Ble.unpairDevice(old); }
        } catch (ex) {}
        candidate = null;
        confirmed = false;
        pending = 0;
        pattern = null;
        message = reason;
        reset = false;
        Ui.requestUpdate();
    }

    function start() {
        selected = 0;
        line = "";
        detail = "";
        offline = false;
        tick = 0;
        limit = 200;
        nextRead = 0;
        operationLimit = 0;
        phase = "profile";
        message = "BLE starten";
        timer = new Timer.Timer();
        timer.start(method(:step), 250, true);
        try {
            if (registered) { scan(); }
            else {
                var chars = [];
                for (var i=1; i<=4; i++) {
                    chars.add({:uuid=>uuids[i], :descriptors=>[]});
                }
                Ble.registerProfile({:uuid=>uuids[0], :characteristics=>chars});
            }
        } catch(ex) { finish("BLE nicht bereit"); }
        Ui.requestUpdate();
    }
    function onProfileRegister(uuid,status) {
        if (!phase.equals("profile")) { return; }
        if (status!=Ble.STATUS_SUCCESS) { finish("Profilfehler"); return; }
        registered = true;
        try { scan(); } catch(ex) { finish("Scanfehler"); }
    }
    function scan() {
        scanUntil = tick+20;
        phase = "scan";
        message = "Suche Herz...";
        Ble.setScanState(Ble.SCAN_STATE_SCANNING);
        Ui.requestUpdate();
    }
    function onScanResults(results) {
        if (!phase.equals("scan")) { return; }
        for (var r=results.next(); r!=null; r=results.next()) {
            var it = (r as Ble.ScanResult).getServiceUuids();
            for (var u=it.next(); u!=null; u=it.next()) {
                if (u.equals(uuids[0])) {
                    if (candidate!=null && !candidate.equals(r)) { finish("Mehrere Badges"); return; }
                    candidate = r;
                }
            }
        }
    }
    function step() as Void {
        tick++;
        if (reset && tick>=resetUntil) { reset=false; Ui.requestUpdate(); }
        if (confirmed && (limit-tick)%4==0) { Ui.requestUpdate(); }
        if (operationLimit > 0 && tick >= operationLimit) { finish("Keine Antwort"); return; }
        if (tick>=limit) { finish("Zeit abgelaufen"); return; }
        try {
            if (phase.equals("scan") && tick>=scanUntil) {
                if (candidate==null) { finish("Kein Badge"); return; }
                Ble.setScanState(Ble.SCAN_STATE_OFF);
                phase = "connect";
                message = "Koppeln...";
                device = Ble.pairDevice(candidate);
                if (device==null) { finish("Koppeln fehlg."); }
                Ui.requestUpdate();
            } else if (nextRead>0 && tick>=nextRead) {
                nextRead = 0;
                var idx = confirmed ? 4 : 2;
                characteristic(idx).requestRead();
            }
        } catch(ex) { finish("BLE-Fehler"); }
    }
    function onConnectedStateChanged(dev,status) {
        if (phase.equals("idle") || device==null || !dev.equals(device)) { return; }
        if (status!=Ble.CONNECTION_STATE_CONNECTED) { finish("Getrennt"); return; }
        if (!phase.equals("connect")) { return; }
        phase = "bond";
        message = "Verschlüsseln";
        Ui.requestUpdate();
        try {
            if (!(dev has :requestBond)) { finish("Bonding fehlt"); return; }
            if (dev.isBonded()) { readInfo(); }
            else { dev.requestBond(); }
        } catch(ex) { finish("Bonding fehlt"); }
    }
    function onEncryptionStatus(dev,status) {
        if (!phase.equals("bond") || !dev.equals(device)) { return; }
        if (status!=Ble.STATUS_SUCCESS) { finish("Kopplungsfehler"); return; }
        try { readInfo(); } catch(ex) { finish("Profil fehlt"); }
    }
    function characteristic(i) {
        return device.getService(uuids[0]).getCharacteristic(uuids[i]);
    }
    function readInfo() {
        phase = "info";
        characteristic(1).requestRead();
    }
    function onCharacteristicRead(ch,status,v) {
        if (device==null || !ch.getService().getDevice().equals(device)) { return; }
        if (status!=Ble.STATUS_SUCCESS || v==null) { finish("Lesefehler "+status); return; }
        var id=ch.getUuid();
        if (id.equals(uuids[1]) && phase.equals("info")) {
            if (v.size()!=5 || v[0]!=1 || (v[4]&31)!=31) { finish("Profil ungueltig"); return; }
            message = "FW "+v[1]+"."+v[2]+"."+v[3];
            Ui.requestUpdate();
            phase="verify";
            nextRead=tick+1;
        } else if (id.equals(uuids[2]) && phase.equals("verify")) {
            receiveSession(v);
        } else if (id.equals(uuids[4]) && phase.equals("read")) {
            receiveStatus(v);
        }
    }
    function receiveSession(v) {
        if (v.size()!=3 || v[0]<1 || v[0]>4) { finish("Sitzungsfehler"); return; }
        var bits=v[1]+256*v[2];
        if (pattern!=null && (bits!=pattern || v[0]<3)) {
            finish("Muster geändert");
            return;
        }
        if (v[0]==3) {
            pattern=bits;
            Ui.requestUpdate();
        } else if (v[0]==4) {
            if (pattern==null || pattern!=bits) { finish("Falsches Muster"); return; }
            confirmed=true;
            phase="read";
            operationLimit=tick+24;
            limit=tick+480;
        }
        nextRead=tick+1;
    }
    function receiveStatus(v) {
        if (v.size()!=11 || v[1]>4 || v[2]<5 || v[2]>100 || v[2]%5!=0 ||
            v[3]>v[2] || v[4]>1 || v[5]>1 || v[6]>1 || v[10]>1) {
            finish("Statusfehler");
            return;
        }
        if (pending!=0 && v[0]!=pending) { nextRead=tick+1; return; }
        if (pending!=0 && v[1]==0) { limit=tick+480; }
        if (pending!=0 && v[1]==1) { finish("Neu verbinden"); return; }
        var errors=["","","Befehl ungültig","Bitte warten","Sequenzkonflikt"];
        line = (pending!=0 && v[1]!=0) ? errors[v[1]] : "Limit "+v[2]+" %";
        offline = v[10]==1;
        detail = "Aktiv "+v[3]+" % "+(v[5]==1 ? "Auto":"Fest");
        pending=0;
        operationLimit=0;
        phase="ready";
        Ui.requestUpdate();
    }
    function onCharacteristicWrite(ch,status) {
        if (!phase.equals("write") || !ch.getService().getDevice().equals(device)) { return; }
        if (status!=Ble.STATUS_SUCCESS) { finish("Schreibfehler"); return; }
        phase="read";
        nextRead=tick+1;
    }
    function move(delta) {
        if (phase.equals("ready")) {
            selected=(selected+names.size()+delta)%names.size();
            reset=false;
            Ui.requestUpdate();
        }
    }
    function command(number,index) {
        var payload=[1,number]b;
        var args=bodies[index];
        for(var i=0; i<args.size(); i++){ payload.add(args[i]); }
        return payload;
    }
    function select() {
        if (phase.equals("idle")) { start(); return; }
        if (!phase.equals("ready")) { return; }
        if (selected==names.size()-1 && !reset) { reset=true; resetUntil=tick+16; Ui.requestUpdate(); return; }
        reset=false;
        operationLimit=tick+24;
        if (selected==0) { phase="read"; nextRead=tick+1; }
        else {
            seq=seq%255+1;
            pending=seq;
            var payload=command(seq,selected);
            phase="write";
            try { characteristic(3).requestWrite(payload,{:writeType=>Ble.WRITE_TYPE_WITH_RESPONSE}); }
            catch(ex) { finish("Senden fehlg."); }
        }
        Ui.requestUpdate();
    }
}

class Keys extends Ui.BehaviorDelegate {
    var badge;
    function initialize(b) { BehaviorDelegate.initialize(); badge=b; }
    function onSelect() { badge.select(); return true; }
    function onPreviousPage() { badge.move(-1); return true; }
    function onNextPage() { badge.move(1); return true; }
    function onBack() {
        if (badge.phase.equals("idle")) { return false; }
        badge.finish("Getrennt");
        return true;
    }
}

class HerzView extends Ui.View {
    var b;
    function initialize(session) { View.initialize(); b=session; }
    function onUpdate(dc) {
        dc.setColor(G.COLOR_WHITE,G.COLOR_BLACK);
        dc.clear();
        var w=dc.getWidth();
        var h=dc.getHeight();
        var x=w/2;
        var center=G.TEXT_JUSTIFY_CENTER|G.TEXT_JUSTIFY_VCENTER;
        dc.setColor(0xff506d,G.COLOR_TRANSPARENT);
        if (b.confirmed) {
            dc.setColor(b.offline ? 0xffaa44 : 0xff506d,G.COLOR_TRANSPARENT);
            dc.drawText(x,h/6,G.FONT_XTINY,(b.offline ? "Offline " : "Herz ")+b.remaining(),center);
        } else {
            dc.drawText(x,h/6,G.FONT_SMALL,"HERZ",center);
        }
        dc.setColor(G.COLOR_WHITE,G.COLOR_TRANSPARENT);
        if (b.phase.equals("verify") && b.pattern!=null) {
            var step=h/11;
            for (var i=0;i<16;i++) {
                dc.setColor((b.pattern&(1<<i))!=0 ? 0x2288ff:0x333333,G.COLOR_TRANSPARENT);
                dc.fillRectangle(x+(i%4-2)*step,h/2+(i/4-2)*step,step-2,step-2);
            }
            dc.setColor(G.COLOR_WHITE,G.COLOR_TRANSPARENT);
            dc.drawText(x,h*78/100,G.FONT_XTINY,"Gleich? BOOT kurz",center);
        } else if (b.confirmed) {
            dc.drawText(x,h*33/100,G.FONT_XTINY,b.line,center);
            dc.setColor(0x66ddaa,G.COLOR_TRANSPARENT);
            dc.drawText(x,h/2,G.FONT_SMALL,b.phase.equals("ready")?(b.reset?"Reset OK?":b.names[b.selected]):"...",center);
            dc.setColor(G.COLOR_WHITE,G.COLOR_TRANSPARENT);
            dc.drawText(x,h*67/100,G.FONT_XTINY,b.detail,center);
            dc.drawText(x,h*80/100,G.FONT_XTINY,b.reset ? "Start bestätigt" : "Hoch / Runter",center);
        } else {
            dc.drawText(x,h*43/100,G.FONT_SMALL,b.message,center);
            dc.drawText(x,h*64/100,G.FONT_XTINY,b.phase.equals("idle")?"Start / Tippen":"Zurueck: Abbruch",center);
        }
    }
}
