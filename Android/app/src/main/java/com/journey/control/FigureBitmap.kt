package com.journey.control

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.PorterDuff
import android.graphics.PorterDuffColorFilter
import android.graphics.PorterDuffXfermode
import android.graphics.RadialGradient
import android.graphics.RectF
import android.graphics.Shader
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.graphics.toArgb
import kotlin.math.abs
import kotlin.math.min

/**
 * 2.4.241: the drawing of FigureCarVisual as one still bitmap, for the home
 * screen widget and the Android Auto screen.
 */
object FigureBitmap {
    /** null when this car has no drawing (the caller then shows its old picture). */
    fun render(c: Context, device: String, s: VehicleState, width: Int, height: Int): Bitmap? {
        val car = CarList.load(c).firstOrNull { it.device == device } ?: return null
        val figure = CarFigure.load(c, car.shape) ?: return null
        val out = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(out)
        val k = min(width * 1.05f / figure.w, height / figure.h)
        val left = (width - figure.w * k) / 2
        val top = (height - figure.h * k) / 2
        val dst = RectF(left, top, left + figure.w * k, top + figure.h * k)
        val paintColor = CarPaint.color(car.color).toArgb()

        fun layer(name: String, tint: Int? = null) {
            val image = CarFigure.image(c, car.shape, name) ?: return
            val p = Paint(Paint.FILTER_BITMAP_FLAG)
            if (tint != null) p.colorFilter = PorterDuffColorFilter(tint, PorterDuff.Mode.MULTIPLY)
            canvas.drawBitmap(image.asAndroidBitmap(), null, dst, p)
        }
        fun painted(name: String) { layer(name); layer(name + "Paint", paintColor) }

        val sh = figure.shadow
        canvas.drawOval(RectF(left + (sh[0] - sh[2]) * k, top + (sh[1] - sh[3]) * k, left + (sh[0] + sh[2]) * k, top + (sh[1] + sh[3]) * k),
            Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(115, 0, 0, 0) })
        val driverFront = s.doorOpen(0x02); val passengerFront = s.doorOpen(0x04)
        listOf("RL" to s.doorOpen(0x08), "RR" to s.doorOpen(0x10), "FL" to driverFront, "FR" to passengerFront)
            .filter { it.second }.forEach { (name, _) ->
                figure.doors[name]?.forEach { door(canvas, it, k, left, top, car.color, paintColor, if (name.startsWith("R")) .78f else 1f) }
            }
        painted("body")
        if (!passengerFront) painted("mirrorR")
        if (!driverFront) painted("mirrorL")
        layer(if (CarPaint.isLight(car.color)) "topDark" else "topLight")

        fun glow(spot: FloatArray, color: Int) {
            val r = spot[2] * k
            val x = left + spot[0] * k; val y = top + spot[1] * k
            val p = Paint(Paint.ANTI_ALIAS_FLAG)
            p.shader = RadialGradient(x, y, r, color, color and 0x00FFFFFF, Shader.TileMode.CLAMP)
            p.xfermode = PorterDuffXfermode(PorterDuff.Mode.SCREEN)
            canvas.drawOval(RectF(x - r, y - r * .65f, x + r, y + r * .65f), p)
        }
        if (figure.lamps.size == 2) {
            if (s.drl || s.lowBeam || s.projectors) figure.lamps.forEach { glow(it, Color.WHITE) }
            // 0 is on the screen's left (passenger side), 1 is the driver's.
            if (s.rightTurn) glow(figure.lamps[0], 0xFFFF9500.toInt())
            if (s.leftTurn) glow(figure.lamps[1], 0xFFFF9500.toInt())
        }
        if (car.plate.isNotBlank()) {
            val box = RectF(left + figure.plate[0] * k, top + figure.plate[1] * k,
                left + (figure.plate[0] + figure.plate[2]) * k, top + (figure.plate[1] + figure.plate[3]) * k)
            val p = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.WHITE }
            canvas.drawRoundRect(box, 3f, 3f, p)
            p.color = Color.BLACK
            p.textAlign = Paint.Align.CENTER
            p.typeface = android.graphics.Typeface.DEFAULT_BOLD
            p.textSize = box.height() * .75f
            val text = p.measureText(car.plate)
            if (text > box.width() - 6) p.textSize *= (box.width() - 6) / text
            canvas.drawText(car.plate, box.centerX(), box.centerY() - (p.ascent() + p.descent()) / 2, p)
        }
        return out
    }

    private fun door(canvas: Canvas, op: CarFigure.Op, k: Float, left: Float, top: Float, paintId: String, base: Int, dim: Float) {
        val path = Path()
        for (cmd in op.d) {
            val n = FloatArray(cmd.n.size) { cmd.n[it] * k + if (it % 2 == 0) left else top }
            when {
                cmd.c == "M" && n.size == 2 -> path.moveTo(n[0], n[1])
                cmd.c == "L" && n.size == 2 -> path.lineTo(n[0], n[1])
                cmd.c == "C" && n.size == 6 -> path.cubicTo(n[0], n[1], n[2], n[3], n[4], n[5])
                cmd.c == "Z" -> path.close()
            }
        }
        val alpha = (op.a * 255).toInt().coerceIn(0, 255)
        fun shade(v: Int) = Color.rgb((Color.red(v) * dim).toInt(), (Color.green(v) * dim).toInt(), (Color.blue(v) * dim).toInt())
        fun rgb(v: Int) = shade(v)
        fun hex(text: String) = rgb((text.drop(1).toLongOrNull(16) ?: 0L).toInt())
        // The paint mixed towards white (t > 0) or black (t < 0).
        fun tone(t: Float): Int {
            val target = if (t > 0) 255 else 0
            fun mix(v: Int) = (v + (target - v) * abs(t)).toInt()
            return shade(Color.rgb(mix(Color.red(base)), mix(Color.green(base)), mix(Color.blue(base))))
        }
        val box = RectF(); path.computeBounds(box, true)
        fun gradient(colors: IntArray, stops: FloatArray?, x0: Float, y0: Float, x1: Float, y1: Float) =
            Paint(Paint.ANTI_ALIAS_FLAG).apply { shader = LinearGradient(x0, y0, x1, y1, colors, stops, Shader.TileMode.CLAMP); this.alpha = alpha }
        fun vertical(colors: IntArray, stops: FloatArray?) = gradient(colors, stops, box.centerX(), box.top, box.centerX(), box.bottom)
        when (op.fill) {
            "" -> Unit
            "paint" -> canvas.drawPath(path, vertical(intArrayOf(tone(.35f), tone(0f), tone(-.22f)), floatArrayOf(0f, .5f, 1f)))
            "glass" -> canvas.drawPath(path, gradient(intArrayOf(rgb(0x7D8B97), rgb(0x252D35), rgb(0x0C1014)), floatArrayOf(0f, .45f, 1f),
                box.left, box.top, box.right, box.bottom))
            "chrome" -> canvas.drawPath(path, vertical(intArrayOf(shade(Color.WHITE), rgb(0x8D949C), rgb(0xEEF0F2), rgb(0x767D86)), null))
            else -> canvas.drawPath(path, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = hex(op.fill); this.alpha = alpha })
        }
        if (op.stroke.isNotEmpty()) {
            val line = if (op.stroke == "edge") tone(if (CarPaint.isLight(paintId)) -.35f else .28f) else hex(op.stroke)
            canvas.drawPath(path, Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.STROKE; strokeWidth = op.sw * k; strokeJoin = Paint.Join.ROUND
                color = line; this.alpha = alpha
            })
        }
    }
}
