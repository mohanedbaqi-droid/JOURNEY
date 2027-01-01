package com.journey.control

import android.app.TimePickerDialog
import android.content.Context
import android.location.Location
import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import java.util.Calendar

/** Same alerts and scheduled start as the iPhone, each setting per car. */
object CarAlerts {
    fun prefs(c: Context, id: String) = c.getSharedPreferences("journey.alerts.$id", Context.MODE_PRIVATE)
    fun coolantLimit(c: Context, id: String) = prefs(c, id).getInt("coolantLimit", 105)
    fun rpmLimit(c: Context, id: String) = prefs(c, id).getInt("rpmLimit", 0)
    fun roadLimitOn(c: Context, id: String) = prefs(c, id).getBoolean("roadLimit", true)

    /** "coolant,rpm,road" for the board, or null on a phone that never touched them. */
    fun wantedLimits(c: Context, id: String): String? {
        val p = prefs(c, id)
        if (listOf("coolantLimit", "rpmLimit", "roadLimit").none { p.contains(it) }) return null
        return "${coolantLimit(c, id)},${rpmLimit(c, id)},${if (roadLimitOn(c, id)) 1 else 0}"
    }

    private val lowFuelSent = HashSet<String>()
    private val speedSentAt = HashMap<String, Long>()
    private val cabinSentAt = HashMap<String, Long>()
    private val inZone = HashMap<String, Boolean>()

    /** Called every 15 s while the car's state is fresh. [start] sends the remote start. */
    fun check(c: Context, id: String, s: VehicleState, own: Boolean = true, start: () -> Boolean) {
        if (id.isBlank()) return
        val p = prefs(c, id)
        val now = System.currentTimeMillis()
        fun say(n: Int, ar: String, en: String, bodyAr: String, bodyEn: String, actions: List<String> = emptyList()) =
            CareNotify.show(c, n, CareText.t(c, ar, en), CareText.t(c, bodyAr, bodyEn), actions = if (own) actions else emptyList(), from = id)

        val fuel = if (s.fuelValid && s.fuel > 0) s.fuel else null
        if (fuel != null && p.getBoolean("lowFuel", true)) {
            if (fuel > 20) lowFuelSent.remove(id)
            else if (fuel <= 15 && lowFuelSent.add(id)) say(7780, "⛽️ البانزين قليل", "⛽️ Low fuel", "باقي $fuel%.", "$fuel% left.")
        }
        val limit = p.getInt("speedLimit", 0)
        // On a road with a recorded limit the board raises the alert itself.
        val roadHandles = roadLimitOn(c, id) && s.roadLimit > 0
        if (!roadHandles && limit > 0 && s.speedValid && s.speed >= limit && now - (speedSentAt[id] ?: 0) >= 600_000) {
            speedSentAt[id] = now
            say(7781, "🏎️ سرعة عالية", "🏎️ Speeding", "السيارة ماشية ${s.speed} كم/س، أكثر من الحد اللي حطيته ($limit).", "The car is doing ${s.speed} km/h, above your limit of $limit.")
        }
        if (s.gpsValid && s.latitude != 0.0) for (place in SavedPlaces.load(c, id)) {
            val r = maxOf(place.radius, 100.0)
            val out = FloatArray(1)
            Location.distanceBetween(place.lat, place.lon, s.latitude, s.longitude, out)
            // 20 % hysteresis so GPS drift at the edge does not flip it.
            val here: Boolean? = if (out[0] < r * 0.8) true else if (out[0] > r * 1.2) false else null
            if (here != null) {
                val was = inZone.put("$id.${place.id}", here)
                if (was != null && was != here) {
                    if (here) say(7782, "🏠 السيارة وصلت", "🏠 Car arrived", "السيارة وصلت إلى ${place.name}.", "The car reached ${place.name}.")
                    else say(7782, "🚗 السيارة طلعت", "🚗 Car left", "السيارة طلعت من ${place.name}.", "The car left ${place.name}.")
                }
            }
        }
        val hot = p.getInt("cabinHot", 45)
        val cabin = s.cabinTemp
        if (hot > 0 && cabin != null && !s.engineRunning && cabin >= hot && now - (cabinSentAt[id] ?: 0) >= 3_600_000) {
            cabinSentAt[id] = now
            say(7783, "🔥 السيارة حارة من جوه", "🔥 Hot cabin", "حرارة داخل السيارة ${Math.round(cabin)}°.", "Inside the car it is ${Math.round(cabin)}°.", listOf("start"))
        }
        if (own) schedule(c, p, s, start) { n, ar, en, bodyAr, bodyEn, actions -> say(n, ar, en, bodyAr, bodyEn, actions) }
    }

    private fun schedule(c: Context, p: android.content.SharedPreferences, s: VehicleState, start: () -> Boolean,
                         say: (Int, String, String, String, String, List<String>) -> Unit) {
        if (!p.getBoolean("sched", false)) return
        val cal = Calendar.getInstance()
        val weekday = cal.get(Calendar.DAY_OF_WEEK) - 1   // 0 = Sunday
        if (p.getInt("schedDays", 0x1F) and (1 shl weekday) == 0) return
        if (cal.get(Calendar.HOUR_OF_DAY) != p.getInt("schedHour", 7) || cal.get(Calendar.MINUTE) != p.getInt("schedMinute", 0)) return
        val day = cal.get(Calendar.YEAR) * 1000 + cal.get(Calendar.DAY_OF_YEAR)
        if (p.getInt("schedDoneDay", 0) == day) return
        p.edit().putInt("schedDoneDay", day).commit()
        val running = s.engineRunning || (s.rpmValid && s.rpm > 300)
        val moving = s.speedValid && s.speed > 0
        val locked = if (s.canLockValid) s.canLocked else s.locked
        val reason = when {
            running -> "السيارة شغالة أصلاً" to "the car is already running"
            moving -> "السيارة ماشية" to "the car is moving"
            !locked -> "السيارة مو مقفولة" to "the car is not locked"
            else -> null
        }
        if (reason != null) return say(7784, "⏰ التشغيل المجدول ما صار", "⏰ Scheduled start skipped", reason.first, reason.second, if (!locked && !running && !moving) listOf("lock") else emptyList())
        if (start()) say(7784, "⏰ التشغيل المجدول", "⏰ Scheduled start", "انرسل أمر تشغيل السيارة.", "The start command was sent.", emptyList())
        else say(7784, "⏰ التشغيل المجدول", "⏰ Scheduled start", "ما كدرت أرسل أمر التشغيل، القطعة مو متصلة.", "Could not send the start command: the car unit is not connected.", emptyList())
    }
}

@Composable fun AlertsCard(vm: JourneyViewModel, s: VehicleState) = CardX(L("التنبيهات والتشغيل المجدول", "Alerts and scheduled start")) {
    val c = LocalContext.current
    val id by vm.selectedDeviceID.collectAsState()
    if (id.isBlank()) { Text(L("أضف سيارتك أول.", "Add your car first."), fontSize = 13.sp); return@CardX }
    var changes by remember { mutableIntStateOf(0) }
    val p = remember(id, changes) { CarAlerts.prefs(c, id) }
    fun edit(change: android.content.SharedPreferences.Editor.() -> Unit) { p.edit().apply(change).apply(); changes++ }
    val shown = changes

    @Composable fun toggle(title: String, on: Boolean, set: (Boolean) -> Unit) = Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Text(title, Modifier.weight(1f)); Switch(on, set)
    }
    @Composable fun stepper(title: String, value: Int, step: Int, max: Int, unit: String, set: (Int) -> Unit) = Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Text(title, Modifier.weight(1f))
        TextButton({ set((value - step).coerceAtLeast(0)) }) { Text("−", fontSize = 20.sp) }
        Text(if (value == 0) L("طافي", "Off") else "$value $unit", fontSize = 13.sp)
        TextButton({ set((value + step).coerceAtMost(max)) }) { Text("+", fontSize = 20.sp) }
    }

    toggle(L("تشغيل مجدول", "Scheduled start"), p.getBoolean("sched", false)) { edit { putBoolean("sched", it) } }
    val hour = p.getInt("schedHour", 7); val minute = p.getInt("schedMinute", 0)
    OutlinedButton({ TimePickerDialog(c, { _, h, m -> edit { putInt("schedHour", h); putInt("schedMinute", m) } }, hour, minute, false).show() }) {
        Text(L("الوقت", "Time") + "  " + "%02d:%02d".format(java.util.Locale.US, hour, minute))
    }
    val days = p.getInt("schedDays", 0x1F)
    val names = listOf(L("أحد", "Sun"), L("اثنين", "Mon"), L("ثلاثا", "Tue"), L("أربعا", "Wed"), L("خميس", "Thu"), L("جمعة", "Fri"), L("سبت", "Sat"))
    for (row in (0..6).chunked(4)) Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        row.forEach { i -> FilterChip(days and (1 shl i) != 0, { edit { putInt("schedDays", days xor (1 shl i)) } }, { Text(names[i], fontSize = 11.sp) }) }
    }
    Text(L("التطبيق يرسل أمر التشغيل بالوقت المختار، بس إذا التطبيق شغال بالخلفية، وإذا سحبته من التطبيقات أو أوقفه التلفون ما يشتغل. ويشغل بس إذا السيارة مقفولة وواقفة.",
        "The app sends the start at the chosen time only while it is running in the background; not if you swipe it away or the phone stops it. It starts only if the car is locked and standing."),
        fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
    HorizontalDivider()
    toggle(L("البانزين قليل (15%)", "Low fuel (15%)"), p.getBoolean("lowFuel", true)) { edit { putBoolean("lowFuel", it) } }
    toggle(L("البريك القوي", "Hard braking"), p.getBoolean("harshBrake", true)) { edit { putBoolean("harshBrake", it) } }
    toggle(L("تسارع عالي", "Hard acceleration"), p.getBoolean("harshAccel", true)) { edit { putBoolean("harshAccel", it) } }
    stepper(L("تنبيه السرعة", "Speed alert"), p.getInt("speedLimit", 0), 10, 200, L("كم/س", "km/h")) { edit { putInt("speedLimit", it) } }
    toggle(L("استخدام سرعة الشارع", "Use the road's speed limit"), p.getBoolean("roadLimit", true)) { edit { putBoolean("roadLimit", it) } }
    Text(L("ينبهك من تعبر حد الشارع بأكثر من 5 كم/س. الحدود من خرائط OpenStreetMap ومو كل الشوارع مسجلة، والشارع اللي ماله حد يمشي على الرقم اللي فوك.",
        "Alerts when you are more than 5 km/h over the road's limit. Limits come from OpenStreetMap and many roads have none; those follow the number you set above."),
        fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
    // 0 = off; the first press up starts at the lowest useful value.
    @Composable fun ranged(title: String, value: Int, first: Int, step: Int, max: Int, unit: String, set: (Int) -> Unit) = Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Text(title, Modifier.weight(1f))
        TextButton({ set(if (value <= first) 0 else value - step) }) { Text("−", fontSize = 20.sp) }
        Text(if (value == 0) L("طافي", "Off") else "\u2066$value$unit\u2069", fontSize = 13.sp)
        TextButton({ set(if (value == 0) first else (value + step).coerceAtMost(max)) }) { Text("+", fontSize = 20.sp) }
    }
    ranged(L("تنبيه حرارة المحرك", "Engine temperature alert"), p.getInt("coolantLimit", 105), 90, 1, 125, "°") { edit { putInt("coolantLimit", it) } }
    ranged(L("تنبيه الرون", "RPM alert"), p.getInt("rpmLimit", 0), 2500, 250, 7000, "") { edit { putInt("rpmLimit", it) } }
    stepper(L("السيارة حارة من جوه", "Hot cabin"), p.getInt("cabinHot", 45), 5, 70, "°") { edit { putInt("cabinHot", it) } }
    var places by remember(id) { mutableStateOf(SavedPlaces.load(c, id)) }
    fun keep(list: List<SavedPlace>) { SavedPlaces.save(c, id, list); places = list }
    Text(L("الأماكن المحفوظة", "Saved places"))
    places.forEach { place ->
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Text(place.name, Modifier.weight(1f), fontSize = 13.sp)
            Text("${place.radius.toInt()} " + L("م", "m"), fontSize = 13.sp)
            TextButton({ keep(places.filter { it.id != place.id }) }) { Text(L("امسح", "Clear")) }
        }
    }
    val placeName = L("مكان", "Place")
    Button({ keep(places + SavedPlace(java.util.UUID.randomUUID().toString(), "$placeName ${places.size + 1}", s.latitude, s.longitude)) },
        enabled = s.gpsValid && s.latitude != 0.0) {
        Text(L("احفظ مكان السيارة هسه", "Save the car's place now"))
    }
}
