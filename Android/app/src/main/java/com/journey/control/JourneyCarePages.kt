package com.journey.control

import android.content.Context
import android.content.Intent
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Canvas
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
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import org.json.JSONArray
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale

private val Green = Color(0xFF22C55E)
private val Orange = Color(0xFFF97316)
private val Red = Color(0xFFEF4444)
private const val DAY_MS = 86_400_000L

private fun f1(v: Double) = String.format(Locale.US, "%.1f", v)
private fun f0(v: Double) = String.format(Locale.US, "%.0f", v)

// ---------------- smart assistant ----------------
data class Insight(val title: String, val detail: String, val advice: String, val level: Int) // 0 info, 1 attention, 2 critical
data class CarReport(val score: Int, val summary: String, val insights: List<Insight>)

object CarAnalysis {
    fun report(c: Context, en: Boolean, s: VehicleState): CarReport {
        fun t(ar: String, e: String) = if (en) JourneyI18n.t(e) else ar
        val out = mutableListOf<Insight>()
        val now = System.currentTimeMillis()
        val live = s.online
        // engine
        if (live && s.coolantValid) {
            if (s.coolant >= 112) out += Insight(t("حرارة المحرك عالية كلش", "Engine is very hot"), "${s.coolant}°C", t("وقف السيارة بمكان آمن وطفيها، وافحص الماي والمروحة.", "Stop safely, switch off and check the coolant and fan."), 2)
            else if (s.coolant >= 106) out += Insight(t("حرارة المحرك عالية", "Engine temperature is high"), "${s.coolant}°C", t("خفف السرعة وراقب الحرارة، وافحص مستوى الماي.", "Ease off and watch the temperature; check the coolant level."), 1)
            if (s.engineRunning && CarCare.runningSince > 0 && now - CarCare.runningSince > 20 * 60_000 && s.coolant < 75)
                out += Insight(t("المحرك ما يوصل حرارته الطبيعية", "Engine stays cold"), "${s.coolant}°C " + t("بعد 20 دقيقة", "after 20 minutes"), t("غالباً الثرموستات مفتوح وعاطل. يزيد صرف البانزين.", "Usually a stuck-open thermostat. It raises fuel use."), 1)
        }
        if (live && s.engineRunning && s.battery in 6.0..18.0) {
            if (s.battery < 13.0) out += Insight(t("الدينمو ما يشحن زين", "Alternator charging low"), f1(s.battery) + " V", t("الطبيعي 13.5–14.7 فولت والمحرك شغال. افحص الدينمو والقايش.", "Normal is 13.5–14.7 V with the engine on. Check the alternator and belt."), 1)
            else if (s.battery > 14.9) out += Insight(t("فولتية الشحن عالية", "Charging voltage high"), f1(s.battery) + " V", t("افحص منظم الدينمو، الشحن الزايد يضر البطارية.", "Check the regulator; overcharging harms the battery."), 1)
        }
        // battery history
        val bat = CarCare.batteryLog()
        val rest = bat.filter { !it.running }
        rest.filter { it.t > now - DAY_MS }.minOfOrNull { it.v }?.let { m ->
            if (m < 11.8) out += Insight(t("البطارية واطية كلش وهي واكفة", "Battery very low at rest"), f1(m) + " V", t("اشحنها أو افحصها، ممكن السيارة ما تشتغل.", "Charge or test it; the car may not start."), 2)
            else if (m < 12.0) out += Insight(t("البطارية واطية وهي واكفة", "Battery low at rest"), f1(m) + " V", t("سوق مشوار طويل أو افحص البطارية.", "Take a longer drive or have it tested."), 1)
        }
        val wk = rest.filter { it.t > now - 7 * DAY_MS }.map { it.v }
        val prevWk = rest.filter { it.t in (now - 14 * DAY_MS)..(now - 7 * DAY_MS) }.map { it.v }
        if (wk.size >= 10 && prevWk.size >= 10 && prevWk.average() - wk.average() >= 0.2)
            out += Insight(t("البطارية دا تضعف", "Battery is weakening"), f1(prevWk.average()) + " → " + f1(wk.average()) + " V", t("معدلها نزل عن الأسبوع الفات. افحصها قبل الشتا.", "Its average dropped from last week. Have it tested."), 1)
        // fuel
        val cons = CarCare.consumption()
        if (live && s.fuelValid && s.fuel <= 12) {
            val km = CarCare.rangeKm(s.fuel / 100.0 * CarCare.tankLiters)
            val fill = (100 - s.fuel) / 100.0 * CarCare.tankLiters * CarCare.price
            out += Insight(t("البانزين قليل", "Fuel is low"), "${s.fuel}% • " + t("يكفي تقريباً ${f0(km)} كم", "about ${f0(km)} km left"), t("تعبئة كاملة تكلف تقريباً ", "A full tank costs about ") + CarCare.money(c, fill), 1)
        }
        CarCare.measuredConsumption()?.let { m ->
            if (m > 15.5) out += Insight(t("صرف البانزين عالي", "High fuel consumption"), f1(m) + t(" لتر/100 كم", " L/100 km"), t("افحص هوا التايرات وفلتر الهواء والبلكات، وخفف الدعس.", "Check tyre pressure, air filter and plugs; drive gentler."), 1)
            else out += Insight(t("معدل الصرف", "Fuel consumption"), f1(m) + t(" لتر/100 كم", " L/100 km") + " • " + CarCare.money(c, m / 100 * CarCare.price) + t(" للكيلومتر", " per km"), t("محسوب من التعبئات أو نزول الخزان.", "Measured from refuels or the tank going down."), 0)
        }
        val cal = Calendar.getInstance().apply { set(Calendar.DAY_OF_MONTH, 1); set(Calendar.HOUR_OF_DAY, 0); set(Calendar.MINUTE, 0) }
        val thisMonth = CarCare.fuelSpent(cal.timeInMillis, now)
        val endPrev = cal.timeInMillis - 1; cal.add(Calendar.MONTH, -1)
        val lastMonth = CarCare.fuelSpent(cal.timeInMillis, endPrev)
        if (lastMonth > 0 && thisMonth > lastMonth * 1.2) out += Insight(t("صرفت أكثر هالشهر", "Spending more this month"), CarCare.money(c, thisMonth) + t(" مقابل ", " vs ") + CarCare.money(c, lastMonth), t("قارن مشاويرك ويه الشهر الفات.", "Compare with last month's driving."), 0)
        // maintenance
        if (CarCare.odometer() == null) out += Insight(t("اكتب عداد السيارة", "Enter the odometer"), t("حتى تشتغل مواعيد الصيانة بالكيلومترات.", "So maintenance by distance works."), t("من «سيارتي» ← الصيانة.", "In My car › Maintenance."), 0)
        for (m in CarCare.maintenance()) {
            val u = CarCare.usage(m)
            val name = CarCare.maintTitle(en, m.id)
            if (u.fraction >= 1) out += Insight(t("فات موعد: ", "Overdue: ") + name, u.kmLeft?.let { f0(-it) + t(" كم متأخر", " km over") } ?: t("حسب الوقت", "by time"), t("سويها وعلّمها «انسوت» من صفحة الصيانة.", "Do it and mark it done in Maintenance."), 1)
            else if (u.fraction >= 0.9) out += Insight(t("قرب موعد: ", "Due soon: ") + name, u.kmLeft?.let { t("باقي ${f0(it)} كم", "${f0(it)} km left") } ?: u.daysLeft?.let { t("باقي $it يوم", "$it days left") } ?: "", t("خطط لها قريباً.", "Plan it soon."), 0)
        }
        // driving
        val week = CarCare.range(now - 6 * DAY_MS, now)
        if (week.trips >= 5 && week.km / week.trips < 5) out += Insight(t("أغلب مشاويرك قصيرة", "Mostly short trips"), t("${week.trips} مشوار بمعدل ${f1(week.km / week.trips)} كم", "${week.trips} trips, ${f1(week.km / week.trips)} km average"), t("المشاوير القصيرة تضعف البطارية وتزيد الصرف. سوق مشوار طويل مرة بالأسبوع.", "Short trips drain the battery and raise consumption. Take a longer drive weekly."), 0)
        if (week.maxKph >= 140) out += Insight(t("سرعة عالية هالأسبوع", "High speed this week"), "${week.maxKph} " + t("كم/س", "km/h"), t("انتبه، الصرف والخطر يزيدون كلش فوق 120.", "Careful: consumption and risk rise sharply above 120."), 1)
        // tyres
        if (s.tirePsi.size == 4) {
            val names = if (en) listOf("front left", "front right", "rear left", "rear right") else listOf("الأمامي اليسار", "الأمامي اليمين", "الخلفي اليسار", "الخلفي اليمين")
            s.tirePsi.forEachIndexed { i, p ->
                if (p < 22) out += Insight(t("تاير ${names[i]} ناقص هوا كلش", "Tyre ${names[i]} very low"), "${f0(p)} PSI", t("لا تسوق عليه بسرعة، افحصه هسه. الطبيعي حدود 35.", "Don't drive fast on it; check it now. Normal is about 35."), 2)
                else if (p < 28) out += Insight(t("تاير ${names[i]} ناقص هوا", "Tyre ${names[i]} low"), "${f0(p)} PSI", t("املاه للضغط الطبيعي حدود 35 PSI.", "Fill to about 35 PSI."), 1)
            }
            if (s.tirePsi.max() - s.tirePsi.min() >= 4) out += Insight(t("التايرات مو متساوية", "Uneven tyre pressure"), s.tirePsi.joinToString(" / ") { f0(it) }, t("ساوي الهوا بالأربعة.", "Even out all four."), 1)
        }
        // fault codes
        val codes = (s.dtc.codes() + s.pendingCodes.codes() + s.permanentCodes.codes()).distinct()
        for (code in codes) {
            val e = TroubleCodes.describe(en, code)
            out += Insight("${e.code} • ${e.title}", t("كود عطل", "Fault code"), e.advice, if (e.severity == 2) 2 else 1)
        }
        val crit = out.count { it.level == 2 }; val att = out.count { it.level == 1 }
        val score = (100 - crit * 30 - att * 10).coerceIn(0, 100)
        val summary = when {
            crit > 0 -> t("اكو شي يحتاج انتباهك هسه.", "Something needs your attention now.")
            att > 0 -> t("السيارة زينة، بس اكو ملاحظات.", "The car is fine, with a few notes.")
            !live -> t("ما متصل هسه. الملاحظات من السجل المحفوظ.", "Not connected now. Notes come from the saved history.")
            else -> t("كلشي طبيعي.", "Everything looks normal.")
        }
        return CarReport(score, summary, out.sortedByDescending { it.level })
    }
}

fun String.codes(): List<String> {
    val t = trim()
    if (t.isEmpty() || t == "[]") return emptyList()
    return runCatching { val a = JSONArray(t); (0 until a.length()).map { a.getString(it) } }.getOrElse { t.split(',', ' ', ';') }
        .map { it.trim().uppercase() }.filter { it.length == 5 }
}

fun carShareText(en: Boolean, s: VehicleState, ctx: Context): String? {
    var lat = s.latitude; var lon = s.longitude
    if (!(s.gpsValid && (lat != 0.0 || lon != 0.0))) {
        val last = JourneyHistory.load(ctx).lastOrNull() ?: return null
        lat = last.lat; lon = last.lon
    }
    val p = String.format(Locale.US, "%.6f,%.6f", lat, lon)
    return (if (en) JourneyI18n.t("My car Sayarti IQ is here:\n") else "موقع سيارتي Sayarti IQ:\n") +
        "https://maps.google.com/?q=$p\nhttps://maps.apple.com/?ll=$p&q=Sayarti IQ"
}

// ---------------- page ----------------
@Composable fun MyCarPage(vm: JourneyViewModel, s: VehicleState) {
    var sec by rememberSaveable { mutableIntStateOf(0) }
    var tick by remember { mutableIntStateOf(0) }
    val ctx = LocalContext.current
    val device by vm.selectedDeviceID.collectAsState()
    LaunchedEffect(device) { CarCare.use(ctx, device) }
    Page {
        Segments(listOf(L("المساعد", "Assistant"), L("البانزين", "Fuel"), L("إحصائيات", "Stats"), L("الصيانة", "Service"), L("البطارية", "Battery")), sec) { sec = it }
        key(tick) {
            when (sec) {
                0 -> AssistantSection(vm, s)
                1 -> FuelSection(s) { tick++ }
                2 -> StatsSection()
                3 -> { MaintenanceSection { tick++ }; CarPapersCard(device); WorkshopReportButton(s) }
                else -> BatterySection(s)
            }
        }
        Spacer(Modifier.height(90.dp))
    }
}

@Composable private fun Note(t: String) = Text(t, fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurface.copy(alpha = .6f))
private fun levelColor(l: Int) = when (l) { 2 -> Red; 1 -> Orange; else -> Cyan }

@Composable private fun AssistantSection(vm: JourneyViewModel, s: VehicleState) {
    val ctx = LocalContext.current
    val en = English.current
    val r = CarAnalysis.report(ctx, en, s)
    GlassCard {
        Row(verticalAlignment = Alignment.CenterVertically) {
            val col = if (r.score >= 80) Green else if (r.score >= 50) Orange else Red
            Box(Modifier.size(86.dp), contentAlignment = Alignment.Center) {
                Canvas(Modifier.fillMaxSize()) {
                    drawArc(col.copy(alpha = .18f), 0f, 360f, false, style = Stroke(10f))
                    drawArc(col, -90f, 360f * r.score / 100f, false, style = Stroke(10f, cap = StrokeCap.Round))
                }
                Text("${r.score}", fontSize = 26.sp, fontWeight = FontWeight.Black, color = col)
            }
            Spacer(Modifier.width(14.dp))
            Column(Modifier.weight(1f)) {
                Text(L("صحة السيارة", "Car health"), fontWeight = FontWeight.Bold, fontSize = 17.sp)
                Text(r.summary, fontSize = 13.sp, color = MaterialTheme.colorScheme.onSurface.copy(alpha = .7f))
            }
        }
    }
    if (r.insights.isEmpty()) GlassCard { Note(L("ماكو ملاحظات هسه. الملاحظات تتجمع من سجل البانزين والبطارية والصيانة.", "No notes yet. They build up from the fuel, battery and service history.")) }
    r.insights.forEach { i ->
        var open by remember(i.title) { mutableStateOf(false) }
        GlassCard {
            Row(Modifier.fillMaxWidth().clickable { open = !open }, verticalAlignment = Alignment.CenterVertically) {
                Icon(when (i.level) { 2 -> Icons.Default.Error; 1 -> Icons.Default.Warning; else -> Icons.Default.Info }, null, tint = levelColor(i.level))
                Spacer(Modifier.width(10.dp))
                Column(Modifier.weight(1f)) {
                    Text(i.title, fontWeight = FontWeight.Bold, fontSize = 14.sp)
                    if (i.detail.isNotEmpty()) Text(i.detail, fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurface.copy(alpha = .65f))
                }
                Icon(if (open) Icons.Default.ExpandLess else Icons.Default.ExpandMore, null)
            }
            if (open) Text(i.advice, fontSize = 13.sp, color = levelColor(i.level))
        }
    }
    ReadingsCard(s)
    GlassCard {
        SectionTitle(L("أكواد الأعطال", "Fault codes"), Icons.Default.MedicalServices)
        val codes = (s.dtc.codes() + s.pendingCodes.codes() + s.permanentCodes.codes()).distinct()
        if (codes.isEmpty()) Note(if (s.dtcResult.isNotBlank()) L("آخر فحص: ماكو أكواد.", "Last scan: no codes.") else L("دوس «فحص الأعطال» حتى تقرا الأكواد. القراءة توكف 3 ثواني بس.", "Tap “Scan faults” to read codes. Live readings pause for about 3 seconds."))
        codes.forEach { code ->
            val e = TroubleCodes.describe(en, code)
            val kind = when { s.permanentCodes.codes().contains(code) -> L("دائم", "permanent"); s.pendingCodes.codes().contains(code) -> L("معلق", "pending"); else -> L("مخزن", "stored") }
            Row(verticalAlignment = Alignment.Top) {
                Box(Modifier.padding(top = 5.dp).size(9.dp).clip(CircleShape).background(when (e.severity) { 2 -> Red; 1 -> Orange; else -> Cyan }))
                Spacer(Modifier.width(8.dp))
                Column { Text("${e.code} • ${e.title}", fontWeight = FontWeight.Bold, fontSize = 13.sp); Text("$kind — ${e.advice}", fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurface.copy(alpha = .65f)) }
            }
        }
        OutlinedButton({ vm.send("obd_scan_dtc") }, enabled = s.online && !s.dtcBusy) { Text(if (s.dtcBusy) L("جاري الفحص…", "Scanning…") else L("فحص الأعطال", "Scan faults")) }
    }
    GlassCard {
        SectionTitle(L("مشاركة موقع السيارة", "Share car location"), Icons.Default.Share)
        Note(L("يرسل رابط Google Maps وApple Maps لأي شخص.", "Sends a Google Maps and Apple Maps link to anyone."))
        Button({
            val text = carShareText(en, s, ctx)
            if (text != null) ctx.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, text), null))
        }) { Icon(Icons.Default.Share, null); Spacer(Modifier.width(6.dp)); Text(L("شارك الموقع", "Share location")) }
    }
}

@Composable private fun ReadingsCard(s: VehicleState) {
    GlassCard {
        SectionTitle(L("قراءات السيارة", "Car readings"), Icons.Default.TireRepair)
        val p = s.tirePsi.takeIf { it.size == 4 }
        CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) { TireCell(L("أمامي يسار", "Front left"), p?.get(0), Modifier.weight(1f)); TireCell(L("أمامي يمين", "Front right"), p?.get(1), Modifier.weight(1f)) }
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) { TireCell(L("خلفي يسار", "Rear left"), p?.get(2), Modifier.weight(1f)); TireCell(L("خلفي يمين", "Rear right"), p?.get(3), Modifier.weight(1f)) }
            }
        }
        Row2(L("حرارة الجو", "Outside temperature"), s.outsideTemp?.let { "$it°C" } ?: "—")
        if (s.fuelValid) Row2(L("المسافة الباقية (حساب التطبيق)", "Range (app)"), f0(CarCare.rangeKm(s.fuel / 100.0 * CarCare.tankLiters)) + " " + L("كم", "km"))
        Row2(L("المسافة الباقية (الطبلون)", "Range (cluster)"), s.rangeKm?.let { "$it " + L("كم", "km") } ?: "—")
        if (p == null && s.outsideTemp == null && s.rangeKm == null) Note(L("هذني القراءات تطلع بعد مشوار الفحص، لما نلكى رسائلهن بالسيارة.", "These appear after the test drive, once their messages are found in the car."))
    }
}

private fun tireColor(v: Double?) = when { v == null -> Color.Gray; v < 22 -> Red; v < 28 -> Orange; else -> Green }
@Composable private fun TireCell(label: String, v: Double?, m: Modifier) {
    Column(m.clip(RoundedCornerShape(12.dp)).background(tireColor(v).copy(alpha = .12f)).padding(10.dp), horizontalAlignment = Alignment.CenterHorizontally) {
        Text(v?.let { f0(it) } ?: "--", fontSize = 22.sp, fontWeight = FontWeight.Black, color = tireColor(v))
        Text("PSI • $label", fontSize = 11.sp, color = MaterialTheme.colorScheme.onSurface.copy(alpha = .6f))
    }
}

/** Tyre pressure around the home picture and outside temperature above it (car faces the viewer, driver side on the right). */
@Composable fun TireTempOverlay(s: VehicleState, m: Modifier) {
    val ctx = androidx.compose.ui.platform.LocalContext.current
    val p = CarPresence.tires(ctx, s)
    LaunchedEffect(s.latitude, s.longitude, s.lastPacket / 60000) { CarWeather.refresh(s.latitude, s.longitude) }
    CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
        BoxWithConstraints(m) {
            val w = maxWidth; val h = maxHeight
            @Composable fun badge(v: Double?, x: Float, y: Float) {
                if (v == null) return
                Column(Modifier.offset(w * x - 25.dp, h * y - 21.dp).size(50.dp, 42.dp).clip(RoundedCornerShape(10.dp)).background(Color.Black.copy(alpha = .45f))
                    .border(1.dp, tireColor(v).copy(alpha = .55f), RoundedCornerShape(10.dp)), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
                    Text(f0(v), fontSize = 16.sp, fontWeight = FontWeight.Bold, color = tireColor(v))
                    Text("PSI", fontSize = 9.sp, color = Color.White.copy(alpha = .6f))
                }
            }
            badge(p[3], .10f, .28f)   // rear right
            badge(p[1], .09f, .74f)   // front right
            badge(p[2], .90f, .28f)   // rear left (driver)
            badge(p[0], .91f, .74f)   // front left (driver)
            // Weather above the car, the car's outside sensor below it, the cabin on the windshield.
            @Composable fun temp(value: Int?, icon: androidx.compose.ui.graphics.vector.ImageVector, c: Color, mod: Modifier) {
                if (value == null) return
                Row(mod.clip(CircleShape).background(Color.Black.copy(alpha = .5f)).border(1.dp, c.copy(alpha = .45f), CircleShape).padding(horizontal = 10.dp, vertical = 4.dp),
                    verticalAlignment = Alignment.CenterVertically) {
                    Icon(icon, null, Modifier.size(14.dp), tint = c)
                    Text("$value°", fontSize = 14.sp, fontWeight = FontWeight.Bold, color = c)
                }
            }
            temp(CarWeather.temperature.value?.let { Math.round(it).toInt() }, Icons.Default.WbCloudy, Color(0xFF22D3EE), Modifier.align(Alignment.TopCenter))
            temp(CarPresence.outside(ctx, s), Icons.Default.Thermostat, Color(0xFFFACC15), Modifier.align(Alignment.BottomCenter))
            temp(CarPresence.cabin(ctx, s)?.let { Math.round(it).toInt() }, Icons.Default.DirectionsCar, Color(0xFFFB923C), Modifier.align(Alignment.TopCenter).offset(y = h * .29f - 31.dp))
        }
    }
}

// ---------------- fuel ----------------
@Composable private fun NumField(label: String, value: String, onChange: (String) -> Unit, m: Modifier = Modifier) =
    OutlinedTextField(value, onChange, m, label = { Text(label, fontSize = 12.sp) }, singleLine = true, keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal))

@Composable private fun FuelSection(s: VehicleState, changed: () -> Unit) {
    val ctx = LocalContext.current
    val en = English.current
    val cons = CarCare.consumption()
    val level = if (s.fuelValid) s.fuel else null
    val inTank = level?.let { it / 100.0 * CarCare.tankLiters }
    FuelGaugeCard(level, inTank, inTank?.let { CarCare.rangeKm(it) })
    FuelMonthsCard(CarCare.fuelLog())
    GlassCard {
        SectionTitle(L("الخزان", "Tank"), Icons.Default.LocalGasStation)
        if (s.fuelValid) {
            val liters = s.fuel / 100.0 * CarCare.tankLiters
            Row2(L("المستوى", "Level"), "${s.fuel}% • ${f1(liters)} " + L("لتر", "L"))
            Row2(L("يكفي تقريباً", "Range about"), f0(CarCare.rangeKm(liters)) + " " + L("كم", "km"))
            Row2(L("كلفة التعبئة الكاملة", "Full fill cost"), CarCare.money(ctx, (CarCare.tankLiters - liters) * CarCare.price))
        } else Note(L("مستوى البانزين غير متاح هسه.", "Fuel level is not available right now."))
    }
    GlassCard {
        SectionTitle(L("الإعدادات", "Settings"), Icons.Default.Tune)
        var price by remember { mutableStateOf(f0(CarCare.price)) }
        var tank by remember { mutableStateOf(f0(CarCare.tankLiters)) }
        var manual by remember { mutableStateOf(CarCare.manualConsumption.takeIf { it > 0 }?.let { f1(it) } ?: "") }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            NumField(L("سعر اللتر (دينار)", "Price per liter (IQD)"), price, { price = it }, Modifier.weight(1f))
            NumField(L("حجم الخزان (لتر)", "Tank (L)"), tank, { tank = it }, Modifier.weight(1f))
        }
        NumField(L("معدل الصرف (لتر/100 كم) — فارغ = تلقائي", "Consumption (L/100 km) — empty = automatic"), manual, { manual = it }, Modifier.fillMaxWidth())
        var idle by remember { mutableStateOf(f1(CarCare.idleRate)) }
        NumField(L("صرف الوكفة والمحرك شغال (لتر/ساعة)", "Idling use (L/hour)"), idle,
            { idle = it; it.toDoubleOrNull()?.takeIf { v -> v in 0.3..5.0 }?.let { v -> CarCare.idleRate = v } }, Modifier.fillMaxWidth())
        val src = when {
            CarCare.manualConsumption > 0 -> L("كتبته انت", "set by you")
            CarCare.consumptionFromRefuels() != null -> L("من التعبئات", "from refuels")
            CarCare.consumptionFromTank() != null -> L("من نزول الخزان", "from the tank going down")
            else -> L("تقديري", "estimate")
        }
        Note(L("المستخدم هسه: ", "In use: ") + f1(cons) + " (" + src + ")" +
            (CarCare.consumptionFromRefuels()?.let { L(" • التعبئات: ", " • refuels: ") + f1(it) } ?: "") +
            (CarCare.consumptionFromTank()?.let { L(" • الخزان: ", " • tank: ") + f1(it) } ?: ""))
        Button({
            price.toDoubleOrNull()?.takeIf { it in 50.0..5000.0 }?.let { CarCare.price = it }
            tank.toDoubleOrNull()?.takeIf { it in 20.0..200.0 }?.let { CarCare.tankLiters = it }
            val m = manual.trim()
            if (m.isEmpty()) CarCare.manualConsumption = 0.0 else m.toDoubleOrNull()?.takeIf { it in 3.0..40.0 }?.let { CarCare.manualConsumption = it }
            changed()
        }) { Text(L("حفظ", "Save")) }
    }
    var editing by remember { mutableStateOf<FuelEntry?>(null) }
    var adding by remember { mutableStateOf(false) }
    GlassCard {
        Row(verticalAlignment = Alignment.CenterVertically) {
            SectionTitle(L("سجل التعبئة", "Refuel log"), Icons.Default.History)
            Spacer(Modifier.weight(1f))
            TextButton({ adding = true }) { Icon(Icons.Default.Add, null); Text(L("إضافة", "Add")) }
        }
        val log = CarCare.fuelLog()
        if (log.isEmpty()) Note(L("التعبئات تتسجل تلقائياً لما يصعد مستوى الخزان 7% أو أكثر.", "Refuels are logged automatically when the tank rises 7% or more."))
        log.forEach { e ->
            Row(Modifier.fillMaxWidth().clickable { editing = e }.padding(vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                Column(Modifier.weight(1f)) {
                    Text(SimpleDateFormat("d/M/yyyy HH:mm", Locale.US).format(Date(e.t)), fontWeight = FontWeight.Bold, fontSize = 13.sp)
                    Text(f1(e.liters) + L(" لتر × ", " L × ") + f0(e.price) + (if (e.after > 0) " • ${f0(e.before)}% → ${f0(e.after)}%" else ""), fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurface.copy(alpha = .6f))
                }
                Text(CarCare.money(ctx, e.cost), color = Cyan, fontWeight = FontWeight.Bold)
            }
            HorizontalDivider(color = MaterialTheme.colorScheme.onSurface.copy(alpha = .08f))
        }
    }
    editing?.let { e ->
        var l by remember(e) { mutableStateOf(f1(e.liters)) }
        var p by remember(e) { mutableStateOf(f0(e.price)) }
        AlertDialog({ editing = null }, title = { Text(L("تعديل التعبئة", "Edit refuel")) }, text = {
            Column { NumField(L("اللترات", "Liters"), l, { l = it }); NumField(L("سعر اللتر", "Price per liter"), p, { p = it }) }
        }, confirmButton = { TextButton({ val lv = l.toDoubleOrNull(); val pv = p.toDoubleOrNull(); if (lv != null && pv != null) CarCare.editFuel(e, lv, pv); editing = null; changed() }) { Text(L("حفظ", "Save")) } },
            dismissButton = { TextButton({ CarCare.deleteFuel(e); editing = null; changed() }) { Text(L("حذف", "Delete"), color = Red) } })
    }
    if (adding) {
        var l by remember { mutableStateOf("") }
        var p by remember { mutableStateOf(f0(CarCare.price)) }
        AlertDialog({ adding = false }, title = { Text(L("إضافة تعبئة", "Add refuel")) }, text = {
            Column { NumField(L("اللترات", "Liters"), l, { l = it }); NumField(L("سعر اللتر", "Price per liter"), p, { p = it }) }
        }, confirmButton = { TextButton({ val lv = l.toDoubleOrNull(); val pv = p.toDoubleOrNull(); if (lv != null && lv > 0 && pv != null) CarCare.addFuel(lv, pv); adding = false; changed() }) { Text(L("إضافة", "Add")) } },
            dismissButton = { TextButton({ adding = false }) { Text(L("إلغاء", "Cancel")) } })
    }
}

// ---------------- stats ----------------
@Composable private fun StatsSection() {
    val ctx = LocalContext.current
    val en = English.current
    val now = System.currentTimeMillis()
    val startToday = Calendar.getInstance().apply { set(Calendar.HOUR_OF_DAY, 0); set(Calendar.MINUTE, 0); set(Calendar.SECOND, 0) }.timeInMillis
    val startMonth = Calendar.getInstance().apply { set(Calendar.DAY_OF_MONTH, 1); set(Calendar.HOUR_OF_DAY, 0); set(Calendar.MINUTE, 0) }.timeInMillis
    for ((title, from) in listOf(L("اليوم", "Today") to startToday, L("آخر 7 أيام", "Last 7 days") to startToday - 6 * DAY_MS, L("هالشهر", "This month") to startMonth)) {
        val r = CarCare.range(from, now)
        val liters = r.km * CarCare.consumption() / 100
        GlassCard {
            SectionTitle(title, Icons.Default.BarChart)
            Row2(L("المسافة", "Distance"), f1(r.km) + L(" كم", " km"))
            Row2(L("المشاوير", "Trips"), "${r.trips}")
            Row2(L("وقت السياقة", "Driving time"), "${r.sec / 3600}h ${(r.sec % 3600) / 60}m")
            Row2(L("معدل السرعة", "Average speed"), if (r.sec > 60) f0(r.km / (r.sec / 3600.0)) + L(" كم/س", " km/h") else "—")
            Row2(L("أعلى سرعة", "Top speed"), if (r.maxKph > 0) "${r.maxKph}" + L(" كم/س", " km/h") else "—")
            Row2(L("البانزين (تقدير)", "Fuel (estimate)"), f1(liters) + L(" لتر • ", " L • ") + CarCare.money(ctx, liters * CarCare.price))
        }
    }
    GlassCard {
        SectionTitle(L("المسافة آخر 7 أيام", "Distance, last 7 days"), Icons.Default.ShowChart)
        val vals = (6 downTo 0).map { CarCare.day(now - it * DAY_MS).km }
        val maxV = (vals.maxOrNull() ?: 0.0).coerceAtLeast(1.0)
        CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
            Row(Modifier.fillMaxWidth().height(120.dp), horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.Bottom) {
                vals.forEachIndexed { i, v ->
                    Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally) {
                        Text(f0(v), fontSize = 10.sp)
                        Box(Modifier.fillMaxWidth().height((80 * v / maxV).dp.coerceAtLeast(2.dp)).clip(RoundedCornerShape(4.dp)).background(Cyan))
                        Text(SimpleDateFormat("E", if (en) Locale.ENGLISH else Locale("ar")).format(Date(now - (6 - i) * DAY_MS)), fontSize = 10.sp)
                    }
                }
            }
        }
    }
    val m = CarCare.lastMonth(en)
    GlassCard {
        SectionTitle(L("تقرير ", "Report: ") + m.label, Icons.Default.Description)
        Row2(L("المسافة", "Distance"), f0(m.km) + L(" كم", " km"))
        Row2(L("المشاوير", "Trips"), "${m.trips}")
        Row2(L("البانزين", "Fuel"), f0(m.liters) + L(" لتر • ", " L • ") + CarCare.money(ctx, m.cost) + if (m.estimated) L(" (تقدير)", " (estimate)") else "")
        Row2(L("أقل فولتية للبطارية", "Lowest battery"), m.minBattery?.let { f1(it) + " V" } ?: "—")
        if (m.overdue.isNotEmpty()) Note(L("صيانة متأخرة: ", "Overdue service: ") + m.overdue.joinToString(if (en) JourneyI18n.t(", ") else "، "))
    }
}

// ---------------- maintenance ----------------
@Composable private fun MaintenanceSection(changed: () -> Unit) {
    val en = English.current
    GlassCard {
        SectionTitle(L("عداد السيارة", "Odometer"), Icons.Default.Speed)
        CarCare.odometer()?.let { Text(f0(it) + L(" كم", " km"), fontSize = 32.sp, fontWeight = FontWeight.Black, modifier = Modifier.fillMaxWidth(), textAlign = androidx.compose.ui.text.style.TextAlign.Center) }
        var odo by remember { mutableStateOf(CarCare.odometer()?.let { f0(it) } ?: "") }
        Note(L("اكتب قراءة العداد مرة وحدة، والتطبيق يزيد عليها المسافة من الـ GPS.", "Enter the reading once; the app adds the GPS distance."))
        Row(verticalAlignment = Alignment.CenterVertically) {
            NumField(L("الكيلومترات", "Kilometers"), odo, { odo = it }, Modifier.weight(1f))
            Spacer(Modifier.width(8.dp))
            Button({ odo.toDoubleOrNull()?.takeIf { it > 0 }?.let { CarCare.setOdometer(it); changed() } }) { Text(L("حفظ", "Save")) }
        }
    }
    var edit by remember { mutableStateOf<MaintItem?>(null) }
    CarCare.maintenance().forEach { m ->
        val u = CarCare.usage(m)
        val col = if (u.fraction >= 1) Red else if (u.fraction >= .9) Orange else Green
        GlassCard {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(CarCare.maintTitle(en, m.id), fontWeight = FontWeight.Bold, modifier = Modifier.weight(1f))
                IconButton({ edit = m }) { Icon(Icons.Default.Edit, null) }
            }
            LinearProgressIndicator({ u.fraction.toFloat().coerceIn(0f, 1f) }, Modifier.fillMaxWidth().height(6.dp).clip(CircleShape), color = col, trackColor = col.copy(alpha = .15f))
            val parts = listOfNotNull(u.kmLeft?.let { if (it >= 0) L("باقي ${f0(it)} كم", "${f0(it)} km left") else L("متأخر ${f0(-it)} كم", "${f0(-it)} km over") },
                u.daysLeft?.let { if (it >= 0) L("باقي $it يوم", "$it days left") else L("متأخر ${-it} يوم", "${-it} days over") })
            Note(parts.joinToString(" • ").ifEmpty { L("اكتب العداد حتى ينحسب", "Enter the odometer to track it") } +
                L(" • كل ", " • every ") + listOfNotNull(m.everyKm.takeIf { it > 0 }?.let { f0(it) + L(" كم", " km") }, m.everyMonths.takeIf { it > 0 }?.let { "$it" + L(" شهر", " months") }).joinToString(L(" أو ", " or ")) +
                L(" • آخر مرة ", " • last ") + java.text.SimpleDateFormat("yyyy-MM-dd", java.util.Locale.US).format(java.util.Date(m.lastDate)) + (if (m.lastKm > 0) " (${f0(m.lastKm)})" else ""))
            OutlinedButton({ CarCare.markServiced(m.id); changed() }) { Icon(Icons.Default.Check, null); Spacer(Modifier.width(6.dp)); Text(L("انسوت هسه", "Done now")) }
        }
    }
    edit?.let { m ->
        var km by remember(m) { mutableStateOf(f0(m.everyKm)) }
        var mo by remember(m) { mutableStateOf("${m.everyMonths}") }
        var lastKm by remember(m) { mutableStateOf(if (m.lastKm > 0) f0(m.lastKm) else "") }
        var lastDate by remember(m) { mutableLongStateOf(m.lastDate) }
        val dctx = androidx.compose.ui.platform.LocalContext.current
        fun day(t: Long) = java.text.SimpleDateFormat("yyyy-MM-dd", java.util.Locale.US).format(java.util.Date(t))
        AlertDialog({ edit = null }, title = { Text(CarCare.maintTitle(en, m.id)) }, text = {
            Column { NumField(L("كل كم كيلومتر (0 = بالوقت بس)", "Every km (0 = by time only)"), km, { km = it }); NumField(L("كل كم شهر (0 = بالمسافة بس)", "Every months (0 = by distance only)"), mo, { mo = it })
                NumField(L("آخر مرة: قراءة العداد", "Last done: odometer"), lastKm, { lastKm = it })
                OutlinedButton({
                    val cal = java.util.Calendar.getInstance().apply { timeInMillis = lastDate }
                    android.app.DatePickerDialog(dctx, { _, y, mm, dd -> lastDate = java.util.Calendar.getInstance().apply { set(y, mm, dd) }.timeInMillis },
                        cal.get(java.util.Calendar.YEAR), cal.get(java.util.Calendar.MONTH), cal.get(java.util.Calendar.DAY_OF_MONTH))
                        .apply { datePicker.maxDate = System.currentTimeMillis() }.show()
                }) { Text(L("آخر مرة: التاريخ ", "Last done: date ") + day(lastDate)) } }
        }, confirmButton = { TextButton({ CarCare.setInterval(m.id, km.toDoubleOrNull() ?: m.everyKm, mo.toIntOrNull() ?: m.everyMonths, lastKm.toDoubleOrNull(), lastDate); edit = null; changed() }) { Text(L("حفظ", "Save")) } },
            dismissButton = { TextButton({ edit = null }) { Text(L("إلغاء", "Cancel")) } })
    }
}

// ---------------- battery ----------------
@Composable private fun BatterySection(s: VehicleState) {
    var span by rememberSaveable { mutableIntStateOf(1) }
    val now = System.currentTimeMillis()
    val days = listOf(1, 7, 30)[span]
    val pts = CarCare.batteryLog().filter { it.t >= now - days * DAY_MS }
    GlassCard {
        SectionTitle(L("بطارية السيارة", "Car battery"), Icons.Default.BatteryChargingFull)
        Row2(L("هسه", "Now"), if (s.online && s.battery in 6.0..18.0) f1(s.battery) + " V" else "—")
        val rest = pts.filter { !it.running }.map { it.v }
        val run = pts.filter { it.running }.map { it.v }
        Row2(L("معدلها واقفة", "Average at rest"), if (rest.isEmpty()) "—" else f1(rest.average()) + " V")
        Row2(L("معدل الشحن", "Average charging"), if (run.isEmpty()) "—" else f1(run.average()) + " V")
        Row2(L("أقل قراءة", "Lowest"), pts.minOfOrNull { it.v }?.let { f1(it) + " V" } ?: "—")
        val verdict = when {
            rest.isEmpty() -> L("ماكو قراءات كافية بعد.", "Not enough readings yet.")
            rest.min() < 11.8 -> L("ضعيفة: نزلت تحت 11.8 فولت. افحصها.", "Weak: dropped below 11.8 V. Have it tested.")
            rest.average() < 12.2 -> L("مقبولة بس تحتاج شحن أكثر. سوق مشاوير أطول.", "Fair but undercharged. Take longer drives.")
            else -> L("زينة.", "Good.")
        }
        Note(verdict)
    }
    GlassCard {
        Segments(listOf(L("يوم", "Day"), L("أسبوع", "Week"), L("شهر", "Month")), span) { span = it }
        if (pts.size < 2) Note(L("الرسم يطلع بعد ما تتجمع قراءات (وحدة كل 5 دقايق والـ OBD متصل).", "The chart appears once readings build up (one every 5 minutes while OBD is connected)."))
        else {
            val minV = minOf(11.0, pts.minOf { it.v }); val maxV = maxOf(15.0, pts.maxOf { it.v })
            val t0 = now - days * DAY_MS
            val line = MaterialTheme.colorScheme.onSurface.copy(alpha = .15f)
            CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
                Canvas(Modifier.fillMaxWidth().height(160.dp)) {
                    fun y(v: Double) = size.height * (1 - ((v - minV) / (maxV - minV)).toFloat())
                    for (g in listOf(12.0, 12.6, 13.5, 14.5)) drawLine(line, Offset(0f, y(g)), Offset(size.width, y(g)), 1f)
                    drawRect(Red.copy(alpha = .07f), Offset(0f, y(12.0)), Size(size.width, size.height - y(12.0)))
                    val path = Path()
                    pts.forEachIndexed { i, p ->
                        val x = size.width * ((p.t - t0).toFloat() / (days * DAY_MS))
                        if (i == 0) path.moveTo(x, y(p.v)) else path.lineTo(x, y(p.v))
                    }
                    drawPath(path, Cyan, style = Stroke(3f))
                }
            }
            Note(L("المنطقة الحمرة تحت 12 فولت. الطبيعي واقفة 12.4–12.8، والمحرك شغال 13.5–14.7.", "Red area is below 12 V. Normal is 12.4–12.8 at rest and 13.5–14.7 running."))
        }
    }
    // 2.4.140: start log
    val ctx = LocalContext.current
    val starts = remember(s.engineRunning) { StartLog.all(ctx).takeLast(15).reversed() }
    GlassCard {
        SectionTitle(L("سجل التشغيل", "Start log"), Icons.Default.BatteryChargingFull)
        if (starts.isEmpty()) Note(L("لسه ماكو تشغيلات مسجلة. كل مرة تشغل السيارة تنسجل هنا الفولتية قبل التشغيل وأوطى نقطة وصلتها.", "No starts recorded yet. Each engine start records the voltage before it and its lowest point."))
        else {
            val fmt = SimpleDateFormat("d/M HH:mm", Locale.US)
            starts.forEach { e ->
                Row2(fmt.format(Date(e.t)), f1(e.rest) + " → " + (if (e.low > 0) f1(e.low) + " V" else "—"))
            }
            Note(L("قبل التشغيل ← أوطى نقطة وقت التشغيل. البطارية الزينة ما تنزل تحت 10 فولت تقريباً. إذا نزلت تحت 9.6 يوصلك تنبيه.", "Before start → lowest while cranking. A healthy battery stays above about 10 V. Below 9.6 V you get an alert."))
        }
    }
}

// ---------------- settings card: alerts and backup ----------------
@Composable fun CareSettingsCard() {
    val ctx = LocalContext.current
    var theft by remember { mutableStateOf(CareText.flag(ctx, "notifyTheft", true)) }
    var leave by remember { mutableStateOf(CareText.flag(ctx, "notifyLeave", true)) }
    var report by remember { mutableStateOf(CareText.flag(ctx, "monthlyReport", true)) }
    var msg by remember { mutableStateOf("") }
    val okText = L("تم.", "Done."); val failText = L("ما نجح. تأكد من الملف.", "Failed. Check the file.")
    val export = rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("application/json")) { uri ->
        if (uri != null) msg = runCatching { ctx.contentResolver.openOutputStream(uri)!!.use { it.write(CarCare.exportAll(ctx).toByteArray()) }; okText }.getOrElse { failText }
    }
    val restore = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri != null) msg = if (runCatching { CarCare.importAll(ctx, ctx.contentResolver.openInputStream(uri)!!.bufferedReader().readText()) }.getOrDefault(false)) okText else failText
    }
    CardX(L("التنبيهات", "Alerts")) {
        @Composable fun sw(t: String, v: Boolean, set: (Boolean) -> Unit) = Row(Modifier.fillMaxWidth(), Arrangement.SpaceBetween, Alignment.CenterVertically) { Text(t, Modifier.weight(1f), fontSize = 14.sp); Switch(v, set) }
        sw(L("تنبيه السرقة (باب، تشغيل، حركة)", "Theft alerts (door, start, movement)"), theft) { theft = it; CareText.setFlag(ctx, "notifyTheft", it) }
        sw(L("تذكير بعد الإطفاء (ضوء، باب، قفل)", "Reminders after switching off (lights, door, lock)"), leave) { leave = it; CareText.setFlag(ctx, "notifyLeave", it) }
        var obd by remember { mutableStateOf(CareText.flag(ctx, "notifyOBD", false)) }
        sw(L("تنبيه اتصال وانقطاع OBD", "OBD connected and disconnected"), obd) { obd = it; CareText.setFlag(ctx, "notifyOBD", it) }
        sw(L("التقرير الشهري", "Monthly report"), report) { report = it; CareText.setFlag(ctx, "monthlyReport", it) }
        Note(L("التنبيهات توصل لما يكون التطبيق شغال أو بالخلفية.", "Alerts arrive while the app is running or in the background."))
    }
    CardX(L("النسخ الاحتياطي", "Backup")) {
        Note(L("التطبيق يحفظ نسخة يومية (آخر 7). تكدر تصدر نسخة لأي مكان وترجعها على تلفون ثاني.", "A daily copy is kept (last 7). Export one anywhere and restore it on another phone."))
        val last = CarCare.lastBackupAt(ctx)
        if (last > 0) Note(L("آخر نسخة: ", "Last copy: ") + SimpleDateFormat("d/M/yyyy HH:mm", Locale.US).format(Date(last)))
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Button({ export.launch("Sayarti-IQ-backup-${CarCare.dayKey(System.currentTimeMillis())}.json") }, Modifier.weight(1f)) { Text(L("صدّر نسخة", "Export"), fontSize = 13.sp) }
            OutlinedButton({ restore.launch(arrayOf("application/json", "text/plain", "*/*")) }, Modifier.weight(1f)) { Text(L("استرجع", "Restore"), fontSize = 13.sp) }
        }
        if (msg.isNotEmpty()) Text(msg, color = Cyan, fontSize = 12.sp, textAlign = TextAlign.Start)
    }
}
