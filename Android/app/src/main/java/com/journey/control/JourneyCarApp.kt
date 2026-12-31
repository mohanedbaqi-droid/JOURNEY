package com.journey.control

import android.content.Intent
import android.content.pm.ApplicationInfo
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.PorterDuff
import android.graphics.PorterDuffColorFilter
import androidx.car.app.CarAppService
import androidx.car.app.CarContext
import androidx.car.app.CarToast
import androidx.car.app.Screen
import androidx.car.app.Session
import androidx.car.app.model.Action
import androidx.car.app.model.CarIcon
import androidx.car.app.model.MessageTemplate
import androidx.car.app.model.Pane
import androidx.car.app.model.PaneTemplate
import androidx.car.app.model.Row
import androidx.car.app.model.Template
import androidx.car.app.validation.HostValidator
import androidx.compose.ui.graphics.toArgb
import androidx.core.graphics.drawable.IconCompat
import androidx.lifecycle.DefaultLifecycleObserver
import androidx.lifecycle.LifecycleOwner
import androidx.lifecycle.lifecycleScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** Android Auto: the same page as CarPlay (the car, lock and unlock, live data). */
class JourneyCarAppService : CarAppService() {
    override fun createHostValidator(): HostValidator =
        if (applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE != 0) HostValidator.ALLOW_ALL_HOSTS_VALIDATOR
        else HostValidator.Builder(applicationContext).addAllowedHosts(androidx.car.app.R.array.hosts_allowlist_sample).build()

    override fun onCreateSession(): Session = JourneyCarSession()
}

class JourneyCarSession : Session() {
    override fun onCreateScreen(intent: Intent): Screen {
        val vm = JourneyCore.acquire(carContext.applicationContext as android.app.Application)
        lifecycle.addObserver(object : DefaultLifecycleObserver {
            override fun onStart(owner: LifecycleOwner) { JourneyForeground.car = true }
            override fun onStop(owner: LifecycleOwner) { JourneyForeground.car = false }
            override fun onDestroy(owner: LifecycleOwner) { JourneyForeground.car = false; JourneyCore.release() }
        })
        if (vm.ble.permitted() && !vm.ble.isLinked()) vm.connect()
        return JourneyCarScreen(carContext, vm)
    }
}

class JourneyCarScreen(carContext: CarContext, private val vm: JourneyViewModel) : Screen(carContext) {
    private var shown = ""

    init {
        // The car screen allows only a few refreshes a second; redraw on a visible change.
        lifecycleScope.launch {
            while (true) {
                delay(1000)
                if (signature(vm.state.value) != shown) invalidate()
            }
        }
    }

    private fun t(ar: String, en: String) = JourneyI18n.pick(carContext, ar, en)

    private fun rows(s: VehicleState): List<Pair<String, String>> {
        val on = s.online
        val lock = if (!on) "—" else if (if (s.canLockValid) s.canLocked else s.locked) t("مقفلة", "Locked") else t("مفتوحة", "Unlocked")
        val engine = if (!on || !s.rpmValid) "—" else if (s.rpm > 0) t("المحرك شغال", "Engine running") else t("المحرك طافي", "Engine off")
        val doors = if (!on || !s.doorsValid) "—" else if (s.doorOpenMask == 0) t("الأبواب مسدودة", "Doors closed") else t("باب مفتوح", "Door open")
        val speed = if (on && s.speedValid) "${s.speed} " + t("كم/س", "km/h") else "—"
        val rpm = if (on && s.rpmValid) "${s.rpm} RPM" else "— RPM"
        val fuel = CarPresence.fuel(carContext)?.let { "${CarCare.shownPercent(it)}%" } ?: "—"
        val coolant = CarPresence.coolant(carContext, s)?.let { "$it°C" } ?: "—"
        val volts = CarPresence.volts(carContext, s)?.let { "%.1f V".format(java.util.Locale.US, it) } ?: "—"
        val link = if (on) t("متصل", "Connected") else t("غير متصل", "Not connected")
        return listOf(
            t("السيارة", "Car") to "$lock • $engine • $doors",
            t("السرعة والرون", "Speed and RPM") to "\u2066$speed • $rpm\u2069",
            t("البانزين والحرارة", "Fuel and temperature") to "\u2066$fuel • $coolant\u2069",
            t("البطارية والاتصال", "Battery and link") to "$volts • $link")
    }

    private fun signature(s: VehicleState) =
        rows(s).joinToString("|") { it.second } + "|${s.doorOpenMask}|${s.lowBeam}|${s.drl}|${vm.selectedDeviceID.value}"

    override fun onGetTemplate(): Template {
        if (vm.selectedDeviceID.value.isBlank())
            return MessageTemplate.Builder(t("أضف السيارة من تطبيق التلفون.", "Add the car in the phone app."))
                .setTitle("Sayarti IQ").setHeaderAction(Action.APP_ICON).build()
        val s = vm.state.value
        shown = signature(s)
        val pane = Pane.Builder()
        rows(s).forEach { (title, value) -> pane.addRow(Row.Builder().setTitle(title).addText(value).build()) }
        if (carContext.carAppApiLevel >= 4)
            pane.setImage(CarIcon.Builder(IconCompat.createWithBitmap(picture(s))).build())
        pane.addAction(Action.Builder().setTitle(t("قفل", "Lock")).setOnClickListener { send("lock") }.build())
        pane.addAction(Action.Builder().setTitle(t("فتح", "Unlock")).setOnClickListener { confirmUnlock() }.build())
        return PaneTemplate.Builder(pane.build()).setTitle("Sayarti IQ").setHeaderAction(Action.APP_ICON).build()
    }

    private fun send(action: String) {
        val sent = vm.send(action)
        CarToast.makeText(carContext, if (sent) t("انرسل الأمر", "Command sent")
            else t("ما وصل الأمر، تأكد من الاتصال بالسيارة", "Command not sent; check the car connection"), CarToast.LENGTH_SHORT).show()
    }

    /** One more question, so a stray tap while driving never opens the doors. */
    private fun confirmUnlock() = screenManager.push(object : Screen(carContext) {
        override fun onGetTemplate(): Template = MessageTemplate.Builder(t("فتح الأبواب؟", "Unlock the doors?"))
            .setTitle("Sayarti IQ").setHeaderAction(Action.BACK)
            .addAction(Action.Builder().setTitle(t("فتح", "Unlock")).setOnClickListener { screenManager.pop(); send("unlock") }.build())
            .addAction(Action.Builder().setTitle(t("إلغاء", "Cancel")).setOnClickListener { screenManager.pop() }.build())
            .build()
    })

    fun picture(s: VehicleState): Bitmap = CarPicture.render(carContext, vm.selectedDeviceID.value, s)
}

/** The car as on the phone, flattened into one bitmap for the car screen. */
object CarPicture {
    private val cache = HashMap<Int, Bitmap>()

    fun render(c: android.content.Context, device: String, s: VehicleState): Bitmap {
        CarPhoto.file(c, device).takeIf { it.exists() }?.let { f ->
            BitmapFactory.decodeFile(f.path, BitmapFactory.Options().apply { inSampleSize = 2 })?.let { return it }
        }
        // 2.4.241: the drawing of this make, model and year, when there is one.
        if (!CarList.hasJourneyPhoto(device)) FigureBitmap.render(c, device, s, 640, 400)?.let { return it }
        val out = Bitmap.createBitmap(640, 400, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(out)
        val to = android.graphics.Rect(0, 0, 640, 400)
        fun layer(id: Int, show: Boolean = true, tint: Int? = null) {
            if (!show) return
            val bitmap = cache.getOrPut(id) {
                BitmapFactory.decodeResource(c.resources, id, BitmapFactory.Options().apply { inSampleSize = 2; inScaled = false })
            }
            val paint = Paint(Paint.FILTER_BITMAP_FLAG)
            if (tint != null) paint.colorFilter = PorterDuffColorFilter(tint, PorterDuff.Mode.MULTIPLY)
            canvas.drawBitmap(bitmap, null, to, paint)
        }
        val lights = s.drl || s.lowBeam || s.projectors
        if (CarList.hasJourneyPhoto(device)) {
            layer(R.drawable.journey_layer_liftgate, s.doorOpen(0x40))
            layer(R.drawable.journey_layer_passenger_rear_door, s.doorOpen(0x10))
            layer(R.drawable.journey_layer_driver_rear_door, s.doorOpen(0x08))
            layer(R.drawable.journey_layer_body)
            layer(R.drawable.journey_layer_driver_mirror, !s.doorOpen(0x02))
            layer(R.drawable.journey_layer_passenger_mirror, !s.doorOpen(0x04))
            layer(R.drawable.journey_layer_driver_door, s.doorOpen(0x02))
            layer(R.drawable.journey_layer_passenger_door, s.doorOpen(0x04))
            // The project name and logo on the bonnet, as on the phone (18 of 1200 lower).
            canvas.save(); canvas.translate(0f, 6f); layer(R.drawable.gen_hood_dark); canvas.restore()
            layer(R.drawable.journey_layer_low_beam, s.lowBeam)
            layer(R.drawable.journey_layer_projectors, s.projectors)
        } else {
            val id = CarList.load(c).firstOrNull { it.device == device }?.color ?: ""
            val paint = CarPaint.color(id).toArgb()
            fun part(base: Int, painted: Int, shine: Int, show: Boolean = true) {
                layer(base, show); layer(painted, show, paint); layer(shine, show)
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
            layer(if (CarPaint.isLight(id)) R.drawable.gen_hood_dark else R.drawable.gen_hood_light)
            layer(R.drawable.gen_lights, lights)
            plate(c, canvas, CarList.load(c).firstOrNull { it.device == device }?.plate ?: "")
        }
        return out
    }

    /** The badge, or the typed number, where the plate sits (343 x 74 at 960.5, 976 of 1920 x 1200). */
    private fun plate(c: android.content.Context, canvas: Canvas, number: String) {
        val box = android.graphics.RectF(263f, 313f, 378f, 338f)
        if (number.isBlank()) {
            val badge = BitmapFactory.decodeResource(c.resources, R.drawable.gen_plate, BitmapFactory.Options().apply { inScaled = false })
            canvas.drawBitmap(badge, null, box, Paint(Paint.FILTER_BITMAP_FLAG))
            return
        }
        val paint = Paint(Paint.ANTI_ALIAS_FLAG)
        paint.color = android.graphics.Color.WHITE
        canvas.drawRoundRect(box, 3f, 3f, paint)
        paint.color = android.graphics.Color.BLACK
        paint.style = Paint.Style.STROKE; paint.strokeWidth = 1.5f
        canvas.drawRoundRect(box, 3f, 3f, paint)
        paint.style = Paint.Style.FILL; paint.textAlign = Paint.Align.CENTER
        paint.typeface = android.graphics.Typeface.DEFAULT_BOLD
        paint.textSize = 19f
        val width = paint.measureText(number)
        if (width > box.width() - 8) paint.textSize *= (box.width() - 8) / width
        canvas.drawText(number, box.centerX(), box.centerY() - (paint.ascent() + paint.descent()) / 2, paint)
    }
}
