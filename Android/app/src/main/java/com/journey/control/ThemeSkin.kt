package com.journey.control

import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import kotlin.math.cos
import kotlin.math.sin

// The same as the iPhone's ThemeSkin: a theme is more than a colour. Each one
// has its own corners, card edges, lettering and drawing behind the pages.

internal val HomeTheme.corner: Dp
    get() = when (this) {
        HomeTheme.CLASSIC, HomeTheme.AUTO -> 24.dp
        HomeTheme.CALM, HomeTheme.VIOLET -> 26.dp
        HomeTheme.LIGHT, HomeTheme.DESERT -> 18.dp
        HomeTheme.SPORT -> 14.dp
        HomeTheme.GOLD, HomeTheme.SILVER -> 8.dp
        HomeTheme.CARBON -> 5.dp
        HomeTheme.GLASS, HomeTheme.OCEAN -> 28.dp
        HomeTheme.SUNSET -> 30.dp
        HomeTheme.FOREST -> 20.dp
        HomeTheme.MAP -> 16.dp
        HomeTheme.CLUSTER -> 34.dp
        HomeTheme.UCONNECT -> 10.dp
        HomeTheme.NEON -> 4.dp
    }

internal val HomeTheme.font: FontFamily
    get() = when (this) {
        HomeTheme.GOLD, HomeTheme.DESERT, HomeTheme.FOREST -> FontFamily.Serif
        else -> FontFamily.Default
    }

internal fun HomeTheme.edge(ink: Color): Brush {
    val colors = when (this) {
        HomeTheme.CLASSIC, HomeTheme.AUTO -> listOf(ink.copy(alpha = .16f), accent.copy(alpha = .14f))
        HomeTheme.GOLD, HomeTheme.SILVER -> listOf(accent, accent.copy(alpha = .25f), accent)
        HomeTheme.CARBON -> listOf(Color.White.copy(alpha = .18f), Color.Transparent, accent.copy(alpha = .8f))
        HomeTheme.SPORT, HomeTheme.MAP, HomeTheme.NEON -> listOf(accent, accent.copy(alpha = .15f), accent.copy(alpha = .7f))
        HomeTheme.CLUSTER -> listOf(Color.White.copy(alpha = .55f), Color.White.copy(alpha = .05f), Color.White.copy(alpha = .3f))
        HomeTheme.UCONNECT -> listOf(Color.White.copy(alpha = .22f), Color.Black.copy(alpha = .4f), accent.copy(alpha = .5f))
        HomeTheme.LIGHT, HomeTheme.DESERT -> listOf(Color.Black.copy(alpha = .08f), Color.Black.copy(alpha = .04f))
        else -> listOf(Color.White.copy(alpha = .45f), Color.White.copy(alpha = .06f))
    }
    return Brush.linearGradient(colors)
}

internal val HomeTheme.edgeWidth: Dp get() = when (this) { HomeTheme.CLUSTER -> 2.dp; HomeTheme.NEON -> 1.5.dp; else -> 1.dp }

/** The drawing over the colour that tells one theme from another. */
internal fun DrawScope.themePattern(theme: HomeTheme) {
    val w = size.width
    val h = size.height
    val d = density
    fun line(a: Offset, b: Offset, c: Color, width: Float = 1f) = drawLine(c, a, b, width * d)
    fun ring(x: Float, y: Float, r: Float, c: Color, width: Float = 1f) = drawCircle(c, r, Offset(x, y), style = Stroke(width * d))
    fun hill(top: Float, lift: Float, c: Color) {
        val p = Path().apply {
            moveTo(0f, top)
            cubicTo(w * .3f, top - lift * d, w * .7f, top + lift * d, w, top)
            lineTo(w, h); lineTo(0f, h); close()
        }
        drawPath(p, c)
    }
    when (theme) {
        HomeTheme.CARBON -> {
            var y = 0f
            var row = 0
            while (y < h) {
                var x = if (row % 2 == 0) 0f else 7 * d
                while (x < w) { drawRect(Color.White.copy(alpha = .035f), Offset(x, y), Size(7 * d, 7 * d)); x += 14 * d }
                y += 7 * d; row++
            }
            drawRect(Color.Red, Offset.Zero, Size(w, 4 * d))
        }
        HomeTheme.SPORT, HomeTheme.MAP -> {
            val c = Color.Cyan.copy(alpha = .06f)
            var x = 0f
            while (x < w) { line(Offset(x, 0f), Offset(x, h), c); x += 34 * d }
            var y = 0f
            while (y < h) { line(Offset(0f, y), Offset(w, y), c); y += 34 * d }
        }
        HomeTheme.GOLD, HomeTheme.SILVER -> {
            val c = theme.accent.copy(alpha = .35f)
            drawRect(c, Offset(7 * d, 7 * d), Size(w - 14 * d, h - 14 * d), style = Stroke(d))
            drawRect(c.copy(alpha = .14f), Offset(12 * d, 12 * d), Size(w - 24 * d, h - 24 * d), style = Stroke(d))
        }
        HomeTheme.CLUSTER -> for (centre in listOf(Offset(0f, h * .28f), Offset(w, h * .72f))) {
            ring(centre.x, centre.y, w * .55f, Color.White.copy(alpha = .07f), 2f)
            for (i in 0 until 60) {
                val a = i * Math.PI.toFloat() / 30
                val long = (if (i % 5 == 0) 16 else 7) * d
                line(Offset(centre.x + cos(a) * w * .52f, centre.y + sin(a) * w * .52f),
                    Offset(centre.x + cos(a) * (w * .52f - long), centre.y + sin(a) * (w * .52f - long)),
                    Color.White.copy(alpha = if (i % 5 == 0) .16f else .08f), 2f)
            }
        }
        HomeTheme.UCONNECT -> {
            drawRect(Color.Red.copy(alpha = .8f), Offset(0f, h - 3 * d), Size(w, 3 * d))
            var y = 0f
            while (y < h) { line(Offset(0f, y), Offset(w, y), Color.White.copy(alpha = .018f)); y += 4 * d }
        }
        HomeTheme.NEON -> {
            val horizon = h * .62f
            for (i in -8..8) line(Offset(w / 2 + i * 16 * d, horizon), Offset(w / 2 + i * 110 * d, h), Color(0xFFFF2D9A).copy(alpha = .28f))
            var gap = 6 * d
            var y = horizon
            while (y < h) { line(Offset(0f, y), Offset(w, y), Color.Cyan.copy(alpha = .25f)); y += gap; gap *= 1.35f }
        }
        HomeTheme.DESERT -> {
            hill(h * .78f, 60f, Color(0xFFDBB373).copy(alpha = .55f))
            hill(h * .87f, -50f, Color(0xFFBF8F52).copy(alpha = .55f))
        }
        HomeTheme.OCEAN -> for (i in 0 until 4) hill(h * (.66f + .09f * i), if (i % 2 == 0) 36f else -36f, Color.Cyan.copy(alpha = .07f))
        HomeTheme.FOREST -> {
            var x = 0f
            var i = 0
            while (x < w + 40 * d) {
                val tall = (if (i % 3 == 0) 120 else 80) * d
                drawPath(Path().apply { moveTo(x, h - tall); lineTo(x + 26 * d, h); lineTo(x - 26 * d, h); close() }, Color.Black.copy(alpha = .35f))
                x += 30 * d; i++
            }
        }
        HomeTheme.SUNSET -> {
            drawCircle(Color(0xFFFF9500).copy(alpha = .22f), w * .32f, Offset(w / 2, h * .14f))
            hill(h * .84f, 40f, Color.Black.copy(alpha = .28f))
        }
        HomeTheme.VIOLET -> for (i in 0 until 60) {
            drawCircle(Color.White.copy(alpha = .35f), d, Offset(((i * 73) % 101) / 101f * w, ((i * 37) % 97) / 97f * h))
        }
        HomeTheme.CALM -> {
            ring(w / 2, -w * .55f, w, Color.White.copy(alpha = .06f))
            ring(w / 2, -w * .55f, w * 1.12f, Color.White.copy(alpha = .04f))
        }
        HomeTheme.LIGHT -> drawCircle(Color.Blue.copy(alpha = .07f), w / 2, Offset(w * .95f, 0f))
        else -> {}
    }
}
