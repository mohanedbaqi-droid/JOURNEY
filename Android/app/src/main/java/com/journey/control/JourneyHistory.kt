package com.journey.control

import android.content.Context
import kotlin.math.asin
import kotlin.math.cos
import kotlin.math.pow
import kotlin.math.sin
import kotlin.math.sqrt

/** One recorded GPS position (wall-clock milliseconds). */
data class HistPoint(val t: Long, val lat: Double, val lon: Double)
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

    private fun prefs(c: Context) = c.getSharedPreferences("journey.history", Context.MODE_PRIVATE)

    fun load(c: Context): List<HistPoint> =
        prefs(c).getString(KEY, "").orEmpty().split(';').mapNotNull {
            val p = it.split(',')
            if (p.size != 3) null
            else runCatching { HistPoint(p[0].toLong(), p[1].toDouble(), p[2].toDouble()) }.getOrNull()
        }

    fun record(c: Context, lat: Double, lon: Double, now: Long = System.currentTimeMillis()) {
        if (lat == 0.0 && lon == 0.0) return
        val pts = load(c).filter { now - it.t <= WEEK_MS }.toMutableList()
        val last = pts.lastOrNull()
        if (last != null && meters(last.lat, last.lon, lat, lon) < 15.0) return
        pts.add(HistPoint(now, lat, lon))
        prefs(c).edit().putString(KEY, pts.takeLast(5000).joinToString(";") { "${it.t},${it.lat},${it.lon}" }).apply()
    }

    fun clear(c: Context) = prefs(c).edit().remove(KEY).apply()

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
