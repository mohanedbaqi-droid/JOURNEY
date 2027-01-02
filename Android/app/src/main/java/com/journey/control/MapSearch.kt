package com.journey.control

import android.annotation.SuppressLint
import android.content.Context
import android.content.Intent
import android.location.LocationManager
import android.net.Uri
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.filled.StarBorder
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.delay

/** The phone's last known position; null without the location permission. */
@SuppressLint("MissingPermission")
internal fun phonePosition(c: Context): Pair<Double, Double>? = runCatching {
    val manager = c.getSystemService(Context.LOCATION_SERVICE) as LocationManager
    manager.getProviders(true).mapNotNull { runCatching { manager.getLastKnownLocation(it) }.getOrNull() }
        .maxByOrNull { it.time }?.let { it.latitude to it.longitude }
}.getOrNull()

/** The same place in the phone's own map apps. */
internal fun openNavigation(c: Context, place: MapPlace) {
    val google = Intent(Intent.ACTION_VIEW, Uri.parse("google.navigation:q=${place.lat},${place.lon}")).setPackage("com.google.android.apps.maps")
    val any = Intent(Intent.ACTION_VIEW, Uri.parse("geo:${place.lat},${place.lon}?q=${place.lat},${place.lon}"))
    runCatching { c.startActivity(google) }.onFailure { runCatching { c.startActivity(any) } }
}

/** 2.4.278: search for a place, keep favourites, and pick where to go. */
@Composable internal fun PlaceSearchDialog(near: Pair<Double, Double>?, onClose: () -> Unit, pick: (MapPlace) -> Unit) {
    val ctx = LocalContext.current
    var text by remember { mutableStateOf("") }
    var key by remember { mutableStateOf(PlaceService.key(ctx)) }
    var typed by remember { mutableStateOf("") }
    var results by remember { mutableStateOf<List<MapPlace>>(emptyList()) }
    var saved by remember { mutableStateOf(PlaceService.saved(ctx)) }
    var failed by remember { mutableStateOf(false) }
    var empty by remember { mutableStateOf(false) }
    // A short pause after typing, so each letter is not a request.
    LaunchedEffect(text, key) {
        failed = false
        empty = false
        val wanted = text.trim()
        if (wanted.length < 3) { results = emptyList(); return@LaunchedEffect }
        // The extra places are in the app and answer at once.
        OfflineMaps.load(ctx)
        val local = ExtraPlaces.search(ctx, wanted, near) + OfflineMaps.search(wanted, near)
        results = PlaceService.nearestFirst(local, near)
        if (!OfflineMaps.online) { empty = local.isEmpty(); return@LaunchedEffect }
        if (key.isBlank()) return@LaunchedEffect
        delay(450)
        val found = PlaceService.search(ctx, wanted, near)
        results = PlaceService.nearestFirst(found.orEmpty() + local, near)
        failed = found == null
        empty = found != null && results.isEmpty()
    }
    AlertDialog(onDismissRequest = onClose, confirmButton = { TextButton(onClose) { Text(L("إغلاق", "Close")) } },
        title = { Text(L("وين تريد تروح؟", "Where to?")) },
        text = {
            Column(Modifier.heightIn(max = 420.dp).verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                if (key.isBlank() || failed) {
                    OutlinedTextField(typed, { typed = it }, Modifier.fillMaxWidth(), singleLine = true, label = { Text(L("مفتاح البحث (Geoapify)", "Search key (Geoapify)")) })
                    Text(L("مفتاح مجاني من geoapify.com، يلزم للبحث ورسم الطريق.", "A free key from geoapify.com, needed for search and routes."), fontSize = 11.sp)
                    Button({ PlaceService.setKey(ctx, typed); key = PlaceService.key(ctx) }, enabled = typed.isNotBlank()) { Text(L("حفظ المفتاح", "Save key")) }
                }
                OutlinedTextField(text, { text = it }, Modifier.fillMaxWidth(), singleLine = true, label = { Text(L("اسم المكان أو الشارع", "Place or street name")) })
                if (failed) Text(L("ما كدر يوصل للخدمة، تأكد من النت والمفتاح.", "The service did not answer; check the network and the key."), color = Color(0xFFF97316), fontSize = 12.sp)
                if (empty) Text(when {
                    OfflineMaps.online -> L("ماكو نتائج", "No results")
                    OfflineMaps.installed.isEmpty() -> L("ماكو نت وما منزّل أي خريطة. نزّلها من «خرائط بدون نت».", "No internet and no map downloaded. Get one in Offline maps.")
                    else -> L("ماكو نتائج بالخرائط المنزّلة: ", "Nothing in the downloaded maps: ") + OfflineMaps.installed.joinToString("، ") { it.title } +
                        L(". إذا المكان بمحافظة ثانية نزّلها.", ". If the place is in another governorate, download it.")
                }, fontSize = 12.sp)
                if (text.isBlank()) OfflineMapsButton()
                val shown = if (text.isBlank()) saved else results
                if (text.isBlank()) Text(if (saved.isEmpty()) L("ابحث عن مكان واضغط النجمة حتى ينحفظ.", "Search for a place and tap the star to keep it.") else L("الأماكن المحفوظة", "Saved places"), fontSize = 12.sp)
                shown.forEach { place ->
                    val kept = saved.any { it.lat == place.lat && it.lon == place.lon }
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Column(Modifier.weight(1f).clickable { pick(place) }.padding(vertical = 6.dp)) {
                            Text(place.name, fontWeight = FontWeight.Bold, fontSize = 14.sp)
                            Text(place.detail, fontSize = 11.sp)
                        }
                        IconButton({
                            saved = if (kept) saved.filterNot { it.lat == place.lat && it.lon == place.lon } else saved + place
                            PlaceService.save(ctx, saved)
                        }) { Icon(if (kept) Icons.Default.Star else Icons.Default.StarBorder, null, tint = Color(0xFFF5C542)) }
                    }
                }
            }
        })
}

/** Next turn, distance and time to the picked place. */
@Composable internal fun NavigationCard(destination: MapPlace, route: NavRoute?, here: Pair<Double, Double>?, modifier: Modifier,
    driving: Boolean, drive: (Boolean) -> Unit, cancel: () -> Unit) {
    val ctx = LocalContext.current
    var muted by remember { mutableStateOf(NavigationVoice.muted(ctx)) }
    val left = here?.let { JourneyHistory.meters(it.first, it.second, destination.lat, destination.lon) }
    Column(modifier.fillMaxWidth().clip(RoundedCornerShape(16.dp)).background(Color.Black.copy(alpha = .78f)).padding(12.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
        if (left != null && left < 40) Text(L("وصلت", "You have arrived"), color = Color.White, fontWeight = FontWeight.Bold)
        else if (route != null) {
            val turn = here?.let { route.next(it.first, it.second) }
            if (turn != null) Text("${PlaceService.distanceText(turn.second)} • ${turn.first}", color = Color.White, fontWeight = FontWeight.Bold, fontSize = 14.sp)
            Text(PlaceService.summary(route), color = Color.White.copy(alpha = .8f), fontSize = 12.sp)
        } else Text(L("دا يحسب الطريق…", "Working out the route…"), color = Color.White, fontSize = 12.sp)
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(destination.name, Modifier.weight(1f), color = Color.White, fontSize = 12.sp, maxLines = 1)
            TextButton({ drive(!driving) }, enabled = route != null) { Text(if (driving) L("وقف", "Stop") else L("ابدأ", "Start"), color = Color(0xFF22C55E)) }
            TextButton({ muted = !muted; NavigationVoice.setMuted(ctx, muted) }) { Text(if (muted) "🔇" else "🔊") }
            TextButton({ openNavigation(ctx, destination) }) { Text("↗", color = Color.White) }
            TextButton(cancel) { Text(L("إلغاء", "Cancel"), color = Color(0xFFEF4444)) }
        }
    }
}

/** 2.4.283: fresh phone positions and a lit screen while driving a route. */
@SuppressLint("MissingPermission")
@Composable internal fun NavigationUpdates(on: Boolean, moved: (Pair<Double, Double>) -> Unit) {
    val ctx = LocalContext.current
    val view = androidx.compose.ui.platform.LocalView.current
    val report by rememberUpdatedState(moved)
    DisposableEffect(on) {
        if (!on) return@DisposableEffect onDispose { }
        val manager = ctx.getSystemService(Context.LOCATION_SERVICE) as LocationManager
        val listener = object : android.location.LocationListener {
            override fun onLocationChanged(l: android.location.Location) = report(l.latitude to l.longitude)
            override fun onProviderEnabled(provider: String) {}
            override fun onProviderDisabled(provider: String) {}
            @Deprecated("Deprecated in Java")
            override fun onStatusChanged(provider: String?, status: Int, extras: android.os.Bundle?) {}
        }
        runCatching { manager.requestLocationUpdates(LocationManager.GPS_PROVIDER, 1000L, 5f, listener, android.os.Looper.getMainLooper()) }
        view.keepScreenOn = true
        onDispose {
            runCatching { manager.removeUpdates(listener) }
            view.keepScreenOn = false
        }
    }
}
