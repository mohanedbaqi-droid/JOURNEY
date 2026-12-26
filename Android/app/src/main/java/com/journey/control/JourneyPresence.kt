package com.journey.control

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import androidx.compose.runtime.mutableStateOf
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL

/** 2.4.167, same rule as the iPhone: an item appears after its first reading and
 *  then stays, with its last value, even while OBD or CAN is off. */
object CarPresence {
    private fun p(c: Context) = c.getSharedPreferences("journey.presence." +
        (c.getSharedPreferences("journey", Context.MODE_PRIVATE).getString("mqtt.deviceID", "") ?: ""), Context.MODE_PRIVATE)
    fun note(c: Context, s: VehicleState) {
        if (!s.online) return
        val prefs = p(c)
        val e = prefs.edit()
        fun has(k: String) { if (!prefs.getBoolean("has.$k", false)) e.putBoolean("has.$k", true) }
        if (s.tirePsi.size == 4 && s.tirePsi.any { it > 0 }) e.putString("tires", JSONArray(s.tirePsi).toString())
        s.outsideTemp?.let { e.putInt("outside", it) }
        s.cabinTemp?.let { e.putFloat("cabin", it.toFloat()) }
        if (s.rpmValid) has("rpm")
        if (s.speedValid) has("speed")
        if (s.coolantValid) { has("coolant"); e.putInt("coolant.value", s.coolant) }
        if (s.fuelValid) { has("fuel"); e.putInt("fuel.value", s.fuel) }
        if (s.gearValid && s.gear.isNotBlank()) { has("gear"); e.putString("gear.value", s.gear) }
        if (s.battery > 0) e.putFloat("volts.value", s.battery.toFloat())
        e.apply()
    }
    fun has(c: Context, k: String) = p(c).getBoolean("has.$k", false)
    fun fuel(c: Context): Int? = if (p(c).contains("fuel.value")) p(c).getInt("fuel.value", 0) else null
    // 2.4.208 parity: the last real reading stays on screen; nil until reported once.
    fun coolant(c: Context, s: VehicleState): Int? = if (s.online && s.coolantValid) s.coolant else if (p(c).contains("coolant.value")) p(c).getInt("coolant.value", 0) else null
    fun gear(c: Context, s: VehicleState): String? = if (s.online && s.gearValid && s.gear.isNotBlank()) s.gear else p(c).getString("gear.value", null)
    fun volts(c: Context, s: VehicleState): Double? = if (s.battery > 0) s.battery else if (p(c).contains("volts.value")) p(c).getFloat("volts.value", 0f).toDouble() else null
    fun outside(c: Context, s: VehicleState): Int? = s.outsideTemp ?: if (p(c).contains("outside")) p(c).getInt("outside", 0) else null
    fun cabin(c: Context, s: VehicleState): Double? = s.cabinTemp ?: if (p(c).contains("cabin")) p(c).getFloat("cabin", 0f).toDouble() else null
    /** FL, FR, RL, RR; null for a wheel that was never read. */
    fun tires(c: Context, s: VehicleState): List<Double?> {
        val saved = runCatching { JSONArray(p(c).getString("tires", "[]")).let { a -> (0 until a.length()).map { a.getDouble(it) } } }.getOrDefault(emptyList())
        val live = s.tirePsi.takeIf { it.size == 4 && it.any { v -> v > 0 } } ?: saved
        return if (live.size == 4) live.map { it.takeIf { v -> v > 0 } } else listOf(null, null, null, null)
    }
}

/** Weather temperature at the car's position (same free source as the iPhone). */
object CarWeather {
    val temperature = mutableStateOf<Double?>(null)
    private var fetchedAt = 0L
    private var busy = false
    fun refresh(latitude: Double, longitude: Double) {
        if (busy || (Math.abs(latitude) < 0.01 && Math.abs(longitude) < 0.01)) return
        val now = SystemClock.elapsedRealtime()
        if (fetchedAt != 0L && now - fetchedAt < 900_000) return
        busy = true
        val lat = Math.round(latitude * 100) / 100.0
        val lon = Math.round(longitude * 100) / 100.0
        Thread {
            val t = runCatching {
                val c = URL("https://api.open-meteo.com/v1/forecast?latitude=$lat&longitude=$lon&current=temperature_2m").openConnection() as HttpURLConnection
                c.connectTimeout = 10000; c.readTimeout = 10000
                try { JSONObject(c.inputStream.bufferedReader().readText()).getJSONObject("current").getDouble("temperature_2m") }
                finally { c.disconnect() }
            }.getOrNull()
            Handler(Looper.getMainLooper()).post {
                busy = false
                if (t != null) { temperature.value = t; fetchedAt = SystemClock.elapsedRealtime() }
            }
        }.start()
    }
}
