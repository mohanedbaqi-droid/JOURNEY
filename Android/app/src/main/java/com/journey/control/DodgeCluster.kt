package com.journey.control

import android.graphics.Paint
import android.graphics.Typeface
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.unit.dp
import kotlin.math.cos
import kotlin.math.sin

// The "دوج" theme, drawn after the Journey's own instrument panel, as on the
// iPhone: two chrome pods with red rings and the red screen between them.

private fun chrome() = Brush.linearGradient(listOf(Color(0xFFF5F5F5), Color(0xFF8F8F8F), Color(0xFFD9D9D9), Color(0xFF5E5E5E)))

private fun polar(c: Offset, r: Float, degrees: Float): Offset {
    val a = Math.toRadians(degrees.toDouble())
    return Offset(c.x + r * cos(a).toFloat(), c.y + r * sin(a).toFloat())
}

/** Text centred on a point; sizes are in the drawing's own units. */
private fun DrawScope.words(text: String, at: Offset, size: Float, color: Color = Color.White, bold: Boolean = true) {
    drawIntoCanvas {
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            textSize = size
            this.color = color.toArgb()
            textAlign = Paint.Align.CENTER
            typeface = if (bold) Typeface.DEFAULT_BOLD else Typeface.DEFAULT
        }
        it.nativeCanvas.drawText(text, at.x, at.y + size * .35f, paint)
    }
}

/** One round dial. [small] is (low, high, value or null, name) of the gauge inside. */
private fun DrawScope.dial(c: Offset, r: Float, labels: List<String>, from: Float, to: Float, value: Float, caption: String,
                           small: Triple<Pair<String, String>, Float?, String>?) {
    drawCircle(chrome(), r + 9, c)
    drawCircle(Brush.radialGradient(listOf(Color(0xFF1F1F1F), Color(0xFF050505)), c, r), r, c)
    fun arc(centre: Offset, radius: Float, start: Float, sweep: Float, color: Color, width: Float) =
        drawArc(color, start, sweep, false, Offset(centre.x - radius, centre.y - radius), Size(radius * 2, radius * 2), style = Stroke(width))
    arc(c, r * .60f, 135f, 270f, Color.Red, 2.5f)
    val big = r > 90
    val steps = maxOf(labels.size - 1, 1) * 4
    for (i in 0..steps) {
        val a = from + (to - from) * i / steps
        val major = i % 4 == 0
        drawLine(Color.White.copy(alpha = if (major) 1f else .45f), polar(c, r - 3, a), polar(c, r - (if (major) 11 else 7), a), if (major) 1.6f else .8f)
        if (major) words(labels[i / 4], polar(c, r - (if (big) 25 else 19), a), if (big) 13f else 9f)
    }
    if (small != null) {
        val pivot = Offset(c.x, c.y + r * .62f)
        arc(pivot, r * .30f, 215f, 110f, Color.White, 1.4f)
        words(small.first.first, polar(pivot, r * .30f + 8, 215f), 9f)
        words(small.first.second, polar(pivot, r * .30f + 8, 325f), 9f)
        // No needle when the car has not sent the reading.
        small.second?.let { drawLine(Color.Red, pivot, polar(pivot, r * .27f, 215f + 110f * it.coerceIn(0f, 1f)), 2.4f, StrokeCap.Round) }
        words(small.third, Offset(c.x, pivot.y + 9), 8f, Color.Gray)
    }
    if (caption.isNotEmpty()) words(caption, Offset(c.x, c.y - r * .20f), 8f, Color.Gray)
    val needle = from + (to - from) * value.coerceIn(0f, 1f)
    drawLine(Color.Red.copy(alpha = .35f), c, polar(c, r - 8, needle), 7f, StrokeCap.Round)
    drawLine(Color.Red, c, polar(c, r - 8, needle), 3f, StrokeCap.Round)
    drawCircle(chrome(), 11f, c)
    drawCircle(Color(0xFF121212), 7f, c)
}

/** The two pods and the screen. The needles sweep once when it appears. */
@Composable internal fun DodgeClusterView(rpm: Int?, speed: Int?, coolant: Int?, fuel: Int?, gear: String, rangeText: String) {
    val up = remember { Animatable(0f) }
    val settle = remember { Animatable(0f) }
    LaunchedEffect(Unit) {
        up.animateTo(1f, tween(700))
        settle.animateTo(1f, tween(800))
    }
    fun needle(actual: Float) = if (up.value < 1f) up.value else 1f + (actual - 1f) * settle.value
    Canvas(Modifier.fillMaxWidth().aspectRatio(362f / 208f)) {
        val k = size.width / 362f
        scale(k, k, Offset.Zero) {
            val pods = Path().apply {
                moveTo(2f, 104f)
                cubicTo(2f, 28f, 52f, 4f, 91f, 4f)
                cubicTo(134f, 4f, 150f, 34f, 181f, 34f)
                cubicTo(212f, 34f, 228f, 4f, 271f, 4f)
                cubicTo(310f, 4f, 360f, 28f, 360f, 104f)
                cubicTo(360f, 180f, 312f, 204f, 271f, 204f)
                cubicTo(224f, 204f, 212f, 176f, 181f, 176f)
                cubicTo(150f, 176f, 138f, 204f, 91f, 204f)
                cubicTo(50f, 204f, 2f, 180f, 2f, 104f)
            }
            drawPath(pods, Color(0xFF0B0B0B))
            drawPath(pods, Color(0xFF2E2E2E), style = Stroke(2f))
            dial(Offset(90f, 105f), 76f, listOf("0", "1", "2", "3", "4", "5", "6", "7"), 140f, 350f, needle((rpm ?: 0) / 7000f), "RPM x1000",
                Triple("C" to "H", coolant?.let { (it - 40) / 80f }, "TEMP"))
            dial(Offset(272f, 105f), 76f, listOf("0", "40", "80", "120", "160", "200", "220"), 190f, 400f, needle((speed ?: 0) / 220f), "km/h",
                Triple("E" to "F", fuel?.let { it / 100f }, "FUEL"))
            drawRoundRect(chrome(), Offset(148f, 51f), Size(66f, 108f), CornerRadius(8f))
            drawRoundRect(Brush.verticalGradient(listOf(Color(0xFF5C0A0F), Color(0xFF14030A)), 55f, 155f), Offset(152f, 55f), Size(58f, 100f), CornerRadius(5f))
            words(speed?.toString() ?: "—", Offset(181f, 79f), 30f)
            words("km/h", Offset(181f, 100f), 9f, Color.Gray, false)
            words(rangeText, Offset(181f, 125f), if (rangeText.length > 11) 8f else 10f, Color(0xFFFF8C8C))
            words(gear.ifEmpty { "P R N D" }, Offset(181f, 142f), 9f, Color.Gray)
        }
    }
}

/** The fuel page's gauge in the same style. */
@Composable internal fun DodgeFuelDial(percent: Int?) {
    val shown by animateFloatAsState((percent ?: 0) / 100f, tween(1000), label = "fuel")
    Canvas(Modifier.size(208.dp)) {
        val k = size.width / 208f
        scale(k, k, Offset.Zero) {
            val c = Offset(104f, 104f)
            dial(c, 95f, listOf("E", "¼", "½", "¾", "F"), 140f, 400f, shown, "FUEL", null)
            words(percent?.let { "$it%" } ?: "—", Offset(104f, 150f), 24f)
        }
    }
}
