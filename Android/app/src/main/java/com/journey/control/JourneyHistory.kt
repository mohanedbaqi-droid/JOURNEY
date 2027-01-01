package com.journey.control

import android.content.Context
import kotlin.math.asin
import kotlin.math.cos
import kotlin.math.pow
import kotlin.math.sin
import kotlin.math.sqrt

/** One recorded GPS position (wall-clock milliseconds). */
/** Speed km/h, peak engine RPM and coolant °C; 0 = not known. */
data class HistPoint(val t: Long, val lat: Double, val lon: Double, val kph: Int = 0, val rpm: Int = 0, val temp: Int = 0)
data class HistTrip(val start: HistPoint, val end: HistPoint, val km: Double, val points: List<HistPoint>)
data class HistStop(val at: HistPoint, val from: Long, val to: Long)

/**
 * Local 7-day GPS history, like the iPhone's JourneyLocalHistory: points are
 * kept only while the app runs, so recording may stop when the app is closed.
 * A point is stored only after the car moved 15 m, so a parked car leaves a
 * time gap; a gap over 10 minutes ends a trip and becomes a stop.
 */
object JourneyHistory {
    private const val KEY = "points"
    private const val WEEK_MS = 7L * 24 * 3600 * 1000
    private const val TRIP_GAP_MS = 10 * 60_000L
    private const val STOP_MIN_MS = 5 * 60_000L

    private const val MAX_POINTS = 20_000

    private fun prefs(c: Context) = c.getSharedPreferences("journey.history", Context.MODE_PRIVATE)

    /** 2.4.277: the car on screen; each car keeps its own path. */
    var car: String = ""
        set(value) { if (value != field) { flush(); field = value; cache = null; revision.intValue++ } }
    /** Bumped when the list changes, so the map and the trips redraw. */
    val revision = androidx.compose.runtime.mutableIntStateOf(0)
    private var cache: MutableList<HistPoint>? = null
    private var app: Context? = null
    private var dirty = false
    private var savedAt = 0L

    private fun key() = if (car.isBlank()) KEY else "$KEY.$car"

    private fun parse(text: String) = text.split(';').mapNotNull {
        val p = it.split(',')
        if (p.size != 3 && p.size != 6) null
        else runCatching {
            HistPoint(p[0].toLong(), p[1].toDouble(), p[2].toDouble(), p.getOrNull(3)?.toInt() ?: 0,
                p.getOrNull(4)?.toInt() ?: 0, p.getOrNull(5)?.toInt() ?: 0)
        }.getOrNull()
    }

    private fun points(c: Context): MutableList<HistPoint> {
        cache?.let { return it }
        app = c.applicationContext
        val p = prefs(c)
        // The list saved before cars had their own goes to the first car opened.
        if (car.isNotBlank() && !p.contains(key()) && p.contains(KEY))
            p.edit().putString(key(), p.getString(KEY, "")).remove(KEY).apply()
        return parse(p.getString(key(), "").orEmpty()).toMutableList().also { cache = it }
    }

    fun load(c: Context): List<HistPoint> = points(c).toList()

    /** Writes what is still only in memory. */
    fun flush() {
        val c = app ?: return
        val pts = cache ?: return
        if (!dirty) return
        dirty = false
        savedAt = System.currentTimeMillis()
        prefs(c).edit().putString(key(), pts.joinToString(";") { "${it.t},${it.lat},${it.lon},${it.kph},${it.rpm},${it.temp}" }).apply()
    }

    private fun trim(pts: MutableList<HistPoint>, now: Long) {
        pts.removeAll { now - it.t > WEEK_MS }
        if (pts.size > MAX_POINTS) pts.subList(0, pts.size - MAX_POINTS).clear()
    }

    /** RPM peaks between stored points would be lost by the thinning. */
    private var peak = 0

    fun record(c: Context, lat: Double, lon: Double, now: Long = System.currentTimeMillis(), kph: Int = 0, rpm: Int = 0, temp: Int = 0) {
        if (lat == 0.0 && lon == 0.0) return
        peak = maxOf(peak, rpm)
        val pts = points(c)
        val last = pts.lastOrNull()
        if (last != null && meters(last.lat, last.lon, lat, lon) < 15.0) return
        pts.add(HistPoint(now, lat, lon, kph, peak, temp))
        peak = 0
        trim(pts, now)
        dirty = true
        if (now - savedAt > 15_000) flush()
        revision.intValue++
    }

    /**
     * Points the board recorded, also while no app was open. Between [from] and
     * [to] they replace what the phone had. Only the moving ones are given: a
     * parked car must leave a time gap, or two trips would join into one.
     */
    fun merge(c: Context, from: Long, to: Long, moving: List<HistPoint>) {
        val now = System.currentTimeMillis()
        val pts = points(c)
        val kept = mutableListOf<HistPoint>()
        for (p in moving.sortedBy { it.t }) {
            val l = kept.lastOrNull()
            if (l == null || meters(l.lat, l.lon, p.lat, p.lon) >= 15.0) kept.add(p)
        }
        // A live reading the board did not record stays with the nearest point.
        val old = pts.filter { it.t in from..to && (it.rpm > 0 || it.temp != 0) }
        var i = 0
        val filled = kept.map { p ->
            while (i + 1 < old.size && kotlin.math.abs(old[i + 1].t - p.t) <= kotlin.math.abs(old[i].t - p.t)) i++
            val o = old.getOrNull(i)?.takeIf { kotlin.math.abs(it.t - p.t) <= 10_000 } ?: return@map p
            p.copy(rpm = maxOf(p.rpm, o.rpm), temp = if (p.temp != 0) p.temp else o.temp)
        }
        pts.removeAll { it.t in from..to }
        pts.addAll(filled)
        pts.sortBy { it.t }
        trim(pts, now)
        dirty = true
        flush()
        revision.intValue++
    }

    fun clear(c: Context) {
        cache = mutableListOf()
        dirty = false
        prefs(c).edit().remove(key()).apply()
        revision.intValue++
    }

    fun meters(a: Double, b: Double, c: Double, d: Double): Double {
        val dLat = Math.toRadians(c - a)
        val dLon = Math.toRadians(d - b)
        val h = sin(dLat / 2).pow(2) + cos(Math.toRadians(a)) * cos(Math.toRadians(c)) * sin(dLon / 2).pow(2)
        return 2 * 6371000.0 * asin(sqrt(h))
    }

    /** Trips, newest first. */
    fun trips(pts: List<HistPoint>): List<HistTrip> {
        val out = mutableListOf<HistTrip>()
        var seg = mutableListOf<HistPoint>()
        fun close() {
            if (seg.size >= 2) {
                var m = 0.0
                for (i in 1 until seg.size) m += meters(seg[i - 1].lat, seg[i - 1].lon, seg[i].lat, seg[i].lon)
                if (m >= 200.0) out.add(HistTrip(seg.first(), seg.last(), m / 1000.0, seg.toList()))
            }
            seg = mutableListOf()
        }
        for (p in pts) {
            val l = seg.lastOrNull()
            if (l != null && p.t - l.t > TRIP_GAP_MS) close()
            seg.add(p)
        }
        close()
        return out.reversed()
    }

    /** Stops between trips (newest first) that lasted at least 5 minutes. */
    fun stops(tripsNewestFirst: List<HistTrip>): List<HistStop> {
        val asc = tripsNewestFirst.reversed()
        val out = mutableListOf<HistStop>()
        for (i in 1 until asc.size) {
            val a = asc[i - 1].end
            val b = asc[i].start
            if (b.t - a.t >= STOP_MIN_MS) out.add(HistStop(a, a.t, b.t))
        }
        return out.reversed()
    }
}
