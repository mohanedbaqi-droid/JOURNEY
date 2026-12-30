package com.journey.control

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import androidx.compose.ui.graphics.toArgb
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build

/**
 * Android alternative to iOS Live Activity. This is a notification, not a
 * lock-screen widget, and Android controls how much is shown on the lock screen.
 * It reflects last data the app actually received, never an invented BLE link.
 */
object JourneyStatusNotification {
 private const val CHANNEL="journey_vehicle_status"
 private const val ID=8300

 fun cancel(context:Context){
  (context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).cancel(ID)
 }

 fun update(context:Context,s:VehicleState,demo:Boolean){
  val p=JourneyDemoStore.preferences(context)
  if(!p.getBoolean("lockStatus.enabled",false))return
  if(Build.VERSION.SDK_INT>=33 &&
   context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)!=PackageManager.PERMISSION_GRANTED)return

  val manager=context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
  if(Build.VERSION.SDK_INT>=26)
   manager.createNotificationChannel(
    NotificationChannel(CHANNEL,"Sayarti IQ vehicle status",NotificationManager.IMPORTANCE_LOW).apply {
     description="Vehicle status and demo readings from Sayarti IQ"
     lockscreenVisibility=Notification.VISIBILITY_PRIVATE
    }
   )

  val title=if(demo)"Sayarti IQ • DEMO"else if(s.online)JourneyI18n.pick(context,"Sayarti IQ • متصل","Sayarti IQ • Connected") else JourneyI18n.pick(context,"Sayarti IQ • غير متصل","Sayarti IQ • Not connected")
  val doors=if(s.online&&s.doorsValid)listOf(2,4,8,16,32,64).count{s.doorOpen(it)}.toString()else "—"
  val motor=if(s.online&&s.rpmValid)if(s.engineRunning)JourneyI18n.pick(context,"شغال","Running") else JourneyI18n.pick(context,"مطفأ","Off") else "—"
  val lock=if(s.online)if(s.locked)JourneyI18n.pick(context,"مقفلة","Locked") else JourneyI18n.pick(context,"مفتوحة","Unlocked") else "—"
  val rpm=if(s.online&&s.rpmValid)s.rpm.toString()else "—"
  val summary=JourneyI18n.pick(context,"القفل: ","Lock: ")+lock+" • "+JourneyI18n.pick(context,"المحرك: ","Engine: ")+motor+" • "+JourneyI18n.pick(context,"أبواب: ","Doors: ")+doors+" • RPM: "+rpm
  val flags=PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
  fun action(name:String,code:Int)=PendingIntent.getActivity(context,code,
   Intent(context,MainActivity::class.java)
    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
    .putExtra(JourneyHomeWidget.EXTRA_ACTION,name),flags)

  val builder=if(Build.VERSION.SDK_INT>=26)Notification.Builder(context,CHANNEL)else Notification.Builder(context)
  manager.notify(ID,builder
   .setSmallIcon(android.R.drawable.ic_lock_lock)
   .setColor(ThemeState.run{load(context);current}.accent.toArgb())
   .setContentTitle(title)
   .setContentText(summary)
   .setStyle(Notification.BigTextStyle().bigText(summary+
    " • "+if(demo)JourneyI18n.pick(context,"محاكاة فقط","Simulation only") else JourneyI18n.pick(context,"آخر قراءة وصلتها للتطبيق","Last reading received by the app")))
   .setContentIntent(action("open",8400))
   .addAction(android.R.drawable.ic_menu_view,JourneyI18n.pick(context,"فتح","Unlock"),action("unlock",8401))
   .addAction(android.R.drawable.ic_lock_lock,JourneyI18n.pick(context,"قفل","Lock"),action("lock",8402))
   .setVisibility(Notification.VISIBILITY_PRIVATE)
   .setAutoCancel(false)
   .setOngoing(false)
   .setOnlyAlertOnce(true)
   .build())
 }
}
