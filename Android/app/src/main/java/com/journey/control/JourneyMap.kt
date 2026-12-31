package com.journey.control

import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.viewinterop.AndroidView
import org.osmdroid.config.Configuration
import org.osmdroid.tileprovider.tilesource.TileSourceFactory
import org.osmdroid.util.GeoPoint
import org.osmdroid.views.CustomZoomButtonsController
import org.osmdroid.views.MapView
import org.osmdroid.views.overlay.Marker
import org.osmdroid.views.overlay.Polyline
import java.io.File

/**
 * Live vehicle map (OpenStreetMap, no API key). The marker moves with every
 * GPS packet; with [follow] on, the map keeps the car in the centre.
 */
@Composable
fun JourneyOsmMap(
    lat: Double,
    lon: Double,
    valid: Boolean,
    follow: Boolean,
    track: List<GeoPoint>,
    title: String,
    modifier: Modifier = Modifier,
    others: List<Triple<String, Double, Double>> = emptyList(),
    onUserMove: () -> Unit = {},
) {
    val ctx = LocalContext.current
    val map = remember {
        Configuration.getInstance().apply {
            userAgentValue = ctx.packageName
            osmdroidBasePath = File(ctx.cacheDir, "osmdroid")
            osmdroidTileCache = File(ctx.cacheDir, "osmdroid/tiles")
        }
        MapView(ctx).apply {
            setTileSource(TileSourceFactory.MAPNIK)
            setMultiTouchControls(true)
            zoomController.setVisibility(CustomZoomButtonsController.Visibility.NEVER)
            controller.setZoom(16.5)
            controller.setCenter(GeoPoint(if (valid) lat else 30.5154, if (valid) lon else 47.8213))
        }
    }
    val marker = remember { Marker(map).apply { setAnchor(Marker.ANCHOR_CENTER, Marker.ANCHOR_BOTTOM) } }
    val line = remember {
        Polyline(map).apply {
            outlinePaint.color = 0xFF35D9FF.toInt()
            outlinePaint.strokeWidth = 9f
        }
    }
    val otherMarkers = remember { mutableListOf<Marker>() }
    val fitted = remember { booleanArrayOf(false) }
    // 2.4.269: a finger moving on the map stops the following.
    val moved by rememberUpdatedState(onUserMove)
    DisposableEffect(map) {
        val slop = android.view.ViewConfiguration.get(ctx).scaledTouchSlop
        var x = 0f
        var y = 0f
        map.setOnTouchListener { _, e ->
            when (e.actionMasked) {
                android.view.MotionEvent.ACTION_DOWN -> { x = e.x; y = e.y }
                android.view.MotionEvent.ACTION_POINTER_DOWN -> { fitted[0] = true; moved() }
                android.view.MotionEvent.ACTION_MOVE ->
                    if (kotlin.math.abs(e.x - x) > slop || kotlin.math.abs(e.y - y) > slop) { fitted[0] = true; moved() }
            }
            false
        }
        onDispose { map.setOnTouchListener(null) }
    }
    LaunchedEffect(others, valid, follow) {
        map.overlays.removeAll(otherMarkers)
        otherMarkers.clear()
        for ((name, a, o) in others) otherMarkers.add(Marker(map).apply {
            setAnchor(Marker.ANCHOR_CENTER, Marker.ANCHOR_BOTTOM)
            position = GeoPoint(a, o)
            this.title = name
            icon = ctx.getDrawable(org.osmdroid.library.R.drawable.marker_default)?.mutate()?.apply { setTint(0xFF9B59F6.toInt()) }
        })
        map.overlays.addAll(otherMarkers)
        // Once, while not following: a view that holds all the cars.
        if (!follow && !fitted[0] && others.isNotEmpty()) {
            fitted[0] = true
            val spots = others.map { GeoPoint(it.second, it.third) } + if (valid) listOf(GeoPoint(lat, lon)) else emptyList()
            map.post {
                if (spots.size > 1) map.zoomToBoundingBox(org.osmdroid.util.BoundingBox.fromGeoPoints(spots).increaseByScale(1.4f), false)
                else map.controller.setCenter(spots[0])
            }
        }
        map.invalidate()
    }
    DisposableEffect(map) {
        map.overlays.add(line)
        map.onResume()
        onDispose {
            map.onPause()
            map.onDetach()
        }
    }
    LaunchedEffect(lat, lon, valid, follow, track.size) {
        line.setPoints(track)
        if (valid) {
            val p = GeoPoint(lat, lon)
            marker.position = p
            marker.title = title
            if (!map.overlays.contains(marker)) map.overlays.add(marker)
            if (follow) map.controller.animateTo(p)
        } else {
            map.overlays.remove(marker)
        }
        map.invalidate()
    }
    AndroidView(factory = { map }, modifier = modifier)
}
