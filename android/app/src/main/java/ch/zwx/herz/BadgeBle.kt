package ch.zwx.herz

import android.Manifest
import android.annotation.SuppressLint
import android.bluetooth.*
import android.bluetooth.le.*
import android.content.Context
import android.os.*
import java.util.UUID

@SuppressLint("MissingPermission")
@Suppress("DEPRECATION")
class BadgeBle(private val context: Context, private val emit: (String,String)->Unit,
               private val state: (ByteArray)->Unit) {
    private val h = Handler(Looper.getMainLooper())
    private val adapter get() = context.getSystemService(BluetoothManager::class.java)?.adapter
    private fun uuid(i:Int) = UUID.fromString("f46d200$i-8196-4d47-a562-014f83b920a1")
    private var generation=0
    private var scanner: ScanCallback?=null
    private var gatt: BluetoothGatt?=null
    private var code:Int?=null
    private var active=false
    private var waiting=false
    private var seq=0
    private var sent=0L
    private val timeout=Runnable {
        close(if (waiting) "Befehl nicht bestätigt. Status nach dem Verbinden prüfen."
              else if (code != null) "Keine Antwort vom Badge. BOOT erneut halten."
              else "Zeitlimit erreicht. Bluetooth-Kopplung prüfen.")
    }
    private fun arm(ms:Long) {
        h.removeCallbacks(timeout)
        h.postDelayed(timeout,ms)
    }
    private fun stopScan() {
        scanner?.let { runCatching { adapter?.bluetoothLeScanner?.stopScan(it) } }
        scanner=null
    }
    private fun close(why:String) {
        generation++
        h.removeCallbacksAndMessages(null)
        stopScan()
        val old=gatt
        gatt=null
        runCatching { old?.disconnect() }
        runCatching { old?.close() }
        active=false
        waiting=false
        code=null
        emit("done",why)
    }
    fun disconnect() = close("Verbindung beendet.")
    private fun safe(block:()->Unit) {
        try { block() } catch(e:Exception) { close(e.message ?: "Bluetooth-Fehler") }
    }
    fun connect() = safe {
        if(scanner!=null || gatt!=null) return@safe
        val radio=adapter?.bluetoothLeScanner ?: error("Bitte Bluetooth aktivieren.")
        val token=++generation
        val devices=mutableMapOf<String,BluetoothDevice>()
        val cb=object:ScanCallback(){
            override fun onScanResult(type:Int,r:ScanResult){
                if(scanner===this) devices[r.device.address]=r.device
            }
            override fun onScanFailed(c:Int){ if(scanner===this)close("Suche fehlgeschlagen ($c).") }
        }
        scanner=cb
        radio.startScan(listOf(ScanFilter.Builder().setServiceUuid(ParcelUuid(uuid(0))).build()),
            ScanSettings.Builder().setScanMode(ScanSettings.SCAN_MODE_LOW_LATENCY).build(),cb)
        emit("message","Suche nach einem Herz in der Nähe …")
        h.postDelayed({
            if(generation==token) safe {
                stopScan()
                if(devices.isEmpty()) error("Kein Badge gefunden. BOOT 3 Sekunden halten und loslassen.")
                if(devices.size!=1) error("${devices.size} Badges gefunden. Nur ein Badge öffnen.")
                emit("message","Verbinde …")
                gatt=devices.values.single().connectGatt(context,false,cbGatt,BluetoothDevice.TRANSPORT_LE)
                    ?: error("Verbindung nicht möglich.")
                arm(45000)
            }
        },5000)
    }
    private fun callback(g:BluetoothGatt, block:()->Unit) {
        h.post { if(g===gatt) safe(block) }
    }
    private fun char(i:Int)=gatt?.getService(uuid(0))?.getCharacteristic(uuid(i))
        ?: error("Companion-Profil fehlt.")
    private fun read(i:Int) {
        check(gatt!!.readCharacteristic(char(i))) { "Lesen fehlgeschlagen." }
    }
    private val cbGatt=object:BluetoothGattCallback(){
        override fun onConnectionStateChange(g:BluetoothGatt,status:Int,newState:Int)=callback(g){
            if(status!=0 || newState==0) close("Verbindung beendet ($status).")
            else if(newState==2) check(g.discoverServices()) { "Dienstsuche nicht möglich." }
        }
        override fun onServicesDiscovered(g:BluetoothGatt,status:Int)=callback(g){
            check(status==0) { "Dienstsuche fehlgeschlagen ($status)." }
            read(1)
        }
        override fun onCharacteristicRead(g:BluetoothGatt,c:BluetoothGattCharacteristic,status:Int) {
            val v=c.value?.clone()?:byteArrayOf()
            callback(g){ result(c.uuid,v,status) }
        }
        override fun onCharacteristicRead(g:BluetoothGatt,c:BluetoothGattCharacteristic,v:ByteArray,status:Int)=
            callback(g){result(c.uuid,v,status)}
        override fun onCharacteristicWrite(g:BluetoothGatt,c:BluetoothGattCharacteristic,status:Int)=callback(g){
            check(status==0 && c.uuid==uuid(3)){"Schreibfehler $status"}
            h.postDelayed({callback(g){read(4)}},100)
        }
    }
    private fun result(id:UUID,b:ByteArray,status:Int){
        check(status==0){"Bluetooth-Fehler $status. Kopplung prüfen."}
        fun u(i:Int)=b[i].toInt() and 255
        when(id){
            uuid(1)->{
                check(b.size==5 && u(0)==1 && u(4) and 31==31){"Profil nicht unterstützt."}
                emit("version","${u(1)}.${u(2)}.${u(3)}")
                emit("message","Bitte Bluetooth-Kopplung bestätigen.")
                read(2)
            }
            uuid(2)->{
                check(b.size==3 && u(0) in 1..4) { "Ungültige Sitzungsdaten." }
                run {
                    val pattern=u(1)+256*u(2)
                    check(code==null || (code==pattern && u(0)>=3)) { "Muster geändert. Neu verbinden." }
                    if(u(0)==3 && code==null){code=pattern;emit("pattern",pattern.toString())}
                    if(u(0)==4){
                        check(code==pattern){"Muster stimmt nicht überein."}
                        active=true
                        emit("active","120")
                        refresh()
                        return
                    }
                }
                h.postDelayed({safe {read(2)}},300)
            }
            uuid(4)->{
                check(b.size==11 && u(1) in 0..4 && u(2) in 5..100 && u(2)%5==0 &&
                    u(3)<=u(2) && u(4)<=1 && u(5)<=1 && u(6)<=1 && u(10)<=1) {
                    "Ungültige Statusdaten."
                }
                if(waiting && u(0)==seq && u(1)==1) {
                    close("Sitzung gesperrt (1). Neu verbinden und Muster bestätigen.")
                    return
                }
                if(waiting && u(0)!=seq){
                    h.postDelayed({safe {read(4)}},120)
                    return
                }
                h.removeCallbacks(timeout)
                if(waiting){
                    if(u(1)==0)emit("active","120")
                    emit("message",when(u(1)) {
                        0 -> "Befehl bestätigt."
                        2 -> "Ungültiger Befehl (2). Einstellungen prüfen."
                        3 -> "Zu schnell (3). Kurz warten und erneut versuchen."
                        else -> "Sequenzkonflikt (4). Neu verbinden."
                    })
                }
                waiting=false
                active=true
                state(b)
            }
        }
    }
    fun refresh()=safe {
        if(!active)return@safe
        active=false
        emit("busy","Status wird geladen …")
        arm(5000)
        read(4)
    }
    fun send(op:Int,vararg args:Int)=safe {
        if(!active)return@safe
        val now=SystemClock.elapsedRealtime()
        if(now-sent<250){emit("message","Bitte kurz warten.");return@safe}
        active=false
        waiting=true
        emit("busy","Warte auf Bestätigung …")
        sent=now
        seq=seq%255+1
        arm(5000)
        val bytes=byteArrayOf(1,seq.toByte(),op.toByte())+ByteArray(args.size){args[it].toByte()}
        val c=char(3)
        c.writeType=BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT
        c.value=bytes
        check(gatt!!.writeCharacteristic(c)){"Schreiben fehlgeschlagen."}
    }
}
