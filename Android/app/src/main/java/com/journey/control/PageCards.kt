package com.journey.control

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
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
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import java.util.Calendar
import java.util.Locale

// The cards at the top of the redrawn pages, as on the iPhone.

/** Fuel as a dial, and how far it goes. */
@Composable internal fun FuelGaugeCard(percent: Int?, liters: Double?, rangeKm: Double?) = GlassCard {
    Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(6.dp)) {
        val litersText = liters?.let { "%.1f ".format(Locale.US, it) + L("لتر", "L") }
        if (ThemeState.current == HomeTheme.CLUSTER) {
            DodgeFuelDial(percent)
        } else {
            val tint = if (percent == null) Color.Gray else if (percent <= 15) Color(0xFFEF4444) else if (percent <= 30) Color(0xFFF97316) else Color(0xFF22C55E)
            val track = MaterialTheme.colorScheme.onSurface.copy(alpha = .10f)
            Box(Modifier.size(170.dp), contentAlignment = Alignment.Center) {
                Canvas(Modifier.fillMaxSize().padding(7.dp)) {
                    val line = Stroke(14.dp.toPx(), cap = StrokeCap.Round)
                    drawArc(track, 135f, 270f, false, style = line)
                    drawArc(tint, 135f, 270f * (percent ?: 0).coerceIn(0, 100) / 100f, false, style = line)
                }
                Text(percent?.let { "$it%" } ?: "—", fontSize = 38.sp, fontWeight = FontWeight.Black)
            }
        }
        if (litersText != null) Text(litersText, fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
        if (rangeKm != null) Text(L("يكفي", "About") + " %.0f ".format(Locale.US, rangeKm) + L("كم", "km left"), fontWeight = FontWeight.Bold, fontSize = 20.sp)
        else Text(L("مستوى البانزين ينقرا أول ما يشتغل المحرك.", "The fuel level is read once the engine runs."),
            fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant, textAlign = TextAlign.Center)
    }
}

/** What was spent on petrol in each of the last six months. */
@Composable internal fun FuelMonthsCard(entries: List<FuelEntry>) = GlassCard {
    Text(L("مصروف البانزين بالشهر", "Petrol spend by month"), fontWeight = FontWeight.Bold)
    val months = (5 downTo 0).map { back ->
        val cal = Calendar.getInstance().apply { set(Calendar.DAY_OF_MONTH, 1); add(Calendar.MONTH, -back) }
        val year = cal.get(Calendar.YEAR)
        val month = cal.get(Calendar.MONTH)
        val cost = entries.filter { e ->
            val at = Calendar.getInstance().apply { timeInMillis = e.t }
            at.get(Calendar.YEAR) == year && at.get(Calendar.MONTH) == month
        }.sumOf { it.cost }
        (month + 1) to cost
    }
    val top = months.maxOf { it.second }.coerceAtLeast(1.0)
    Row(Modifier.fillMaxWidth().height(130.dp), horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.Bottom) {
        for ((month, cost) in months) Column(Modifier.weight(1f).fillMaxHeight(), verticalArrangement = Arrangement.Bottom, horizontalAlignment = Alignment.CenterHorizontally) {
            Box(Modifier.fillMaxWidth().height((100 * cost / top).toInt().dp).clip(RoundedCornerShape(6.dp)).background(Cyan))
            Text("$month", fontSize = 11.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }
}

/** A big answer at the top of a page: all right, or what is wrong. */
@Composable internal fun StatusHeroCard(good: Boolean, title: String, note: String) {
    val color = if (good) Color(0xFF22C55E) else Color(0xFFF97316)
    Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(22.dp)).background(Color(0xFF10141C))
        .background(Brush.verticalGradient(listOf(color.copy(alpha = .75f), color.copy(alpha = .35f)))).padding(horizontal = 12.dp, vertical = 14.dp),
        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Icon(if (good) Icons.Default.CheckCircle else Icons.Default.Warning, null, Modifier.size(38.dp), tint = Color.White)
        Text(title, color = Color.White, fontSize = 19.sp, fontWeight = FontWeight.Bold)
        Text(note, color = Color.White.copy(alpha = .85f), fontSize = 12.sp, textAlign = TextAlign.Center)
    }
}

/** A row of big numbers with a word under each. */
@Composable internal fun BigStats(items: List<Pair<String, String>>) = Row(Modifier.fillMaxWidth()) {
    for ((value, title) in items) Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally) {
        Text(value, fontWeight = FontWeight.Bold, fontSize = 17.sp, maxLines = 1)
        Text(title, fontSize = 11.sp, color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1)
    }
}

@Composable internal fun BoardHero(s: VehicleState) {
    val good = s.online && s.obdConnected && s.espThermalLevel <= 0
    StatusHeroCard(good,
        if (!s.online) L("القطعة غير متصلة", "The module is offline")
        else if (s.espThermalLevel > 0) L("حرارة القطعة مرتفعة", "The module is running hot")
        else if (!s.obdConnected) L("قطعة OBD غير متصلة", "The OBD adapter is not connected")
        else L("القطعة تمام", "The module is fine"),
        if (!s.online) L("تأكد من الشريحة والإنترنت، أو اقترب من السيارة.", "Check the SIM and the internet, or go near the car.")
        else L("متصلة بالتطبيق", "Connected to the app"))
}
