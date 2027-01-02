package com.journey.control

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.viewinterop.AndroidView
import org.maplibre.android.MapLibre
import org.maplibre.android.annotations.Icon
import org.maplibre.android.annotations.IconFactory
import org.maplibre.android.annotations.Marker
import org.maplibre.android.annotations.MarkerOptions
import org.maplibre.android.camera.CameraUpdateFactory
import org.maplibre.android.geometry.LatLng
import org.maplibre.android.geometry.LatLngBounds
import org.maplibre.android.maps.MapLibreMap
import org.maplibre.android.maps.MapLibreMapOptions
import org.maplibre.android.maps.MapView
import org.maplibre.android.maps.Style
import org.maplibre.android.style.layers.LineLayer
import org.maplibre.android.style.layers.Property
import org.maplibre.android.style.layers.PropertyFactory
import org.maplibre.android.style.sources.GeoJsonSource
import org.maplibre.geojson.Feature
import org.maplibre.geojson.FeatureCollection
import org.maplibre.geojson.LineString
import org.maplibre.geojson.Point

/** A dot with a letter, or with an arrow turned to [turn] degrees. */
private fun mark(ctx: android.content.Context, color: Int, sizeDp: Int, letter: String = "", turn: Float? = null): Icon {
    val size = (sizeDp * ctx.resources.displayMetrics.density).toInt()
    val bitmap = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
    val canvas = Canvas(bitmap)
    val paint = Paint(Paint.ANTI_ALIAS_FLAG)
    paint.color = android.graphics.Color.WHITE
    canvas.drawCircle(size / 2f, size / 2f, size / 2f, paint)
    paint.color = color
    canvas.drawCircle(size / 2f, size / 2f, size * 0.43f, paint)
    paint.color = android.graphics.Color.WHITE
    if (turn != null) {
        canvas.rotate(turn, size / 2f, size / 2f)
        val arrow = android.graphics.Path().apply {
            moveTo(size * .5f, size * .18f); lineTo(size * .74f, size * .76f)
            lineTo(size * .5f, size * .62f); lineTo(size * .26f, size * .76f); close()
        }
        canvas.drawPath(arrow, paint)
    } else if (letter.isNotEmpty()) {
        paint.textAlign = Paint.Align.CENTER
        paint.textSize = size * .55f
        paint.isFakeBoldText = true
        canvas.drawText(letter, size / 2f, size / 2f - (paint.ascent() + paint.descent()) / 2, paint)
    }
    return IconFactory.getInstance(ctx).fromBitmap(bitmap)
}

private fun dot(ctx: android.content.Context, color: Int, sizeDp: Int): Icon {
    val size = (sizeDp * ctx.resources.displayMetrics.density).toInt()
    val bitmap = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
    val canvas = Canvas(bitmap)
    val paint = Paint(Paint.ANTI_ALIAS_FLAG)
    paint.color = android.graphics.Color.WHITE
    canvas.drawCircle(size / 2f, size / 2f, size / 2f, paint)
    paint.color = color
    canvas.drawCircle(size / 2f, size / 2f, size * 0.36f, paint)
    return IconFactory.getInstance(ctx).fromBitmap(bitmap)
}

// 2.4.287: the path and the route are layers of the style itself. The old
// line annotations did not show on the phone.
private const val TRACK = "sayarti.track"
private const val ROUTE = "sayarti.route"

private fun addLines(style: Style) {
    for (name in listOf(TRACK, ROUTE)) {
        style.addSource(GeoJsonSource(name))
        val layer = LineLayer(name, name).withProperties(
            PropertyFactory.lineWidth(5f),
            PropertyFactory.lineCap(Property.LINE_CAP_ROUND),
            PropertyFactory.lineJoin(Property.LINE_JOIN_ROUND),
        )
        // Under the markers, so the car stays on top of its own path.
        val marks = style.layers.firstOrNull { "annotations.points" in it.id }
        if (marks != null) style.addLayerBelow(layer, marks.id) else style.addLayer(layer)
    }
}

/** Two points farther apart than this are a hole in the record, not a road. */
private const val HOLE_METERS = 500.0

private fun drawLine(style: Style, name: String, points: List<Pair<Double, Double>>, color: Int, breakHoles: Boolean) {
    val parts = mutableListOf(mutableListOf<Pair<Double, Double>>())
    for (point in points) {
        val last = parts.last().lastOrNull()
        if (breakHoles && last != null && JourneyHistory.meters(last.first, last.second, point.first, point.second) > HOLE_METERS)
            parts.add(mutableListOf())
        parts.last().add(point)
    }
    val lines = parts.filter { it.size > 1 }.map { part ->
        Feature.fromGeometry(LineString.fromLngLats(part.map { Point.fromLngLat(it.second, it.first) }))
    }
    style.getLayer(name)?.setProperties(PropertyFactory.lineColor(color))
    style.getSourceAs<GeoJsonSource>(name)?.setGeoJson(FeatureCollection.fromFeatures(lines))
}

/**
 * 2.4.278: the live map, drawn by MapLibre from OpenFreeMap's OpenStreetMap
 * tiles, the same map as the iPhone. With [follow] on it keeps the car in the centre.
 */
@Suppress("DEPRECATION")
@Composable
fun JourneyLiveMap(
    lat: Double,
    lon: Double,
    valid: Boolean,
    follow: Boolean,
    track: List<Pair<Double, Double>>,
    title: String,
    modifier: Modifier = Modifier,
    others: List<Triple<String, Double, Double>> = emptyList(),
    onUserMove: () -> Unit = {},
    dark: Boolean = true,
    route: List<Pair<Double, Double>> = emptyList(),
    destination: MapPlace? = null,
    me: Pair<Double, Double>? = null,
    meRequest: Int = 0,
    /** 2.4.283: while driving a route the map stays with the driver. */
    driver: Pair<Double, Double>? = null,
    heading: Double = 0.0,
    stops: List<Triple<String, Double, Double>> = emptyList(),
    /** A picked trip: drawn in its own colour, flagged and fitted. */
    selected: Boolean = false,
    carColor: Int = 0xFF22C55E.toInt(),
    moving: Boolean = false,
    course: Double = 0.0,
    carRequest: Int = 0,
    onTap: () -> Unit = {},
) {
    val ctx = LocalContext.current
    var ready by remember { mutableStateOf<MapLibreMap?>(null) }
    // Counts the styles loaded, so everything is drawn again on each new one.
    var styled by remember { mutableIntStateOf(0) }
    val moved by rememberUpdatedState(onUserMove)
    val tapped by rememberUpdatedState(onTap)
    val view = remember {
        MapLibre.getInstance(ctx.applicationContext)
        val at = LatLng(if (valid) lat else 30.5154, if (valid) lon else 47.8213)
        // A texture view, so rounded corners and scrolling clip the map.
        val options = MapLibreMapOptions.createFromAttributes(ctx).textureMode(true).logoEnabled(false)
            .camera(org.maplibre.android.camera.CameraPosition.Builder().target(at).zoom(14.5).build())
        MapView(ctx, options).apply { onCreate(null) }
    }
    DisposableEffect(view) {
        view.onStart()
        view.onResume()
        view.getMapAsync { map ->
            map.addOnCameraMoveStartedListener { reason ->
                if (reason == MapLibreMap.OnCameraMoveStartedListener.REASON_API_GESTURE) moved()
            }
            map.addOnMapClickListener { tapped(); false }
            ready = map
        }
        onDispose {
            view.onPause()
            view.onStop()
            view.onDestroy()
        }
    }
    val theme = ThemeState.current
    remember { OfflineMaps.load(ctx); true }
    // 2.4.288: without internet the downloaded map is drawn.
    val near = if (valid) lat to lon else null
    val offline = if (!OfflineMaps.online) OfflineMaps.installed.firstOrNull { near != null && it.holds(near) }?.code
        ?: OfflineMaps.installed.firstOrNull()?.code else null
    LaunchedEffect(ready, dark, theme, offline) {
        // 2.4.281: always the light style; names on the dark one could not be read.
        val url = "https://tiles.openfreemap.org/styles/liberty"
        val saved = if (offline != null) OfflineMaps.styleJson(near) else null
        ready?.setStyle(if (saved != null) Style.Builder().fromJson(saved.second) else Style.Builder().fromUri(url)) {
            paintMap(it, theme)
            ExtraPlaces.add(ctx, it, theme)
            addLines(it)
            styled++
        }
    }
    val marks = remember { mutableListOf<Marker>() }
    val car = remember { arrayOfNulls<Marker>(1) }
    val fitted = remember { booleanArrayOf(false) }
    val seenMe = remember { intArrayOf(meRequest) }
    val seenRoute = remember { arrayOf("") }

    // Trails, the route and the other places.
    LaunchedEffect(ready, styled, track, route, destination, others, me, stops, selected) {
        val map = ready ?: return@LaunchedEffect
        marks.forEach { map.removeAnnotation(it) }
        marks.clear()
        val style = map.style?.takeIf { it.isFullyLoaded }
        style?.let { drawLine(it, TRACK, track, if (selected) 0xFFA855F7.toInt() else 0xFFFF9F1C.toInt(), true) }
        if (selected) track.firstOrNull()?.let { marks.add(map.addMarker(MarkerOptions().position(LatLng(it.first, it.second)).icon(dot(ctx, 0xFF22C55E.toInt(), 20)))) }
        for ((name, a, o) in stops) marks.add(map.addMarker(MarkerOptions().position(LatLng(a, o)).title(name).icon(mark(ctx, 0xFF2F80FF.toInt(), 22, "P"))))
        style?.let { drawLine(it, ROUTE, route, 0xFF2F80FF.toInt(), false) }
        for ((name, a, o) in others) marks.add(map.addMarker(MarkerOptions().position(LatLng(a, o)).title(name).icon(dot(ctx, 0xFF9B59F6.toInt(), 26))))
        destination?.let { marks.add(map.addMarker(MarkerOptions().position(LatLng(it.lat, it.lon)).title(it.name).icon(dot(ctx, 0xFFEF4444.toInt(), 28)))) }
        me?.let { marks.add(map.addMarker(MarkerOptions().position(LatLng(it.first, it.second)).icon(dot(ctx, 0xFF2F80FF.toInt(), 18)))) }
        val target = destination?.let { "${it.lat},${it.lon}" }.orEmpty()
        if (route.size > 1 && target != seenRoute[0] && !follow) {
            seenRoute[0] = target
            val box = LatLngBounds.Builder().includes(route.map { LatLng(it.first, it.second) }).build()
            map.animateCamera(CameraUpdateFactory.newLatLngBounds(box, 90))
        }
    }

    // Once, while not following: a view that holds all the cars.
    LaunchedEffect(ready, others, follow) {
        val map = ready ?: return@LaunchedEffect
        if (follow || fitted[0] || others.isEmpty() || destination != null) return@LaunchedEffect
        fitted[0] = true
        val spots = others.map { LatLng(it.second, it.third) } + if (valid) listOf(LatLng(lat, lon)) else emptyList()
        if (spots.size > 1) map.moveCamera(CameraUpdateFactory.newLatLngBounds(LatLngBounds.Builder().includes(spots).build(), 120))
        else map.moveCamera(CameraUpdateFactory.newLatLngZoom(spots[0], 14.0))
    }

    // A picked trip is shown whole, once the map has its style and its size.
    LaunchedEffect(ready, styled, selected, track.firstOrNull()) {
        val map = ready ?: return@LaunchedEffect
        if (!selected || styled == 0 || track.size < 2) return@LaunchedEffect
        var waited = 0
        while ((view.width == 0 || view.height == 0) && waited++ < 40) kotlinx.coroutines.delay(50)
        val box = LatLngBounds.Builder().includes(track.map { LatLng(it.first, it.second) }).build()
        runCatching { map.moveCamera(CameraUpdateFactory.newLatLngBounds(box, 90)) }
    }

    val seenCar = remember { intArrayOf(carRequest) }
    LaunchedEffect(ready, carRequest) {
        val map = ready ?: return@LaunchedEffect
        if (carRequest == seenCar[0] || !valid) return@LaunchedEffect
        seenCar[0] = carRequest
        map.animateCamera(CameraUpdateFactory.newLatLngZoom(LatLng(lat, lon), maxOf(map.cameraPosition.zoom, 15.0)))
    }

    LaunchedEffect(ready, styled, lat, lon, valid, follow, carColor, moving, course) {
        val map = ready ?: return@LaunchedEffect
        if (!valid) {
            car[0]?.let { map.removeAnnotation(it) }
            car[0] = null
            return@LaunchedEffect
        }
        val at = LatLng(lat, lon)
        val marker = car[0]
        // The map turns with a moving car, so its arrow then points up.
        val bearing = if (follow && moving) course else map.cameraPosition.bearing
        val icon = mark(ctx, carColor, 32, turn = if (moving) (course - bearing).toFloat() else null)
        if (marker == null) car[0] = map.addMarker(MarkerOptions().position(at).title(title).icon(icon))
        else { marker.position = at; marker.title = title; marker.icon = icon }
        if (follow && driver == null) map.animateCamera(CameraUpdateFactory.newCameraPosition(
            org.maplibre.android.camera.CameraPosition.Builder().target(at).zoom(map.cameraPosition.zoom).bearing(bearing).build()))
    }

    LaunchedEffect(ready, driver, heading) {
        val map = ready ?: return@LaunchedEffect
        val at = driver ?: return@LaunchedEffect
        val camera = org.maplibre.android.camera.CameraPosition.Builder().target(LatLng(at.first, at.second))
            .zoom(maxOf(map.cameraPosition.zoom, 16.5)).bearing(heading).build()
        map.animateCamera(CameraUpdateFactory.newCameraPosition(camera))
    }

    LaunchedEffect(ready, meRequest, me) {
        val map = ready ?: return@LaunchedEffect
        val at = me ?: return@LaunchedEffect
        if (meRequest == seenMe[0]) return@LaunchedEffect
        seenMe[0] = meRequest
        map.animateCamera(CameraUpdateFactory.newLatLngZoom(LatLng(at.first, at.second), 15.0))
    }

    AndroidView(factory = { view }, modifier = modifier)
}
