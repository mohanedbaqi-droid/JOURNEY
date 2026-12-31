package com.journey.control

import android.content.Context
import androidx.compose.foundation.background
import androidx.compose.foundation.border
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
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import org.json.JSONArray

/** 2.4.251: the same looks as the iPhone. "classic" is the app as it was. */
internal enum class HomeTheme(
    val ar: String, val en: String, val dark: Boolean, val accent: Color,
    val top: Color, val bottom: Color, val card: Color,
) {
    CLASSIC("الأصلي", "Classic", true, Color(0xFF35D9FF), Color(0xFF02070C), Color(0xFF02070C), Color(0xFF122330)),
    CALM("هادئ وفخم", "Calm", true, Color(0xFF8CB8F2), Color(0xFF000000), Color(0xFF14171C), Color(0xFF2A2E36)),
    LIGHT("فاتح ونظيف", "Light", false, Color(0xFF2664EB), Color(0xFFEDF2F7), Color(0xFFEDF2F7), Color(0xFFFFFFFF)),
    SPORT("عدادات رياضي", "Sport gauges", true, Color(0xFF21CCED), Color(0xFF0A1426), Color(0xFF03060D), Color(0xFF1C2A44)),
    GOLD("ذهبي ملكي", "Royal gold", true, Color(0xFFD9AE4D), Color(0xFF171310), Color(0xFF0A0806), Color(0xFF332A1C)),
    CARBON("كاربون أحمر", "Red carbon", true, Color(0xFFED333D), Color(0xFF131416), Color(0xFF131416), Color(0xFF2B2D31)),
    GLASS("زجاج ملوّن", "Colour glass", true, Color(0xFF80B3FF), Color(0xFF38247A), Color(0xFF5A1F5C), Color(0xFF6B5BB8)),
    MAP("الخريطة", "Map", true, Color(0xFF21CCED), Color(0xFF0F1726), Color(0xFF0F1726), Color(0xFF232C45)),
    SILVER("فضي", "Silver", true, Color(0xFF9EB3D1), Color(0xFF2B3038), Color(0xFF0D0F12), Color(0xFF454C57)),
    OCEAN("أزرق البحر", "Ocean", true, Color(0xFF33B3E6), Color(0xFF004D73), Color(0xFF031229), Color(0xFF17678C)),
    SUNSET("غروب", "Sunset", true, Color(0xFFFA8547), Color(0xFF9E401F), Color(0xFF170A29), Color(0xFF9C4C62)),
    FOREST("أخضر غامق", "Forest", true, Color(0xFF38B875), Color(0xFF0A3D2B), Color(0xFF03120D), Color(0xFF1C5A42)),
    CLUSTER("دوج", "Dodge", true, Color(0xFFF2382E), Color(0xFF17191F), Color(0xFF000000), Color(0xFF22242C)),
    UCONNECT("شاشة الجورني", "Journey centre screen", true, Color(0xFFDE1F29), Color(0xFF1A1C24), Color(0xFF050508), Color(0xFF333842)),
    NEON("نيون", "Neon", true, Color(0xFFFF2EBF), Color(0xFF0D001A), Color(0xFF1F002E), Color(0xFF3A1458)),
    DESERT("صحراوي", "Desert", false, Color(0xFFAD611F), Color(0xFFFAEDD1), Color(0xFFEDD4A8), Color(0xFFFFF7E8)),
    VIOLET("بنفسجي ليلي", "Violet night", true, Color(0xFFB385FF), Color(0xFF47197A), Color(0xFF12082E), Color(0xFF5A3A8C)),
    AUTO("تلقائي (فاتح نهاراً وغامق ليلاً)", "Automatic (light by day)", true, Color(0xFF8CB8F2), Color.Black, Color.Black, Color.Black);

    /** What is really drawn: "auto" is light from 6 to 18 and calm otherwise. */
    val resolved: HomeTheme
        get() = if (this != AUTO) this
        else if (java.util.Calendar.getInstance().get(java.util.Calendar.HOUR_OF_DAY) in 6..17) LIGHT else CALM

    val brush: Brush get() = Brush.verticalGradient(listOf(top, bottom))
}

internal object ThemeState {
    var picked by mutableStateOf(HomeTheme.CLASSIC)
        private set

    val current: HomeTheme get() = picked.resolved

    private fun prefs(c: Context) = c.getSharedPreferences("home_theme", Context.MODE_PRIVATE)

    fun load(c: Context) {
        picked = runCatching { HomeTheme.valueOf(prefs(c).getString("theme", "") ?: "") }.getOrDefault(HomeTheme.CLASSIC)
    }

    fun set(c: Context, theme: HomeTheme) {
        picked = theme
        prefs(c).edit().putString("theme", theme.name).apply()
        JourneyHomeWidget.refreshAll(c.applicationContext)
    }
}

@Composable internal fun ThemeCard() = CardX(L("ثيم التطبيق", "App theme")) {
    var open by remember { mutableStateOf(false) }
    OutlinedButton({ open = true }, Modifier.fillMaxWidth()) { Text(L(ThemeState.picked.ar, ThemeState.picked.en)) }
    if (open) ThemePickerDialog { open = false }
}

internal fun faultCodes(s: VehicleState): List<String> {
    val stored = runCatching { val a = JSONArray(s.dtc); (0 until a.length()).map { a.getString(it) } }
        .getOrElse { if (s.dtc.isBlank()) emptyList() else listOf(s.dtc) }
    return (stored + s.pendingCodes.codes() + s.permanentCodes.codes()).filter { it.isNotBlank() }.distinct()
}

private class Command(val icon: ImageVector, val title: String, val color: Color, val on: Boolean, val run: () -> Unit)

/** The car, its readings and the commands, drawn by the chosen theme. */
@Composable internal fun ThemedHome(vm: JourneyViewModel, s: VehicleState, go: (Int) -> Unit) {
    val theme = ThemeState.current
    val ctx = LocalContext.current
    val ink = MaterialTheme.colorScheme.onSurface
    val muted = ink.copy(alpha = .6f)

    val fuel = if (s.fuelValid) s.fuel else null
    val fuelText = fuel?.let { "${CarCare.shownPercent(it)}%" } ?: "—"
    val rangeText = fuel?.let { "${CarCare.rangeKm(it / 100.0 * CarCare.tankLiters).toInt()} " + L("كم", "km") } ?: "—"
    val voltsText = if (s.battery > 0) "%.1f V".format(java.util.Locale.US, s.battery) else "—"
    val codes = faultCodes(s)
    val faultsText = if (codes.isNotEmpty()) "${codes.size}" else if (s.dtcResult.isNotBlank()) L("ماكو", "None") else "—"

    val parts = mutableListOf(if (s.online) L("متصلة", "Online") else L("غير متصلة", "Offline"))
    if (s.online && s.canLockValid) parts.add(if (s.canLocked) L("مقفلة", "Locked") else L("مفتوحة", "Unlocked"))
    if (s.online && s.rpmValid) parts.add(if (s.engineRunning) L("المحرك شغال", "Engine running") else L("المحرك طافي", "Engine off"))
    val summary = parts.joinToString(" · ")
    val powerText = if (!s.online) L("غير متاح", "Unavailable") else if (s.remotePowered) L("مشتغلة", "On") else L("طافية", "Off")
    val gpsText = if (s.online && s.gpsValid) L("على الخريطة", "On the map") else L("ماكو GPS", "No GPS")

    val lock = Command(Icons.Default.Lock, L("قفل", "Lock"), Color(0xFF3B82F6), s.feedbackLock) { vm.send("lock") }
    val unlock = Command(Icons.Default.LockOpen, L("فتح", "Unlock"), Color(0xFF22C55E), s.feedbackUnlock) { vm.send("unlock") }
    val start = Command(Icons.Default.PowerSettingsNew, L("تشغيل", "Start"), Color(0xFFF97316), s.feedbackStart) { (ctx as? MainActivity)?.requestAction("start") }
    val alarm = Command(Icons.Default.NotificationsActive, L("إنذار", "Alarm"), Color(0xFFEF4444), s.feedbackAlarm) { vm.send("horn") }
    val remote = Command(Icons.Default.VpnKey, L("الريموت", "Remote"), Color(0xFFA855F7), s.online && s.remotePowered) {
        vm.send(if (s.remotePowered) "remote_power_off" else "remote_power_on")
    }
    val place = Command(Icons.Default.NearMe, L("الموقع", "Location"), Color(0xFF22D3EE), false) { go(4) }
    val main = listOf(lock, unlock, start, alarm)

    @Composable fun panel(content: @Composable ColumnScope.() -> Unit) = Column(
        Modifier.fillMaxWidth().clip(RoundedCornerShape(theme.corner)).background(theme.card.copy(alpha = if (theme.dark) .55f else 1f))
            .border(theme.edgeWidth, theme.edge(ink), RoundedCornerShape(theme.corner)).padding(12.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp), content = content)

    @Composable fun row(c: Command, title: String, value: String) = Row(
        Modifier.fillMaxWidth().clickable { c.run() }.padding(vertical = 12.dp), verticalAlignment = Alignment.CenterVertically) {
        Icon(c.icon, null, Modifier.size(20.dp), tint = theme.accent)
        Spacer(Modifier.width(12.dp)); Text(title, Modifier.weight(1f)); Text(value, color = muted, fontSize = 13.sp)
    }

    @Composable fun extraRows() {
        row(remote, L("طاقة الريموت", "Remote power"), powerText)
        HorizontalDivider(color = ink.copy(alpha = .1f))
        row(place, L("موقع السيارة", "Car location"), gpsText)
    }

    @Composable fun stats(color: Color) = Row(Modifier.fillMaxWidth()) {
        listOf(Triple(fuelText, L("البانزين", "Fuel"), color), Triple(rangeText, L("يكفي", "Range"), color),
            Triple(voltsText, L("البطارية", "Battery"), color),
            Triple(faultsText, L("الأعطال", "Faults"), if (codes.isNotEmpty()) Color(0xFFF97316) else color)).forEachIndexed { i, (v, t, c) ->
            Column(Modifier.weight(1f).clickable(enabled = i == 3) { go(1) }, horizontalAlignment = Alignment.CenterHorizontally) {
                Text(v, fontWeight = FontWeight.Bold, fontSize = 17.sp, color = c, maxLines = 1)
                Text(t, fontSize = 11.sp, color = muted)
            }
        }
    }

    @Composable fun tiles(commands: List<Command>, plain: Color, fill: Color, onFill: Color, outlined: Boolean) =
        Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(8.dp)) {
            commands.forEach { c ->
                val tint = if (outlined) c.color else if (c.on) onFill else plain
                Column(Modifier.weight(1f).clip(RoundedCornerShape(18.dp))
                    .background(if (outlined) c.color.copy(alpha = if (c.on) .35f else .08f) else if (c.on) theme.accent else fill)
                    .border(1.dp, if (outlined) c.color else ink.copy(alpha = .08f), RoundedCornerShape(18.dp))
                    .clickable { c.run() }.padding(vertical = 13.dp),
                    horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(5.dp)) {
                    Icon(c.icon, c.title, tint = tint)
                    Text(c.title, fontSize = 12.sp, color = if (outlined) ink else tint, fontWeight = FontWeight.Bold)
                }
            }
        }

    @Composable fun round(c: Command, size: Int, color: Color, ring: Color) = Column(
        Modifier.size(size.dp).clip(CircleShape).background(if (c.on) color else Color.Transparent)
            .border(1.5.dp, ring, CircleShape).clickable { c.run() },
        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
        Icon(c.icon, c.title, tint = if (c.on) Color.Black else color)
        Text(c.title, fontSize = 11.sp, color = if (c.on) Color.Black else color)
    }

    @Composable fun gauge(value: String, fraction: Float, title: String, color: Color) =
        Column(horizontalAlignment = Alignment.CenterHorizontally) {
            Box(Modifier.size(112.dp), contentAlignment = Alignment.Center) {
                androidx.compose.foundation.Canvas(Modifier.fillMaxSize().padding(6.dp)) {
                    val line = Stroke(10.dp.toPx(), cap = StrokeCap.Round)
                    drawArc(ink.copy(alpha = .10f), 135f, 270f, false, style = line)
                    drawArc(color, 135f, 270f * fraction.coerceIn(0f, 1f), false, style = line)
                }
                Text(value, fontWeight = FontWeight.Bold, fontSize = 22.sp)
            }
            Text(title, fontSize = 12.sp, color = muted)
        }

    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Text(summary, Modifier.fillMaxWidth(), color = muted, fontSize = 13.sp, textAlign = TextAlign.Center)
        when (theme) {
            HomeTheme.LIGHT, HomeTheme.DESERT -> {
                panel { VehicleHero(vm, s) }
                panel { stats(ink) }
                tiles(main, ink, theme.card, Color.White, false)
                panel { extraRows() }
            }
            HomeTheme.SPORT, HomeTheme.NEON -> {
                Row(Modifier.fillMaxWidth().padding(horizontal = 20.dp), Arrangement.SpaceBetween) {
                    gauge(fuelText, (fuel ?: 0) / 100f, L("البانزين", "Fuel"), Color(0xFFFF9F1C))
                    gauge(if (s.battery > 0) "%.1f".format(java.util.Locale.US, s.battery) else "—",
                        ((s.battery - 10.0) / 5.0).toFloat(), L("الفولت", "Volts"), theme.accent)
                }
                VehicleHero(vm, s)
                Text((if (codes.isNotEmpty()) "⚠ " + L("الأعطال", "Faults") + ": ${codes.size} · " else "") + L("البانزين يكفي", "Range") + " $rangeText",
                    Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).background(Color(0x1AFF9F1C)).clickable { go(1) }.padding(10.dp),
                    color = Color(0xFFFFC266), fontSize = 13.sp, textAlign = TextAlign.Center)
                tiles(listOf(lock, unlock, start), ink, theme.card, Color.White, outlined = true)
                tiles(listOf(alarm, remote, place), ink, theme.card, Color.White, outlined = true)
            }
            HomeTheme.GOLD, HomeTheme.SILVER -> {
                Box(Modifier.fillMaxWidth().padding(horizontal = 50.dp).height(1.dp)
                    .background(Brush.horizontalGradient(listOf(Color.Transparent, theme.accent, Color.Transparent))))
                VehicleHero(vm, s)
                stats(theme.accent)
                Row(Modifier.fillMaxWidth(), Arrangement.SpaceEvenly) { main.forEach { round(it, 70, theme.accent, theme.accent) } }
                extraRows()
            }
            HomeTheme.CARBON -> {
                VehicleHero(vm, s)
                stats(ink)
                Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
                    Column(Modifier.size(124.dp).clip(CircleShape)
                        .background(Brush.radialGradient(listOf(Color(0xFFEF3340), Color(0xFF800A14))))
                        .border(5.dp, if (start.on) Color(0xFF22C55E) else Color.White.copy(alpha = .15f), CircleShape)
                        .clickable { start.run() },
                        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
                        Icon(start.icon, start.title, Modifier.size(44.dp), tint = Color.White)
                        Text(start.title, color = Color.White, fontWeight = FontWeight.Bold)
                    }
                }
                tiles(listOf(lock, unlock, alarm), ink, theme.card, Color.White, false)
                extraRows()
            }
            HomeTheme.GLASS, HomeTheme.OCEAN, HomeTheme.SUNSET, HomeTheme.FOREST, HomeTheme.VIOLET -> {
                panel { VehicleHero(vm, s) }
                panel { stats(Color.White) }
                panel { tiles(main, Color.White, Color.White.copy(alpha = .08f), Color.Black, false) }
                panel { extraRows() }
            }
            HomeTheme.CLUSTER -> {
                DodgeClusterView(if (s.online && s.rpmValid) s.rpm else null, if (s.online && s.speedValid) s.speed else null,
                    if (s.online && s.coolantValid) s.coolant else null, fuel, if (s.gearValid) s.gear else "",
                    if (rangeText == "—") "" else L("يكفي ", "") + rangeText)
                Row(Modifier.fillMaxWidth().padding(horizontal = 6.dp), Arrangement.SpaceBetween, Alignment.CenterVertically) {
                    @Composable fun light(icon: ImageVector, lit: Boolean, color: Color) =
                        Icon(icon, null, Modifier.size(19.dp), tint = if (lit) color else Color.White.copy(alpha = .14f))
                    val orange = Color(0xFFF97316)
                    light(Icons.Default.Build, codes.isNotEmpty(), orange)
                    light(if (s.canLockValid && !s.canLocked) Icons.Default.LockOpen else Icons.Default.Lock, s.online && s.canLockValid,
                        if (s.canLocked) Color(0xFF22C55E) else orange)
                    light(Icons.Default.MeetingRoom, s.online && s.doorsValid && s.doorOpenMask != 0, Color(0xFFEF4444))
                    light(Icons.Default.Highlight, s.online && s.lightsValid && s.headlightsOn, Color(0xFF22C55E))
                    light(Icons.Default.LocalGasStation, fuel != null && fuel <= 15, orange)
                    light(Icons.Default.BatteryAlert, s.battery > 6 && s.battery < 11.8, Color(0xFFEF4444))
                    Text(voltsText, fontSize = 12.sp, color = Color.White.copy(alpha = .6f))
                }
                Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp))
                    .background(Brush.verticalGradient(listOf(Color(0xFF290A0F), Color(0xFF080808))))
                    .border(3.dp, Color(0xFF9E9E9E), RoundedCornerShape(14.dp))) {
                    Row(Modifier.fillMaxWidth().background(Color.Black.copy(alpha = .6f)).padding(horizontal = 10.dp, vertical = 5.dp)) {
                        Text(summary, Modifier.weight(1f), fontSize = 12.sp, color = Color.White)
                        Text(java.text.DateFormat.getTimeInstance(java.text.DateFormat.SHORT).format(java.util.Date()), fontSize = 12.sp, color = Color.White)
                    }
                    Box(Modifier.fillMaxWidth().height(2.dp).background(Color.Red))
                    VehicleHero(vm, s)
                }
                Row(Modifier.fillMaxWidth(), Arrangement.SpaceEvenly) {
                    main.forEach { c ->
                        Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(4.dp)) {
                            Box(Modifier.size(66.dp).clip(CircleShape)
                                .background(Brush.radialGradient(if (c.on) listOf(Color(0xFFE61F2B), Color(0xFF4D0308)) else listOf(Color(0xFF3D3D3D), Color(0xFF0D0D0D))))
                                .border(3.dp, Brush.linearGradient(listOf(Color.White, Color.Gray, Color.White.copy(alpha = .7f))), CircleShape)
                                .clickable { c.run() }, contentAlignment = Alignment.Center) { Icon(c.icon, c.title, tint = Color.White) }
                            Text(c.title, fontSize = 11.sp, color = Color.White.copy(alpha = .75f))
                        }
                    }
                }
                extraRows()
            }
            HomeTheme.UCONNECT -> {
                Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(18.dp)).background(Color(0xFF050505))
                    .border(2.dp, Color.White.copy(alpha = .28f), RoundedCornerShape(18.dp)).padding(8.dp)) {
                    Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp))
                        .background(Brush.verticalGradient(listOf(Color(0xFF212633), Color(0xFF0A0D12)))), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        Row(Modifier.fillMaxWidth().background(Color.Black.copy(alpha = .55f)).padding(horizontal = 12.dp, vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                            Text(java.text.DateFormat.getTimeInstance(java.text.DateFormat.SHORT).format(java.util.Date()), Modifier.weight(1f), fontWeight = FontWeight.Bold, color = Color.White)
                            Icon(if (s.online) Icons.Default.Wifi else Icons.Default.WifiOff, null, Modifier.size(18.dp), tint = Color.White)
                            Spacer(Modifier.width(8.dp)); Text(voltsText, fontSize = 12.sp, color = Color.White)
                        }
                        Text(summary, Modifier.fillMaxWidth(), fontSize = 12.sp, color = Color.White.copy(alpha = .7f), textAlign = TextAlign.Center)
                        VehicleHero(vm, s)
                        val map = Command(Icons.Default.Map, L("الخريطة", "Map"), Color(0xFF22D3EE), false) { go(4) }
                        for (line in (main + listOf(remote, map)).chunked(3)) Row(Modifier.fillMaxWidth().padding(horizontal = 8.dp), Arrangement.spacedBy(8.dp)) {
                            line.forEach { c ->
                                Column(Modifier.weight(1f).clip(RoundedCornerShape(8.dp))
                                    .background(Brush.verticalGradient(if (c.on) listOf(Color(0xFFE5202A), Color(0xFF73080F)) else listOf(Color(0xFF3D3D3D), Color(0xFF171717))))
                                    .border(1.dp, Color.White.copy(alpha = .18f), RoundedCornerShape(8.dp)).clickable { c.run() }.padding(vertical = 14.dp),
                                    horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(6.dp)) {
                                    Icon(c.icon, c.title, tint = Color.White)
                                    Text(c.title, fontSize = 12.sp, color = Color.White, fontWeight = FontWeight.Bold)
                                }
                            }
                        }
                        Box(Modifier.fillMaxWidth().height(2.dp).background(Color.Red))
                        Box(Modifier.padding(bottom = 8.dp)) { stats(Color.White) }
                    }
                }
                extraRows()
            }
            HomeTheme.MAP -> {
                Box(Modifier.fillMaxWidth().height(240.dp).clip(RoundedCornerShape(24.dp))) {
                    JourneyOsmMap(s.latitude, s.longitude, s.gpsValid, true, emptyList(), L("سيارتك", "Your car"), Modifier.fillMaxSize())
                    // A tap opens the map page; the small map itself stays still.
                    Box(Modifier.fillMaxSize().clickable { go(4) })
                }
                panel {
                    VehicleHero(vm, s)
                    stats(ink)
                    tiles(main, ink, Color.White.copy(alpha = .06f), Color.Black, false)
                    row(remote, L("طاقة الريموت", "Remote power"), powerText)
                }
            }
            else -> {
                VehicleHero(vm, s)
                Column(Modifier.fillMaxWidth().padding(horizontal = 28.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                    Text(rangeText, fontSize = 44.sp, fontWeight = FontWeight.Thin)
                    LinearProgressIndicator(progress = { (fuel ?: 0) / 100f }, modifier = Modifier.fillMaxWidth(), color = Color.White)
                    Text(L("البانزين", "Fuel") + " $fuelText · $voltsText", fontSize = 12.sp, color = muted)
                }
                Row(Modifier.fillMaxWidth().clip(CircleShape).background(Color.White.copy(alpha = .10f)).padding(vertical = 8.dp), Arrangement.SpaceEvenly) {
                    main.forEach { c -> IconButton({ c.run() }) { Icon(c.icon, c.title, tint = if (c.on) Color(0xFF22C55E) else Color.White) } }
                }
                extraRows()
                HorizontalDivider(color = ink.copy(alpha = .1f))
                row(Command(Icons.Default.MedicalServices, "", theme.accent, false) { go(1) }, L("الأعطال", "Faults"), faultsText)
            }
        }
    }
}
