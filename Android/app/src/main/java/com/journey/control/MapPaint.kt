package com.journey.control

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.graphics.toArgb
import org.maplibre.android.maps.Style
import org.maplibre.android.style.layers.BackgroundLayer
import org.maplibre.android.style.layers.FillExtrusionLayer
import org.maplibre.android.style.layers.FillLayer
import org.maplibre.android.style.layers.LineLayer
import org.maplibre.android.style.layers.Property
import org.maplibre.android.style.layers.PropertyFactory
import org.maplibre.android.style.layers.RasterLayer
import org.maplibre.android.style.layers.SymbolLayer

/**
 * 2.4.282: the map takes the theme's colours, the same as the iPhone. Names are
 * drawn with a halo so they can be read; classic keeps the map's own colours.
 */
internal fun paintMap(style: Style, theme: HomeTheme) {
    if (theme == HomeTheme.CLASSIC) return
    val dark = theme.dark
    val away = if (dark) Color.White else Color.Black
    // A dark theme's land stays a step above black, or the map looks dim.
    val land = if (dark) lerp(lerp(theme.top, Color.Black, .2f), Color.White, .11f) else lerp(theme.top, Color.Black, .03f)
    val water = lerp(land, Color(0xFF298CF2), if (dark) .42f else .38f)
    val green = lerp(land, Color(0xFF29B35C), if (dark) .24f else .28f)
    val building = lerp(land, away, .08f)
    val minor = if (dark) lerp(land, Color.White, .30f) else Color.White
    val major = if (dark) lerp(minor, theme.accent, .65f) else lerp(Color.White, theme.accent, .55f)
    val casing = lerp(land, Color.Black, if (dark) .35f else .18f)
    val faint = lerp(land, away, .18f)
    val text = if (dark) Color.White else Color(0xFF1F1F1F)
    val halo = if (dark) lerp(land, Color.Black, .5f) else Color.White

    for (layer in style.layers) {
        val id = layer.id
        fun has(vararg words: String) = words.any { it in id }
        when {
            layer is BackgroundLayer -> layer.setProperties(PropertyFactory.backgroundColor(land.toArgb()))
            layer is RasterLayer || has("wetland", "road_area_pattern") ->
                layer.setProperties(PropertyFactory.visibility(Property.NONE))
            layer is FillLayer -> {
                val color = when {
                    has("water") -> water
                    has("park", "wood", "grass", "pitch", "track", "cemetery") -> green
                    has("building") -> building
                    else -> lerp(land, away, .025f)
                }.toArgb()
                layer.setProperties(PropertyFactory.fillColor(color), PropertyFactory.fillOutlineColor(color))
            }
            layer is FillExtrusionLayer -> layer.setProperties(PropertyFactory.fillExtrusionColor(building.toArgb()))
            layer is LineLayer -> {
                val color = when {
                    has("water") -> water
                    has("boundary", "rail", "path", "park") -> faint
                    has("casing") -> casing
                    has("motorway", "trunk", "primary", "secondary") -> major
                    else -> minor
                }
                layer.setProperties(PropertyFactory.lineColor(color.toArgb()))
            }
            layer is SymbolLayer && !has("shield", "one_way") -> layer.setProperties(
                PropertyFactory.textColor(text.toArgb()),
                PropertyFactory.textHaloColor(halo.toArgb()),
                PropertyFactory.textHaloWidth(1.4f),
            )
        }
    }
}
