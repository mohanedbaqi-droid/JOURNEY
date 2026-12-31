package com.journey.control

import android.app.NotificationManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import org.json.JSONArray
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/** 2.4.168: which refuel the petrol question is about. */
data class RefuelRequest(val car: String, val ts: Long)

object RefuelPrompt {
    const val PREMIUM = 850.0
    const val CAR = "journey.refuel.car"
    const val TS = "journey.refuel.ts"
    val request = mutableStateOf<RefuelRequest?>(null)
    /** kind: regular, premium or none ("I did not refuel"). */
    fun apply(c: Context, kind: String, r: RefuelRequest) {
        CarCare.use(c, r.car)
        when (kind) {
            "regular" -> CarCare.setFuelPrice(r.ts, CarCare.price)
            "premium" -> CarCare.setFuelPrice(r.ts, PREMIUM)
            "none" -> CarCare.removeFuel(r.ts)
        }
    }
}

/** The buttons on the refuel notification. */
class RefuelActionReceiver : BroadcastReceiver() {
    override fun onReceive(c: Context, i: Intent) {
        val car = i.getStringExtra(RefuelPrompt.CAR) ?: return
        val ts = i.getLongExtra(RefuelPrompt.TS, 0L)
        if (ts == 0L) return
        RefuelPrompt.apply(c.applicationContext, i.action ?: return, RefuelRequest(car, ts))
        (c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).cancel(7710)
    }
}

/** Every notification the app posts is also kept here, newest first, at most 200. */
object NotificationLog {
    data class Item(val t: Long, val title: String, val body: String, val car: String, val ts: Long)
    val revision = mutableStateOf(0)
    private fun p(c: Context) = c.getSharedPreferences("journey.log", Context.MODE_PRIVATE)
    fun items(c: Context): List<Item> = runCatching {
        val a = JSONArray(p(c).getString("items", "[]"))
        (0 until a.length()).map { a.getJSONObject(it).run { Item(getLong("t"), optString("title"), optString("body"), optString("car"), optLong("ts")) } }
    }.getOrDefault(emptyList())
    private fun save(c: Context, list: List<Item>) {
        val a = JSONArray()
        list.take(200).forEach { a.put(JSONObject().put("t", it.t).put("title", it.title).put("body", it.body).put("car", it.car).put("ts", it.ts)) }
        p(c).edit().putString("items", a.toString()).apply()
        revision.value++
    }
    @Synchronized fun add(c: Context, title: String, body: String, car: String = "", ts: Long = 0L) =
        save(c, listOf(Item(System.currentTimeMillis(), title, body, car, ts)) + items(c))
    fun remove(c: Context, item: Item) = save(c, items(c) - item)
    fun clear(c: Context) = save(c, emptyList())
    fun unread(c: Context): Int { val seen = p(c).getLong("seen", 0L); return items(c).count { it.t > seen } }
    fun markSeen(c: Context) { p(c).edit().putLong("seen", System.currentTimeMillis()).apply(); revision.value++ }
}

@Composable fun RefuelDialog() {
    val c = LocalContext.current
    val r = RefuelPrompt.request.value ?: return
    fun choose(kind: String) { RefuelPrompt.apply(c.applicationContext, kind, r); RefuelPrompt.request.value = null }
    AlertDialog(onDismissRequest = { RefuelPrompt.request.value = null },
        title = { Text(L("شنو نوع البانزين؟", "Which petrol?")) },
        text = {
            Column(Modifier.fillMaxWidth()) {
                TextButton({ choose("regular") }, Modifier.fillMaxWidth()) { Text(L("عادي", "Regular")) }
                TextButton({ choose("premium") }, Modifier.fillMaxWidth()) { Text(L("محسن", "Premium")) }
                TextButton({ choose("none") }, Modifier.fillMaxWidth()) { Text(L("ما فولت", "I did not refuel"), color = MaterialTheme.colorScheme.error) }
            }
        },
        confirmButton = { TextButton({ RefuelPrompt.request.value = null }) { Text(L("إلغاء", "Cancel")) } })
}

/** 2.4.268: the sections of the list. A line is sorted by its words, so older ones are sorted too. */
enum class NoteSection(val ar: String, val en: String) {
    ALL("الكل", "All"), SECURITY("الأمان", "Security"), FUEL("البانزين", "Fuel"), CARE("الصيانة", "Service"), CAR("السيارة", "Car");
    companion object {
        private val careWords = listOf("صيانة", "📄", "تقرير شهر", "بطارية", "البطارية", "خطأ", "أعطال", "maintenance", "service", "monthly report", "battery", "check engine", "fault", "weak engine start")
        fun of(item: NotificationLog.Item): NoteSection {
            val title = item.title.lowercase()
            val text = title + " " + item.body.lowercase()
            fun has(s: String, words: List<String>) = words.any { s.contains(it) }
            if (title.contains("🚨") || title.contains("🅿️")) return SECURITY
            if (has(title, listOf("⛽", "بانزين", "تعبئة", "fuel", "refuel", "trip cost", "كلفة المشوار"))) return FUEL
            if (has(title, careWords)) return CARE
            if (has(text, listOf("سرقة", "تحركت", "الباب", "بيبان", "الصندوق", "مقفول", "قفل", "انفتح", "مفتاح", "theft", "door", "trunk", "lock", "moved", "key"))) return SECURITY
            if (has(text, listOf("بانزين", "fuel"))) return FUEL
            if (has(text, careWords)) return CARE
            return CAR
        }
    }
}

@Composable fun NotificationCenterDialog(onClose: () -> Unit) {
    val c = LocalContext.current
    val rev = NotificationLog.revision.value
    val list = remember(rev) { NotificationLog.items(c) }
    LaunchedEffect(Unit) { NotificationLog.markSeen(c) }
    val time = remember { SimpleDateFormat("yyyy-MM-dd  h:mm a", Locale.getDefault()) }
    var section by remember { mutableStateOf(NoteSection.ALL) }
    val shown = if (section == NoteSection.ALL) list else list.filter { NoteSection.of(it) == section }
    AlertDialog(onDismissRequest = onClose,
        title = { Text(L("مركز الإشعارات", "Notifications")) },
        text = {
            Column(Modifier.heightIn(max = 440.dp).verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                if (list.isEmpty()) Text(L("ما اجت أي إشعارات بعد.", "No notifications yet."))
                else {
                    Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        NoteSection.values().forEach { s ->
                            val count = if (s == NoteSection.ALL) list.size else list.count { NoteSection.of(it) == s }
                            Surface(shape = RoundedCornerShape(50), color = if (s == section) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.surfaceVariant,
                                modifier = Modifier.clickable { section = s }) {
                                Text("${L(s.ar, s.en)} $count", Modifier.padding(horizontal = 12.dp, vertical = 7.dp), fontSize = 12.sp, fontWeight = FontWeight.Bold,
                                    color = if (s == section) MaterialTheme.colorScheme.onPrimary else MaterialTheme.colorScheme.onSurfaceVariant)
                            }
                        }
                    }
                    if (shown.isEmpty()) Text(L("ماكو إشعارات بهذا القسم.", "Nothing in this section."))
                }
                shown.forEach { item ->
                    Column(Modifier.fillMaxWidth().clickable { if (item.ts != 0L) RefuelPrompt.request.value = RefuelRequest(item.car, item.ts) }) {
                        Text(item.title, fontWeight = FontWeight.Bold, fontSize = 14.sp)
                        Text(item.body, fontSize = 13.sp)
                        Row(Modifier.fillMaxWidth(), Arrangement.SpaceBetween) {
                            Text(time.format(Date(item.t)), fontSize = 11.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                            Text(L("حذف", "Delete"), fontSize = 12.sp, color = MaterialTheme.colorScheme.error, modifier = Modifier.clickable { NotificationLog.remove(c, item) })
                        }
                        HorizontalDivider()
                    }
                }
            }
        },
        confirmButton = { TextButton(onClose) { Text(L("إغلاق", "Close")) } },
        dismissButton = { if (shown.isNotEmpty()) TextButton({
            if (section == NoteSection.ALL) NotificationLog.clear(c) else shown.forEach { NotificationLog.remove(c, it) }
        }) { Text(if (section == NoteSection.ALL) L("مسح الكل", "Clear all") else L("مسح القسم", "Clear section")) } })
}
