package com.journey.control

import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.delay

/** Paint choices for the drawn car, the same ids as on the iPhone. */
object CarPaint {
    val all = listOf("white" to 0xFFEEF0F2, "black" to 0xFF2A2D31, "silver" to 0xFFB7BCC2, "grey" to 0xFF6C7178,
        "red" to 0xFFB3161D, "maroon" to 0xFF6B1420, "blue" to 0xFF1D4F9E, "green" to 0xFF2E5D43,
        "beige" to 0xFFC7B391, "brown" to 0xFF5A3D2B)
    fun color(id: String) = Color((all.firstOrNull { it.first == id } ?: all[0]).second)
    /** Light paints take dark lettering on the bonnet, the others white. */
    fun isLight(id: String) = id in listOf("", "white", "silver", "beige")
}

@Composable fun CarPaintPicker(selected: String, choose: (String) -> Unit) =
    Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        CarPaint.all.forEach { (id, _) ->
            val chosen = id == selected.ifEmpty { "white" }
            Box(Modifier.size(38.dp).border(3.dp, if (chosen) MaterialTheme.colorScheme.primary else Color.Transparent, CircleShape)
                .padding(4.dp).clip(CircleShape).background(CarPaint.color(id)).border(1.dp, Color.Gray, CircleShape).clickable { choose(id) })
        }
    }

/** A car without its own photo: our drawn car in the customer's colour, with
 *  moving doors and lights. The plate shows the badge until a number is typed. */
@Composable fun GenericCarVisual(s: VehicleState, paint: String, plate: String) {
    val signalling = s.leftTurn || s.rightTurn
    var blink by remember { mutableStateOf(true) }
    LaunchedEffect(signalling) { blink = true; while (signalling) { delay(450); blink = !blink } }
    CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
        // Every layer shares one 1920 x 1200 canvas, framed like the Journey layers.
        BoxWithConstraints(Modifier.fillMaxWidth().aspectRatio(1920f / 1200f)) {
            val k = maxWidth / 1920f
            @Composable fun layer(id: Int, show: Boolean = true, tint: Color? = null) {
                if (show) Image(painterResource(id), null, Modifier.fillMaxSize(), contentScale = ContentScale.Fit,
                    colorFilter = tint?.let { ColorFilter.tint(it, androidx.compose.ui.graphics.BlendMode.Modulate) })
            }
            // One body part: the fixed details, then the paint tinted, then its shine.
            @Composable fun part(base: Int, painted: Int, shine: Int, show: Boolean = true) {
                if (show) { layer(base); layer(painted, tint = CarPaint.color(paint)); layer(shine) }
            }
            part(R.drawable.gen_liftgate_base, R.drawable.gen_liftgate_paint, R.drawable.gen_liftgate_shine, s.doorOpen(0x40))
            part(R.drawable.gen_driver_rear_door_base, R.drawable.gen_driver_rear_door_paint, R.drawable.gen_driver_rear_door_shine, s.doorOpen(0x08))
            part(R.drawable.gen_passenger_rear_door_base, R.drawable.gen_passenger_rear_door_paint, R.drawable.gen_passenger_rear_door_shine, s.doorOpen(0x10))
            part(R.drawable.gen_body_base, R.drawable.gen_body_paint, R.drawable.gen_body_shine)
            part(R.drawable.gen_driver_mirror_base, R.drawable.gen_driver_mirror_paint, R.drawable.gen_driver_mirror_shine, !s.doorOpen(0x02))
            part(R.drawable.gen_passenger_mirror_base, R.drawable.gen_passenger_mirror_paint, R.drawable.gen_passenger_mirror_shine, !s.doorOpen(0x04))
            part(R.drawable.gen_driver_door_base, R.drawable.gen_driver_door_paint, R.drawable.gen_driver_door_shine, s.doorOpen(0x02))
            part(R.drawable.gen_passenger_door_base, R.drawable.gen_passenger_door_paint, R.drawable.gen_passenger_door_shine, s.doorOpen(0x04))
            layer(R.drawable.gen_face)
            layer(if (CarPaint.isLight(paint)) R.drawable.gen_hood_dark else R.drawable.gen_hood_light)
            layer(R.drawable.gen_lights, s.drl || s.lowBeam || s.projectors)
            layer(R.drawable.gen_signal_driver, s.leftTurn && blink)
            layer(R.drawable.gen_signal_passenger, s.rightTurn && blink)
            Box(Modifier.offset(k * (960.5f - 343f / 2), k * (976f - 74f / 2)).size(k * 343f, k * 74f)) {
                if (plate.isBlank()) Image(painterResource(R.drawable.gen_plate), null, Modifier.fillMaxSize(), contentScale = ContentScale.FillBounds)
                else IraqPlate(plate, k * 74f)
            }
            if (s.doorOpen(0x20)) Text("HOOD OPEN • البنيد مفتوح", Modifier.align(Alignment.TopCenter).background(Color.Black.copy(alpha = .78f)),
                color = Color(0xFFFFB15D), fontWeight = FontWeight.Bold)
        }
    }
}

@Composable internal fun IraqPlate(number: String, height: androidx.compose.ui.unit.Dp) {
    // Sizes follow the drawing, not the phone's text size setting.
    val density = LocalDensity.current
    fun size(part: Float) = with(density) { (height * part).toSp() }
    val shape = RoundedCornerShape(height * 0.08f)
    Row(Modifier.fillMaxSize().background(Color.White, shape).border(height * 0.06f, Color.Black, shape),
        verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.width(height * 0.3f), horizontalAlignment = Alignment.CenterHorizontally) {
            listOf("I", "R", "Q").forEach { Text(it, color = Color.Black, fontSize = size(0.19f), lineHeight = size(0.21f), fontWeight = FontWeight.Black) }
        }
        Box(Modifier.width(1.dp).fillMaxHeight().background(Color.Black))
        Text(number, Modifier.weight(1f), color = Color.Black, fontSize = size(if (number.length > 8) 0.48f else 0.66f),
            lineHeight = size(0.8f), fontWeight = FontWeight.Black, maxLines = 1, textAlign = androidx.compose.ui.text.style.TextAlign.Center)
    }
}
