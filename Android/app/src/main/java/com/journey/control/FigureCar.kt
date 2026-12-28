package com.journey.control

import android.content.Context
import android.graphics.BitmapFactory
import android.util.LruCache
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.*
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.LayoutDirection
import kotlinx.coroutines.delay
import org.json.JSONObject
import kotlin.math.roundToInt

/**
 * 2.4.240: the drawing made from a real front photo of this make, model and
 * year, the same files the iPhone uses (packed into the APK from
 * ios/JourneyControl/CarFigures). Mirrors FigureCarView.swift.
 */
class CarFigure private constructor(
    val w: Float, val h: Float, val plate: FloatArray, val shadow: FloatArray,
    val lamps: List<FloatArray>, val doors: Map<String, List<Op>>,
) {
    class Command(val c: String, val n: FloatArray)
    class Op(val d: List<Command>, val fill: String, val stroke: String, val sw: Float, val a: Float)

    companion object {
        private val cache = HashMap<String, CarFigure?>()
        private val images = object : LruCache<String, ImageBitmap>(48 * 1024 * 1024) {
            override fun sizeOf(key: String, value: ImageBitmap) = value.width * value.height * 4
        }

        /** null when there is no drawing for this car yet. */
        fun load(c: Context, shape: String): CarFigure? {
            if (shape.isEmpty()) return null
            return cache.getOrPut(shape) {
                runCatching { parse(JSONObject(c.assets.open("fig_$shape.json").bufferedReader().use { it.readText() })) }.getOrNull()
            }
        }

        private fun parse(j: JSONObject): CarFigure {
            fun floats(name: String) = j.getJSONArray(name).let { a -> FloatArray(a.length()) { a.getDouble(it).toFloat() } }
            val lamps = j.getJSONArray("lamps").let { a ->
                (0 until a.length()).map { i -> a.getJSONArray(i).let { s -> FloatArray(s.length()) { s.getDouble(it).toFloat() } } }
            }
            val doors = HashMap<String, List<Op>>()
            val d = j.getJSONObject("doors")
            d.keys().forEach { name ->
                val ops = d.getJSONArray(name)
                doors[name] = (0 until ops.length()).map { i ->
                    val o = ops.getJSONObject(i)
                    val cmds = o.getJSONArray("d")
                    Op((0 until cmds.length()).map { k ->
                        val cmd = cmds.getJSONArray(k)
                        Command(cmd.getString(0), FloatArray(cmd.length() - 1) { cmd.getDouble(it + 1).toFloat() })
                    }, o.getString("fill"), o.getString("stroke"), o.getDouble("sw").toFloat(), o.getDouble("a").toFloat())
                }
            }
            return CarFigure(j.getDouble("w").toFloat(), j.getDouble("h").toFloat(), floats("plate"), floats("shadow"), lamps, doors)
        }

        fun image(c: Context, shape: String, layer: String): ImageBitmap? {
            val name = "fig_${shape}_$layer.webp"
            images.get(name)?.let { return it }
            val bitmap = runCatching { c.assets.open(name).use { BitmapFactory.decodeStream(it) } }.getOrNull() ?: return null
            return bitmap.asImageBitmap().also { images.put(name, it) }
        }
    }
}

@Composable fun FigureCarVisual(s: VehicleState, shape: String, figure: CarFigure, paint: String, plate: String) {
    val c = LocalContext.current
    val signalling = s.leftTurn || s.rightTurn
    var blink by remember { mutableStateOf(true) }
    LaunchedEffect(signalling) { blink = true; while (signalling) { delay(450); blink = !blink } }
    val driverFront = s.doorOpen(0x02); val passengerFront = s.doorOpen(0x04)
    CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
        Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally) {
            // The canvas keeps room for all four doors, so the car never moves.
            BoxWithConstraints(Modifier.fillMaxWidth().aspectRatio(figure.w / (figure.h * 1.05f))) {
                val boxWidth = constraints.maxWidth.toFloat()
                val k = boxWidth * 1.05f / figure.w
                val left = (boxWidth - figure.w * k) / 2
                val top = (constraints.maxHeight - figure.h * k) / 2
                val dst = IntSize((figure.w * k).roundToInt(), (figure.h * k).roundToInt())
                val at = IntOffset(left.roundToInt(), top.roundToInt())
                Canvas(Modifier.fillMaxSize()) {
                    fun layer(name: String, tint: Color? = null) {
                        val image = CarFigure.image(c, shape, name) ?: return
                        drawImage(image, dstOffset = at, dstSize = dst,
                            colorFilter = tint?.let { ColorFilter.tint(it, BlendMode.Modulate) })
                    }
                    fun painted(name: String) { layer(name); layer(name + "Paint", CarPaint.color(paint)) }
                    val sh = figure.shadow
                    drawOval(Color.Black.copy(alpha = .45f), Offset(left + (sh[0] - sh[2]) * k, top + (sh[1] - sh[3]) * k), Size(sh[2] * 2 * k, sh[3] * 2 * k))
                    listOf("RL" to s.doorOpen(0x08), "RR" to s.doorOpen(0x10), "FL" to driverFront, "FR" to passengerFront)
                        .filter { it.second }.forEach { (name, _) ->
                            // The rear door sits behind the front one, so it is a bit darker.
                            figure.doors[name]?.forEach { drawDoor(it, k, left, top, paint, if (name.startsWith("R")) .78f else 1f) }
                        }
                    painted("body")
                    if (!passengerFront) painted("mirrorR")
                    if (!driverFront) painted("mirrorL")
                    layer(if (CarPaint.isLight(paint)) "topDark" else "topLight")
                    fun glow(spot: FloatArray, color: Color) {
                        val r = spot[2] * k
                        val center = Offset(left + spot[0] * k, top + spot[1] * k)
                        drawOval(Brush.radialGradient(listOf(color.copy(alpha = .95f), color.copy(alpha = 0f)), center, r),
                            Offset(center.x - r, center.y - r * .65f), Size(r * 2, r * 1.3f), blendMode = BlendMode.Screen)
                    }
                    if (figure.lamps.size == 2) {
                        if (s.drl || s.lowBeam || s.projectors) figure.lamps.forEach { glow(it, Color.White) }
                        // 0 is on the screen's left (passenger side), 1 is the driver's.
                        if (s.rightTurn && blink) glow(figure.lamps[0], Color(0xFFFF9500))
                        if (s.leftTurn && blink) glow(figure.lamps[1], Color(0xFFFF9500))
                    }
                }
                if (plate.isNotBlank()) {
                    val density = androidx.compose.ui.platform.LocalDensity.current
                    with(density) {
                        Box(Modifier.offset((left + figure.plate[0] * k).toDp(), (top + figure.plate[1] * k).toDp())
                            .size((figure.plate[2] * k).toDp(), (figure.plate[3] * k).toDp())) {
                            IraqPlate(plate, (figure.plate[3] * k).toDp())
                        }
                    }
                }
            }
            if (s.doorOpen(0x40)) Text(L("الصندوق مفتوح", "Tailgate open"), color = Color(0xFFFF9500), fontWeight = FontWeight.Bold)
        }
    }
}

private fun DrawScope.drawDoor(op: CarFigure.Op, k: Float, left: Float, top: Float, paint: String, dim: Float) {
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
    fun shade(color: Color) = Color(color.red * dim, color.green * dim, color.blue * dim, color.alpha)
    fun rgb(v: Long) = shade(Color(0xFF000000 or v))
    fun hex(text: String) = rgb(text.drop(1).toLongOrNull(16) ?: 0L)
    val base = CarPaint.color(paint)
    // The paint mixed towards white (t > 0) or black (t < 0).
    fun tone(t: Float): Color {
        val target = if (t > 0) 1f else 0f
        fun mix(v: Float) = v + (target - v) * kotlin.math.abs(t)
        return shade(Color(mix(base.red), mix(base.green), mix(base.blue)))
    }
    val box = path.getBounds()
    val start = Offset(box.center.x, box.top); val end = Offset(box.center.x, box.bottom)
    when (op.fill) {
        "" -> Unit
        "paint" -> drawPath(path, Brush.linearGradient(0f to tone(.35f), .5f to tone(0f), 1f to tone(-.22f), start = start, end = end), alpha = op.a)
        "glass" -> drawPath(path, Brush.linearGradient(0f to rgb(0x7D8B97), .45f to rgb(0x252D35), 1f to rgb(0x0C1014),
            start = Offset(box.left, box.top), end = Offset(box.right, box.bottom)), alpha = op.a)
        "chrome" -> drawPath(path, Brush.linearGradient(listOf(shade(Color.White), rgb(0x8D949C), rgb(0xEEF0F2), rgb(0x767D86)), start, end), alpha = op.a)
        else -> drawPath(path, hex(op.fill), alpha = op.a)
    }
    if (op.stroke.isNotEmpty()) {
        val line = if (op.stroke == "edge") tone(if (CarPaint.isLight(paint)) -.35f else .28f) else hex(op.stroke)
        drawPath(path, line, alpha = op.a, style = Stroke(op.sw * k, join = StrokeJoin.Round))
    }
}

/** A dropdown for the add-car screen. */
@Composable fun PickOne(title: String, value: String, options: List<Pair<String, String>>, choose: (String) -> Unit) {
    var open by remember { mutableStateOf(false) }
    Box {
        androidx.compose.material3.OutlinedButton({ open = true }, Modifier.fillMaxWidth(), enabled = options.isNotEmpty()) {
            Text("$title: ${value.ifEmpty { "—" }}")
        }
        androidx.compose.material3.DropdownMenu(open, { open = false }) {
            options.forEach { (id, label) ->
                androidx.compose.material3.DropdownMenuItem({ Text(label) }, { open = false; choose(id) })
            }
        }
    }
}
