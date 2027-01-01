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
import org.maplibre.android.annotations.Polyline
import org.maplibre.android.annotations.PolylineOptions
import org.maplibre.android.camera.CameraUpdateFactory
import org.maplibre.android.geometry.LatLng
import org.maplibre.android.geometry.LatLngBounds
import org.maplibre.android.maps.MapLibreMap
import org.maplibre.android.maps.MapLibreMapOptions
import org.maplibre.android.maps.MapView
import org.maplibre.android.maps.Style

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
) {
    val ctx = LocalContext.current
    var ready by remember { mutableStateOf<MapLibreMap?>(null) }
    var styled by remember { mutableStateOf("") }
    val moved by rememberUpdatedState(onUserMove)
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
            ready = map
        }
        onDispose {
            view.onPause()
            view.onStop()
            view.onDestroy()
        }
    }
    val theme = ThemeState.current
    LaunchedEffect(ready, dark, theme) {
        // 2.4.281: always the light style; names on the dark one could not be read.
        val url = "https://tiles.openfreemap.org/styles/liberty"
        ready?.setStyle(Style.Builder().fromUri(url)) {
            paintMap(it, theme)
            ExtraPlaces.add(ctx, it, theme)
            styled = url + theme.name
        }
    }
    val marks = remember { mutableListOf<Marker>() }
    val lines = remember { mutableListOf<Polyline>() }
    val car = remember { arrayOfNulls<Marker>(1) }
    val fitted = remember { booleanArrayOf(false) }
    val seenMe = remember { intArrayOf(meRequest) }
    val seenRoute = remember { arrayOf("") }

    // Trails, the route and the other places.
    LaunchedEffect(ready, styled, track, route, destination, others, me) {
        val map = ready ?: return@LaunchedEffect
        marks.forEach { map.removeAnnotation(it) }
        marks.clear()
        lines.forEach { map.removeAnnotation(it) }
        lines.clear()
        fun line(points: List<Pair<Double, Double>>, color: Long) {
            if (points.size > 1) lines.add(map.addPolyline(PolylineOptions().addAll(points.map { LatLng(it.first, it.second) }).color(color.toInt()).width(4.5f)))
        }
        line(track, 0xFFFF9F1C)
        line(route, 0xFF2F80FF)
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

    LaunchedEffect(ready, styled, lat, lon, valid, follow) {
        val map = ready ?: return@LaunchedEffect
        if (!valid) {
            car[0]?.let { map.removeAnnotation(it) }
            car[0] = null
            return@LaunchedEffect
        }
        val at = LatLng(lat, lon)
        val marker = car[0]
        if (marker == null) car[0] = map.addMarker(MarkerOptions().position(at).title(title).icon(dot(ctx, 0xFF22C55E.toInt(), 32)))
        else { marker.position = at; marker.title = title }
        if (follow && driver == null) map.animateCamera(CameraUpdateFactory.newLatLng(at))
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
