package com.journey.control

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.*
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.nio.channels.FileChannel

/**
 * 2.4.288: maps of Iraq kept on the phone, one download per governorate or the
 * whole country: the map itself, the names to search and the roads to route.
 * The files are built by maps/build.py and published on GitHub; the fonts and
 * icons come from OpenFreeMap, whose terms ask the app to name itself.
 */
object OfflineMaps {
    data class Region(val code: String, val ar: String, val en: String, val box: List<Double>, val map: Long, val graph: Long, val places: Long) {
        val bytes get() = map + graph + places
        val title get() = if (JourneyI18n.current == "ar") ar else en
        fun holds(p: Pair<Double, Double>) = p.second >= box[0] && p.first >= box[1] && p.second <= box[2] && p.first <= box[3]
        val area get() = (box[2] - box[0]) * (box[3] - box[1])
        fun json() = JSONObject().put("code", code).put("ar", ar).put("en", en).put("bbox", JSONArray(box))
            .put("map", map).put("graph", graph).put("places", places)
    }

    private const val RELEASE = "https://github.com/mohanedbaqi-droid/JOURNEY/releases/download/offline-maps/"
    private const val TILES = "https://tiles.openfreemap.org/"

    var regions by mutableStateOf<List<Region>>(emptyList())
        private set
    var installed by mutableStateOf<List<Region>>(emptyList())
        private set
    var busy by mutableStateOf<String?>(null)
        private set
    var progress by mutableFloatStateOf(0f)
        private set
    var failed by mutableStateOf(false)
        private set
    var online by mutableStateOf(true)
        private set

    private var app: Context? = null
    private var job: Job? = null
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private var router: Pair<String, OfflineRouter>? = null
    private val names = java.util.concurrent.ConcurrentHashMap<String, List<Pair<String, MapPlace>>>()

    private fun folder() = File(app!!.filesDir, "offline-maps")

    private fun region(j: JSONObject) = Region(j.getString("code"), j.getString("ar"), j.getString("en"),
        j.getJSONArray("bbox").let { b -> (0 until 4).map { b.getDouble(it) } }, j.getLong("map"), j.getLong("graph"), j.getLong("places"))

    private fun list(text: String) = JSONArray(text).let { a -> (0 until a.length()).map { region(a.getJSONObject(it)) } }
        .sortedWith(compareBy({ it.code != "IQ" }, { it.title }))

    fun load(c: Context) {
        if (app != null) return
        app = c.applicationContext
        readInstalled()
        runCatching { regions = list(File(folder(), "index.json").readText()) }
        runCatching {
            val manager = app!!.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
            online = manager.getNetworkCapabilities(manager.activeNetwork)?.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) == true
            manager.registerDefaultNetworkCallback(object : ConnectivityManager.NetworkCallback() {
                override fun onAvailable(network: Network) { online = true }
                override fun onLost(network: Network) { online = false }
            })
        }
    }

    private fun readInstalled() {
        installed = folder().listFiles().orEmpty().mapNotNull { dir ->
            runCatching { region(JSONObject(File(dir, "region.json").readText())) }.getOrNull()
        }.sortedBy { it.area }
    }

    private fun connect(address: String): HttpURLConnection {
        val link = URL(address).openConnection() as HttpURLConnection
        link.connectTimeout = 15_000
        link.readTimeout = 30_000
        link.setRequestProperty("User-Agent", "SayartiIQ/${BuildConfig.VERSION_NAME} (offline map)")
        if (link.responseCode != 200) { link.disconnect(); error("HTTP ${link.responseCode}") }
        return link
    }

    private fun fetch(address: String, to: File, read: (Long) -> Unit = {}) {
        val link = connect(address)
        try {
            link.inputStream.use { input ->
                to.outputStream().use { out ->
                    val buffer = ByteArray(64 * 1024)
                    var total = 0L
                    while (true) {
                        val n = input.read(buffer)
                        if (n < 0) break
                        out.write(buffer, 0, n)
                        total += n
                        read(total)
                        job?.ensureActive()
                    }
                }
            }
        } finally { link.disconnect() }
    }

    fun refresh() {
        scope.launch {
            runCatching {
                folder().mkdirs()
                val part = File(folder(), "index.part")
                fetch(RELEASE + "index.json", part)
                regions = list(part.readText())
                part.renameTo(File(folder(), "index.json"))
                failed = false
            }.onFailure { failed = regions.isEmpty() }
        }
    }

    fun start(region: Region) {
        if (busy != null) return
        busy = region.code
        progress = 0f
        failed = false
        job = scope.launch {
            val part = File(folder(), region.code + ".part")
            try {
                style()
                part.deleteRecursively()
                part.mkdirs()
                var before = 0L
                for ((suffix, name, size) in listOf(Triple(".places.json", "places.json", region.places),
                        Triple(".graph", "graph", region.graph), Triple(".mbtiles", "map.mbtiles", region.map))) {
                    val done = before
                    fetch(RELEASE + region.code + suffix, File(part, name)) { progress = (done + it).toFloat() / region.bytes }
                    before += size
                }
                File(part, "region.json").writeText(region.json().toString())
                val home = File(folder(), region.code)
                home.deleteRecursively()
                check(part.renameTo(home))
                router = null
                names.clear()
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                failed = true
            } finally {
                part.deleteRecursively()
                busy = null
                readInstalled()
            }
        }
    }

    fun cancel() { job?.cancel() }

    fun delete(code: String) {
        File(folder(), code).deleteRecursively()
        router = null
        names.clear()
        readInstalled()
    }

    /** The map's style, letters and icons, kept once for all governorates. */
    private fun style() {
        val home = File(folder(), "style")
        val ready = File(home, "liberty.json")
        if (ready.exists()) return
        val ranges = listOf("0-255", "256-511", "512-767", "768-1023", "1024-1279", "1536-1791", "1792-2047", "2048-2303",
            "8192-8447", "64256-64511", "64512-64767", "64768-65023", "65024-65279")
        for (font in listOf("Noto Sans Regular", "Noto Sans Bold", "Noto Sans Italic")) {
            val dir = File(home, "glyphs/$font").apply { mkdirs() }
            for (range in ranges) fetch(TILES + "fonts/${font.replace(" ", "%20")}/$range.pbf", File(dir, "$range.pbf"))
        }
        val part = File(home, "liberty.part")
        fetch(TILES + "styles/liberty", part)
        val sprite = JSONObject(part.readText()).getString("sprite")
        for (suffix in listOf(".json", ".png", "@2x.json", "@2x.png")) fetch(sprite + suffix, File(home, "sprite$suffix"))
        check(part.renameTo(ready))
    }

    private fun pick(near: Pair<Double, Double>?) =
        installed.firstOrNull { near != null && it.holds(near) } ?: installed.firstOrNull()

    /** The style that draws from the phone, used when there is no internet. */
    fun styleJson(near: Pair<Double, Double>?): Pair<String, String>? {
        val region = pick(near) ?: return null
        val home = File(folder(), "style")
        return runCatching {
            val style = JSONObject(File(home, "liberty.json").readText())
            val sources = style.getJSONObject("sources")
            sources.put("openmaptiles", JSONObject().put("type", "vector")
                .put("url", "mbtiles://" + File(folder(), "${region.code}/map.mbtiles").absolutePath))
            sources.remove("ne2_shaded")
            val layers = style.getJSONArray("layers")
            val kept = JSONArray()
            for (i in 0 until layers.length()) layers.getJSONObject(i).let { if (it.optString("source") != "ne2_shaded") kept.put(it) }
            style.put("layers", kept)
            style.put("glyphs", "file://" + File(home, "glyphs").absolutePath + "/{fontstack}/{range}.pbf")
            style.put("sprite", "file://" + File(home, "sprite").absolutePath)
            region.code to style.toString()
        }.getOrNull()
    }

    private fun plain(text: String): String {
        var s = text.lowercase()
        for ((a, b) in listOf("أ" to "ا", "إ" to "ا", "آ" to "ا", "ة" to "ه", "ى" to "ي", "ـ" to "")) s = s.replace(a, b)
        return s
    }

    private fun places(region: Region): List<Pair<String, MapPlace>> = names[region.code] ?: run {
        val list = ArrayList<Pair<String, MapPlace>>()
        runCatching {
            android.util.JsonReader(File(folder(), "${region.code}/places.json").reader()).use { r ->
                r.beginArray()
                while (r.hasNext()) {
                    r.beginArray()
                    val name = r.nextString()
                    val lat = r.nextDouble()
                    val lon = r.nextDouble()
                    while (r.hasNext()) r.skipValue()
                    r.endArray()
                    list.add(plain(name) to MapPlace(name, region.title, lat, lon))
                }
                r.endArray()
            }
        }
        names[region.code] = list
        list
    }

    /** Every downloaded governorate, nearest first; all of Iraq holds the rest. */
    suspend fun search(text: String, near: Pair<Double, Double>?): List<MapPlace> = withContext(Dispatchers.IO) {
        val words = plain(text).split(" ").filter { it.isNotBlank() }
        if (words.isEmpty()) return@withContext emptyList()
        val whole = installed.filter { it.code == "IQ" }
        whole.ifEmpty { installed }.flatMap { region -> places(region).filter { (key, _) -> words.all { it in key } } }
            .distinctBy { (key, p) -> "$key ${p.lat} ${p.lon}" }
            .map { (_, p) -> p to (near?.let { JourneyHistory.meters(it.first, it.second, p.lat, p.lon) } ?: 0.0) }
            .sortedBy { it.second }.take(10)
            .map { (p, away) -> if (near == null) p else p.copy(detail = p.detail + " • " + PlaceService.distanceText(away)) }
    }

    /** The smallest downloaded map holding both ends. */
    suspend fun route(from: Pair<Double, Double>, to: Pair<Double, Double>, walking: Boolean): NavRoute? = withContext(Dispatchers.Default) {
        for (region in installed.filter { it.holds(from) && it.holds(to) }) {
            if (router?.first != region.code) {
                val made = runCatching {
                    java.io.RandomAccessFile(File(folder(), "${region.code}/graph"), "r").use {
                        OfflineRouter.open(it.channel.map(FileChannel.MapMode.READ_ONLY, 0, it.length()))
                    }
                }.getOrNull() ?: continue
                router = region.code to made
            }
            val found = runCatching {
                router?.second?.route(from, to, walking) { kind, exit -> NavigationVoice.turnWords(kind, exit) }
            }.getOrNull()
            if (found != null) return@withContext found
        }
        null
    }
}

/** Choose the governorates to keep on the phone, or all of Iraq. */
@Composable internal fun OfflineMapsDialog(onClose: () -> Unit) {
    val ctx = LocalContext.current
    LaunchedEffect(Unit) { OfflineMaps.load(ctx); OfflineMaps.refresh() }
    fun size(bytes: Long) = "%.0f MB".format(java.util.Locale.US, bytes / 1_000_000.0)
    AlertDialog(onDismissRequest = onClose, confirmButton = { TextButton(onClose) { Text(L("إغلاق", "Close")) } },
        title = { Text(L("خرائط بدون نت", "Offline maps")) },
        text = {
            Column(Modifier.heightIn(max = 430.dp).verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text(L("نزّل محافظتك أو العراق كله، وتشتغل الخريطة والبحث والتوجيه بدون نت. خلي التطبيق مفتوح أثناء التحميل. موقع السيارة والأوامر يبقى يحتاج نت.",
                    "Download a governorate or all of Iraq; the map, search and routes then work without the internet. Keep the app open while downloading. The car's position and commands still need the internet."), fontSize = 11.sp)
                if (OfflineMaps.failed) Text(L("ما كمل التحميل، تأكد من النت وجرب مرة ثانية.", "The download did not finish; check the network and try again."), color = Color(0xFFF97316), fontSize = 12.sp)
                if (OfflineMaps.regions.isEmpty() && !OfflineMaps.failed) CircularProgressIndicator()
                OfflineMaps.regions.forEach { region ->
                    val have = OfflineMaps.installed.any { it.code == region.code }
                    // All of Iraq holds every governorate already.
                    val inside = !have && region.code != "IQ" && OfflineMaps.installed.any { it.code == "IQ" }
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Column(Modifier.weight(1f)) {
                            Text(region.title, fontWeight = FontWeight.Bold, fontSize = 14.sp)
                            Text(if (inside) L("محمّلة ضمن العراق كله", "Downloaded with all of Iraq")
                                else size(region.bytes) + if (have) " • " + L("محمّلة", "downloaded") else "", fontSize = 11.sp,
                                color = if (have || inside) Color(0xFF22C55E) else Color.Unspecified)
                        }
                        when {
                            OfflineMaps.busy == region.code -> TextButton({ OfflineMaps.cancel() }) { Text(L("إلغاء", "Cancel")) }
                            have -> TextButton({ OfflineMaps.delete(region.code) }) { Text(L("حذف", "Delete"), color = Color(0xFFEF4444)) }
                            inside -> Text("✓", color = Color(0xFF22C55E), fontWeight = FontWeight.Bold)
                            else -> TextButton({ OfflineMaps.start(region) }, enabled = OfflineMaps.busy == null) { Text(L("تحميل", "Download")) }
                        }
                    }
                    if (OfflineMaps.busy == region.code) LinearProgressIndicator({ OfflineMaps.progress.coerceIn(0f, 1f) }, Modifier.fillMaxWidth())
                }
            }
        })
}

@Composable internal fun OfflineMapsButton() {
    var open by remember { mutableStateOf(false) }
    OutlinedButton({ open = true }, Modifier.fillMaxWidth()) { Text(L("خرائط بدون نت", "Offline maps")) }
    if (open) OfflineMapsDialog { open = false }
}
