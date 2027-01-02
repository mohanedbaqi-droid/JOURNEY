package com.journey.control

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties

private val shade = Color.Black.copy(alpha = .75f)

/** 2.4.284: the map page's map, with the same parts as the iPhone's. */
@Composable internal fun MapPanel(
    vm: JourneyViewModel, s: VehicleState, carName: String, shownTrip: HistTrip?, track: List<Pair<Double, Double>>,
    stops: List<HistStop>, others: List<Triple<String, Double, Double>>, follow: Boolean, setFollow: (Boolean) -> Unit,
    live: () -> Unit, modifier: Modifier,
) {
    val ctx = LocalContext.current
    val gps = s.online && s.gpsValid
    var searching by remember { mutableStateOf(false) }
    var full by remember { mutableStateOf(false) }
    var destination by remember { mutableStateOf<MapPlace?>(null) }
    var route by remember { mutableStateOf<NavRoute?>(null) }
    var walk by remember { mutableStateOf<NavRoute?>(null) }
    var walkFrom by remember { mutableStateOf<Pair<Double, Double>?>(null) }
    var walkTo by remember { mutableStateOf<Pair<Double, Double>?>(null) }
    var routedAt by remember { mutableLongStateOf(0L) }
    var me by remember { mutableStateOf<Pair<Double, Double>?>(null) }
    var meRequest by remember { mutableIntStateOf(0) }
    var carRequest by remember { mutableIntStateOf(0) }
    var driving by remember { mutableStateOf(false) }
    NavigationUpdates(driving) { me = it }
    LaunchedEffect(Unit) { while (true) { me = phonePosition(ctx); kotlinx.coroutines.delay(4000) } }
    // Where the driver is: the phone, or the car without a phone position.
    val here = me ?: if (gps) s.latitude to s.longitude else null
    LaunchedEffect(destination, here) {
        val to = destination ?: return@LaunchedEffect
        val from = here ?: return@LaunchedEffect
        val now = System.currentTimeMillis()
        val old = route
        // A new route after leaving the old one, at most every 30 seconds.
        if (old != null && (old.nearest(from.first, from.second).second < 70 || now - routedAt < 30_000)) return@LaunchedEffect
        routedAt = now
        PlaceService.route(ctx, from, to.lat to to.lon)?.let { NavigationVoice.reset(); route = it }
    }
    // The walk from the phone to the car, worked out again after moving 25 m.
    LaunchedEffect(me, s.latitude, s.longitude, gps, destination) {
        val from = me
        if (destination != null || from == null || !gps || (PlaceService.key(ctx).isBlank() && OfflineMaps.installed.isEmpty())) { walk = null; return@LaunchedEffect }
        val car = s.latitude to s.longitude
        val away = JourneyHistory.meters(from.first, from.second, car.first, car.second)
        if (away < 15) { walk = null; return@LaunchedEffect }
        val a = walkFrom
        val b = walkTo
        if (walk != null && a != null && b != null && JourneyHistory.meters(a.first, a.second, from.first, from.second) < 25 &&
            JourneyHistory.meters(b.first, b.second, car.first, car.second) < 25) return@LaunchedEffect
        PlaceService.route(ctx, from, car, walking = away <= 3000)?.let { walk = it; walkFrom = from; walkTo = car }
    }
    // 2.4.283: says the turn ahead while driving.
    LaunchedEffect(driving, here, route) {
        val to = destination ?: return@LaunchedEffect
        val at = here ?: return@LaunchedEffect
        if (!driving) return@LaunchedEffect
        if (JourneyHistory.meters(at.first, at.second, to.lat, to.lon) < 40)
            NavigationVoice.say(ctx, "arrived", if (JourneyI18n.current == "ar") "وصلت" else "You have arrived")
        else route?.next(at.first, at.second)?.let { NavigationVoice.turn(ctx, it.first, it.second, it.third) }
    }

    val dark = MaterialTheme.colorScheme.background.luminance() < .5f
    val stopMarks = stops.map { Triple(fmtTime(it.from) + " • " + fmtSpan(it.to - it.from), it.at.lat, it.at.lon) }
    val carColor = if (s.online && s.rpmValid) (if (s.engineRunning) 0xFF22C55E else 0xFFEAB308) else 0xFF8E8E93

    @Composable fun TheMap(area: Modifier) {
        Box(area) {
            JourneyLiveMap(s.latitude, s.longitude, gps, follow, track, carName, Modifier.fillMaxSize(), others,
                onUserMove = { setFollow(false); driving = false }, dark = dark,
                route = if (destination != null) route?.points.orEmpty() else walk?.points.orEmpty(),
                destination = destination, me = me, meRequest = meRequest,
                driver = if (driving) here else null,
                heading = if (driving) here?.let { route?.heading(it.first, it.second) } ?: 0.0 else 0.0,
                stops = stopMarks, selected = shownTrip != null, carColor = carColor.toInt(),
                moving = s.gpsSpeed >= 5, course = s.gpsCourse, carRequest = carRequest,
                onTap = { if (!full) full = true })
            Column(Modifier.align(Alignment.TopStart).padding(12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Badge(if (gps) L("الموقع الحي", "Live location") else L("بانتظار GPS", "Waiting for GPS"),
                    if (gps) Icons.Default.LocationOn else Icons.Default.LocationOff)
                walk?.takeIf { destination == null }?.let { Badge(PlaceService.summary(it), Icons.Default.DirectionsWalk) }
                if (s.online && s.speedValid) Badge("${PhoneLook.speed(s.speed)} " + speedUnit(), null)
            }
            Column(Modifier.align(Alignment.TopEnd).padding(12.dp), horizontalAlignment = Alignment.End, verticalArrangement = Arrangement.spacedBy(10.dp)) {
                RoundButton(Icons.Default.DirectionsCar, if (follow) Color(0xFF22C55E) else Color.White, L("موقع السيارة", "Car location")) {
                    live(); driving = false; setFollow(true); carRequest++
                }
                RoundButton(Icons.Default.MyLocation, Color.White, L("موقعي", "My location")) {
                    driving = false; setFollow(false); me = phonePosition(ctx); meRequest++
                }
                RoundButton(Icons.Default.Search, Color.White, L("بحث عن مكان", "Search for a place")) { searching = true }
                if (gps && s.roadLimit > 0) Box(Modifier.size(44.dp), contentAlignment = Alignment.Center) { RoadLimitSign(s.roadLimit, Modifier.requiredSize(60.dp)) }
            }
            Column(Modifier.align(Alignment.BottomCenter).fillMaxWidth().padding(10.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    if (shownTrip != null) Badge(L("الموقع الحي", "Live"), Icons.Default.Sensors, Color(0xFF16A34A), live)
                    Spacer(Modifier.weight(1f))
                    if (!full) Badge(L("تكبير الخريطة", "Expand map"), Icons.Default.Fullscreen) { full = true }
                }
                if (shownTrip != null) TripBar(shownTrip)
                else destination?.let {
                    NavigationCard(it, route, here, Modifier, driving, { on -> driving = on; if (on) setFollow(false) else NavigationVoice.reset() }) {
                        driving = false; NavigationVoice.reset(); destination = null; route = null; setFollow(true)
                    }
                }
            }
        }
    }

    if (!full) TheMap(modifier)
    else {
        Box(modifier)
        Dialog({ full = false }, DialogProperties(usePlatformDefaultWidth = false)) {
            Surface(Modifier.fillMaxSize()) {
                Column {
                    Row(Modifier.fillMaxWidth().padding(horizontal = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                        TextButton({ full = false }) { Text(L("إغلاق", "Close")) }
                        Spacer(Modifier.weight(1f))
                        TextButton({ searching = true }) {
                            Icon(Icons.Default.Search, null); Spacer(Modifier.width(6.dp))
                            Text(L("وين تريد تروح؟", "Where to?"), fontWeight = FontWeight.Bold)
                        }
                        Spacer(Modifier.weight(1f))
                        Spacer(Modifier.width(64.dp))
                    }
                    TheMap(Modifier.weight(1f).fillMaxWidth())
                }
            }
        }
    }
    if (searching) PlaceSearchDialog(if (gps) s.latitude to s.longitude else me, { searching = false }) { place ->
        searching = false; driving = false; live(); destination = place; route = null; setFollow(false)
    }
}

@Composable private fun Badge(text: String, icon: ImageVector?, color: Color = shade, action: (() -> Unit)? = null) {
    Row(Modifier.clip(CircleShape).background(color).then(if (action != null) Modifier.clickable { action() } else Modifier)
        .padding(horizontal = 12.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
        if (icon != null) { Icon(icon, null, Modifier.size(16.dp), tint = Color.White); Spacer(Modifier.width(6.dp)) }
        Text(text, color = Color.White, fontSize = 12.sp, fontWeight = FontWeight.Bold)
    }
}

@Composable private fun RoundButton(icon: ImageVector, tint: Color, label: String, action: () -> Unit) {
    Box(Modifier.size(44.dp).clip(CircleShape).background(shade).clickable { action() }, contentAlignment = Alignment.Center) {
        Icon(icon, label, tint = tint)
    }
}

/** The picked trip's numbers. */
@Composable private fun TripBar(trip: HistTrip) {
    val ctx = LocalContext.current
    val hours = (trip.end.t - trip.start.t) / 3_600_000.0
    val kmh = L("كم/س", "km/h")
    val top = trip.points.maxOfOrNull { it.kph } ?: 0
    val rpm = trip.points.maxOfOrNull { it.rpm } ?: 0
    val temp = trip.points.maxOfOrNull { it.temp } ?: 0
    val litres = if (CarCare.price > 0) CarGuard.cost(trip) / CarCare.price else 0.0
    Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(shade).padding(10.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        TripCells(listOf(
            L("المسافة", "Distance") to "%.1f ".format(java.util.Locale.US, trip.km) + L("كم", "km"),
            L("معدل السرعة", "Average speed") to "${if (hours > 0) (trip.km / hours).toInt() else 0} $kmh",
            L("أعلى سرعة", "Max speed") to "$top $kmh",
        ))
        TripCells(listOf(
            L("أعلى RPM", "Max RPM") to if (rpm > 0) "$rpm" else "—",
            L("حرارة المحرك", "Engine temperature") to if (temp != 0) "$temp °C" else "—",
            L("البانزين", "Fuel") to "~%.1f ".format(java.util.Locale.US, litres) + L("لتر", "L"),
            L("الكلفة", "Cost") to "~" + CarCare.money(ctx, CarGuard.cost(trip)),
        ))
    }
}

@Composable private fun TripCells(cells: List<Pair<String, String>>) = Row(Modifier.fillMaxWidth()) {
    cells.forEach { (title, value) ->
        Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally) {
            Text(title, color = Color.White.copy(alpha = .7f), fontSize = 10.sp)
            Text(value, color = Color.White, fontSize = 12.sp, fontWeight = FontWeight.Bold)
        }
    }
}
