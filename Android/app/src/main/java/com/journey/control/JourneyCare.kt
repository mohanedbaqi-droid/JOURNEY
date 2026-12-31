package com.journey.control

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale
import kotlin.math.abs

/**
 * 2.4.137 (Android): same "My car" data as the iPhone: automatic fuel log,
 * car-battery history, maintenance reminders and daily driving totals.
 * Everything comes from readings the ESP already sends.
 */
data class FuelEntry(val t: Long, val before: Double, val after: Double, val liters: Double, val price: Double, val km: Double) {
    val cost get() = liters * price
}
data class BatterySample(val t: Long, val v: Double, val running: Boolean)
data class LevelPoint(val t: Long, val v: Double, val km: Double)
data class MaintItem(val id: String, val everyKm: Double, val everyMonths: Int, val lastKm: Double, val lastDate: Long)
data class DayStat(val km: Double = 0.0, val sec: Long = 0, val maxKph: Int = 0, val trips: Int = 0)

object CarCare {
    private const val DAY = 86_400_000L
    private var appCtx: Context? = null
    private var deviceId = ""

    // ---------- book (one file per ESP) ----------
    private var fuel = mutableListOf<FuelEntry>()
    private var battery = mutableListOf<BatterySample>()
    private var levels = mutableListOf<LevelPoint>()
    private var maint = mutableListOf<MaintItem>()
    private var days = sortedMapOf<String, DayStat>()
    private var totalKm = 0.0           // GPS distance counted by the phone
    private var odoKm = 0.0             // user's odometer reading
    private var odoAtTotal = 0.0        // totalKm when the reading was entered
    private var anchorLevel: Double? = null
    private var anchorAt = 0L
    var revision = 0; private set

    private fun prefs(c: Context) = c.getSharedPreferences("journey.care", Context.MODE_PRIVATE)
    fun folder(c: Context) = File(c.filesDir, "care").apply { mkdirs() }
    private fun file(c: Context, id: String) = File(folder(c), id.filter { it.isLetterOrDigit() || it == '-' || it == '_' }.ifEmpty { "default" } + ".json")

    fun use(c: Context, id: String) {
        appCtx = c.applicationContext
        val key = id.ifBlank { "default" }
        if (key == deviceId && revision > 0) return
        if (deviceId.isNotEmpty()) save()
        deviceId = key
        load()
    }

    private fun load() {
        val c = appCtx ?: return
        fuel.clear(); battery.clear(); levels.clear(); maint.clear(); days.clear()
        totalKm = 0.0; odoKm = 0.0; odoAtTotal = 0.0; anchorLevel = null; anchorAt = 0
        runCatching {
            val j = JSONObject(file(c, deviceId).readText())
            j.optJSONArray("fuel")?.let { a -> for (i in 0 until a.length()) a.getJSONObject(i).run { fuel += FuelEntry(getLong("t"), optDouble("b"), optDouble("a"), optDouble("l"), optDouble("p", 450.0), optDouble("k")) } }
            j.optJSONArray("battery")?.let { a -> for (i in 0 until a.length()) a.getJSONObject(i).run { battery += BatterySample(getLong("t"), getDouble("v"), optBoolean("r")) } }
            j.optJSONArray("levels")?.let { a -> for (i in 0 until a.length()) a.getJSONObject(i).run { levels += LevelPoint(getLong("t"), getDouble("v"), optDouble("k")) } }
            j.optJSONArray("maint")?.let { a -> for (i in 0 until a.length()) a.getJSONObject(i).run { maint += MaintItem(getString("id"), optDouble("km"), optInt("mo"), optDouble("lk"), optLong("ld")) } }
            j.optJSONObject("days")?.let { o -> o.keys().forEach { k -> o.getJSONObject(k).run { days[k] = DayStat(optDouble("km"), optLong("s"), optInt("mx"), optInt("tr")) } } }
            totalKm = j.optDouble("totalKm", 0.0); odoKm = j.optDouble("odoKm", 0.0); odoAtTotal = j.optDouble("odoAt", 0.0)
            if (j.has("anchor")) anchorLevel = j.optDouble("anchor"); anchorAt = j.optLong("anchorAt")
        }
        if (maint.isEmpty()) maint += defaultMaintenance()
        revision++
    }

    private fun toJson(): JSONObject = JSONObject().apply {
        put("fuel", JSONArray().apply { fuel.forEach { put(JSONObject().put("t", it.t).put("b", it.before).put("a", it.after).put("l", it.liters).put("p", it.price).put("k", it.km)) } })
        put("battery", JSONArray().apply { battery.forEach { put(JSONObject().put("t", it.t).put("v", it.v).put("r", it.running)) } })
        put("levels", JSONArray().apply { levels.forEach { put(JSONObject().put("t", it.t).put("v", it.v).put("k", it.km)) } })
        put("maint", JSONArray().apply { maint.forEach { put(JSONObject().put("id", it.id).put("km", it.everyKm).put("mo", it.everyMonths).put("lk", it.lastKm).put("ld", it.lastDate)) } })
        put("days", JSONObject().apply { days.forEach { (k, d) -> put(k, JSONObject().put("km", d.km).put("s", d.sec).put("mx", d.maxKph).put("tr", d.trips)) } })
        put("totalKm", totalKm); put("odoKm", odoKm); put("odoAt", odoAtTotal)
        anchorLevel?.let { put("anchor", it) }; put("anchorAt", anchorAt)
    }

    private var lastSaveAt = 0L
    private var dirty = false
    fun save() {
        val c = appCtx ?: return
        if (deviceId.isEmpty()) return
        runCatching { file(c, deviceId).writeText(toJson().toString()) }
        dirty = false; lastSaveAt = System.currentTimeMillis()
    }
    private fun changed() {
        revision++; dirty = true
        if (System.currentTimeMillis() - lastSaveAt > 30_000) save()
    }

    // ---------- settings ----------
    var price: Double
        get() = appCtx?.let { prefs(it).getFloat("price", 450f).toDouble() } ?: 450.0
        set(v) { appCtx?.let { prefs(it).edit().putFloat("price", v.toFloat()).apply() }; revision++ }
    var tankLiters: Double
        get() = appCtx?.let { prefs(it).getFloat("tank", 78f).toDouble() } ?: 78.0
        set(v) { appCtx?.let { prefs(it).edit().putFloat("tank", v.toFloat()).apply() }; revision++ }
    /** The user's own L/100 km. 0 = automatic. */
    var manualConsumption: Double
        get() = appCtx?.let { prefs(it).getFloat("manual", 0f).toDouble() } ?: 0.0
        set(v) { appCtx?.let { prefs(it).edit().putFloat("manual", v.toFloat()).apply() }; revision++ }

    // ---------- idling ----------
    /** Litres an hour with the car standing and the engine on. */
    var idleRate: Double
        get() = appCtx?.let { prefs(it).getFloat("idleRate", 1.2f).toDouble() } ?: 1.2
        set(v) { appCtx?.let { prefs(it).edit().putFloat("idleRate", v.toFloat()).apply() }; revision++ }

    private fun idleKey() = "idle.$deviceId"
    private fun idleSpans(): List<Pair<Long, Long>> =
        appCtx?.let { prefs(it).getString(idleKey(), "") }.orEmpty().split(';').mapNotNull {
            val a = it.substringBefore(',').toLongOrNull()
            val b = it.substringAfter(',', "").toLongOrNull()
            if (a != null && b != null) a to b else null
        }
    private fun noteIdle(from: Long, to: Long) {
        val c = appCtx ?: return
        val spans = idleSpans().filter { to - it.second < 8 * 86_400_000L }.toMutableList()
        val last = spans.lastOrNull()
        if (last != null && from - last.second <= 5_000) spans[spans.lastIndex] = last.first to to else spans.add(from to to)
        prefs(c).edit().putString(idleKey(), spans.takeLast(600).joinToString(";") { "${it.first},${it.second}" }).apply()
    }
    fun idleMillis(from: Long, to: Long): Long = idleSpans().sumOf { maxOf(0L, minOf(it.second, to) - maxOf(it.first, from)) }
    /** A measured figure already holds the idling, so it is only added otherwise. */
    fun idleLiters(millis: Long): Double =
        if (manualConsumption <= 0 && measuredConsumption() != null) 0.0 else millis / 3_600_000.0 * idleRate

    // ---------- live input ----------
    // A real refuel happens with the engine off: only a rise seen right after the
    // engine came back from 3+ minutes off (or 3+ minutes of silence), before the
    // car moved, counts.
    private var engineOffSince = 0L
    private var lastSeenAt = 0L
    private var refuelWindowUntil = 0L
    private fun manualKey() = "manualAt.$deviceId"
    private var recent = mutableListOf<Pair<Long, Double>>()
    private var lastBatteryAt = 0L
    private var lastFuelAt = 0L
    private var refuelRise: Pair<Long, Double>? = null
    /** The car's own gauge reads full from about 95 %, so the app does too. */
    fun shownPercent(p: Int) = if (p >= 95) 100 else p
    private var lastDueAt = 0L
    private var lastGps: Triple<Long, Double, Double>? = null
    private var lastDriveAt = 0L
    private var wasRunning = false
    var runningSince = 0L; private set

    fun dayKey(t: Long) = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date(t))
    private fun bumpDay(t: Long, change: (DayStat) -> DayStat) { val k = dayKey(t); days[k] = change(days[k] ?: DayStat()) }

    fun ingest(c: Context, id: String, s: VehicleState) {
        use(c, id)
        if (!s.online) { lastGps = null; return }
        val now = System.currentTimeMillis()
        // GPS distance (odometer, stats, consumption)
        if (s.gpsValid && (s.latitude != 0.0 || s.longitude != 0.0)) {
            val prev = lastGps
            if (prev == null || now - prev.first > 180_000) lastGps = Triple(now, s.latitude, s.longitude)
            else {
                val m = JourneyHistory.meters(prev.second, prev.third, s.latitude, s.longitude)
                if (m >= 15 && m < 3000) {
                    totalKm += m / 1000; bumpDay(now) { it.copy(km = it.km + m / 1000) }
                    lastGps = Triple(now, s.latitude, s.longitude); changed()
                } else if (m >= 3000) lastGps = Triple(now, s.latitude, s.longitude)
            }
        }
        // driving time, top speed, trips (engine starts)
        val running = s.rpmValid && s.engineRunning
        val silent = if (lastSeenAt == 0L) 0 else now - lastSeenAt
        lastSeenAt = now
        if (running && s.speedValid && s.speed < 3 && silent in 1..120_000) noteIdle(now - silent, now)
        if (running) {
            if (engineOffSince != 0L) {
                if (now - engineOffSince >= 180_000) refuelWindowUntil = now + 900_000
                engineOffSince = 0
            } else if (silent >= 180_000) refuelWindowUntil = now + 900_000
        } else if (engineOffSince == 0L) engineOffSince = now
        if (s.speedValid && s.speed >= 5) refuelWindowUntil = 0
        if (running && !wasRunning) { bumpDay(now) { it.copy(trips = it.trips + 1) }; runningSince = now; changed() }
        if (!running) runningSince = 0
        wasRunning = running
        if (running && s.speedValid && s.speed > 0) {
            val dt = if (lastDriveAt == 0L) 0 else ((now - lastDriveAt) / 1000).coerceIn(0, 10)
            bumpDay(now) { it.copy(sec = it.sec + dt, maxKph = maxOf(it.maxKph, s.speed)) }
            lastDriveAt = now
            if (dt > 0) revision++
        } else lastDriveAt = 0
        // battery every 5 minutes, kept 30 days
        if (s.obdConnected && s.battery in 6.0..18.0 && now - lastBatteryAt >= 300_000) {
            lastBatteryAt = now
            battery += BatterySample(now, Math.round(s.battery * 100) / 100.0, running)
            battery.removeAll { it.t < now - 30 * DAY }
            changed()
        }
        if (now - lastDueAt >= 6 * 3600_000L) { lastDueAt = now; checkMaintenanceDue(c) }
        if (s.fuelValid && s.fuel > 0 && now - lastFuelAt >= 2000) {
            lastFuelAt = now
            ingestFuel(c, s.fuel.toDouble(), now, !s.speedValid || s.speed == 0)
        }
        if (dirty && now - lastSaveAt > 30_000) save()
    }

    /** The gauge float sloshes while driving, so a rise is a refuel only when the car
     *  stands still, the engine was just off, the last 4 readings are clearly above the
     *  settled level and nothing was added by hand in the last 3 hours. */
    private fun ingestFuel(c: Context, level: Double, now: Long, parked: Boolean) {
        extendRefuel(level, now)
        if (!parked) { recent.clear(); return }
        if (recent.lastOrNull()?.let { now - it.first > 300_000 } != false) recent.clear()
        recent += now to level
        while (recent.size > 12) recent.removeAt(0)
        if (recent.size < 4 || now - recent.first().first < 6000) return
        val median = recent.map { it.second }.sorted()[recent.size / 2]
        val lp = levels.lastOrNull()
        if (lp == null || now - lp.t >= 600_000 || abs(lp.v - median) >= 2) {
            levels += LevelPoint(now, median, totalKm)
            levels.removeAll { it.t < now - 90 * DAY }
            changed()
        }
        val anchor = anchorLevel
        if (anchor == null) { anchorLevel = median; anchorAt = now; changed(); return }
        val last4 = recent.takeLast(4).map { it.second }.sorted()
        val rMedian = last4[2]
        val rise = rMedian - anchor
        val inWindow = refuelWindowUntil > now
        val manualHold = now - prefs(c).getLong(manualKey(), 0L) < 10_800_000
        if (rise >= 7 && last4[0] - anchor >= 4 && inWindow && !manualHold) {
            val last = fuel.lastOrNull()
            val entry = if (last != null && (last.before > 0 || last.after > 0) && now - last.t < 1_200_000) {
                fuel.removeAt(fuel.size - 1)
                last.copy(after = rMedian, liters = (rMedian - last.before) / 100 * tankLiters)
            } else FuelEntry(now, anchor, rMedian, rise / 100 * tankLiters, price, totalKm)
            fuel += entry
            anchorLevel = rMedian; anchorAt = now; changed(); save()
            CareNotify.refuel(c, deviceId, entry)
        } else if (median < anchor || (now - anchorAt > 600_000 && (abs(rise) < 7 || !inWindow || manualHold))) {
            anchorLevel = median; anchorAt = now
        }
    }

    /** The float keeps climbing after filling and the car is only asked every 15 minutes:
     *  for 40 minutes a higher reading completes the same refuel. */
    private fun extendRefuel(level: Double, now: Long) {
        val last = fuel.lastOrNull()
        if (last == null || (last.before <= 0 && last.after <= 0) || now - last.t >= 2_400_000 ||
            level <= last.after + 0.9 || level - last.after > 12) { refuelRise = null; return }
        // Two readings 6 s apart, so one slosh does not count.
        val seen = refuelRise
        if (seen == null) { refuelRise = now to level; return }
        if (now - seen.first < 6000) return
        refuelRise = null
        val after = minOf(seen.second, level)
        if (after <= last.after) return
        fuel[fuel.size - 1] = last.copy(after = after, liters = (after - last.before) / 100 * tankLiters)
        anchorLevel = after; anchorAt = now; changed(); save()
    }

    fun setFuelPrice(ts: Long, value: Double) {
        val i = fuel.indexOfFirst { it.t == ts }; if (i < 0) return
        fuel[i] = fuel[i].copy(price = value); changed(); save()
    }
    fun removeFuel(ts: Long) { if (fuel.removeAll { it.t == ts }) { changed(); save() } }

    // ---------- fuel ----------
    fun fuelLog(): List<FuelEntry> = fuel.sortedByDescending { it.t }
    fun deleteFuel(e: FuelEntry) { fuel.removeAll { it.t == e.t }; changed(); save() }
    fun editFuel(e: FuelEntry, liters: Double, price: Double) {
        val i = fuel.indexOfFirst { it.t == e.t }; if (i < 0) return
        fuel[i] = fuel[i].copy(liters = liters, price = price); changed(); save()
    }
    fun addFuel(liters: Double, price: Double) { fuel += FuelEntry(System.currentTimeMillis(), 0.0, 0.0, liters, price, totalKm); appCtx?.let { prefs(it).edit().putLong(manualKey(), System.currentTimeMillis()).apply() }; changed(); save() }

    /** L/100 km between refuels, from the km the phone counted between them. */
    fun consumptionFromRefuels(): Double? {
        val l = fuel.sortedBy { it.t }
        if (l.size < 2) return null
        var liters = 0.0; var km = 0.0
        for (i in 1 until l.size) { val d = l[i].km - l[i - 1].km; if (l[i - 1].km > 0 && d > 20) { liters += l[i].liters; km += d } }
        return if (km > 50) liters / km * 100 else null
    }
    /** L/100 km from the tank going down (stretches between refuels, 10 % or more, last 60 days, 80 km+). */
    fun consumptionFromTank(): Double? {
        val since = System.currentTimeMillis() - 60 * DAY
        val pts = levels.filter { it.t >= since }.sortedBy { it.t }
        if (pts.size < 2) return null
        var liters = 0.0; var km = 0.0
        var start = pts[0]; var prev = pts[0]
        fun close(end: LevelPoint) {
            val drop = start.v - end.v; val d = end.km - start.km
            if (drop >= 10 && d > 20) { liters += drop / 100 * tankLiters; km += d }
        }
        for (p in pts.drop(1)) { if (p.v - prev.v >= 5) { close(prev); start = p }; prev = p }
        close(prev)
        if (km < 80) return null
        val c = liters / km * 100
        return if (c in 3.0..40.0) c else null
    }
    fun measuredConsumption() = consumptionFromRefuels() ?: consumptionFromTank()
    fun consumption(): Double = manualConsumption.takeIf { it > 0 } ?: measuredConsumption() ?: 11.5
    /** The cluster keeps about 3.5 L in reserve that its range does not count. */
    fun rangeKm(liters: Double): Double = maxOf(liters - 3.5, 0.0) / maxOf(consumption(), 1.0) * 100

    // ---------- battery ----------
    fun batteryLog(): List<BatterySample> = battery.toList()

    // ---------- stats ----------
    fun day(t: Long) = days[dayKey(t)] ?: DayStat()
    fun range(fromMs: Long, toMs: Long): DayStat {
        var r = DayStat(); var t = fromMs
        val seen = HashSet<String>()
        while (t <= toMs) { val k = dayKey(t); if (seen.add(k)) days[k]?.let { d -> r = DayStat(r.km + d.km, r.sec + d.sec, maxOf(r.maxKph, d.maxKph), r.trips + d.trips) }; t += DAY / 2 }
        return r
    }
    fun fuelSpent(fromMs: Long, toMs: Long) = fuel.filter { it.t in fromMs..toMs }.sumOf { it.cost }

    // ---------- maintenance ----------
    fun defaultMaintenance(): List<MaintItem> {
        val now = System.currentTimeMillis()
        return listOf(MaintItem("oil", 5000.0, 6, 0.0, now), MaintItem("oil_filter", 5000.0, 6, 0.0, now), MaintItem("air_filter", 15000.0, 12, 0.0, now),
            MaintItem("ac_filter", 15000.0, 12, 0.0, now), MaintItem("spark_plugs", 50000.0, 0, 0.0, now), MaintItem("brakes", 20000.0, 0, 0.0, now),
            MaintItem("transmission", 60000.0, 0, 0.0, now), MaintItem("coolant", 0.0, 24, 0.0, now), MaintItem("battery", 0.0, 36, 0.0, now))
    }
    fun maintTitle(en: Boolean, id: String) = when (id) {
        "oil" -> if (en) JourneyI18n.t("Engine oil") else "دهن المحرك"
        "oil_filter" -> if (en) JourneyI18n.t("Oil filter") else "فلتر الدهن"
        "air_filter" -> if (en) JourneyI18n.t("Air filter") else "فلتر الهواء"
        "ac_filter" -> if (en) JourneyI18n.t("Cabin (A/C) filter") else "فلتر المبردة"
        "spark_plugs" -> if (en) JourneyI18n.t("Spark plugs") else "البلكات"
        "brakes" -> if (en) JourneyI18n.t("Brakes and pads") else "فحص الفرامل والصفايح"
        "transmission" -> if (en) JourneyI18n.t("Transmission fluid") else "زيت الگير"
        "coolant" -> if (en) JourneyI18n.t("Coolant") else "ماي الراديتر (كولنت)"
        "battery" -> if (en) JourneyI18n.t("Car battery") else "بطارية السيارة"
        else -> id
    }
    fun odometer(): Double? = if (odoKm > 0) odoKm + (totalKm - odoAtTotal) else null
    fun setOdometer(km: Double) {
        for (i in maint.indices) if (maint[i].lastKm == 0.0) maint[i] = maint[i].copy(lastKm = km)
        odoKm = km; odoAtTotal = totalKm
        appCtx?.let { prefs(it).edit().putLong("odoAtTime.$deviceId", System.currentTimeMillis()).apply() }
        changed(); save()
    }
    fun maintenance(): List<MaintItem> = maint.toList()
    fun markServiced(itemId: String) {
        val i = maint.indexOfFirst { it.id == itemId }; if (i < 0) return
        maint[i] = maint[i].copy(lastKm = odometer() ?: 0.0, lastDate = System.currentTimeMillis()); changed(); save()
    }
    fun setInterval(itemId: String, km: Double, months: Int, lastKm: Double? = null, lastDate: Long? = null) {
        val i = maint.indexOfFirst { it.id == itemId }; if (i < 0) return
        maint[i] = maint[i].copy(everyKm = km, everyMonths = months,
            lastKm = lastKm?.takeIf { it > 0 } ?: maint[i].lastKm, lastDate = lastDate ?: maint[i].lastDate); changed(); save()
    }
    data class Usage(val fraction: Double, val kmLeft: Double?, val daysLeft: Int?)
    fun usage(m: MaintItem): Usage {
        var f = 0.0; var kmLeft: Double? = null; var daysLeft: Int? = null
        val odo = odometer()
        if (m.everyKm > 0 && odo != null && m.lastKm > 0) { val used = odo - m.lastKm; kmLeft = m.everyKm - used; f = maxOf(f, used / m.everyKm) }
        if (m.everyMonths > 0) {
            val due = Calendar.getInstance().apply { timeInMillis = m.lastDate; add(Calendar.MONTH, m.everyMonths) }.timeInMillis
            val now = System.currentTimeMillis()
            daysLeft = ((due - now) / DAY).toInt(); f = maxOf(f, (now - m.lastDate).toDouble() / (due - m.lastDate))
        }
        return Usage(f, kmLeft, daysLeft)
    }
    private fun checkMaintenanceDue(c: Context) {
        val p = prefs(c)
        for (m in maint) {
            val key = "due.$deviceId.${m.id}.${m.lastDate}"
            if (usage(m).fraction >= 1 && !p.getBoolean(key, false)) {
                p.edit().putBoolean(key, true).apply()
                val en = CareText.en(c)
                CareNotify.show(c, 7720 + m.id.hashCode() % 50, if (en) JourneyI18n.t("Maintenance due") else "موعد صيانة",
                    (if (en) JourneyI18n.t("Time for: ") else "جاء موعد: ") + maintTitle(en, m.id))
            }
        }
    }

    // ---------- 2.4.239: the shared car book (see CareSync) ----------
    private fun r2(x: Double) = Math.round(x * 100) / 100.0

    /** Everything this phone knows about the car, plus the keys still at factory values. */
    fun careRecords(c: Context, id: String): Pair<Map<String, JSONObject>, Set<String>> {
        use(c, id)
        val out = LinkedHashMap<String, JSONObject>()
        val factory = HashSet<String>()
        val p = prefs(c)
        fuel.forEach { out["f:${it.t / 1000}"] = JSONObject().put("t", it.t / 1000).put("b", r2(it.before)).put("a", r2(it.after)).put("l", r2(it.liters)).put("p", r2(it.price)) }
        val standard = defaultMaintenance()
        maint.forEach { m ->
            out["m:${m.id}"] = JSONObject().put("km", r2(m.everyKm)).put("mo", m.everyMonths).put("lk", r2(m.lastKm)).put("ld", m.lastDate / 1000)
            if (m.lastKm == 0.0 && standard.any { it.id == m.id && it.everyKm == m.everyKm && it.everyMonths == m.everyMonths }) factory += "m:${m.id}"
        }
        if (odoKm > 0) {
            var at = p.getLong("odoAtTime.$id", 0L)
            if (at == 0L) {  // a reading from before 2.4.239 has no date: take today's figure
                at = System.currentTimeMillis(); odoKm = odometer() ?: odoKm; odoAtTotal = totalKm
                p.edit().putLong("odoAtTime.$id", at).apply(); changed(); save()
            }
            out["o"] = JSONObject().put("km", r2(odoKm)).put("at", at / 1000)
        }
        listOf("price" to "price", "tank" to "tank", "manual" to "manual").forEach { (name, key) ->
            if (p.contains(key)) out["s:$name"] = JSONObject().put("x", r2(p.getFloat(key, 0f).toDouble()))
        }
        CarList.load(c).firstOrNull { it.device == id }?.let {
            out["c"] = JSONObject().put("name", it.name).put("plate", it.plate).put("color", it.color)
                .put("make", it.make).put("model", it.model).put("year", it.year).put("shape", it.shape)
        }
        SavedPlaces.load(c, id).forEach { out["p:${it.id}"] = JSONObject().put("n", it.name).put("la", it.lat).put("lo", it.lon).put("r", it.radius) }
        battery.forEach { val k = "b:${it.t / 3_600_000 * 3600}"; if (k !in out) out[k] = JSONObject().put("v", r2(it.v)).put("r", if (it.running) 1 else 0) }
        StartLog.all(c).forEach { out["st:${it.t / 1000}"] = JSONObject().put("r", r2(it.rest)).put("l", r2(it.low)) }
        return out to factory
    }

    /** Writes one record that came from the board. */
    fun careApply(c: Context, id: String, key: String, v: JSONObject, deleted: Boolean) {
        use(c, id)
        val p = prefs(c)
        val type = key.substringBefore(':')
        val tail = key.substringAfter(':', "")
        val now = System.currentTimeMillis()
        when (type) {
            "f" -> {
                val t = tail.toLongOrNull() ?: return
                val i = fuel.indexOfFirst { it.t / 1000 == t }
                if (deleted) { if (i >= 0) { fuel.removeAt(i); changed() }; return }
                val at = if (i >= 0) fuel[i].t else t * 1000
                val km = if (i >= 0) fuel[i].km else if (now - at < 3_600_000) totalKm else 0.0
                val e = FuelEntry(at, v.optDouble("b", 0.0), v.optDouble("a", 0.0), v.optDouble("l", 0.0), v.optDouble("p", 450.0), km)
                if (i >= 0) fuel[i] = e else fuel.add(e)
                changed()
            }
            "m" -> {
                if (deleted) return
                val m = MaintItem(tail, v.optDouble("km", 0.0), v.optInt("mo"), v.optDouble("lk", 0.0), v.optLong("ld") * 1000)
                val i = maint.indexOfFirst { it.id == tail }
                if (i >= 0) maint[i] = m else maint.add(m)
                changed()
            }
            "o" -> {
                if (deleted || v.optDouble("km", 0.0) <= 0) return
                val at = v.optLong("at") * 1000
                // Days after the reading already counted by this phone stay added.
                val since = days.filterKeys { it > dayKey(at) }.values.sumOf { it.km }
                odoKm = v.optDouble("km"); odoAtTotal = totalKm - since
                p.edit().putLong("odoAtTime.$id", at).apply(); changed()
            }
            "s" -> if (!deleted && tail in listOf("price", "tank", "manual")) { p.edit().putFloat(tail, v.optDouble("x", 0.0).toFloat()).apply(); changed() }
            "c" -> {
                if (deleted) return
                CarList.save(c, CarList.load(c).map {
                    if (it.device != id) it else it.copy(
                        name = v.optString("name").ifEmpty { it.name },
                        plate = if (v.has("plate")) v.optString("plate") else it.plate,
                        color = if (v.has("color")) v.optString("color") else it.color,
                        make = if (v.has("make")) v.optString("make") else it.make,
                        model = if (v.has("model")) v.optString("model") else it.model,
                        year = if (v.has("year")) v.optInt("year") else it.year,
                        shape = if (v.has("shape")) v.optString("shape") else it.shape)
                })
                revision++
            }
            "p" -> {
                val list = SavedPlaces.load(c, id).toMutableList()
                val i = list.indexOfFirst { it.id == tail }
                if (deleted) { if (i >= 0) list.removeAt(i) } else {
                    val place = SavedPlace(tail, v.optString("n"), v.optDouble("la"), v.optDouble("lo"), v.optDouble("r", 300.0))
                    if (i >= 0) list[i] = place else list.add(place)
                }
                SavedPlaces.save(c, id, list)
                revision++
            }
            "b" -> {
                val t = tail.toLongOrNull() ?: return
                if (deleted || t * 1000 < now - 30 * DAY || battery.any { it.t / 3_600_000 * 3600 == t }) return
                battery.add(BatterySample(t * 1000, v.optDouble("v"), v.optInt("r") == 1))
                battery.sortBy { it.t }
                changed()
            }
            "st" -> {
                val t = tail.toLongOrNull() ?: return
                if (!deleted) StartLog.merge(c, t * 1000, v.optDouble("r"), v.optDouble("l"))
            }
        }
    }

    /** Two phones can detect the same refuel: keep one of them. */
    fun careFinishApply(c: Context) {
        val kept = ArrayList<FuelEntry>()
        for (e in fuel.sortedBy { it.t }) {
            val auto = e.before > 0 || e.after > 0
            val i = kept.indexOfLast { it.before > 0 || it.after > 0 }
            if (auto && i >= 0 && e.t - kept[i].t < 1_800_000) {
                // Keep a price the driver chose on either phone.
                if (abs(kept[i].price - price) < 0.01) kept[i] = kept[i].copy(price = e.price)
                // The fuller of the two readings is the complete refuel.
                if (e.liters > kept[i].liters) kept[i] = kept[i].copy(liters = e.liters, after = e.after)
                continue
            }
            kept.add(e)
        }
        fuel.clear(); fuel.addAll(kept)
        changed(); save()
    }

    // ---------- backup ----------
    fun exportAll(c: Context): String {
        save()
        val out = JSONObject().put("app", "JOURNEY-android").put("version", 1).put("created", System.currentTimeMillis())
        val books = JSONObject()
        folder(c).listFiles()?.filter { it.extension == "json" }?.forEach { f -> runCatching { books.put(f.nameWithoutExtension, JSONObject(f.readText())) } }
        out.put("care", books)
        out.put("history", c.getSharedPreferences("journey.history", Context.MODE_PRIVATE).getString("points", ""))
        out.put("price", price).put("tank", tankLiters).put("manual", manualConsumption)
        return out.toString()
    }
    fun importAll(c: Context, text: String): Boolean = runCatching {
        val j = JSONObject(text)
        if (!j.has("care")) return false
        autoBackup(c, force = true)
        val books = j.getJSONObject("care")
        books.keys().forEach { k -> File(folder(c), "$k.json").writeText(books.getJSONObject(k).toString()) }
        j.optString("history").takeIf { it.isNotEmpty() }?.let { c.getSharedPreferences("journey.history", Context.MODE_PRIVATE).edit().putString("points", it).apply() }
        prefs(c).edit().putFloat("price", j.optDouble("price", 450.0).toFloat()).putFloat("tank", j.optDouble("tank", 78.0).toFloat())
            .putFloat("manual", j.optDouble("manual", 0.0).toFloat()).apply()
        val id = deviceId; deviceId = ""; revision = 0; use(c, id)
        CareSync.reset(c)
        true
    }.getOrDefault(false)
    fun backupDir(c: Context) = File(c.getExternalFilesDir(null) ?: c.filesDir, "Backups").apply { mkdirs() }
    fun lastBackupAt(c: Context) = prefs(c).getLong("lastBackup", 0L)
    /** Daily copy, last 7 kept. */
    fun autoBackup(c: Context, force: Boolean = false) {
        val now = System.currentTimeMillis()
        if (!force && now - lastBackupAt(c) < DAY) return
        runCatching {
            File(backupDir(c), "Sayarti-IQ-backup-${dayKey(now)}${if (force) "-before-restore" else ""}.json").writeText(exportAll(c))
            backupDir(c).listFiles()?.sortedByDescending { it.lastModified() }?.drop(7)?.forEach { it.delete() }
            prefs(c).edit().putLong("lastBackup", now).apply()
        }
    }

    // ---------- monthly report ----------
    data class Month(val label: String, val km: Double, val trips: Int, val hours: Double, val liters: Double, val cost: Double, val estimated: Boolean, val minBattery: Double?, val overdue: List<String>)
    fun lastMonth(en: Boolean): Month {
        val cal = Calendar.getInstance().apply { set(Calendar.DAY_OF_MONTH, 1); set(Calendar.HOUR_OF_DAY, 0); set(Calendar.MINUTE, 0); set(Calendar.SECOND, 0); set(Calendar.MILLISECOND, 0) }
        val end = cal.timeInMillis - 1
        cal.add(Calendar.MONTH, -1)
        val start = cal.timeInMillis
        val r = range(start, end)
        val refuels = fuel.filter { it.t in start..end }
        val estimated = refuels.isEmpty()
        val liters = if (estimated) r.km * consumption() / 100 else refuels.sumOf { it.liters }
        val cost = if (estimated) liters * price else refuels.sumOf { it.cost }
        val label = SimpleDateFormat("MMMM yyyy", if (en) Locale.ENGLISH else Locale("ar")).format(Date(start))
        return Month(label, r.km, r.trips, r.sec / 3600.0, liters, cost, estimated,
            battery.filter { it.t in start..end && !it.running }.minOfOrNull { it.v },
            maint.filter { usage(it).fraction >= 1 }.map { maintTitle(en, it.id) })
    }
    fun monthlyIfDue(c: Context) {
        if (!CareText.flag(c, "monthlyReport", true)) return
        val key = "report." + SimpleDateFormat("yyyy-MM", Locale.US).format(Date())
        val p = prefs(c)
        if (p.getBoolean(key, false)) return
        p.edit().putBoolean(key, true).apply()
        val en = CareText.en(c)
        val m = lastMonth(en)
        if (m.km < 1 && m.liters < 1) return
        val text = if (en) "%.0f km, %d trips, fuel %.0f L (%s)%s".format(Locale.US, m.km, m.trips, m.liters, money(c, m.cost), if (m.overdue.isEmpty()) "" else ". Due: " + m.overdue.joinToString())
        else "%.0f كم، %d مشوار، بانزين %.0f لتر (%s)%s".format(Locale.US, m.km, m.trips, m.liters, money(c, m.cost), if (m.overdue.isEmpty()) "" else ". صيانة متأخرة: " + m.overdue.joinToString("، "))
        CareNotify.show(c, 7730, (if (en) JourneyI18n.t("Monthly report: ") else "تقرير شهر ") + m.label, text)
    }

    fun money(c: Context?, iqd: Double): String {
        val v = Math.round(iqd / 250) * 250
        val s = String.format(Locale.US, "%,d", v)
        return if (c != null && CareText.en(c)) "$s IQD" else "$s دينار"
    }
}

object CareText {
    fun en(c: Context) = JourneyI18n.code(c) != "ar"
    fun t(c: Context, ar: String, en: String) = JourneyI18n.pick(c, ar, en)
    fun flag(c: Context, key: String, def: Boolean) = c.getSharedPreferences("journey", Context.MODE_PRIVATE).getBoolean("settings.$key", def)
    fun setFlag(c: Context, key: String, v: Boolean) = c.getSharedPreferences("journey", Context.MODE_PRIVATE).edit().putBoolean("settings.$key", v).apply()
}

object CareNotify {
    fun refuel(c: Context, car: String, e: FuelEntry) {
        val liters = e.liters.toInt()
        show(c, 7710, CareText.t(c, "تعبئة بانزين", "Refuel"),
            CareText.t(c, "انضاف تقريباً $liters لتر. شنو نوع البانزين؟", "About $liters L added. Which petrol?"), car = car, ts = e.t)
    }
    fun show(c: Context, id: Int, title: String, text: String, urgent: Boolean = false, car: String = "", ts: Long = 0L, actions: List<String> = emptyList(), from: String = "") {
        // With more than one car saved, every alert says which one it is about.
        val cars = CarList.load(c)
        val selected = c.getSharedPreferences("journey", Context.MODE_PRIVATE).getString("mqtt.deviceID", "").orEmpty()
        val source = from.ifBlank { car.ifBlank { selected } }
        val named = if (cars.size > 1) cars.firstOrNull { it.device == source }?.let { "${it.name} · ${it.device}" } else null
        NotificationLog.add(c, if (named == null) title else "$title — $named", text, car, ts)
        if (Build.VERSION.SDK_INT >= 33 && c.checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) return
        val m = c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val ch = if (urgent) "journey_alerts" else "journey_car"
        if (Build.VERSION.SDK_INT >= 26) m.createNotificationChannel(NotificationChannel(ch, if (urgent) "Security alerts" else "Car", if (urgent) NotificationManager.IMPORTANCE_HIGH else NotificationManager.IMPORTANCE_DEFAULT))
        val open = c.packageManager.getLaunchIntentForPackage(c.packageName)?.let {
            android.app.PendingIntent.getActivity(c, 0, it, android.app.PendingIntent.FLAG_IMMUTABLE or android.app.PendingIntent.FLAG_UPDATE_CURRENT)
        }
        val b = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(c, ch) else Notification.Builder(c)
        b.setSmallIcon(if (urgent) android.R.drawable.stat_sys_warning else android.R.drawable.ic_dialog_info)
            .setContentTitle(title).setContentText(text).setStyle(Notification.BigTextStyle().bigText(text)).setAutoCancel(true)
        if (ts != 0L) {
            val flags = android.app.PendingIntent.FLAG_IMMUTABLE or android.app.PendingIntent.FLAG_UPDATE_CURRENT
            val tap = android.content.Intent(c, MainActivity::class.java).putExtra(RefuelPrompt.CAR, car).putExtra(RefuelPrompt.TS, ts)
                .addFlags(android.content.Intent.FLAG_ACTIVITY_SINGLE_TOP or android.content.Intent.FLAG_ACTIVITY_CLEAR_TOP)
            b.setContentIntent(android.app.PendingIntent.getActivity(c, 7710, tap, flags))
            listOf("regular" to CareText.t(c, "عادي", "Regular"), "premium" to CareText.t(c, "محسن", "Premium"), "none" to CareText.t(c, "ما فولت", "Not me"))
                .forEachIndexed { n, (kind, label) ->
                    val i = android.content.Intent(c, RefuelActionReceiver::class.java).setAction(kind).putExtra(RefuelPrompt.CAR, car).putExtra(RefuelPrompt.TS, ts)
                    @Suppress("DEPRECATION")
                    b.addAction(Notification.Action.Builder(0, label, android.app.PendingIntent.getBroadcast(c, 7711 + n, i, flags)).build())
                }
        } else {
            if (open != null) b.setContentIntent(open)
            actions.forEach { action ->
                val label = when (action) {
                    "start" -> CareText.t(c, "شغّل السيارة", "Start the car")
                    "lock" -> CareText.t(c, "اقفل", "Lock")
                    else -> CareText.t(c, "افتح", "Unlock")
                }
                val i = android.content.Intent(c, MainActivity::class.java).putExtra(JourneyHomeWidget.EXTRA_ACTION, action)
                    .addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK or android.content.Intent.FLAG_ACTIVITY_SINGLE_TOP or android.content.Intent.FLAG_ACTIVITY_CLEAR_TOP)
                @Suppress("DEPRECATION")
                b.addAction(Notification.Action.Builder(0, label, android.app.PendingIntent.getActivity(c, 7600 + action.hashCode() % 1000, i,
                    android.app.PendingIntent.FLAG_IMMUTABLE or android.app.PendingIntent.FLAG_UPDATE_CURRENT)).build())
            }
        }
        if (named != null) b.setSubText(named)
        m.notify(if (source.isNotBlank() && source != selected) source else null, id, b.build())
    }
}

/** Vehicle events from the ESP (theft alerts, keyless, engine, warnings). */
object VehicleEvents {
    private val seen = LinkedHashSet<String>()
    private val lastByType = HashMap<String, Long>()
    fun label(en: Boolean, type: String): String? = when (type) {
        "engine_started_obd" -> if (en) JourneyI18n.t("Engine started") else "تم تشغيل السيارة"
        "engine_stopped_obd" -> if (en) JourneyI18n.t("Engine stopped") else "تم إطفاء السيارة"
        "coolant_high" -> if (en) JourneyI18n.t("Warning: high engine temperature") else "تحذير: حرارة المحرك مرتفعة"
        "rpm_high" -> if (en) JourneyI18n.t("RPM above the limit") else "الرون تجاوز الحد"
        "road_limit" -> if (en) JourneyI18n.t("Over the road limit") else "عبرت سرعة الشارع"
        "battery_low" -> if (en) JourneyI18n.t("Warning: low car battery voltage") else "تحذير: فولت بطارية السيارة منخفض"
        "theft_door_open" -> if (en) JourneyI18n.t("Alert: a door opened while the car is locked") else "تنبيه: انفتح باب والسيارة مقفولة"
        "theft_engine_start" -> if (en) JourneyI18n.t("Alert: the engine started without your phone nearby") else "تنبيه: السيارة اشتغلت وتلفونك مو قريب"
        "theft_moved" -> if (en) JourneyI18n.t("Alert: the car moved while switched off") else "تنبيه: السيارة تحركت وهي طافية"
        "keyless_unlock" -> if (en) JourneyI18n.t("Approaching vehicle — unlocked") else "اقتربت من السيارة — تم فتح السيارة"
        "keyless_lock", "keyless_lock_departure" -> if (en) JourneyI18n.t("Leaving vehicle — locked") else "ابتعدت عن السيارة — تم قفل السيارة"
        "esp_temperature_high" -> if (en) JourneyI18n.t("Warning: high board chip temperature") else "تنبيه: حرارة شريحة البورد مرتفعة"
        else -> null
    }
    private val limitAt = HashMap<String, Long>()
    private fun ltr(part: String) = "\u2066$part\u2069"

    /** The notification text with the reading and the time of the event.
     *  [ageSec] is null when unknown; [coolantNow] is what the engine reads now. */
    private fun body(c: Context, type: String, text: String, ageSec: Int?, coolantNow: Int): String? {
        val en = CareText.en(c)
        val numbers = Regex("[0-9]+(\\.[0-9]+)?").findAll(text).map { it.value }.toList()
        val reading = numbers.lastOrNull()?.toDoubleOrNull()
        var line = label(en, type) ?: text.ifBlank { return null }
        when {
            type == "coolant_high" -> {
                val v = reading?.toInt() ?: coolantNow
                if (v > 0) line = if (en) JourneyI18n.t("Engine temperature is high: ${ltr("$v°C")}") else "حرارة المحرك ارتفعت: ${ltr("$v°C")}"
            }
            type == "rpm_high" && reading != null ->
                line = if (en) JourneyI18n.t("RPM above the limit: ${ltr("${reading.toInt()} RPM")}") else "الرون تجاوز الحد: ${ltr("${reading.toInt()} RPM")}"
            type == "road_limit" && numbers.size == 2 ->
                line = if (en) JourneyI18n.t("Over the road limit (${numbers[0]}): you are doing ${ltr(numbers[1])} km/h")
                    else "عبرت سرعة الشارع (${numbers[0]}): سرعتك ${ltr(numbers[1])} كم/س"
            type == "battery_low" && reading != null ->
                line = if (en) JourneyI18n.t("Low vehicle battery voltage: ${ltr("%.1f V".format(java.util.Locale.US, reading))}")
                    else "فولت بطارية السيارة واطي: ${ltr("%.1f V".format(java.util.Locale.US, reading))}"
        }
        if (ageSec == null) return line
        val at = System.currentTimeMillis() - ageSec * 1000L
        val format = if (ageSec < 12 * 3600) java.text.DateFormat.getTimeInstance(java.text.DateFormat.SHORT)
            else java.text.DateFormat.getDateTimeInstance(java.text.DateFormat.SHORT, java.text.DateFormat.SHORT)
        line += " — \u2068" + format.format(java.util.Date(at)) + "\u2069"
        // An alert that arrives late also says what the engine reads now.
        if (type == "coolant_high" && ageSec > 120 && coolantNow > 0)
            line += " — " + if (en) JourneyI18n.t("now ${ltr("$coolantNow°C")}") else "وهسه ${ltr("$coolantNow°C")}"
        return line
    }

    /** Returns true when shown (or deliberately skipped), so the ESP may drop it. */
    fun handle(c: Context, id: String, type: String, text: String, cloud: Boolean,
               car: String = "", ageSec: Int? = null, coolantNow: Int = 0): Boolean {
        if (type.isBlank()) return false
        val key = id.ifBlank { "$type.${System.currentTimeMillis() / 30000}" }
        if (!seen.add("$car.$key")) return true
        if (seen.size > 200) seen.remove(seen.first())
        if (type == "road_limit" && !CarAlerts.roadLimitOn(c, car)) return true
        // Follow this phone's limits, and one engine alert per five minutes.
        if (type == "coolant_high" || type == "rpm_high") {
            val value = Regex("[0-9]+(\\.[0-9]+)?").findAll(text).lastOrNull()?.value?.toDoubleOrNull() ?: 0.0
            val limit = if (type == "rpm_high") CarAlerts.rpmLimit(c, car) else CarAlerts.coolantLimit(c, car)
            val at = System.currentTimeMillis() - (ageSec ?: 0) * 1000L
            if (limit == 0 || (value > 0 && value < limit)) return true
            if (kotlin.math.abs(at - (limitAt["$type.$car"] ?: 0L)) < 300_000) return true
            limitAt["$type.$car"] = at
        }
        // 2.4.140: the start log is recorded silently; only a weak start alerts.
        if (type == "battery_start") {
            val nums = Regex("[0-9]+\\.[0-9]+").findAll(text).mapNotNull { it.value.toDoubleOrNull() }.filter { it in 5.0..20.0 }.toList()
            val rest = nums.getOrNull(0) ?: 0.0
            val low = nums.getOrNull(1) ?: 0.0
            if (rest > 0) StartLog.add(c, rest, low)
            if (!(low > 0 && low < 9.6)) return true
            CareNotify.show(c, 7790, "Sayarti IQ", if (CareText.en(c)) JourneyI18n.t("Weak engine start (lowest ${"%.1f".format(low)} V). Have the battery tested.") else text + ". التشغيل ضعيف، افحص البطارية.", from = car)
            return true
        }
        val now = System.currentTimeMillis()
        if (cloud && now - (lastByType["$type.$car"] ?: 0) < 30_000) return true
        lastByType["$type.$car"] = now
        val theft = type.startsWith("theft_")
        if (theft && !CareText.flag(c, "notifyTheft", true)) return true
        val en = CareText.en(c)
        val body = body(c, type, text, ageSec, coolantNow) ?: return true
        CareNotify.show(c, 7800 + (abs(key.hashCode()) % 100), if (theft) "🚨 Sayarti IQ" else "Sayarti IQ", body, urgent = theft, from = car)
        return true
    }
}

/** 2.4.140: one entry per engine start: battery before it and its lowest point while cranking. */
object StartLog {
    data class Entry(val t: Long, val rest: Double, val low: Double)
    private fun p(c: Context) = c.getSharedPreferences("journey.care", Context.MODE_PRIVATE)
    fun all(c: Context): List<Entry> = runCatching {
        val a = org.json.JSONArray(p(c).getString("startlog", "[]"))
        (0 until a.length()).map { a.getJSONObject(it).run { Entry(getLong("t"), getDouble("r"), getDouble("l")) } }
    }.getOrDefault(emptyList())
    fun add(c: Context, rest: Double, low: Double) {
        val list = all(c).toMutableList()
        val now = System.currentTimeMillis()
        if (list.isNotEmpty() && now - list.last().t < 120_000) return   // BLE and server both deliver it
        list += Entry(now, rest, low)
        val keep = list.takeLast(90)
        val a = org.json.JSONArray()
        keep.forEach { a.put(org.json.JSONObject().put("t", it.t).put("r", it.rest).put("l", it.low)) }
        p(c).edit().putString("startlog", a.toString()).apply()
    }
    /** 2.4.239: a start recorded by another phone of the same car. */
    fun merge(c: Context, t: Long, rest: Double, low: Double) {
        val list = all(c)
        if (list.any { kotlin.math.abs(it.t - t) < 120_000 }) return
        val a = org.json.JSONArray()
        (list + Entry(t, rest, low)).sortedBy { it.t }.takeLast(90).forEach { a.put(org.json.JSONObject().put("t", it.t).put("r", it.rest).put("l", it.low)) }
        p(c).edit().putString("startlog", a.toString()).apply()
    }
}

/** 2.4.239: several saved places per car, shared with the iPhone. */
data class SavedPlace(val id: String, val name: String, val lat: Double, val lon: Double, val radius: Double = 300.0)

object SavedPlaces {
    fun load(c: Context, car: String): List<SavedPlace> {
        val p = CarAlerts.prefs(c, car)
        p.getString("places", null)?.let { text ->
            return runCatching {
                val a = JSONArray(text)
                (0 until a.length()).map { a.getJSONObject(it).run { SavedPlace(getString("id"), optString("n"), getDouble("la"), getDouble("lo"), optDouble("r", 300.0)) } }
            }.getOrDefault(emptyList())
        }
        // The single place saved by earlier versions becomes the first one.
        val lat = p.getString("zoneLat", null)?.toDoubleOrNull() ?: return emptyList()
        val lon = p.getString("zoneLon", null)?.toDoubleOrNull() ?: return emptyList()
        return listOf(SavedPlace("old", "المكان المحفوظ", lat, lon, p.getInt("zoneRadius", 300).toDouble()))
    }
    fun save(c: Context, car: String, list: List<SavedPlace>) {
        val a = JSONArray()
        list.forEach { a.put(JSONObject().put("id", it.id).put("n", it.name).put("la", it.lat).put("lo", it.lon).put("r", it.radius)) }
        CarAlerts.prefs(c, car).edit().putString("places", a.toString()).apply()
    }
}

/** 2.4.140: "the car stopped reporting" and the 11 pm lock reminder. */
object CarWatch {
    private var serverUpSince = 0L
    private var lastTickAt = 0L
    private var staleSent = false
    /** [stateAge]: ms since the last state from the car (BLE or server), -1 = none yet. */
    fun tick(c: Context, serverUp: Boolean, stateAge: Long, s: VehicleState) {
        val now = android.os.SystemClock.elapsedRealtime()
        // Ticks every 15 s. A longer gap means the phone had the app asleep:
        // start counting the 5 minutes online again before blaming the car.
        if (lastTickAt != 0L && now - lastTickAt > 45_000) serverUpSince = 0L
        lastTickAt = now
        serverUpSince = if (serverUp) (if (serverUpSince == 0L) now else serverUpSince) else 0L
        val en = CareText.en(c)
        if (stateAge < 0) return
        if (serverUpSince != 0L && now - serverUpSince >= 300_000 && stateAge >= 900_000) {
            if (!staleSent && CareText.flag(c, "notifyOffline", true)) {
                staleSent = true
                val m = stateAge / 60_000
                CareNotify.show(c, 7770, if (en) JourneyI18n.t("📡 Car not responding") else "📡 السيارة ما ترد",
                    if (en) JourneyI18n.t("The car unit has not reported for $m minutes. It may have lost power or signal.") else "القطعة ما ترسل من $m دقيقة. ممكن انقطعت الكهرباء عنها أو الشبكة.", urgent = true)
            }
        } else if (stateAge < 120_000 && staleSent) {
            staleSent = false
            CareNotify.show(c, 7770, if (en) JourneyI18n.t("✅ Car is back online") else "✅ السيارة رجعت ترد", if (en) JourneyI18n.t("The car unit is reporting again.") else "القطعة رجعت ترسل طبيعي.")
        }
        // Once a night at 11 pm: engine off and not locked.
        val cal = java.util.Calendar.getInstance()
        if (cal.get(java.util.Calendar.HOUR_OF_DAY) != 23 || stateAge >= 900_000) return
        val day = cal.get(java.util.Calendar.YEAR) * 1000 + cal.get(java.util.Calendar.DAY_OF_YEAR)
        val p = c.getSharedPreferences("journey.care", Context.MODE_PRIVATE)
        if (p.getInt("nightDay", 0) == day) return
        p.edit().putInt("nightDay", day).apply()
        if (!CareText.flag(c, "notifyLeave", true)) return
        val locked = if (s.canLockValid) s.canLocked else s.locked
        if (!locked && !s.engineRunning)
            CareNotify.show(c, 7771, if (en) JourneyI18n.t("🔓 Car not locked") else "🔓 السيارة مو مقفولة",
                if (en) JourneyI18n.t("It is 11 pm and the car is still unlocked.") else "صارت الساعة 11 بالليل والسيارة بعدها مو مقفولة.", actions = listOf("lock"))
    }
}

/** 2.4.133 parity: reminders after switching the car off. */
object LeaveReminder {
    private var stoppedAt = 0L
    private var wasRunning = false
    private val sent = HashSet<String>()
    private var openSince = 0L; private var lightSince = 0L; private var unlockedSince = 0L
    fun ingest(c: Context, s: VehicleState) {
        if (!s.online || !s.rpmValid) return
        val now = System.currentTimeMillis()
        if (s.engineRunning) { wasRunning = true; stoppedAt = 0; sent.clear(); openSince = 0; lightSince = 0; unlockedSince = 0; return }
        if (wasRunning) { wasRunning = false; stoppedAt = now }
        if (stoppedAt == 0L || !CareText.flag(c, "notifyLeave", true)) return
        val en = CareText.en(c)
        fun once(key: String, since: Long, wait: Long, ar: String, enText: String) {
            if (since > 0 && now - since >= wait && sent.add(key)) CareNotify.show(c, 7740 + key.length, "Sayarti IQ", if (en) enText else ar, actions = if (key == "lock") listOf("lock") else emptyList())
        }
        lightSince = if (s.lightsValid && s.headlightsOn) (if (lightSince == 0L) now else lightSince) else 0
        openSince = if (s.doorsValid && s.doorsOpen) (if (openSince == 0L) now else openSince) else 0
        unlockedSince = if (s.canLockValid && !s.canLocked) (if (unlockedSince == 0L) now else unlockedSince) else 0
        once("light", lightSince, 60_000, "الضوء بقى شغال والسيارة طافية.", "The lights are still on with the car off.")
        once("door", openSince, 120_000, "باب السيارة بقى مفتوح.", "A car door is still open.")
        once("lock", unlockedSince, 600_000, "السيارة بقت مو مقفولة.", "The car has been left unlocked.")
    }
}

/** Meaning of OBD fault codes (same list as the iPhone). */
object TroubleCodes {
    data class Entry(val code: String, val title: String, val advice: String, val severity: Int) // 0 info, 1 check, 2 urgent
    private class K(val ar: String, val en: String, val aAr: String, val aEn: String, val sev: Int)
    fun describe(en: Boolean, raw: String): Entry {
        val code = raw.trim().uppercase()
        known[code]?.let { return Entry(code, if (en) JourneyI18n.t(it.en) else it.ar, if (en) JourneyI18n.t(it.aEn) else it.aAr, it.sev) }
        if (code.startsWith("P030")) return Entry(code,
            if (en) JourneyI18n.t("Misfire in cylinder ${code.last()}") else "تقطيع (Misfire) بسلندر ${code.last()}",
            if (en) JourneyI18n.t("Check the plug and coil of that cylinder. Avoid long drives if the lamp flashes.") else "افحص البلكة والكويل لهذا السلندر. لا تسوق مسافات طويلة إذا اللمبة تفلش.", 2)
        // 2.4.245: the full list (assets/dtc.json, shared with the iPhone). P1
        // codes are the maker's own, so the Dodge list is only for Dodge, Chrysler or Jeep.
        val english = list?.optJSONObject("g")?.optString(code).orEmpty()
            .ifEmpty { if (chryslerCar()) list?.optJSONObject("dodge")?.optString(code).orEmpty() else "" }
        if (english.isNotEmpty()) {
            val own = list?.optJSONObject("ar")?.optJSONArray(code)
            val title = if (en) english else own?.optString(0) ?: "${system(false, code)} — $english"
            val advice = if (en) JourneyI18n.t("Have it checked to find the exact cause.")
                else own?.optString(1).orEmpty().ifEmpty { "اعرضه على الفحص حتى يحدد السبب بالضبط." }
            return Entry(code, title, advice, 1)
        }
        return Entry(code, system(en, code), if (en) JourneyI18n.t("General code. Have it checked to find the exact cause.") else "كود عام. اعرضه على الفحص حتى يحدد السبب بالضبط.", 1)
    }
    /** Set by the view model: the assets and the selected car. */
    var app: android.content.Context? = null
    var device: () -> String = { "" }
    private val list: org.json.JSONObject? by lazy {
        app?.let { c -> runCatching { org.json.JSONObject(c.assets.open("dtc.json").bufferedReader().use { it.readText() }) }.getOrNull() }
    }
    private fun chryslerCar(): Boolean {
        val c = app ?: return false
        val id = device()
        if (CarList.hasJourneyPhoto(id)) return true
        val make = CarList.load(c).firstOrNull { it.device == id }?.make?.lowercase().orEmpty()
        return listOf("dodge", "chrysler", "jeep").any { it in make }
    }
    private fun system(en: Boolean, code: String): String {
        if (code.length != 5) return if (en) JourneyI18n.t("Unknown code") else "كود غير معروف"
        val maker = code[1] != '0' && code[1] != '2'
        val mt = if (!maker) "" else if (en) JourneyI18n.t(" (manufacturer)") else " (خاص بالشركة)"
        when (code[0]) {
            'B' -> return (if (en) JourneyI18n.t("Body fault (doors, seats, airbags…)") else "عطل بالبدي (أبواب، كراسي، أكياس هواء…)") + mt
            'C' -> return (if (en) JourneyI18n.t("Chassis fault (ABS, steering, suspension…)") else "عطل بالشاصي (ABS، ستيرن، تعليق…)") + mt
            'U' -> return (if (en) JourneyI18n.t("Communication fault between vehicle modules") else "عطل اتصال بين كمبيوترات السيارة") + mt
        }
        val sys = when (code[2]) {
            '0', '1' -> if (en) JourneyI18n.t("Fuel and air metering") else "قياس الهواء والوقود"
            '2' -> if (en) JourneyI18n.t("Fuel injector circuit") else "دائرة البخاخات والوقود"
            '3' -> if (en) JourneyI18n.t("Ignition or timing") else "الإشعال أو التوقيت"
            '4' -> if (en) JourneyI18n.t("Emission controls") else "نظام العوادم والانبعاثات"
            '5' -> if (en) JourneyI18n.t("Speed and idle control") else "السرعة والسلانسي (Idle)"
            '6' -> if (en) JourneyI18n.t("Engine computer and circuits") else "كمبيوتر المحرك ودوائره"
            '7', '8', '9' -> if (en) JourneyI18n.t("Transmission") else "الگير (ناقل الحركة)"
            else -> if (en) JourneyI18n.t("Engine") else "المحرك"
        }
        return (if (en) JourneyI18n.t("Fault in: ") else "عطل بنظام: ") + sys + mt
    }
    private val known: Map<String, K> = mapOf(
        "P0016" to K("توقيت الكرنك والكام غير متطابق", "Crank/cam position correlation", "غالباً سلسلة التايمن أو حساس الكام. افحصها قريباً.", "Often the timing chain or cam sensor. Check soon.", 2),
        "P0101" to K("حساس الهواء MAF قراءته غير منطقية", "MAF sensor range/performance", "نظف أو بدّل حساس MAF وافحص فلتر الهواء.", "Clean or replace the MAF sensor and check the air filter.", 1),
        "P0106" to K("حساس الضغط MAP قراءته غير منطقية", "MAP sensor range/performance", "افحص حساس MAP وخراطيم الفاكيوم.", "Check the MAP sensor and vacuum hoses.", 1),
        "P0107" to K("حساس MAP فولتيته واطية", "MAP sensor low input", "افحص فيشة وأسلاك حساس MAP.", "Check the MAP sensor plug and wiring.", 1),
        "P0108" to K("حساس MAP فولتيته عالية", "MAP sensor high input", "افحص فيشة وأسلاك حساس MAP.", "Check the MAP sensor plug and wiring.", 1),
        "P0112" to K("حساس حرارة الهواء الداخل قراءته واطية", "Intake air temp sensor low", "افحص الحساس وأسلاكه.", "Check the sensor and its wiring.", 0),
        "P0113" to K("حساس حرارة الهواء الداخل قراءته عالية", "Intake air temp sensor high", "غالباً فيشة مفصولة أو الحساس عاطل.", "Usually an unplugged connector or a bad sensor.", 0),
        "P0117" to K("حساس حرارة الماي قراءته واطية", "Coolant temp sensor low", "افحص حساس حرارة الماي وأسلاكه.", "Check the coolant temp sensor and wiring.", 1),
        "P0118" to K("حساس حرارة الماي قراءته عالية", "Coolant temp sensor high", "افحص حساس حرارة الماي وأسلاكه.", "Check the coolant temp sensor and wiring.", 1),
        "P0122" to K("حساس دعسة البانزين (TPS) واطي", "Throttle position sensor low", "افحص بوابة الهواء وحساسها.", "Check the throttle body and its sensor.", 1),
        "P0123" to K("حساس دعسة البانزين (TPS) عالي", "Throttle position sensor high", "افحص بوابة الهواء وحساسها.", "Check the throttle body and its sensor.", 1),
        "P0128" to K("المحرك ما يوصل حرارته الطبيعية", "Coolant below thermostat temperature", "غالباً الثرموستات مفتوح وعاطل. بدّله.", "Usually a stuck-open thermostat. Replace it.", 1),
        "P0133" to K("حساس الأوكسجين بطيء", "O2 sensor slow response", "بدّل حساس الأوكسجين الأمامي.", "Replace the upstream O2 sensor.", 1),
        "P0135" to K("سخان حساس الأوكسجين الأمامي عاطل", "O2 sensor heater circuit (bank 1 sensor 1)", "بدّل حساس الأوكسجين الأمامي أو افحص فيوزه.", "Replace the upstream O2 sensor or check its fuse.", 1),
        "P0141" to K("سخان حساس الأوكسجين الخلفي عاطل", "O2 sensor heater circuit (bank 1 sensor 2)", "بدّل حساس الأوكسجين الخلفي.", "Replace the downstream O2 sensor.", 1),
        "P0171" to K("الخلطة فقيرة (هواء زايد)", "System too lean (bank 1)", "افحص تهريب الفاكيوم، فلتر البانزين، والبخاخات.", "Check for vacuum leaks, the fuel filter and injectors.", 1),
        "P0172" to K("الخلطة غنية (بانزين زايد)", "System too rich (bank 1)", "افحص البخاخات وحساس الهواء وضغط البانزين.", "Check injectors, the air sensor and fuel pressure.", 1),
        "P0174" to K("الخلطة فقيرة (الجهة الثانية)", "System too lean (bank 2)", "افحص تهريب الفاكيوم وضغط البانزين.", "Check for vacuum leaks and fuel pressure.", 1),
        "P0300" to K("تقطيع عشوائي بأكثر من سلندر", "Random/multiple cylinder misfire", "افحص البلكات والكويلات والبانزين. لا تضغط على المحرك.", "Check plugs, coils and fuel. Go easy on the engine.", 2),
        "P0325" to K("حساس الطرق (Knock) عاطل", "Knock sensor circuit", "افحص حساس الطرق وأسلاكه.", "Check the knock sensor and wiring.", 1),
        "P0335" to K("حساس الكرنك عاطل", "Crankshaft position sensor circuit", "بدّله قريباً، ممكن السيارة تطفي أو ما تشتغل.", "Replace soon: the engine may stall or not start.", 2),
        "P0340" to K("حساس الكام عاطل", "Camshaft position sensor circuit", "بدّله قريباً، ممكن السيارة ما تشتغل.", "Replace soon: the engine may not start.", 2),
        "P0401" to K("تدفق EGR قليل", "EGR flow insufficient", "نظف أو بدّل صمام EGR.", "Clean or replace the EGR valve.", 1),
        "P0420" to K("كفاءة الدبة (الكتلايزر) واطية", "Catalyst efficiency below threshold", "غالباً الدبة ضعفت أو حساس الأوكسجين الخلفي. مو عاجل.", "Usually a worn catalyst or rear O2 sensor. Not urgent.", 0),
        "P0430" to K("كفاءة الدبة واطية (الجهة الثانية)", "Catalyst efficiency below threshold (bank 2)", "غالباً الدبة ضعفت. مو عاجل.", "Usually a worn catalyst. Not urgent.", 0),
        "P0440" to K("عطل بنظام أبخرة البانزين EVAP", "EVAP system malfunction", "ابدأ بفحص غطاء الخزان وتأكد مسدود زين.", "Start by checking that the fuel cap is tight.", 0),
        "P0441" to K("تدفق أبخرة البانزين غير صحيح", "EVAP incorrect purge flow", "افحص صمام الـ Purge.", "Check the purge valve.", 0),
        "P0442" to K("تهريب صغير بأبخرة البانزين", "EVAP small leak detected", "تأكد من غطاء الخزان، وبعدين افحص خراطيم EVAP.", "Check the fuel cap, then the EVAP hoses.", 0),
        "P0455" to K("تهريب كبير بأبخرة البانزين", "EVAP large leak detected", "غالباً غطاء الخزان مفتوح أو تالف.", "Usually a loose or damaged fuel cap.", 0),
        "P0456" to K("تهريب صغير جداً بأبخرة البانزين", "EVAP very small leak", "شائع بالجورني. افحص غطاء الخزان وصمام الـ Purge.", "Common on the Journey. Check the fuel cap and purge valve.", 0),
        "P0457" to K("غطاء خزان البانزين مفتوح", "EVAP leak: fuel cap loose/off", "سد غطاء الخزان زين، والكود يروح بعد كم رحلة.", "Tighten the fuel cap; the code clears after a few drives.", 0),
        "P0480" to K("دائرة مروحة التبريد عاطلة", "Cooling fan relay circuit", "افحص المروحة وريليها. انتبه للحرارة.", "Check the fan and relay. Watch the temperature.", 2),
        "P0500" to K("حساس السرعة عاطل", "Vehicle speed sensor", "افحص حساس السرعة وأسلاكه.", "Check the speed sensor and wiring.", 1),
        "P0505" to K("نظام السلانسي (Idle) غير طبيعي", "Idle control system", "نظف بوابة الهواء.", "Clean the throttle body.", 1),
        "P0506" to K("السلانسي أقل من الطبيعي", "Idle RPM lower than expected", "نظف بوابة الهواء وافحص تهريب الفاكيوم.", "Clean the throttle body and check for vacuum leaks.", 1),
        "P0507" to K("السلانسي أعلى من الطبيعي", "Idle RPM higher than expected", "افحص تهريب الهواء ونظف بوابة الهواء.", "Check for air leaks and clean the throttle body.", 1),
        "P0562" to K("فولتية الكهرباء واطية", "System voltage low", "افحص البطارية والدينمو.", "Check the battery and alternator.", 2),
        "P0563" to K("فولتية الكهرباء عالية", "System voltage high", "افحص منظم الدينمو.", "Check the alternator regulator.", 2),
        "P0601" to K("ذاكرة كمبيوتر المحرك عاطلة", "ECM memory checksum error", "يحتاج فحص كمبيوتر المحرك.", "The engine computer needs checking.", 2),
        "P0622" to K("دائرة الدينمو عاطلة", "Generator field control circuit", "افحص الدينمو وفيشته. ممكن البطارية تفرغ.", "Check the alternator and its plug. The battery may drain.", 2),
        "P0627" to K("دائرة ماطور البانزين عاطلة", "Fuel pump control circuit", "افحص ريلي وفيوز ماطور البانزين.", "Check the fuel pump relay and fuse.", 2),
        "P0700" to K("عطل بالگير (كمبيوتر الگير سجل كود)", "Transmission control system fault", "اقرا أكواد كمبيوتر الگير بفحص كامل.", "Read the transmission module codes with a full scan.", 1),
        "P0730" to K("نسبة الگير غير صحيحة", "Incorrect gear ratio", "افحص زيت الگير ومستواه.", "Check the transmission fluid level and condition.", 2),
        "P0740" to K("دائرة القفل (Torque Converter) عاطلة", "Torque converter clutch circuit", "افحص زيت الگير والسولنويد.", "Check the transmission fluid and solenoid.", 1),
        "P0841" to K("حساس ضغط زيت الگير", "Transmission fluid pressure sensor", "افحص مستوى زيت الگير.", "Check the transmission fluid level.", 1),
        "P0868" to K("ضغط زيت الگير واطي", "Transmission fluid pressure low", "افحص مستوى زيت الگير فوراً.", "Check the transmission fluid level now.", 2),
        "P1281" to K("المحرك بارد لفترة طويلة", "Engine cold too long", "غالباً الثرموستات. بدّله.", "Usually the thermostat. Replace it.", 1),
        "P1684" to K("انقطعت كهرباء البطارية عن الكمبيوتر", "Battery disconnected", "طبيعي بعد فصل البطارية. امسحه.", "Normal after the battery was disconnected. Clear it.", 0),
        "P2096" to K("الخلطة فقيرة بعد الدبة", "Post-catalyst fuel trim too lean", "افحص تهريب الإكزوز وحساس الأوكسجين.", "Check for exhaust leaks and the O2 sensor.", 0),
        "P2101" to K("ماطور بوابة الهواء الإلكترونية عاطل", "Throttle actuator control motor", "نظف أو بدّل بوابة الهواء.", "Clean or replace the throttle body.", 2),
        "P2135" to K("حساسات دعسة البانزين متعارضة", "Throttle position sensor correlation", "افحص بوابة الهواء وحساس الدعسة.", "Check the throttle body and pedal sensor.", 2),
        "P2181" to K("أداء نظام التبريد غير طبيعي", "Cooling system performance", "افحص الثرموستات ومستوى الماي.", "Check the thermostat and coolant level.", 1),
        "U0100" to K("انقطع الاتصال بكمبيوتر المحرك", "Lost communication with ECM", "افحص البطارية والأرضيات وفيشة الكمبيوتر.", "Check the battery, grounds and ECM plug.", 2),
        "U0101" to K("انقطع الاتصال بكمبيوتر الگير", "Lost communication with TCM", "افحص فيشة وفيوز كمبيوتر الگير.", "Check the TCM plug and fuse.", 1),
        "U0121" to K("انقطع الاتصال بكمبيوتر ABS", "Lost communication with ABS", "افحص فيوز وفيشة الـ ABS.", "Check the ABS fuse and plug.", 1),
        "U0140" to K("انقطع الاتصال بكمبيوتر البدي BCM", "Lost communication with BCM", "افحص البطارية وفيوزات الـ BCM.", "Check the battery and BCM fuses.", 1),
        "U0155" to K("انقطع الاتصال بالعدادات", "Lost communication with instrument cluster", "افحص فيشة العدادات.", "Check the instrument cluster plug.", 1),
    )
}
