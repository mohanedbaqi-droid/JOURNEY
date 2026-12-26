package com.journey.control

import android.app.Application
import android.graphics.Bitmap
import androidx.car.app.model.PaneTemplate
import androidx.car.app.testing.TestCarContext
import androidx.test.core.app.ActivityScenario
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.uiautomator.By
import androidx.test.uiautomator.UiDevice
import androidx.test.uiautomator.Until
import androidx.test.uiautomator.UiScrollable
import androidx.test.uiautomator.UiSelector
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File

@RunWith(AndroidJUnit4::class)
class DashboardSmokeTest {
 @Test fun dashboardAndPagesRenderWithoutCrash(){
  val instrumentation=InstrumentationRegistry.getInstrumentation()
  val device=UiDevice.getInstance(instrumentation)
  ActivityScenario.launch(MainActivity::class.java).use {
   assertTrue(device.wait(Until.hasObject(By.text("قفل")),10000))
   device.waitForIdle()
   capture("01-home")
   val about=device.findObjects(By.text("معلومات")).last()
   about.click()
   assertTrue(device.wait(Until.hasObject(By.text("عن البرنامج")),5000))
   scrollTo(device,"2.4.219 (190)")
   assertTrue(device.hasObject(By.text("غير متصل")))
   capture("02-about")
   device.findObjects(By.text("الفحص")).last().click()
   device.waitForIdle()
   scrollTo(device,"قطعة OBD المعتمدة")
   capture("03-obd")
   device.findObjects(By.text("الخريطة")).last().click()
   assertTrue(device.wait(Until.hasObject(By.text("بانتظار GPS")),5000))
   capture("04-map")
   device.findObjects(By.desc("الإعدادات")).first().click()
   assertTrue(device.wait(Until.hasObject(By.text("سياراتي")),5000))
   UiScrollable(UiSelector().scrollable(true)).scrollIntoView(UiSelector().text("واجهة التطبيق"))
   assertTrue(device.hasObject(By.text("واجهة التطبيق")))
   capture("05-settings")
   device.findObjects(By.desc("البورد")).first().click()
   assertTrue(device.wait(Until.hasObject(By.text("صحة البورد")),5000))
   assertTrue(device.hasObject(By.text("بانتظار قراءة حرارة فعلية")))
   assertTrue(device.hasObject(By.text("بداية تنبيه الحرارة")))
   assertTrue(device.hasObject(By.text("50 °C")))
   UiScrollable(UiSelector().scrollable(true)).scrollIntoView(UiSelector().text("حفظ حد التنبيه على البورد"))
   val save=device.findObject(By.text("حفظ حد التنبيه على البورد"))
   assertNotNull(save)
   save.click() // A disabled button must not send or show a save result offline.
   device.waitForIdle()
   assertFalse(device.hasObject(By.text("تم الإرسال؛ بانتظار تأكيد البورد")))
   assertFalse(device.hasObject(By.text("لم يصل تأكيد؛ تحقق من الاتصال وأعد المحاولة")))
   assertFalse(device.hasObject(By.text("أكد البورد حفظ حد التنبيه")))
   capture("06-esp-health")
  }
  androidAutoScreenBuilds()
 }
 /** The car screen's templates are checked by the car library as they are built. */
 private fun androidAutoScreenBuilds(){
  val i=InstrumentationRegistry.getInstrumentation()
  i.runOnMainSync{
   val app=i.targetContext.applicationContext as Application
   val vm=JourneyCore.acquire(app)
   val screen=JourneyCarScreen(TestCarContext.createCarContext(app),vm)
   val before=vm.selectedDeviceID.value
   vm.selectedDeviceID.value="TEST0001"
   assertTrue(screen.onGetTemplate() is PaneTemplate)
   val open=VehicleState(online=true,doorsValid=true,doorKnownMask=0x7E,doorOpenMask=0x02)
   val dir=File(app.getExternalFilesDir(null),"ui-review").also{it.mkdirs()}
   File(dir,"07-auto-car.png").outputStream().use{screen.picture(open).compress(Bitmap.CompressFormat.PNG,100,it)}
   vm.selectedDeviceID.value=before
   JourneyCore.release()
  }
 }
 /** Swipes up until [text] is on screen; on failure lists what is shown. */
 private fun scrollTo(device:UiDevice,text:String){
  repeat(25){
   if(device.hasObject(By.text(text)))return
   device.swipe(device.displayWidth/2,device.displayHeight*3/4,device.displayWidth/2,device.displayHeight/3,30)
   device.waitForIdle()
  }
  val shown=device.findObjects(By.pkg("com.journey.control")).mapNotNull{it.text}.joinToString(" | ")
  assertTrue("not found: $text; on screen: $shown",device.hasObject(By.text(text)))
 }
 private fun capture(name:String){
  val i=InstrumentationRegistry.getInstrumentation()
  i.waitForIdleSync()
  UiDevice.getInstance(i).waitForIdle()
  Thread.sleep(400)
  val image=i.uiAutomation.takeScreenshot()
  assertNotNull(image)
  val dir=File(i.targetContext.getExternalFilesDir(null),"ui-review").also{it.mkdirs()}
  File(dir,"$name.png").outputStream().use{image.compress(Bitmap.CompressFormat.PNG,100,it)}
  image.recycle()
 }
}
