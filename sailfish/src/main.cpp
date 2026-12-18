#include <QQuickItem>
#include <sailfishapp.h>
#include <QGuiApplication>
#include <QQuickView>
#include <QQmlContext>
#include <QtDBus>
#include <QTimer>
#include <functional>

using Interfaces = QMap<QString, QVariantMap>;
using Objects = QMap<QDBusObjectPath, Interfaces>;
Q_DECLARE_METATYPE(Interfaces)
Q_DECLARE_METATYPE(Objects)

static const QString adapter = "org.bluez.Adapter1";
static const QString device = "org.bluez.Device1";
static const QString characteristic = "org.bluez.GattCharacteristic1";
static QString uuid(int n) {
    return QString("f46d200%1-8196-4d47-a562-014f83b920a1").arg(n);
}

static bool validStatus(const QByteArray &r) {
    if (r.size()!=11) return false;
    const int limit = quint8(r.at(2));
    return quint8(r.at(1))<=4 && limit>=5 && limit<=100 && limit%5==0
        && quint8(r.at(3))<=limit && quint8(r.at(4))<=1 && quint8(r.at(5))<=1
        && quint8(r.at(6))<=1 && quint8(r.at(10))<=1;
}

class Badge : public QObject {
    Q_OBJECT
    QDBusConnection bus = QDBusConnection::systemBus();
    QString radio, peer, paths[5];
    QTimer deadline, expiry;
    int epoch = 0, shown = -1, seq = 0;
    bool scanning = false, active = false, busy = false;
    using Reply = std::function<void(const QDBusMessage &)>;
    using Snapshot = std::function<void(const Objects &)>;

    QDBusMessage method(QString path, QString iface, QString member, QVariantList args = {}) {
        QDBusMessage m = QDBusMessage::createMethodCall("org.bluez", path, iface, member);
        m.setArguments(args);
        return m;
    }
    void call(QString path, QString iface, QString member, QVariantList args, Reply done) {
        auto *watch = new QDBusPendingCallWatcher(bus.asyncCall(method(path,iface,member,args), 40000), this);
        const int id = epoch;
        connect(watch, &QDBusPendingCallWatcher::finished, this, [=]() {
            watch->deleteLater();
            if (id != epoch) return;
            if (watch->isError()) { finish(member + ": " + watch->error().name() + " " + watch->error().message()); return; }
            done(watch->reply());
        });
    }
    void later(int ms, std::function<void()> done) {
        const int id = epoch;
        QTimer::singleShot(ms, this, [=] { if (epoch == id) done(); });
    }
    void objects(Snapshot done) {
        call("/", "org.freedesktop.DBus.ObjectManager", "GetManagedObjects", {}, [=](const QDBusMessage &r) {
            done(qdbus_cast<Objects>(r.arguments().value(0)));
        });
    }
    void stopScan() {
        if (scanning) bus.send(method(radio, adapter, "StopDiscovery"));
        scanning = false;
    }
    void finish(QString reason) {
        qInfo() << "Herz session ended" << reason;
        ++epoch;
        deadline.stop();
        expiry.stop();
        stopScan();
        if (!peer.isEmpty()) {
            bus.disconnect("org.bluez",peer,"org.freedesktop.DBus.Properties","PropertiesChanged",
                           this,SLOT(changed(QString,QVariantMap,QStringList)));
            bus.send(method(peer, device, "Disconnect"));
        }
        radio.clear();
        peer.clear();
        for (auto &p : paths) p.clear();
        shown = -1;
        active = busy = false;
        emit ended(reason);
    }
    QSet<QString> cached, candidates;
    void selectPeer(int remaining) {
        objects([=](const Objects &tree) {
            for (auto it=tree.begin(); it!=tree.end(); ++it) {
                const auto d = it.value().value(device);
                if (it.key().path().startsWith(radio + "/dev_")
                    && d.value("UUIDs").toStringList().contains(uuid(0),Qt::CaseInsensitive)
                    && !d.value("Connected").toBool()
                    && (d.contains("RSSI") || !cached.contains(it.key().path())))
                    candidates.insert(it.key().path());
            }
            if (remaining > 1) {
                later(500,[=]{selectPeer(remaining-1);});
                return;
            }
            const auto found = candidates.values();
            qInfo() << "Herz scan candidates" << found.size();
            stopScan();
            if (found.size()!=1) {
                finish(QString("%1 Badges gefunden. Nur ein BLE-Fenster öffnen.").arg(found.size()));
                return;
            }
            peer = found.first();
            emit notice("Bluetooth-Kopplung am Telefon bestätigen.");
            bus.connect("org.bluez",peer,"org.freedesktop.DBus.Properties","PropertiesChanged",
                        this,SLOT(changed(QString,QVariantMap,QStringList)));
            // Let BlueZ negotiate encryption on the protected session read.
            // Direct Device1.Pair is privileged on Sailfish OS.
            call(peer, device, "Connect", {}, [this](const QDBusMessage &) {
                discover();
            });
        });
    }
    void discover() {
        objects([=](const Objects &tree) {
            for (auto it=tree.begin(); it!=tree.end(); ++it) {
                if (!it.key().path().startsWith(peer + "/service")) continue;
                const auto ch = it.value().value(characteristic);
                if (ch.isEmpty()) continue;
                const auto service = ch.value("Service").value<QDBusObjectPath>();
                if (tree.value(service).value("org.bluez.GattService1").value("UUID").toString()!=uuid(0)) continue;
                for (int n=1;n<=4;++n)
                    if (ch.value("UUID").toString()==uuid(n)) paths[n]=it.key().path();
            }
            for (int i=1;i<=4;++i)
                if (paths[i].isEmpty()) { later(400,[this]{ discover(); }); return; }
            read(1, [this](QByteArray v){
                if (v.size()!=5 || v[0]!=char(1) || (v.at(4)&31)!=31) {
                    finish("Unbekanntes Companion-Profil."); return;
                }
                emit firmware(QString("%1.%2.%3").arg(quint8(v[1])).arg(quint8(v[2])).arg(quint8(v[3])));
                poll();
            });
        });
    }
    void read(int n,std::function<void(QByteArray)> done) {
        call(paths[n],characteristic,"ReadValue",{QVariantMap{}},[=](const QDBusMessage &r) {
            done(r.arguments().value(0).toByteArray());
        });
    }
    void poll() {
        read(2,[this](QByteArray s) {
            if (s.size()!=3 || s.at(0)==0 || quint8(s.at(0))>4) {
                finish("Ungültige Sitzungsdaten."); return;
            }
            const int pattern = quint8(s.at(1)) | (quint8(s.at(2))<<8);
            if (shown>=0 && (pattern!=shown || s.at(0)<3)) {
                finish("Muster geändert. Neu verbinden."); return;
            }
            if (s.at(0)==3 && shown<0) {
                shown=pattern;
                emit verify(pattern);
            }
            if (s.at(0)==4) {
                if (shown!=pattern) { finish("Muster stimmt nicht überein."); return; }
                active=true;
                busy=true;
                expiry.start(120000);
                deadline.start(5000);
                report(false);
                return;
            }
            later(300,[this]{poll();});
        });
    }
    void report(bool written) {
        read(4,[=](QByteArray r) {
            if (!validStatus(r)) { finish("Ungültige Statusdaten."); return; }
            if (written && quint8(r.at(0))!=seq) { later(100,[this]{report(true);}); return; }
            if (written && r.at(1)==1) {
                finish("Sitzung gesperrt oder abgelaufen (1)."); return;
            }
            deadline.stop();
            const bool ok = written && r.at(1)==0;
            if (ok) expiry.start(120000);
            QVariantList values;
            for (auto byte : r) values << int(quint8(byte));
            busy=false;
            emit status(values, written, ok);
        });
    }
private slots:
    void changed(QString iface, QVariantMap fields, QStringList) {
        if (iface==device && fields.contains("Connected") && !fields.value("Connected").toBool())
            finish("Verbindung beendet.");
    }
public:
    Badge() {
        qDBusRegisterMetaType<Interfaces>();
        qDBusRegisterMetaType<Objects>();
        deadline.setSingleShot(true);
        expiry.setSingleShot(true);
        connect(&deadline,&QTimer::timeout,this,[this]{finish(active ? "Keine Antwort vom Badge nach 5 Sekunden."
                : "Zeit zum Verbinden abgelaufen.");});
        connect(&expiry,&QTimer::timeout,this,[this]{finish("Sitzung abgelaufen.");});
    }
    ~Badge() { if (!peer.isEmpty() || scanning) finish(""); }
    Q_INVOKABLE void start() {
        if (deadline.isActive() || active) return;
        deadline.start(60000);
        objects([this](const Objects &tree) {
            for(auto it=tree.begin();it!=tree.end();++it) {
                if(it.value().value(adapter).value("Powered").toBool()) {radio=it.key().path();break;}
            }
            if(radio.isEmpty()){finish("Bitte Bluetooth aktivieren.");return;}
            cached.clear();
            candidates.clear();
            for (auto it=tree.begin();it!=tree.end();++it)
                if (it.value().contains(device)) cached.insert(it.key().path());
            QVariantMap filter{{"Transport","le"},{"UUIDs",QStringList{uuid(0)}}};
            call(radio,adapter,"SetDiscoveryFilter",{filter},[this](const QDBusMessage &){
                scanning=true;
                call(radio,adapter,"StartDiscovery",{},[this](const QDBusMessage &){
                    later(500,[this]{selectPeer(10);});
                });
            });
        });
    }
    Q_INVOKABLE void cancel() { finish("Verbindung beendet."); }
    Q_INVOKABLE void send(int op, QVariantList args) {
        if (!active || busy) return;
        busy=true;
        deadline.start(5000);
        if (!op) {report(false);return;}
        seq=seq%255+1;
        QByteArray b;
        b.append(char(1)).append(char(seq)).append(char(op));
        for(auto a:args)b.append(char(a.toInt()));
        call(paths[3],characteristic,"WriteValue",{b,QVariantMap{{"type","request"}}},
             [this](const QDBusMessage &){later(220,[this]{report(true);});});
    }
signals:
    void notice(QString text);
    void firmware(QString version);
    void verify(int pattern);
    void status(QVariantList data, bool written, bool ok);
    void ended(QString reason);
};

int main(int argc, char **argv) {
    QScopedPointer<QGuiApplication> app(SailfishApp::application(argc,argv));
    Badge badge;
    QScopedPointer<QQuickView> view(SailfishApp::createView());
    view->rootContext()->setContextProperty("badge",&badge);
    view->setSource(SailfishApp::pathToMainQml());
    if (view->status()==QQuickView::Error) return 1;
    if (app->arguments().contains("--check-ui")) {
        auto root = view->rootObject();
        if (!root) return 2;
        badge.verify(0x8001);
        if (root->property("code").toInt()!=0x8001) return 3;
        badge.status({1,0,50,32,0,1,0,0,0,0,1},false,false);
        if (!root->property("ready").toBool() || !root->property("automatic").toBool()
            || root->property("effective").toInt()!=32 || !root->property("offline").toBool()) return 4;
        QByteArray sample=QByteArray::fromHex("0100322000010000000001");
        if (!validStatus(sample) || validStatus(sample.left(10))) return 6;
        for (int field : {1,2,3,4,5,6,10}) {
            auto invalid=sample;
            invalid[field]=char(255);
            if (validStatus(invalid)) return 7;
        }
        for (int result=2;result<=4;++result) {
            badge.status({1,result,50,32,0,1,0,0,0,0,1},true,false);
            if (!root->property("hint").toString().contains(QString("(%1)").arg(result))) return 8;
        }
        badge.ended("Test");
        return root->property("ready").toBool() ? 5 : 0;
    }
    view->showFullScreen();
    return app->exec();
}
#include "main.moc"
