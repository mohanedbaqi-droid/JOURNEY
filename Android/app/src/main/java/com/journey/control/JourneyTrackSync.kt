package com.journey.control

import android.content.Context
import android.util.Base64
import org.json.JSONObject
import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * 2.4.277: the main board records the path itself (16 bytes a point) and sends
 * what is asked for on journey/<id>/track/chunk, as it does for the iPhone.
 */
object TrackSync {
    private var id = ""
    private var car = ""
    private var askedAt = 0L
    private var fullFor = ""
    private val buffer = ArrayList<ByteArray>()

    private fun prefs(c: Context) = c.getSharedPreferences("journey.track", Context.MODE_PRIVATE)

    /** [send] publishes the request and gives back its id, or null if it could not. */
    fun request(c: Context, device: String, send: (JSONObject) -> String?, after: Long? = null) {
        val now = System.currentTimeMillis()
        if (device.isBlank() || (after == null && car == device && id.isNotEmpty() && now - askedAt < 45_000)) return
        val last = prefs(c).getLong("last.$device", 0L)
        val week = now / 1000 - 7 * 86_400
        // The first request after a start re-reads two days, to fill old holes.
        val since = (after ?: if (fullFor != device) minOf(last, now / 1000 - 2 * 86_400) else last - 600).coerceAtLeast(week)
        val sent = send(JSONObject().put("since", since)) ?: return
        id = sent; car = device; askedAt = now; fullFor = device
        buffer.clear()
    }

    fun receive(c: Context, device: String, payload: String, send: (JSONObject) -> String?) {
        val j = JSONObject(payload)
        if (device != car || id.isEmpty() || j.optString("id") != id) return
        askedAt = System.currentTimeMillis()
        if (j.has("tr")) { buffer.add(Base64.decode(j.getString("tr"), Base64.DEFAULT)); return }
        if (!j.optBoolean("done")) return
        var count = 0
        var first = Long.MAX_VALUE
        var last = 0L
        val moving = ArrayList<HistPoint>()
        for (bytes in buffer) {
            val b = ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN)
            while (b.remaining() >= 16) {
                val t = b.int.toLong() and 0xFFFFFFFFL
                val lat = b.int / 1e6
                val lon = b.int / 1e6
                val kph = b.get().toInt() and 0xFF
                b.get()
                val flags = b.short.toInt()
                count++
                if (t <= 1_700_000_000L || (lat == 0.0 && lon == 0.0)) continue
                first = minOf(first, t); last = maxOf(last, t)
                // Bits 1-7 = peak rpm / 100, bits 8-15 = coolant + 40 (0 = unknown).
                val temp = (flags shr 8) and 0xFF
                if (flags and 1 != 0 || kph >= 5) moving.add(HistPoint(t * 1000, lat, lon, kph, ((flags shr 1) and 0x7F) * 100, if (temp > 0) temp - 40 else 0))
            }
        }
        buffer.clear()
        id = ""
        if (last == 0L || JourneyHistory.car != device) return
        JourneyHistory.merge(c, first * 1000, last * 1000, moving)
        // The mark moves only when every point the board counted really arrived.
        if (count >= j.optInt("n", count)) prefs(c).edit().putLong("last.$device", last).apply()
        if (j.optBoolean("more")) request(c, device, send, last)
    }
}
