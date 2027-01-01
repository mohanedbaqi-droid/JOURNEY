package com.journey.control

import android.content.Context
import android.graphics.BitmapFactory
import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.KeyboardArrowDown
import androidx.compose.material.icons.filled.KeyboardArrowUp
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import java.io.File

/** 2.4.286: the iPhone's look choices: text size, speed unit, wallpaper, home order. */
object PhoneLook {
    private var loaded = false
    var textScale by mutableFloatStateOf(1f)
        private set
    var mph by mutableStateOf(false)
        private set
    /** "original", "solid" or "photo"; used by the classic look only. */
    var wallpaper by mutableStateOf("original")
        private set
    var solid by mutableIntStateOf(0xFF0B1F33.toInt())
        private set
    var dim by mutableFloatStateOf(0.45f)
        private set
    var photo by mutableStateOf<ImageBitmap?>(null)
        private set
    var order by mutableStateOf("")
        private set
    var hidden by mutableStateOf("")
        private set

    private fun prefs(c: Context) = c.getSharedPreferences("journey.look", Context.MODE_PRIVATE)
    private fun file(c: Context) = File(c.filesDir, "wallpaper.jpg")

    fun load(c: Context) {
        if (loaded) return
        loaded = true
        val p = prefs(c)
        textScale = p.getFloat("text", 1f)
        mph = p.getBoolean("mph", false)
        wallpaper = p.getString("wall", "original") ?: "original"
        solid = p.getInt("solid", solid)
        dim = p.getFloat("dim", dim)
        order = p.getString("order", "") ?: ""
        hidden = p.getString("hidden", "") ?: ""
        photo = decode(file(c))
    }

    private fun decode(f: File): ImageBitmap? = runCatching {
        val size = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(f.path, size)
        var sample = 1
        while (maxOf(size.outWidth, size.outHeight) / sample > 2048) sample *= 2
        BitmapFactory.decodeFile(f.path, BitmapFactory.Options().apply { inSampleSize = sample })?.asImageBitmap()
    }.getOrNull()

    fun setText(c: Context, v: Float) { textScale = v; prefs(c).edit().putFloat("text", v).apply() }
    fun setSpeedUnit(c: Context, miles: Boolean) { mph = miles; prefs(c).edit().putBoolean("mph", miles).apply() }
    fun setWall(c: Context, v: String) { wallpaper = v; prefs(c).edit().putString("wall", v).apply() }
    fun setColour(c: Context, v: Int) { solid = v; prefs(c).edit().putInt("solid", v).apply() }
    fun setShade(c: Context, v: Float) { dim = v; prefs(c).edit().putFloat("dim", v).apply() }
    fun setPhoto(c: Context, from: Uri): Boolean = runCatching {
        c.contentResolver.openInputStream(from)!!.use { input -> file(c).outputStream().use { input.copyTo(it) } }
        photo = decode(file(c))
        photo != null
    }.getOrDefault(false)
    fun setHome(c: Context, newOrder: String, newHidden: String) {
        order = newOrder; hidden = newHidden
        prefs(c).edit().putString("order", newOrder).putString("hidden", newHidden).apply()
    }

    /** A speed in the chosen unit. */
    fun speed(kph: Int) = if (mph) Math.round(kph * 0.621371).toInt() else kph
}

@Composable internal fun speedUnit() = if (PhoneLook.mph) "mph" else L("كم/س", "km/h")

/** The classic look's own background, when one was chosen. */
@Composable internal fun Wallpaper() {
    when (PhoneLook.wallpaper) {
        "solid" -> Box(Modifier.fillMaxSize().background(Color(PhoneLook.solid)))
        "photo" -> PhoneLook.photo?.let {
            Image(it, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
        }
        else -> return
    }
    Box(Modifier.fillMaxSize().background(MaterialTheme.colorScheme.background.copy(alpha = PhoneLook.dim)))
}

internal val homeSections = listOf("shortcuts", "main", "findCar", "readings", "keyless", "health", "owners")

internal fun orderedHome(): List<String> {
    val saved = PhoneLook.order.split(",").filter { it in homeSections }
    return saved + homeSections.filter { it !in saved }
}

/** The commands can be moved, never hidden. */
internal fun hiddenHome() = PhoneLook.hidden.split(",").filter { it in homeSections && it != "main" }.toSet()

@Composable private fun homeName(id: String) = when (id) {
    "shortcuts" -> L("الأزرار العلوية (الفحص، البورد…)", "Top shortcuts")
    "main" -> L("السيارة والأوامر", "Car and commands")
    "findCar" -> L("وديني للسيارة", "Take me to the car")
    "readings" -> L("بيانات السيارة", "Car readings")
    "keyless" -> L("الدخول الذكي", "Smart entry")
    "health" -> L("صحة النظام", "System health")
    else -> L("المالكين والأجهزة", "Owners and devices")
}

@Composable internal fun LookCard() = CardX(L("الخط والوحدات والخلفية", "Text, units and wallpaper")) {
    val c = LocalContext.current
    Text(L("حجم الخط", "Text size"))
    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        listOf(1f to L("عادي", "Normal"), 1.15f to L("كبير", "Large"), 1.3f to L("أكبر", "Larger"))
            .forEach { (v, t) -> FilterChip(PhoneLook.textScale == v, { PhoneLook.setText(c, v) }, { Text(t) }) }
    }
    Text(L("وحدة السرعة", "Speed unit"))
    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        FilterChip(!PhoneLook.mph, { PhoneLook.setSpeedUnit(c, false) }, { Text(L("كم/س", "km/h")) })
        FilterChip(PhoneLook.mph, { PhoneLook.setSpeedUnit(c, true) }, { Text("mph") })
    }
    HorizontalDivider()
    Text(L("خلفية الشاشة", "Wallpaper"))
    var failed by remember { mutableStateOf(false) }
    val pick = rememberLauncherForActivityResult(ActivityResultContracts.GetContent()) { uri ->
        if (uri != null) { failed = !PhoneLook.setPhoto(c, uri); if (!failed) PhoneLook.setWall(c, "photo") }
    }
    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        FilterChip(PhoneLook.wallpaper == "original", { PhoneLook.setWall(c, "original") }, { Text(L("الأصلية", "Original")) })
        FilterChip(PhoneLook.wallpaper == "solid", { PhoneLook.setWall(c, "solid") }, { Text(L("لون سادة", "Colour")) })
        FilterChip(PhoneLook.wallpaper == "photo", { pick.launch("image/*") }, { Text(L("صورتي", "My photo")) })
    }
    if (PhoneLook.wallpaper == "solid") Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        listOf(0xFF0B1F33, 0xFF14331F, 0xFF33140F, 0xFF241436, 0xFF1F1F1F, 0xFF000000).forEach { v ->
            Box(Modifier.size(34.dp).clip(CircleShape).background(Color(v)).clickable { PhoneLook.setColour(c, v.toInt()) })
        }
    }
    if (PhoneLook.wallpaper != "original") {
        Text(L("تعتيم الخلفية", "Dim the wallpaper"), fontSize = 12.sp)
        Slider(PhoneLook.dim, { PhoneLook.setShade(c, it) }, valueRange = 0f..0.85f)
        Text(L("تظهر مع الشكل الأصلي فقط.", "Shows with the classic look only."), fontSize = 12.sp)
    }
    if (failed) Text(L("تعذر تحميل الصورة", "Could not load the photo"), fontSize = 12.sp)
}

@Composable internal fun HomeOrderCard() = CardX(L("ترتيب الرئيسية", "Arrange home")) {
    val c = LocalContext.current
    val list = orderedHome()
    val off = hiddenHome()
    fun move(i: Int, by: Int) {
        val next = list.toMutableList()
        next.add(i + by, next.removeAt(i))
        PhoneLook.setHome(c, next.joinToString(","), PhoneLook.hidden)
    }
    list.forEachIndexed { i, id ->
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Text(homeName(id), Modifier.weight(1f), fontSize = 13.sp)
            IconButton({ move(i, -1) }, enabled = i > 0) { Icon(Icons.Default.KeyboardArrowUp, L("فوق", "Up")) }
            IconButton({ move(i, 1) }, enabled = i < list.size - 1) { Icon(Icons.Default.KeyboardArrowDown, L("جوه", "Down")) }
            Switch(id !in off, { on ->
                PhoneLook.setHome(c, PhoneLook.order, (if (on) off - id else off + id).joinToString(","))
            }, enabled = id != "main")
        }
    }
    TextButton({ PhoneLook.setHome(c, "", "") }) { Text(L("رجّع الترتيب الأصلي", "Restore the original order")) }
}
