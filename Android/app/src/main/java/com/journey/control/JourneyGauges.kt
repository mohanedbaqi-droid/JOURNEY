package com.journey.control

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlin.math.cos
import kotlin.math.sin

/**
 * Same round gauge as the iPhone header ("Duo" style): an open ring from
 * 135° to 405°, four dots in the bottom gap and a short label in the middle.
 * Ring one colour (cyan), dots one colour (green), like the iPhone app.
 */
@Composable
fun JourneyDuoGauge(ringLevel: Float, dots: Int, label: String, labelActive: Boolean, description: String, onClick: () -> Unit, modifier: Modifier = Modifier) {
    val ink = MaterialTheme.colorScheme.onSurface
    Box(
        modifier.size(60.dp).clip(CircleShape)
            .background(MaterialTheme.colorScheme.surfaceVariant.copy(alpha = .55f))
            .border(1.dp, ink.copy(alpha = .12f), CircleShape)
            .clickable(onClick = onClick)
            .semantics { contentDescription = description },
        contentAlignment = Alignment.Center
    ) {
        Canvas(Modifier.fillMaxSize()) {
            val stroke = 3.2.dp.toPx()
            val radius = size.minDimension / 2 - 8.dp.toPx()
            val c = Offset(size.width / 2, size.height / 2)
            val topLeft = Offset(c.x - radius, c.y - radius)
            val arcSize = Size(radius * 2, radius * 2)
            drawArc(ink.copy(alpha = .18f), 135f, 270f, false, topLeft, arcSize, style = Stroke(stroke, cap = StrokeCap.Round))
            val level = ringLevel.coerceIn(0f, 1f)
            if (level > 0f) drawArc(Color(0xFF35D9FF), 135f, 270f * level, false, topLeft, arcSize, style = Stroke(stroke, cap = StrokeCap.Round))
            for (index in 0 until 4) {
                val a = Math.toRadians(62.0 + index * 18.67)
                drawCircle(
                    if (index < dots) Color(0xFF40D89C) else ink.copy(alpha = .22f),
                    radius = 2.25.dp.toPx(),
                    center = Offset(c.x + radius * cos(a).toFloat(), c.y + radius * sin(a).toFloat())
                )
            }
        }
        Text(label, fontSize = 15.sp, fontWeight = FontWeight.Black, maxLines = 1,
            color = if (labelActive) ink else ink.copy(alpha = .45f))
    }
}

object JourneyGaugeMath {
    /** iPhone thresholds: -65 / -75 / -87 dBm. */
    fun bluetoothBars(rssi: Int): Int = if (rssi >= 0 || rssi <= -120) 0 else if (rssi >= -65) 4 else if (rssi >= -75) 3 else if (rssi >= -87) 2 else 1
    fun cellularBars(dbm: Int, connected: Boolean): Int = if (!connected || dbm <= -120) 0 else if (dbm >= -75) 4 else if (dbm >= -90) 3 else if (dbm >= -105) 2 else 1
    /** SIM7670G is LTE-only: registered means 4G. */
    fun networkLabel(s: VehicleState): String {
        val n = s.cellularNetwork.uppercase()
        if ("5G" in n || "NR" in n) return "5G"
        if ("LTE" in n || "4G" in n || "CAT" in n) return "4G"
        if ("3G" in n || "WCDMA" in n || "UMTS" in n || "HSPA" in n) return "3G"
        if ("2G" in n || "GSM" in n || "EDGE" in n || "GPRS" in n) return "2G"
        if (s.cellularRegistered || s.cellularDataAttached) return "4G"
        if (s.cloudConnected && s.internetRoute == "CELLULAR") return "4G"
        return "—"
    }
    /** Car battery: 11.8 V empty … 12.7 V full, full while charging (13.2 V+). */
    fun carLevel(v: Double): Float = if (v < 6 || v > 18) 0f else if (v >= 13.2) 1f else ((v - 11.8) / 0.9).toFloat().coerceIn(0.04f, 1f)
    fun carLabel(v: Double): String = if (v < 6 || v > 18) "—" else "${v.toInt()}V"
    fun espDots(p: Double?): Int = if (p == null || p <= 0) 0 else minOf(4, ((p + 24.9) / 25).toInt())
}
