package com.journey.control

import android.content.Context
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.*
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.*
import org.json.JSONObject

/** Bits mirror the car's firmware (and the iPhone app). */
object OwnerRights {
    const val LOCKS = 1; const val START = 2; const val KEYLESS = 4; const val HORN = 8; const val MAPS = 16
}

data class OwnerEntry(val id: String, val rights: Int) {
    companion object {
        /** The car sends "XXXXXXXXpp" per phone, the administrator first. */
        fun parse(text: String): List<OwnerEntry> {
            if (text.length % 10 != 0) return emptyList()
            return text.chunked(10).mapNotNull { item ->
                item.substring(8).toIntOrNull(16)?.let { OwnerEntry(item.substring(0, 8), it) }
            }
        }

        /** Maps are hidden only when the car lists this phone without that right. */
        fun mapsAllowed(ownerList: String, phoneId: String): Boolean {
            val me = parse(ownerList).firstOrNull { it.id.equals(phoneId.take(8), ignoreCase = true) } ?: return true
            return me.rights and OwnerRights.MAPS != 0
        }
    }
}

/** One card per registered phone. Shown to the administrator only. */
@Composable
internal fun OwnerDeviceList(vm: JourneyViewModel, ownerList: String) {
    val ctx = LocalContext.current
    val prefs = remember { ctx.getSharedPreferences("journey.ownerNames", Context.MODE_PRIVATE) }
    val entries = OwnerEntry.parse(ownerList)
    var renaming by remember { mutableStateOf<OwnerEntry?>(null) }
    var removing by remember { mutableStateOf<OwnerEntry?>(null) }
    var promoting by remember { mutableStateOf<OwnerEntry?>(null) }
    var newName by remember { mutableStateOf("") }
    var renamed by remember { mutableIntStateOf(0) }
    val ink = MaterialTheme.colorScheme.onSurface
    val mine = vm.phoneId.take(8)

    fun send(action: String, target: String) = vm.send(action, JSONObject().put("ownerTarget", target))

    @Composable
    fun nameOf(entry: OwnerEntry): String {
        renamed // recompose after a rename
        return if (entry.id == mine) L("هذا الهاتف", "This phone")
        else prefs.getString(entry.id, null) ?: L("جهاز ${entry.id.take(4)}", "Device ${entry.id.take(4)}")
    }

    if (entries.isEmpty()) {
        Text(L("قائمة الأجهزة تظهر بعد الاتصال بقطعة البلوتوث.", "The device list appears once the Bluetooth board is connected."),
            fontSize = 12.sp, color = ink.copy(alpha = .6f))
    }

    entries.forEachIndexed { index, entry ->
        val isAdmin = index == 0
        Column(Modifier.fillMaxWidth().padding(top = 8.dp).clip(RoundedCornerShape(14.dp)).background(ink.copy(alpha = .05f)).padding(12.dp)) {
            val name = nameOf(entry)
            Row(verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.Default.PhoneAndroid, null)
                Spacer(Modifier.width(6.dp))
                Text(name, fontWeight = FontWeight.Bold)
                if (entry.id != mine) IconButton({ newName = name; renaming = entry }) { Icon(Icons.Default.Edit, L("تغيير الاسم", "Rename"), tint = Cyan) }
                Spacer(Modifier.weight(1f))
                Text(if (isAdmin) L("المدير", "Admin") else L("مالك", "Owner"), fontSize = 12.sp, fontWeight = FontWeight.Bold,
                    color = if (isAdmin) Color(0xFF22C55E) else Cyan)
            }
            Text(L("معرّف ${entry.id}", "ID ${entry.id}"), fontSize = 11.sp, color = ink.copy(alpha = .5f))
            if (isAdmin) {
                Text(L("كل الصلاحيات", "All permissions"), fontSize = 12.sp, color = ink.copy(alpha = .6f))
            } else {
                listOf(
                    OwnerRights.LOCKS to L("فتح وقفل الأبواب", "Lock and unlock"),
                    OwnerRights.START to L("تشغيل السيارة", "Start the car"),
                    OwnerRights.KEYLESS to L("الدخول بدون مفتاح (كيلس)", "Keyless entry"),
                    OwnerRights.HORN to L("الإنذار", "Alarm"),
                    OwnerRights.MAPS to L("الخرائط وموقع السيارة", "Maps and car location")
                ).forEach { (bit, title) ->
                    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                        Text(title, fontSize = 13.sp, modifier = Modifier.weight(1f))
                        Switch(checked = entry.rights and bit != 0, onCheckedChange = { on ->
                            val rights = if (on) entry.rights or bit else entry.rights and bit.inv()
                            send("owner_perm", entry.id + "%02X".format(java.util.Locale.US, rights))
                        })
                    }
                }
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                    OutlinedButton({ promoting = entry }) { Text(L("اجعله المدير", "Make administrator")) }
                    OutlinedButton({ removing = entry }) { Text(L("حذف الجهاز", "Remove"), color = Color(0xFFEF4444)) }
                }
            }
        }
    }

    renaming?.let { entry ->
        AlertDialog(onDismissRequest = { renaming = null },
            title = { Text(L("اسم الجهاز", "Device name")) },
            text = { OutlinedTextField(newName, { newName = it }, singleLine = true) },
            confirmButton = { TextButton({ prefs.edit().putString(entry.id, newName).apply(); renamed++; renaming = null }) { Text(L("حفظ", "Save")) } },
            dismissButton = { TextButton({ renaming = null }) { Text(L("إلغاء", "Cancel")) } })
    }
    removing?.let { entry ->
        AlertDialog(onDismissRequest = { removing = null },
            title = { Text(L("حذف الجهاز؟", "Remove device?")) },
            text = { Text(nameOf(entry)) },
            confirmButton = { TextButton({ send("owner_remove", entry.id); removing = null }) { Text(L("حذف", "Remove")) } },
            dismissButton = { TextButton({ removing = null }) { Text(L("إلغاء", "Cancel")) } })
    }
    promoting?.let { entry ->
        AlertDialog(onDismissRequest = { promoting = null },
            title = { Text(L("نقل المدير؟", "Transfer administrator?")) },
            text = { Text(L("«${nameOf(entry)}» يصير المدير، وهذا الهاتف يبقى مالكاً عادياً.", "\"${nameOf(entry)}\" becomes the administrator. This phone stays an ordinary owner.")) },
            confirmButton = { TextButton({ send("owner_transfer", entry.id); promoting = null }) { Text(L("نقل", "Transfer")) } },
            dismissButton = { TextButton({ promoting = null }) { Text(L("إلغاء", "Cancel")) } })
    }
}
