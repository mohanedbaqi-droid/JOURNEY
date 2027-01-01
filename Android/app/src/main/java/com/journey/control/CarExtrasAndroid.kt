package com.journey.control

import android.content.Context
import android.content.Intent
import android.content.pm.ShortcutInfo
import android.content.pm.ShortcutManager
import android.graphics.drawable.Icon
import android.hardware.biometrics.BiometricPrompt
import android.net.Uri
import android.os.Build
import android.os.CancellationSignal
import androidx.compose.foundation.layout.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.DirectionsWalk
import androidx.compose.material3.*
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

/** When each car last reported, to say how old the numbers on screen are. */
object CarSeen {
    private fun prefs(c: Context) = c.getSharedPreferences("journey.seen", Context.MODE_PRIVATE)
    fun note(c: Context, device: String) {
        val now = System.currentTimeMillis()
        if (now - at(c, device) > 20_000) prefs(c).edit().putLong(device, now).apply()
    }
    fun at(c: Context, device: String) = prefs(c).getLong(device, 0L)
}

/** Walking directions to where the car is, or was last seen. */
internal fun walkToCar(c: Context, lat: Double, lon: Double) {
    val google = Intent(Intent.ACTION_VIEW, Uri.parse("google.navigation:q=$lat,$lon&mode=w")).setPackage("com.google.android.apps.maps")
        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    val any = Intent(Intent.ACTION_VIEW, Uri.parse("geo:$lat,$lon?q=$lat,$lon")).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    runCatching { c.startActivity(google) }.onFailure { runCatching { c.startActivity(any) } }
}

/** As on the iPhone: a warning for old numbers, and the way back to the car. */
@Composable internal fun FindCarCard(vm: JourneyViewModel, s: VehicleState) {
    val ctx = LocalContext.current
    val device = vm.selectedDeviceID.value
    val seen = CarSeen.at(ctx, device)
    val minutes = (System.currentTimeMillis() - seen) / 60_000
    if (!s.online && seen > 0 && minutes >= 2) Text(
        if (minutes < 60) L("المعلومات قديمة: آخر تحديث قبل $minutes دقيقة", "Old data: last update $minutes min ago")
        else L("المعلومات قديمة: آخر تحديث قبل ${minutes / 60} ساعة", "Old data: last update ${minutes / 60} h ago"),
        color = Color(0xFFF97316), fontSize = 12.sp)
    val spot = if (s.online && s.gpsValid) s.latitude to s.longitude else LastPos.load(ctx, device)
    if (spot != null && OwnerEntry.mapsAllowed(s.ownerList, vm.phoneId)) OutlinedButton({ walkToCar(ctx, spot.first, spot.second) }, Modifier.fillMaxWidth()) {
        Icon(Icons.Default.DirectionsWalk, null); Spacer(Modifier.width(6.dp)); Text(L("وديني للسيارة", "Take me to the car"))
    }
}

/** Fingerprint, face or screen lock before a sensitive action, as Face ID on the iPhone. */
internal fun confirmIdentity(c: Context, title: String, run: () -> Unit) {
    if (Build.VERSION.SDK_INT < 29) { run(); return }
    runCatching {
        BiometricPrompt.Builder(c).setTitle(title).setDeviceCredentialAllowed(true).build().authenticate(
            CancellationSignal(), c.mainExecutor, object : BiometricPrompt.AuthenticationCallback() {
                override fun onAuthenticationSucceeded(result: BiometricPrompt.AuthenticationResult) = run()
                override fun onAuthenticationError(code: Int, text: CharSequence) {
                    android.widget.Toast.makeText(c, text, android.widget.Toast.LENGTH_LONG).show()
                }
            })
    }.onFailure { android.widget.Toast.makeText(c, it.message.orEmpty(), android.widget.Toast.LENGTH_LONG).show() }
}

/** Long press on the app icon: lock, unlock, find the car. */
internal fun addIconShortcuts(c: Context) {
    if (Build.VERSION.SDK_INT < 25) return
    fun item(id: String, ar: String, en: String, icon: Int) = ShortcutInfo.Builder(c, id)
        .setShortLabel(JourneyI18n.pick(c, ar, en))
        .setIcon(Icon.createWithResource(c, icon))
        .setIntent(Intent(c, MainActivity::class.java).setAction(Intent.ACTION_VIEW).putExtra(JourneyHomeWidget.EXTRA_ACTION, id))
        .build()
    runCatching {
        c.getSystemService(ShortcutManager::class.java).dynamicShortcuts = listOf(
            item("unlock", "فتح السيارة", "Unlock", android.R.drawable.ic_lock_idle_lock),
            item("lock", "قفل السيارة", "Lock", android.R.drawable.ic_lock_lock),
            item("find", "وديني للسيارة", "Take me to the car", android.R.drawable.ic_menu_mylocation))
    }
}

/** The iPhone's notices for doors, lights, signals, OBD and new fault codes. */
object VehicleChanges {
    fun notify(c: Context, old: VehicleState, new: VehicleState, car: String) {
        val list = mutableListOf<String>()
        fun say(ar: String, en: String) = list.add(JourneyI18n.pick(c, ar, en))
        if (old.doorsValid && new.doorsValid && old.doorsOpen != new.doorsOpen)
            if (new.doorsOpen) say("الباب مفتوح", "Door open") else say("الأبواب مغلقة", "Doors closed")
        if (old.lightsValid && new.lightsValid && old.headlightsOn != new.headlightsOn)
            if (new.headlightsOn) say("اللايت اشتغل", "Lights on") else say("اللايت انطفأ", "Lights off")
        if (old.turnsValid && new.turnsValid && (old.leftSignal != new.leftSignal || old.rightSignal != new.rightSignal)) when {
            new.leftSignal && new.rightSignal -> say("الإشارتان تعملان", "Both turn signals on")
            new.leftSignal -> say("إشارة اليسار تعمل", "Left signal on")
            new.rightSignal -> say("إشارة اليمين تعمل", "Right signal on")
            else -> say("الإشارات انطفأت", "Signals off")
        }
        if (!old.hornActive && new.hornActive) say("الإنذار يعمل", "Alarm active")
        if (CareText.flag(c, "notifyOBD", false) && old.obdConnected != new.obdConnected)
            if (new.obdConnected) say("OBD متصل", "OBD connected") else say("OBD انقطع", "OBD disconnected")
        if (list.isEmpty()) return
        val name = CarList.load(c).firstOrNull { it.device == car }?.name ?: "Sayarti IQ"
        CareNotify.show(c, 7780, name, list.take(3).joinToString(" • "), car = car)
    }
}
