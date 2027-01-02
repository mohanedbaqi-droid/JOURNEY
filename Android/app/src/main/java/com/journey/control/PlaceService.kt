package com.journey.control

import android.content.Context
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder

/** 2.4.278: place search and driving routes from Geoapify, as on the iPhone. */
data class MapPlace(val name: String, val detail: String, val lat: Double, val lon: Double)
data class RouteStep(val text: String, val from: Int)
data class NavRoute(val points: List<Pair<Double, Double>>, val meters: Double, val seconds: Double, val steps: List<RouteStep>) {
    /** The nearest point of the route to a position and how far away it is. */
    fun nearest(lat: Double, lon: Double): Pair<Int, Double> {
        var best = 0
        var meters = Double.MAX_VALUE
        points.forEachIndexed { i, p ->
            val d = JourneyHistory.meters(lat, lon, p.first, p.second)
            if (d < meters) { meters = d; best = i }
        }
        return best to meters
    }

    /** The next turn ahead and the road distance to it. */
    fun next(lat: Double, lon: Double): Triple<String, Double, Int>? {
        val at = nearest(lat, lon).first
        val step = steps.firstOrNull { it.from > at } ?: return null
        var length = 0.0
        for (i in at until minOf(step.from, points.size - 1))
            length += JourneyHistory.meters(points[i].first, points[i].second, points[i + 1].first, points[i + 1].second)
        return Triple(step.text, length, step.from)
    }

    /** The compass direction of the route where the driver is. */
    fun heading(lat: Double, lon: Double): Double {
        if (points.size < 2) return 0.0
        val i = minOf(nearest(lat, lon).first, points.size - 2)
        val a = points[i]
        val b = points[i + 1]
        val east = (b.second - a.second) * Math.cos(Math.toRadians(a.first))
        return (Math.toDegrees(Math.atan2(east, b.first - a.first)) + 360) % 360
    }
}

object PlaceService {
    private fun words(ar: String, en: String) = JourneyI18n.current.let { if (it == "ar") ar else JourneyI18n.tr(it, en) }

    private fun prefs(c: Context) = c.getSharedPreferences("journey.places", Context.MODE_PRIVATE)

    /** Built in from the GEOAPIFY_KEY secret, or pasted by the owner. */
    fun key(c: Context): String = BuildConfig.GEOAPIFY_KEY.ifBlank { prefs(c).getString("key", "").orEmpty() }
    fun setKey(c: Context, value: String) = prefs(c).edit().putString("key", value.trim()).apply()

    fun saved(c: Context): List<MapPlace> = runCatching {
        val a = JSONArray(prefs(c).getString("saved", "[]"))
        (0 until a.length()).map { i -> a.getJSONObject(i).let { MapPlace(it.getString("n"), it.getString("d"), it.getDouble("la"), it.getDouble("lo")) } }
    }.getOrDefault(emptyList())

    fun save(c: Context, places: List<MapPlace>) {
        val a = JSONArray()
        places.forEach { a.put(JSONObject().put("n", it.name).put("d", it.detail).put("la", it.lat).put("lo", it.lon)) }
        prefs(c).edit().putString("saved", a.toString()).apply()
    }

    private suspend fun get(c: Context, path: String, query: Map<String, String>): JSONObject? = withContext(Dispatchers.IO) {
        runCatching {
            val text = (query + ("apiKey" to key(c))).entries.joinToString("&") { "${it.key}=${URLEncoder.encode(it.value, "UTF-8")}" }
            val link = URL("https://api.geoapify.com/v1/$path?$text").openConnection() as HttpURLConnection
            link.connectTimeout = 10_000
            link.readTimeout = 15_000
            try {
                if (link.responseCode != 200) null else JSONObject(link.inputStream.bufferedReader().readText())
            } finally { link.disconnect() }
        }.getOrNull()
    }

    /** Null when the service could not be reached or refused the key. */
    /** Every source in one list, closest first, each with its distance; the same
     *  place from two sources shows once. */
    fun nearestFirst(found: List<MapPlace>, near: Pair<Double, Double>?): List<MapPlace> {
        val kept = mutableListOf<MapPlace>()
        found.forEach { p ->
            if (kept.none { it.name.equals(p.name, ignoreCase = true) && JourneyHistory.meters(it.lat, it.lon, p.lat, p.lon) < 50 }) kept.add(p)
        }
        if (near == null) return kept
        return kept.map { it to JourneyHistory.meters(near.first, near.second, it.lat, it.lon) }.sortedBy { it.second }
            .map { (p, away) -> if (" • " in p.detail) p else p.copy(detail = p.detail + " • " + distanceText(away)) }
    }

    suspend fun search(c: Context, text: String, near: Pair<Double, Double>?): List<MapPlace>? {
        val query = mutableMapOf("text" to text, "limit" to "10", "filter" to "countrycode:iq", "lang" to "ar")
        near?.let { query["bias"] = "proximity:${it.second},${it.first}" }
        val features = get(c, "geocode/autocomplete", query)?.optJSONArray("features") ?: return null
        return (0 until features.length()).mapNotNull { i ->
            val p = features.getJSONObject(i).optJSONObject("properties") ?: return@mapNotNull null
            if (!p.has("lat") || !p.has("lon")) return@mapNotNull null
            val full = p.optString("formatted")
            MapPlace(p.optString("address_line1").ifBlank { full }, p.optString("address_line2").ifBlank { full }, p.getDouble("lat"), p.getDouble("lon"))
        }
    }

    /** The service when it answers, otherwise the downloaded map. */
    suspend fun route(c: Context, from: Pair<Double, Double>, to: Pair<Double, Double>, walking: Boolean = false): NavRoute? {
        OfflineMaps.load(c)
        if (OfflineMaps.online && key(c).isNotBlank()) onlineRoute(c, from, to, walking)?.let { return it }
        return OfflineMaps.route(from, to, walking)
    }

    private suspend fun onlineRoute(c: Context, from: Pair<Double, Double>, to: Pair<Double, Double>, walking: Boolean): NavRoute? {
        val query = mapOf("waypoints" to "${from.first},${from.second}|${to.first},${to.second}", "mode" to if (walking) "walk" else "drive")
        val answer = get(c, "routing", query + ("details" to "instruction_details")) ?: return null
        val feature = answer.optJSONArray("features")?.optJSONObject(0) ?: return null
        val properties = feature.optJSONObject("properties") ?: return null
        val lines = feature.optJSONObject("geometry")?.optJSONArray("coordinates") ?: return null
        val legs = properties.optJSONArray("legs")
        val points = mutableListOf<Pair<Double, Double>>()
        val steps = mutableListOf<RouteStep>()
        for (n in 0 until lines.length()) {
            val offset = points.size
            val line = lines.getJSONArray(n)
            for (i in 0 until line.length()) line.getJSONArray(i).let { points.add(it.getDouble(1) to it.getDouble(0)) }
            val list = legs?.optJSONObject(n)?.optJSONArray("steps") ?: continue
            for (i in 0 until list.length()) {
                val step = list.getJSONObject(i)
                val info = step.optJSONObject("instruction") ?: continue
                val kind = info.optString("type")
                if (kind.startsWith("StartAt")) continue
                val text = if (kind.isBlank()) info.optString("text") else NavigationVoice.turnWords(kind, info.optInt("roundabout_exit"))
                if (text.isNotBlank() && step.has("from_index")) steps.add(RouteStep(text, offset + step.getInt("from_index")))
            }
        }
        return if (points.size < 2) null else NavRoute(points, properties.optDouble("distance", 0.0), properties.optDouble("time", 0.0), steps)
    }

    fun distanceText(meters: Double): String =
        if (meters >= 1000) "%.1f ".format(java.util.Locale.US, meters / 1000) + words("كم", "km")
        else "%.0f ".format(java.util.Locale.US, meters) + words("م", "m")

    fun summary(route: NavRoute): String =
        "${distanceText(route.meters)} • ${maxOf(1, Math.round(route.seconds / 60).toInt())} " + words("دقيقة", "min")
}
