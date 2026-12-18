package ch.zwx.herz

import android.Manifest
import android.app.Activity
import android.app.AlertDialog
import android.content.pm.PackageManager
import android.content.res.ColorStateList
import android.graphics.*
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.RippleDrawable
import android.os.Build
import android.os.Bundle
import android.os.SystemClock
import android.view.*
import android.widget.*
import java.util.Locale

class MainActivity : Activity() {
    private val page = Color.rgb(242, 244, 248)
    private val ink = Color.rgb(24, 34, 54)
    private val muted = Color.rgb(72, 86, 110)
    private val accent = Color.rgb(188, 38, 73)
    private val subtle = Color.rgb(235, 240, 247)
    private val night = Color.rgb(18, 29, 50)
    private val rose = Color.rgb(255, 80, 109)
    private val controls = mutableListOf<View>()
    private val swatches = mutableListOf<Pair<Button, Int>>()
    private lateinit var ble: BadgeBle
    private lateinit var panel: LinearLayout
    private lateinit var heartGrid: MatrixView
    private lateinit var titleLine: TextView
    private lateinit var note: TextView
    private lateinit var version: TextView
    private lateinit var timer: TextView
    private lateinit var connectButton: Button
    private lateinit var limit: SeekBar
    private lateinit var value: TextView
    private lateinit var effective: TextView
    private lateinit var colorButton: Button
    private lateinit var auto: Button
    private lateinit var fixed: Button
    private lateinit var rotationLabel: TextView
    private var dialog: AlertDialog? = null
    private var connecting = false
    private var active = false
    private var edited = false
    private var lastLimit = -1
    private var deadline = 0L
    private val permissions get() = if (Build.VERSION.SDK_INT >= 31)
        arrayOf(Manifest.permission.BLUETOOTH_SCAN, Manifest.permission.BLUETOOTH_CONNECT)
    else arrayOf(Manifest.permission.ACCESS_FINE_LOCATION)

    private fun dp(n: Int) = (n * resources.displayMetrics.density + .5f).toInt()
    private fun shape(color: Int, radius: Int = 16) = GradientDrawable().apply {
        cornerRadius = dp(radius).toFloat()
        setColor(color)
    }

    private fun LinearLayout.put(v: View, gap: Int = 0, weight: Float = 0f) {
        val w = if (weight > 0) 0 else if (orientation == LinearLayout.HORIZONTAL) -2 else -1
        addView(v, LinearLayout.LayoutParams(w, -2, weight).apply {
            if (orientation == LinearLayout.HORIZONTAL) marginStart = dp(gap) else topMargin = dp(gap)
        })
    }

    private fun LinearLayout.row(gap: Int = 0) = LinearLayout(this@MainActivity).also {
        it.gravity = Gravity.CENTER_VERTICAL
        put(it, gap)
    }

    private fun card(color: Int = Color.WHITE) = LinearLayout(this).apply {
        orientation = LinearLayout.VERTICAL
        setPadding(dp(16), dp(16), dp(16), dp(16))
        background = shape(color, 22)
        panel.put(this, 14)
    }

    private fun label(s: String, size: Int, color: Int = ink, bold: Boolean = false) =
        TextView(this).apply {
            text = s
            textSize = size.toFloat()
            setTextColor(color)
            if (bold) setTypeface(Typeface.DEFAULT, Typeface.BOLD)
            setLineSpacing(dp(2).toFloat(), 1f)
        }

    private fun style(b: Button, primary: Boolean) {
        b.setTextColor(if (primary) Color.WHITE else ink)
        b.background = RippleDrawable(ColorStateList.valueOf(0x33000000),
            shape(if (primary) accent else subtle, 13), null)
    }

    private fun button(s: String, action: () -> Unit) = Button(this).apply {
        text = s
        isAllCaps = false
        textSize = 15f
        minWidth = 0
        minimumWidth = 0
        minHeight = dp(48)
        minimumHeight = dp(48)
        typeface = Typeface.DEFAULT_BOLD
        style(this, false)
        setPadding(dp(8), dp(8), dp(8), dp(8))
        setOnClickListener { if (active) action() }
        controls.add(this)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        ble = BadgeBle(this, ::event, ::render)
        if (Build.VERSION.SDK_INT >= 30) window.setDecorFitsSystemWindows(false)
        else window.decorView.systemUiVisibility = View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN or
            View.SYSTEM_UI_FLAG_LAYOUT_STABLE or View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION
        window.statusBarColor = Color.TRANSPARENT
        window.navigationBarColor = Color.TRANSPARENT
        window.decorView.systemUiVisibility = window.decorView.systemUiVisibility or
            View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR or View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR
        val scroll = ScrollView(this).apply {
            setBackgroundColor(page)
            isFillViewport = true
            setOnApplyWindowInsetsListener { v, insets ->
                if (Build.VERSION.SDK_INT >= 30) {
                    val bars = insets.getInsets(WindowInsets.Type.systemBars() or WindowInsets.Type.displayCutout())
                    v.setPadding(bars.left, bars.top, bars.right, bars.bottom)
                } else v.setPadding(insets.systemWindowInsetLeft, insets.systemWindowInsetTop,
                    insets.systemWindowInsetRight, insets.systemWindowInsetBottom)
                insets
            }
        }
        panel = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(16), dp(20), dp(16), dp(24))
        }
        scroll.addView(panel)
        scroll.addOnLayoutChangeListener { v, _, _, _, _, _, _, _, _ ->
            val pad = maxOf(dp(16), (v.width - v.paddingLeft - v.paddingRight - dp(580)) / 2)
            if (panel.paddingLeft != pad) panel.setPadding(pad, dp(20), pad, dp(24))
        }
        panel.put(label("Herz Companion", 27, ink, true))
        card(night).apply {
            val top = row()
            heartGrid = MatrixView()
            val side = if (resources.configuration.screenWidthDp < 355) 80 else 104
            top.addView(heartGrid, LinearLayout.LayoutParams(dp(side), dp(side)))
            val info = LinearLayout(this@MainActivity).apply { orientation = LinearLayout.VERTICAL }
            top.put(info, 14, 1f)
            titleLine = label("", 19, Color.WHITE, true)
            titleLine.accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE
            version = label("", 13, Color.rgb(191, 206, 229))
            timer = label("", 15, Color.rgb(111, 239, 202), true)
            info.put(titleLine)
            info.put(version, 5)
            info.put(timer, 4)
            note = label("", 15, Color.rgb(215, 225, 242))
            note.accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE
            put(note, 12)
            connectButton = button("") {}
            controls.remove(connectButton)
            style(connectButton, true)
            connectButton.setOnClickListener {
                if (connecting || active) ble.disconnect() else requestConnection()
            }
            put(connectButton, 14)
        }
        card().apply {
            val head = row()
            head.put(label("Helligkeitslimit", 17, ink, true), weight = 1f)
            value = label("", 18, accent, true)
            head.put(value)
            limit = slider(19, 19, "Helligkeitslimit") { n ->
                edited = true
                showLimit(n)
            }
            controls.add(limit)
            put(limit, 4)
            val bottom = row()
            effective = label("", 14, muted)
            bottom.put(effective, weight = 1f)
            bottom.put(button("Übernehmen") { ble.send(0x10, (limit.progress + 1) * 5) }, 6)
        }
        card().apply {
            put(label("Herzfarbe", 17, ink, true))
            val colors = row(8)
            for ((name, hex) in listOf("Rot" to "#EA3558", "Orange" to "#FA9B29",
                    "Grün" to "#119B79", "Blau" to "#2480E5", "Violett" to "#7956EA")) {
                val c = Color.parseColor(hex)
                val b = button("") { sendColor(c) }
                b.contentDescription = name
                b.background = RippleDrawable(ColorStateList.valueOf(0x44000000), shape(c, 14), null)
                colors.put(b, if (swatches.isEmpty()) 0 else 6, 1f)
                swatches.add(b to c)
            }
            colorButton = button("") { pickColor() }
            put(colorButton, 10)
        }
        card().apply {
            put(label("Ausrichtung", 17, ink, true))
            val options = row(10)
            auto = button("Auto") { ble.send(0x11, 0) }
            fixed = button("Fest") { ble.send(0x11, 1) }
            options.put(auto, weight = 1f)
            options.put(fixed, 8, 1f)
            rotationLabel = label("", 14, muted)
            put(rotationLabel, 8)
        }
        val actions = panel.row(14)
        actions.put(button("Finden") { ble.send(0x13) }, weight = 1f)
        actions.put(button("Status lesen") { ble.refresh() }, 8, 1f)
        panel.put(button("Zurücksetzen") {
            val expires = SystemClock.elapsedRealtime() + 4000L
            val resetDialog = AlertDialog.Builder(this).setTitle("Einstellungen zurücksetzen?")
                .setMessage("Helligkeit, Farbe und Ausrichtung auf dem Badge werden zurückgesetzt. Bitte innerhalb von 4 Sekunden bestätigen.")
                .setNegativeButton("Abbrechen", null)
                .setPositiveButton("Zurücksetzen") { _, _ ->
                    if (active && SystemClock.elapsedRealtime() < expires) ble.send(0x14)
                }.show()
            dialog = resetDialog
            val dismiss = Runnable { resetDialog.dismiss() }
            timer.postDelayed(dismiss, 4000L)
            resetDialog.setOnDismissListener { timer.removeCallbacks(dismiss) }
        }.apply { setTextColor(accent) }, 8)
        panel.put(label("Änderungen bleiben bis zum Neustart des Badges aktiv.", 14, muted), 12)
        idle("")
        setContentView(scroll)
        scroll.requestApplyInsets()
    }

    private fun slider(maximum: Int, start: Int, name: String, change: (Int) -> Unit) =
        SeekBar(this).apply {
            max = maximum
            progress = start
            minimumHeight = dp(48)
            contentDescription = name
            thumbTintList = ColorStateList.valueOf(accent)
            progressTintList = ColorStateList.valueOf(accent)
            setOnSeekBarChangeListener(object : SeekBar.OnSeekBarChangeListener {
                override fun onProgressChanged(bar: SeekBar, n: Int, user: Boolean) {
                    if (user) change(n)
                }
                override fun onStartTrackingTouch(bar: SeekBar) {}
                override fun onStopTrackingTouch(bar: SeekBar) {}
            })
        }

    private fun showLimit(n: Int) {
        value.text = "${(n + 1) * 5} %"
        limit.contentDescription = "Helligkeitslimit ${value.text}"
    }

    private fun sendColor(c: Int) = ble.send(0x12, Color.red(c), Color.green(c), Color.blue(c))
    private fun hex(c: Int) = String.format(Locale.ROOT, "#%06X", c and 0xffffff)

    private fun pickColor() {
        val box = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(24), dp(10), dp(24), 0)
        }
        val rgb = intArrayOf(Color.red(heartGrid.tint), Color.green(heartGrid.tint), Color.blue(heartGrid.tint))
        val sample = label("", 17, ink, true).apply {
            gravity = Gravity.CENTER
            minimumHeight = dp(56)
        }
        box.put(sample)
        fun color() = Color.rgb(rgb[0], rgb[1], rgb[2])
        fun preview() {
            val c = color()
            sample.text = hex(c)
            sample.background = shape(c)
            sample.setTextColor(if (Color.luminance(c) > .18f) Color.BLACK else Color.WHITE)
        }
        preview()
        listOf("Rot", "Grün", "Blau").forEachIndexed { i, name ->
            val caption = label("$name  ${rgb[i]}", 14, muted)
            box.put(caption, 10)
            box.put(slider(255, rgb[i], name) {
                rgb[i] = it
                caption.text = "$name  $it"
                preview()
            })
        }
        dialog = AlertDialog.Builder(this).setTitle("Herzfarbe wählen").setView(box)
            .setNegativeButton("Abbrechen", null)
            .setPositiveButton("Übernehmen") { _, _ -> if (active) sendColor(color()) }.show()
    }

    private fun requestConnection() {
        val missing = permissions.filter { checkSelfPermission(it) != PackageManager.PERMISSION_GRANTED }
        if (missing.isEmpty()) startConnection()
        else {
            note.text = if (Build.VERSION.SDK_INT >= 31) "Für die Suche bitte Geräte in der Nähe erlauben."
                else "Android benötigt für die Bluetooth-Suche den Standortzugriff."
            requestPermissions(missing.toTypedArray(), 20)
        }
    }

    override fun onRequestPermissionsResult(code: Int, names: Array<out String>, results: IntArray) {
        super.onRequestPermissionsResult(code, names, results)
        if (code != 20) return
        if (permissions.all { checkSelfPermission(it) == PackageManager.PERMISSION_GRANTED }) startConnection()
        else idle("Für die Bluetooth-Suche bitte die Berechtigung in den App-Einstellungen erlauben.")
    }

    private fun startConnection() {
        if (active || connecting) return
        connecting = true
        connectButton.text = "Abbrechen"
        titleLine.text = "Suche Badge …"
        note.text = "Bluetooth wird gestartet."
        ble.connect()
    }

    private fun enable(enabled: Boolean) {
        controls.forEach {
            it.isEnabled = enabled
            it.alpha = if (enabled) 1f else .47f
        }
    }

    private fun idle(reason: String) {
        dialog?.dismiss()
        dialog = null
        active = false
        connecting = false
        enable(false)
        timer.removeCallbacks(tick)
        timer.text = ""
        version.text = "Bluetooth LE"
        connectButton.text = "Verbinden"
        titleLine.text = "Nicht verbunden"
        note.text = listOf(reason, "BOOT 3 Sekunden halten und loslassen. Bei zwei blauen LEDs auf „Verbinden“ tippen.")
            .filter { it.isNotBlank() }.joinToString("\n")
        heartGrid.show(rose, null)
        value.text = "–"
        limit.progress = 19
        limit.contentDescription = "Helligkeitslimit"
        edited = false
        lastLimit = -1
        effective.text = "Wirksam  –"
        colorButton.text = "Farbe wählen"
        rotationLabel.text = "Aktuelle Ausrichtung unbekannt"
        listOf(auto, fixed).forEach { style(it, false); it.isSelected = false }
        swatches.forEach { (b, _) -> b.text = ""; b.isSelected = false }
    }

    private val tick = object : Runnable {
        override fun run() {
            if (!active) return
            val secs = ((deadline - SystemClock.elapsedRealtime() + 999) / 1000).coerceAtLeast(0)
            timer.text = String.format(Locale.ROOT, "≈ %d:%02d übrig", secs / 60, secs % 60)
            timer.setTextColor(if (secs <= 20) Color.rgb(255, 193, 108) else Color.rgb(111, 239, 202))
            if (secs > 0) timer.postDelayed(this, 1000)
        }
    }

    private fun event(key: String, text: String) {
        if (isDestroyed || isFinishing) return
        when (key) {
            "done" -> idle(text)
            "version" -> version.text = "Firmware $text"
            "message" -> note.text = text
            "busy" -> {
                enable(false)
                note.text = text
            }
            "pattern" -> {
                val code = text.toIntOrNull()?.takeIf { it in 0..65535 } ?: return
                titleLine.text = "Muster vergleichen"
                note.text = "Nur bei identischem Muster BOOT kurz drücken. Bei Abweichung abbrechen."
                heartGrid.show(rose, code)
            }
            "active" -> {
                if (!active) {
                    active = true
                    connecting = false
                    titleLine.text = "Verbunden"
                    note.text = "Status wird geladen …"
                    heartGrid.show(rose, null)
                    connectButton.text = "Trennen"
                }
                deadline = SystemClock.elapsedRealtime() + 1000L * (text.toLongOrNull() ?: 120L)
                timer.removeCallbacks(tick)
                tick.run()
            }
        }
    }

    private fun render(data: ByteArray) {
        if (isDestroyed || !active || data.size != 11) return
        fun u(i: Int) = data[i].toInt() and 255
        if (!edited || lastLimit != u(2) || (limit.progress + 1) * 5 == u(2)) {
            limit.progress = u(2) / 5 - 1
            showLimit(limit.progress)
            edited = false
        }
        lastLimit = u(2)
        effective.text = "Wirksam  ${u(3)} %"
        val c = if (u(6) == 1) Color.rgb(u(7), u(8), u(9)) else rose
        heartGrid.show(c, null)
        colorButton.text = "Farbe wählen  ·  " + if (u(6) == 1) hex(c) else "Standard"
        swatches.forEach { (b, color) ->
            b.isSelected = u(6) == 1 && color == c
            b.text = if (b.isSelected) "✓" else ""
            b.setTextColor(if (Color.luminance(color) > .18f) Color.BLACK else Color.WHITE)
        }
        auto.isSelected = u(4) == 0
        fixed.isSelected = !auto.isSelected
        style(auto, auto.isSelected)
        style(fixed, fixed.isSelected)
        rotationLabel.text = if (u(5) == 1) "Automatische Drehung aktiv" else "Drehung fest"
        titleLine.text = if (u(10) == 1) "Controller offline" else "Verbunden"
        if (note.text == "Status wird geladen …") note.text = "Status gelesen."
        enable(true)
    }

    override fun onDestroy() {
        dialog?.dismiss()
        timer.removeCallbacks(tick)
        ble.disconnect()
        super.onDestroy()
    }

    private inner class MatrixView : View(this@MainActivity) {
        private val heart = intArrayOf(102, 255, 255, 255, 126, 60, 24, 0)
        private val pen = Paint(Paint.ANTI_ALIAS_FLAG)
        private var pattern: Int? = null
        var tint = rose
            private set

        fun show(c: Int, code: Int?) {
            tint = c
            pattern = code
            contentDescription = if (code == null) "LED-Herz ${hex(c)}"
                else "Blaues Vergleichsmuster, von oben nach unten. " +
                    (0..3).joinToString(". ") { y -> (0..3).joinToString(", ") { x ->
                        if (code and (1 shl (4 * y + x)) != 0) "an" else "aus"
                    } }
            invalidate()
        }

        override fun onDraw(canvas: Canvas) {
            val step = minOf(width, height) / 8f
            val code = pattern
            for (y in 0..7) for (x in 0..7) {
                val on = if (code == null) heart[y] and (1 shl x) != 0
                    else code and (1 shl (y / 2 * 4 + x / 2)) != 0
                pen.color = when {
                    !on -> Color.rgb(41, 54, 75)
                    code != null -> Color.rgb(56, 187, 255)
                    else -> tint
                }
                canvas.drawCircle((x + .5f) * step, (y + .5f) * step, step * .364f, pen)
            }
        }
    }
}
