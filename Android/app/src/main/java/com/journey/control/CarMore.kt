package com.journey.control

import android.app.AlarmManager
import android.app.DatePickerDialog
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.location.Location
import androidx.compose.foundation.layout.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Share
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import java.util.Calendar
import java.util.Locale

// The same as the iPhone's CarMore.swift: the car's papers, the report for the
// mechanic, and alerts for a weak battery, a lent car and what a trip cost.

/** Where each car last said it was, for the map that shows all cars. */
object LastPos {
    private fun p(c: Context) = c.getSharedPreferences("journey.lastpos", Context.MODE_PRIVATE)
    fun save(c: Context, id: String, lat: Double, lon: Double) {
        if (id.isNotBlank() && lat != 0.0) p(c).edit().putString(id, "$lat,$lon").apply()
    }
    fun load(c: Context, id: String): Pair<Double, Double>? {
        val parts = p(c).getString(id, null)?.split(",") ?: return null
        val lat = parts.getOrNull(0)?.toDoubleOrNull() ?: return null
        val lon = parts.getOrNull(1)?.toDoubleOrNull() ?: return null
        return lat to lon
    }
}

object CarPapers {
    val kinds = listOf("annual", "licence", "insurance")
    fun title(c: Context, kind: String) = when (kind) {
        "annual" -> CareText.t(c, "السنوية", "Registration")
        "licence" -> CareText.t(c, "إجازة السوق", "Driving licence")
        else -> CareText.t(c, "التأمين", "Insurance")
    }
    private fun p(c: Context) = c.getSharedPreferences("journey.papers", Context.MODE_PRIVATE)
    fun date(c: Context, car: String, kind: String) = p(c).getLong("$car|$kind", 0L)

    fun set(c: Context, car: String, kind: String, at: Long) {
        p(c).edit().putLong("$car|$kind", at).apply()
        book(c, car, kind, at)
    }

    /** Alarms are lost when the phone restarts, so a restart, an update and every launch book them again. */
    fun arm(c: Context) {
        for ((key, value) in p(c).all) {
            val parts = key.split("|")
            if (parts.size == 2 && value is Long) book(c, parts[0], parts[1], value)
        }
    }

    private fun book(c: Context, car: String, kind: String, at: Long) {
        val alarms = c.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        for (before in listOf(30, 0)) {
            val intent = Intent(c, PaperReceiver::class.java).putExtra("car", car).putExtra("kind", kind).putExtra("before", before)
            val pending = PendingIntent.getBroadcast(c, "$car|$kind|$before".hashCode(), intent,
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
            alarms.cancel(pending)
            if (at == 0L) continue
            val day = Calendar.getInstance().apply {
                timeInMillis = at
                add(Calendar.DAY_OF_YEAR, -before)
                set(Calendar.HOUR_OF_DAY, 9); set(Calendar.MINUTE, 0); set(Calendar.SECOND, 0)
            }.timeInMillis
            if (day > System.currentTimeMillis()) alarms.set(AlarmManager.RTC_WAKEUP, day, pending)
        }
    }
}

class PaperBootReceiver : BroadcastReceiver() {
    override fun onReceive(c: Context, i: Intent) {
        if (i.action == Intent.ACTION_BOOT_COMPLETED || i.action == Intent.ACTION_MY_PACKAGE_REPLACED)
            runCatching { CarPapers.arm(c) }
    }
}

class PaperReceiver : BroadcastReceiver() {
    override fun onReceive(c: Context, i: Intent) {
        val car = i.getStringExtra("car") ?: return
        val kind = i.getStringExtra("kind") ?: return
        val body = if (i.getIntExtra("before", 0) > 0) CareText.t(c, "تخلص بعد شهر.", "Runs out in a month.")
        else CareText.t(c, "تخلص اليوم.", "Runs out today.")
        CareNotify.show(c, 7750 + CarPapers.kinds.indexOf(kind), "📄 " + CarPapers.title(c, kind), body, from = car)
    }
}

@Composable fun CarPapersCard(car: String) = CardX(L("أوراق السيارة", "Car papers")) {
    val c = LocalContext.current
    var revision by remember { mutableIntStateOf(0) }
    if (car.isBlank()) { Text(L("أضف سيارتك أول.", "Add your car first."), fontSize = 13.sp); return@CardX }
    for (kind in CarPapers.kinds) {
        val at = remember(car, revision) { CarPapers.date(c, car, kind) }
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Text(CarPapers.title(c, kind), Modifier.weight(1f))
            Switch(at > 0, { on ->
                CarPapers.set(c, car, kind, if (on) Calendar.getInstance().apply { add(Calendar.YEAR, 1) }.timeInMillis else 0L)
                revision++
            })
        }
        if (at > 0) {
            val cal = Calendar.getInstance().apply { timeInMillis = at }
            val today = Calendar.getInstance().apply { set(Calendar.HOUR_OF_DAY, 0); set(Calendar.MINUTE, 0) }.timeInMillis
            val days = Math.floorDiv(at - today, 86_400_000L).toInt()
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                OutlinedButton({
                    DatePickerDialog(c, { _, y, m, d ->
                        CarPapers.set(c, car, kind, Calendar.getInstance().apply { set(y, m, d, 12, 0) }.timeInMillis); revision++
                    }, cal.get(Calendar.YEAR), cal.get(Calendar.MONTH), cal.get(Calendar.DAY_OF_MONTH)).show()
                }) { Text("%d/%d/%d".format(Locale.US, cal.get(Calendar.DAY_OF_MONTH), cal.get(Calendar.MONTH) + 1, cal.get(Calendar.YEAR))) }
                Spacer(Modifier.weight(1f))
                Text(if (days >= 0) L("باقي", "Left:") + " $days " + L("يوم", "days") else L("خلصت من", "Ran out") + " ${-days} " + L("يوم", "days ago"),
                    fontSize = 12.sp, fontWeight = FontWeight.Bold,
                    color = if (days < 0) androidx.compose.ui.graphics.Color(0xFFEF4444) else if (days <= 30) androidx.compose.ui.graphics.Color(0xFFF97316)
                    else androidx.compose.ui.graphics.Color(0xFF22C55E))
            }
        }
    }
    Text(L("يوصلك تذكير قبل شهر وبيوم الانتهاء.", "You are reminded a month before and on the day."),
        fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
}

object WorkshopReport {
    fun text(c: Context, s: VehicleState): String {
        val en = CareText.en(c)
        fun t(ar: String, e: String) = CareText.t(c, ar, e)
        val day = java.text.SimpleDateFormat("d/M/yyyy", Locale.US)
        val lines = mutableListOf(t("تقرير السيارة — Sayarti IQ", "Car report — Sayarti IQ"), day.format(java.util.Date()))
        CarCare.odometer()?.let { lines += t("العداد: ", "Odometer: ") + "%.0f".format(Locale.US, it) + t(" كم", " km") }
        if (s.battery > 6) lines += t("فولت البطارية: ", "Battery: ") + "%.1f V".format(Locale.US, s.battery)
        lines += ""
        lines += t("الأعطال:", "Fault codes:")
        val codes = faultCodes(s)
        if (codes.isEmpty()) lines += t("ماكو أعطال مقروءة", "None read")
        val stored = faultCodes(s.copy(pendingCodes = "", permanentCodes = ""))
        for (raw in codes) {
            val e = TroubleCodes.describe(en, raw)
            val kinds = listOfNotNull(
                if (raw in stored) t("مخزن", "stored") else null,
                if (raw in s.pendingCodes.codes()) t("معلق", "pending") else null,
                if (raw in s.permanentCodes.codes()) t("دائم", "permanent") else null,
            ).joinToString(t("، ", ", "))
            lines += "• ${e.code} ($kinds) — ${e.title}"
        }
        val history = s.dtcHist.split(";").map { it.split("|") }.filter { it.size >= 4 }
        if (history.isNotEmpty()) {
            fun date(v: String) = v.toLongOrNull()?.takeIf { it > 0 }?.let { day.format(java.util.Date(it * 1000)) }
            lines += ""
            lines += t("سجل الأخطاء:", "Fault history:")
            for ((code, times) in history.groupBy { it[1] }) {
                val e = TroubleCodes.describe(en, code)
                lines += "• ${e.code} — ${e.title}" + if (times.size > 1) t(" (تكرر ${times.size} مرات)", " (${times.size} times)") else ""
                for (one in times) lines += "   " + listOfNotNull(
                    date(one[2])?.let { t("ظهر ", "seen ") + it },
                    (if (one[3] == "c") t("انمسح ", "cleared ") else t("راح وحده ", "gone by itself ")) + date(one[0]).orEmpty(),
                ).joinToString(t("، ", ", "))
            }
        }
        val done = CarCare.maintenance().filter { it.lastKm > 0 }
        if (done.isNotEmpty()) {
            lines += ""
            lines += t("آخر الصيانات:", "Last services:")
            for (m in done) lines += "• " + CarCare.maintTitle(en, m.id) + ": " + day.format(java.util.Date(m.lastDate)) +
                " — " + "%.0f".format(Locale.US, m.lastKm) + t(" كم", " km")
        }
        return lines.joinToString("\n")
    }
}

@Composable fun WorkshopReportButton(s: VehicleState) {
    val c = LocalContext.current
    OutlinedButton({
        val send = Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, WorkshopReport.text(c, s))
        runCatching { c.startActivity(Intent.createChooser(send, null)) }
    }, Modifier.fillMaxWidth()) {
        Icon(Icons.Default.Share, null); Spacer(Modifier.width(8.dp)); Text(L("دز تقرير للمصلّح", "Send a report to the mechanic"))
    }
}

object CarGuard {
    fun prefs(c: Context) = c.getSharedPreferences("journey.guard", Context.MODE_PRIVATE)
    private val tripsCheckedAt = HashMap<String, Long>()

    /** [trips] only for the car on screen: the recorded positions are its own. */
    fun check(c: Context, id: String, s: VehicleState, trips: Boolean) {
        if (id.isBlank()) return
        val p = prefs(c)
        val now = System.currentTimeMillis()
        val running = s.engineRunning || (s.rpmValid && s.rpm > 300)
        if (p.getBoolean("battery.$id", true) && !running && s.battery > 6 && s.battery < 12.0 &&
            now - p.getLong("batteryAt.$id", 0L) > 12 * 3_600_000L) {
            p.edit().putLong("batteryAt.$id", now).apply()
            CareNotify.show(c, 7760, CareText.t(c, "🔋 البطارية ضعيفة", "🔋 Weak battery"),
                CareText.t(c, "الفولت %.1f والسيارة طافية. شغّلها أو افحص البطارية قبل لا تگعد.",
                    "%.1f V with the engine off. Start the car or check the battery before it goes flat.").format(Locale.US, s.battery), from = id)
        }
        valet(c, id, s, now)
        if (trips && !running) trip(c, id, now)
    }

    private fun valet(c: Context, id: String, s: VehicleState, now: Long) {
        val p = prefs(c)
        if (!p.getBoolean("valet.$id", false) || !s.gpsValid || s.latitude == 0.0) return
        val from = p.getString("valetAtPlace.$id", null)?.split(",")
        if (from == null) { p.edit().putString("valetAtPlace.$id", "${s.latitude},${s.longitude}").apply(); return }
        val out = FloatArray(1)
        Location.distanceBetween(from[0].toDouble(), from[1].toDouble(), s.latitude, s.longitude, out)
        val speed = if (s.speedValid) s.speed else 0
        if (out[0] <= 300 && speed <= 60) return
        if (now - p.getLong("valetAt.$id", 0L) <= 600_000) return
        p.edit().putLong("valetAt.$id", now).apply()
        CareNotify.show(c, 7761, CareText.t(c, "🅿️ السيارة تحركت", "🅿️ The car is being driven"),
            CareText.t(c, "وضع الصف شغال: السيارة بعيدة %d م وسرعتها %d كم/س.", "Valet mode: the car is %d m away, at %d km/h.")
                .format(Locale.US, out[0].toInt(), speed), urgent = true, from = id)
    }

    /** Tells what the last trip cost, once the car has been still long enough to end it. */
    private fun trip(c: Context, id: String, now: Long) {
        val p = prefs(c)
        if (!p.getBoolean("tripCost.$id", true) || now - (tripsCheckedAt[id] ?: 0L) < 60_000) return
        tripsCheckedAt[id] = now
        val trip = JourneyHistory.trips(JourneyHistory.load(c)).firstOrNull() ?: return
        // A trip on Android ends after ten minutes without movement.
        if (now - trip.end.t !in 600_000L..2_400_000L || trip.km < 1.0 || p.getLong("tripSent.$id", 0L) == trip.start.t) return
        p.edit().putLong("tripSent.$id", trip.start.t).apply()
        CareNotify.show(c, 7762, CareText.t(c, "⛽️ كلفة المشوار", "⛽️ Trip cost"),
            CareText.t(c, "%.1f كم كلفك تقريباً ", "%.1f km cost about ").format(Locale.US, trip.km) + CarCare.money(c, cost(trip)), from = id)
    }

    fun cost(trip: HistTrip) =
        (trip.km / 100 * CarCare.consumption() + CarCare.idleLiters(CarCare.idleMillis(trip.start.t, trip.end.t))) * CarCare.price
}

@Composable fun CarGuardCard(car: String) = CardX(L("حماية ومتابعة", "Watch over the car")) {
    val c = LocalContext.current
    if (car.isBlank()) { Text(L("أضف سيارتك أول.", "Add your car first."), fontSize = 13.sp); return@CardX }
    var revision by remember { mutableIntStateOf(0) }
    @Composable fun toggle(title: String, key: String, def: Boolean) {
        val on = remember(car, revision) { CarGuard.prefs(c).getBoolean("$key.$car", def) }
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Text(title, Modifier.weight(1f))
            Switch(on, {
                // Turning valet mode on or off forgets the old starting place.
                CarGuard.prefs(c).edit().putBoolean("$key.$car", it).apply { if (key == "valet") remove("valetAtPlace.$car") }.apply()
                revision++
            })
        }
    }
    toggle(L("وضع الصف (غسل أو مصلّح)", "Valet mode (wash or mechanic)"), "valet", false)
    toggle(L("تنبيه البطارية الضعيفة", "Weak battery alert"), "battery", true)
    toggle(L("كلفة كل مشوار", "Cost of each trip"), "tripCost", true)
    Text(L("وضع الصف ينبهك إذا ابتعدت السيارة أكثر من 300 متر أو عبرت 60 كم/س. التنبيهات تشتغل والتطبيق بالخلفية.",
        "Valet mode warns you if the car goes more than 300 m away or passes 60 km/h. Alerts work while the app runs in the background."),
        fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
}
