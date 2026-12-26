package com.journey.control

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Build
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.segmentation.subject.SubjectSegmentation
import com.google.mlkit.vision.segmentation.subject.SubjectSegmenterOptions
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

/** 2.4.168: the saved cars. Keyless, commands and data follow the selected one only. */
data class SavedCar(val device: String, val name: String, val address: String = "", val color: String = "", val plate: String = "")

object CarList {
    /** The bundled layered photos are of the owner's car only. */
    fun hasJourneyPhoto(device: String) = device == "27A77884"
    private fun p(c: Context) = c.getSharedPreferences("journey.cars", Context.MODE_PRIVATE)
    fun load(c: Context): List<SavedCar> = runCatching {
        val a = JSONArray(p(c).getString("cars", "[]"))
        (0 until a.length()).map { a.getJSONObject(it).run { SavedCar(getString("id"), optString("name"), optString("address"), optString("color"), optString("plate")) } }
    }.getOrDefault(emptyList())
    fun save(c: Context, list: List<SavedCar>) {
        val a = JSONArray()
        list.forEach { a.put(JSONObject().put("id", it.device).put("name", it.name).put("address", it.address).put("color", it.color).put("plate", it.plate)) }
        p(c).edit().putString("cars", a.toString()).apply()
    }
    /** Bluetooth boards this car may use: any with one car, only its own with several. */
    fun allowedAddress(c: Context, device: String): String? {
        val cars = load(c)
        if (cars.size < 2) return null
        return cars.firstOrNull { it.device == device }?.address ?: ""
    }
}

object CarPhoto {
    val revision = mutableStateOf(0)
    fun file(c: Context, device: String) = File(File(c.filesDir, "cars").apply { mkdirs() },
        device.filter { it.isLetterOrDigit() || it == '-' || it == '_' }.ifEmpty { "default" } + ".png")
    fun delete(c: Context, device: String) { file(c, device).delete(); revision.value++ }
    private fun decode(c: Context, uri: Uri): Bitmap? {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        c.contentResolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, bounds) }
        var sample = 1
        while (maxOf(bounds.outWidth, bounds.outHeight) / sample > 1600) sample *= 2
        val o = BitmapFactory.Options().apply { inSampleSize = sample }
        return c.contentResolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, o) }
    }
    /** Saves the photo without its background; keeps the whole photo if the phone cannot cut it. */
    fun import(c: Context, device: String, uri: Uri, done: (Boolean) -> Unit) {
        val source = runCatching { decode(c, uri) }.getOrNull() ?: return done(false)
        fun store(b: Bitmap, cut: Boolean) {
            runCatching { file(c, device).outputStream().use { b.compress(Bitmap.CompressFormat.PNG, 100, it) } }
            revision.value++; done(cut)
        }
        if (Build.VERSION.SDK_INT < 24) return store(source, false)
        runCatching {
            SubjectSegmentation.getClient(SubjectSegmenterOptions.Builder().enableForegroundBitmap().build())
                .process(InputImage.fromBitmap(source, 0))
                .addOnSuccessListener { r -> val fg = r.foregroundBitmap; if (fg != null) store(fg, true) else store(source, false) }
                .addOnFailureListener { store(source, false) }
        }.onFailure { store(source, false) }
    }
}

@Composable fun CarsCard(vm: JourneyViewModel) = CardX(L("سياراتي", "My cars")) {
    val c = LocalContext.current
    val selected by vm.selectedDeviceID.collectAsState()
    val cars by vm.cars.collectAsState()
    var editing by remember { mutableStateOf<SavedCar?>(null) }
    var adding by remember { mutableStateOf(false) }
    var note by remember { mutableStateOf("") }
    var photoFor by remember { mutableStateOf("") }
    val cutDone = L("انحفظت الصورة", "Photo saved")
    val cutFailed = L("انحفظت الصورة بخلفيتها؛ قص الخلفية ما متوفر هسه", "Photo saved with its background; cut-out is not available now")
    val pick = rememberLauncherForActivityResult(ActivityResultContracts.GetContent()) { uri ->
        if (uri != null && photoFor.isNotBlank()) CarPhoto.import(c.applicationContext, photoFor, uri) { note = if (it) cutDone else cutFailed }
    }
    if (cars.isEmpty()) Text(L("أضف سيارتك باسم و Device ID.", "Add your car with a name and Device ID."), fontSize = 13.sp)
    cars.forEach { car ->
        Column(Modifier.fillMaxWidth().clickable { vm.selectCar(car.device) }) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                RadioButton(car.device == selected, { vm.selectCar(car.device) })
                Column(Modifier.weight(1f)) {
                    Text(car.name, fontWeight = FontWeight.Bold)
                    Text(car.device, fontSize = 11.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }
            Row {
                TextButton({ editing = car }) { Text(L("تعديل", "Edit")) }
                TextButton({ photoFor = car.device; note = ""; pick.launch("image/*") }) { Text(L("صورة", "Photo")) }
                if (CarPhoto.revision.value >= 0 && CarPhoto.file(c, car.device).exists())
                    TextButton({ CarPhoto.delete(c, car.device) }) { Text(L("مسح الصورة", "Remove photo")) }
                TextButton({ vm.removeCar(car.device) }) { Text(L("حذف", "Delete"), color = MaterialTheme.colorScheme.error) }
            }
        }
    }
    if (note.isNotBlank()) Text(note, fontSize = 12.sp)
    Button({ adding = true }) { Text(L("إضافة سيارة", "Add a car")) }
    if (adding || editing != null) {
        val old = editing
        var name by remember(old) { mutableStateOf(old?.name ?: "") }
        var id by remember(old) { mutableStateOf(old?.device ?: "") }
        var color by remember(old) { mutableStateOf(old?.color ?: "") }
        var plate by remember(old) { mutableStateOf(old?.plate ?: "") }
        val close = { adding = false; editing = null }
        AlertDialog(onDismissRequest = close,
            title = { Text(if (old == null) L("إضافة سيارة", "Add a car") else L("تعديل السيارة", "Edit car")) },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    OutlinedTextField(name, { name = it }, label = { Text(L("اسم السيارة", "Car name")) }, singleLine = true)
                    OutlinedTextField(id, { id = it }, label = { Text("Device ID") }, singleLine = true, enabled = old == null)
                    OutlinedTextField(plate, { plate = it.take(12) }, label = { Text(L("رقم السيارة", "Plate number")) }, singleLine = true)
                    if (!CarList.hasJourneyPhoto(id.trim())) {
                        Text(L("لون السيارة", "Car colour"), fontSize = 13.sp)
                        CarPaintPicker(color) { color = it }
                    }
                }
            },
            confirmButton = { TextButton({ if (vm.saveCar(id, name, color, plate)) close() }) { Text(L("حفظ", "Save")) } },
            dismissButton = { TextButton(close) { Text(L("إلغاء", "Cancel")) } })
    }
}
