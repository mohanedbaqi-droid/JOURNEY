package com.journey.control

import android.content.Intent
import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.delay
import org.json.JSONArray
import org.json.JSONObject

/** The board's full report, sent in numbered hex pieces, as the iPhone reads it. */
object BoardReport {
    var report by mutableStateOf("")
        private set
    var progress by mutableStateOf("")
        private set
    var busy by mutableStateOf(false)
        private set
    private var sequence = -1
    private var count = 0
    private val parts = HashMap<Int, ByteArray>()
    private val main = android.os.Handler(android.os.Looper.getMainLooper())

    fun start() { sequence = -1; count = 0; parts.clear(); report = ""; progress = ""; busy = true }
    fun stop() { busy = false; parts.clear(); count = 0 }

    /** Pieces that have not arrived, to be asked for again. */
    fun missing(): Pair<Int, List<Int>>? =
        if (busy && count > 0) sequence to (0 until count).filter { it !in parts }.take(64) else null

    fun receive(payload: String) = main.post {
        if (!busy) return@post
        val j = runCatching { JSONObject(payload) }.getOrNull() ?: return@post
        val ds = j.optInt("ds", -1)
        val i = j.optInt("di", -1)
        val n = j.optInt("dn", 0)
        val hex = j.optString("dx")
        if (ds < 0 || n !in 1..512 || i !in 0 until n || hex.length > 2048 || hex.length % 2 != 0) return@post
        if (sequence < 0) { sequence = ds; count = n }
        if (ds != sequence || n != count) return@post
        val bytes = runCatching { ByteArray(hex.length / 2) { hex.substring(it * 2, it * 2 + 2).toInt(16).toByte() } }.getOrNull() ?: return@post
        parts[i] = bytes
        progress = "${parts.size}/$count"
        if (parts.size == count) {
            val out = java.io.ByteArrayOutputStream()
            for (k in 0 until count) out.write(parts[k]!!)
            report = String(out.toByteArray(), Charsets.UTF_8)
            busy = false
        }
    }
}

@Composable internal fun BoardSettingsCard(vm: JourneyViewModel, s: VehicleState) = CardX(L("إعدادات محفوظة على البورد", "Settings saved on the board")) {
    var pulse by remember(s.remotePulseMs) { mutableFloatStateOf((s.remotePulseMs ?: 450).toFloat()) }
    var wake by remember(s.remoteWakeDelayMs) { mutableFloatStateOf((s.remoteWakeDelayMs ?: 1000).toFloat()) }
    var off by remember(s.remotePowerOffDelayMs) { mutableFloatStateOf((s.remotePowerOffDelayMs ?: 2000).toFloat()) }
    var hud by remember(s.hudBrightness) { mutableFloatStateOf((s.hudBrightness ?: 5).toFloat()) }
    var mode by remember(s.powerSaveMode) { mutableIntStateOf(s.powerSaveMode ?: 0) }
    var idle by remember(s.powerSaveIdleMinutes) { mutableFloatStateOf((s.powerSaveIdleMinutes ?: 30).toFloat()) }
    var note by remember { mutableStateOf("") }
    val sent = L("تم إرسال الإعدادات إلى البورد", "Settings sent to the board")
    val failed = L("تعذر الإرسال؛ تحقق من الاتصال", "Could not send; check the connection")
    fun say(ok: Boolean) { note = if (ok) sent else failed }
    // The values are the board's own only once it has reported them.
    val known = s.online && s.remotePulseMs != null
    if (!known) Text(L("بانتظار قراءة الإعدادات من البورد", "Waiting for the board's settings"), fontSize = 12.sp)

    @Composable fun slide(title: String, value: Float, low: Float, high: Float, unit: String, set: (Float) -> Unit) {
        Text("$title: ${value.toInt()} $unit", fontSize = 13.sp)
        Slider(value.coerceIn(low, high), set, valueRange = low..high)
    }
    slide(L("نبضة زر الريموت", "Remote button pulse"), pulse, 100f, 2000f, "ms") { pulse = it }
    slide(L("انتظار تشغيل الريموت", "Remote wake delay"), wake, 100f, 5000f, "ms") { wake = it }
    slide(L("فصل طاقة الريموت", "Remote power off delay"), off, 200f, 10000f, "ms") { off = it }
    slide(L("سطوع شاشة HUD", "HUD brightness"), hud, 0f, 7f, "") { hud = it }
    Button({
        say(vm.send("esp_settings", JSONObject().put("espSettings", JSONObject().put("remotePulseMs", pulse.toInt())
            .put("remoteWakeDelayMs", wake.toInt()).put("remotePowerOffDelayMs", off.toInt()).put("hudBrightness", hud.toInt()))))
    }, enabled = known) { Text(L("حفظ الإعدادات على البورد", "Save settings to the board")) }

    HorizontalDivider()
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Text(L("وضع الصيانة", "Maintenance mode"), Modifier.weight(1f))
        Switch(s.maintenanceMode == true, { say(vm.send("maintenance_mode", JSONObject().put("maintenanceMode", it))) }, enabled = s.online && s.maintenanceMode != null)
    }
    Text(L("توفير الطاقة", "Power saving"))
    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        listOf(L("إلغاء", "Off"), L("يدوي", "Manual"), L("تلقائي", "Automatic")).forEachIndexed { i, t -> FilterChip(mode == i, { mode = i }, { Text(t) }) }
    }
    if (mode == 2) slide(L("بدء التوفير بعد", "Start saving after"), idle, 1f, 720f, L("دقيقة", "min")) { idle = it }
    OutlinedButton({
        say(vm.send("power_save", JSONObject().put("powerSave", JSONObject().put("mode", mode).put("idleMinutes", idle.toInt()))))
    }, enabled = s.online && s.powerSaveMode != null) { Text(L("حفظ وضع الطاقة", "Save power mode")) }
    if (note.isNotEmpty()) Text(note, fontSize = 12.sp)
}

@Composable internal fun BoardReportCard(vm: JourneyViewModel, s: VehicleState) = CardX(L("تشخيص البورد الكامل", "Full board diagnostics")) {
    val ctx = LocalContext.current
    val clip = LocalClipboardManager.current
    var failed by remember { mutableStateOf("") }
    val noSend = L("تعذر إرسال طلب التشخيص", "Could not request diagnostics")
    val late = L("انتهت مهلة السحب؛ الملف غير مكتمل. جرّب مرة ثانية.", "Timed out; the report is incomplete. Try again.")
    // Lost pieces are asked for every 12 seconds, and it gives up after 90.
    LaunchedEffect(BoardReport.busy) {
        if (!BoardReport.busy) return@LaunchedEffect
        repeat(7) {
            delay(12_000)
            val lost = BoardReport.missing()
            if (lost == null) vm.send("esp_diagnostics", JSONObject().put("diagnosticSince", 0))
            else if (lost.second.isNotEmpty()) vm.send("diag_resend", JSONObject().put("ds", lost.first).put("missing", JSONArray(lost.second)))
        }
        delay(6_000)
        BoardReport.stop()
        failed = late
    }
    Button({
        failed = ""
        BoardReport.start()
        if (!vm.send("esp_diagnostics", JSONObject().put("diagnosticSince", 0))) { BoardReport.stop(); failed = noSend }
    }, enabled = s.online && !BoardReport.busy) { Text(L("سحب التشخيص", "Get diagnostics")) }
    if (BoardReport.busy) Text(L("استلام التشخيص", "Receiving diagnostics") + " " + BoardReport.progress, fontSize = 12.sp)
    if (failed.isNotEmpty()) Text(failed, fontSize = 12.sp)
    if (BoardReport.report.isNotEmpty()) {
        Text(L("اكتمل استلام التشخيص", "Diagnostics received"), fontSize = 12.sp)
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            OutlinedButton({ clip.setText(AnnotatedString(BoardReport.report)) }) { Text(L("نسخ", "Copy")) }
            OutlinedButton({
                runCatching { ctx.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain")
                    .putExtra(Intent.EXTRA_TEXT, BoardReport.report), null)) }
            }) { Text(L("مشاركة", "Share")) }
        }
    }
}
