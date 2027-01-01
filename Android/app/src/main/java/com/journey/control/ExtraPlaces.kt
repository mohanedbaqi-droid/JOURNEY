package com.journey.control

import android.content.Context
import org.json.JSONObject
import org.maplibre.android.maps.Style
import org.maplibre.android.style.expressions.Expression
import org.maplibre.android.style.layers.PropertyFactory
import org.maplibre.android.style.layers.SymbolLayer
import org.maplibre.android.style.sources.GeoJsonSource

/**
 * 2.4.283: places the base map does not have, taken from Overture Maps
 * (overturemaps.org) for Basra. Drawn over the map and found by the search.
 */
object ExtraPlaces {
    private class Spot(val name: String, val key: String, val lat: Double, val lon: Double)
    private var text = ""
    private var all: List<Spot>? = null

    private fun file(c: Context): String {
        if (text.isEmpty()) text = runCatching { c.assets.open("places.json").bufferedReader().use { it.readText() } }.getOrDefault("")
        return text
    }

    /** Arabic letters that people type either way. */
    private fun plain(s: String) = s.lowercase()
        .replace('أ', 'ا').replace('إ', 'ا').replace('آ', 'ا').replace('ة', 'ه').replace('ى', 'ي').replace("ـ", "")

    private fun spots(c: Context): List<Spot> = all ?: runCatching {
        val a = JSONObject(file(c)).getJSONArray("features")
        (0 until a.length()).map { i ->
            val f = a.getJSONObject(i)
            val at = f.getJSONObject("geometry").getJSONArray("coordinates")
            val name = f.getJSONObject("properties").getString("name")
            Spot(name, plain(name), at.getDouble(1), at.getDouble(0))
        }
    }.getOrDefault(emptyList()).also { all = it }

    fun search(c: Context, wanted: String, near: Pair<Double, Double>?): List<MapPlace> {
        val words = plain(wanted).split(" ").filter { it.isNotBlank() }
        if (words.isEmpty()) return emptyList()
        var found = spots(c).filter { p -> words.all { p.key.contains(it) } }
        near?.let { n -> found = found.sortedBy { JourneyHistory.meters(n.first, n.second, it.lat, it.lon) } }
        return found.take(6).map { p ->
            val away = near?.let { " • " + PlaceService.distanceText(JourneyHistory.meters(it.first, it.second, p.lat, p.lon)) }.orEmpty()
            MapPlace(p.name, "Overture$away", p.lat, p.lon)
        }
    }

    internal fun add(c: Context, style: Style, theme: HomeTheme) {
        if (style.getSource("extra-places") != null || file(c).isEmpty()) return
        style.addSource(GeoJsonSource("extra-places", file(c)))
        val dark = theme != HomeTheme.CLASSIC && theme.dark
        style.addLayer(SymbolLayer("extra-places", "extra-places").withProperties(
            PropertyFactory.textField(Expression.get("name")),
            PropertyFactory.textFont(arrayOf("Noto Sans Regular")),
            PropertyFactory.textSize(11.5f),
            PropertyFactory.textColor(if (dark) android.graphics.Color.WHITE else 0xFF2E2E2E.toInt()),
            PropertyFactory.textHaloColor(if (dark) android.graphics.Color.BLACK else android.graphics.Color.WHITE),
            PropertyFactory.textHaloWidth(1.4f),
        ).apply { minZoom = 15f })
    }
}
