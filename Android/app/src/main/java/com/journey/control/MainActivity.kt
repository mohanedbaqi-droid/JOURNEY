package com.journey.control

import android.Manifest
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.widget.Toast
import androidx.activity.compose.setContent
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.core.content.ContextCompat
import androidx.fragment.app.FragmentActivity

class MainActivity:FragmentActivity(){
 private val vm by lazy{JourneyCore.acquire(application)}
 private var pendingAction by mutableStateOf<String?>(null)
 private val permissions=registerForActivityResult(
  ActivityResultContracts.RequestMultiplePermissions()
 ){if(vm.ble.permitted() && !vm.demoEnabled.value)vm.connect()}

 // 2.4.138: the app asks for live cloud state only while it is on screen.
 override fun onResume(){super.onResume();JourneyForeground.active=true;BackgroundLog.add(this,"phase active")}
 override fun onPause(){JourneyForeground.active=false;BackgroundLog.add(this,"phase background");super.onPause()}
 override fun onCreate(b:Bundle?){
  super.onCreate(b)
  vm.requestBlePermission={requestBle()}
  runCatching{addIconShortcuts(this)}
  handleIntent(intent)
  setContent {
   JourneyApp(vm)
   val selected=pendingAction
   if(selected!=null){
    AlertDialog(onDismissRequest={pendingAction=null},
     title={Text(if(selected=="start")JourneyI18n.pick(this@MainActivity,"تأكيد تشغيل السيارة","Confirm engine start") else JourneyI18n.pick(this@MainActivity,"تأكيد الأمر","Confirm command"))},
     text={Text(if(selected=="start")
      JourneyI18n.pick(this@MainActivity,"هل تريد تشغيل محرك السيارة عن بعد؟","Start the engine remotely?")
      else if(selected=="lock")JourneyI18n.pick(this@MainActivity,"هل تريد تنفيذ قفل على السيارة المختارة؟","Lock the selected car?") else JourneyI18n.pick(this@MainActivity,"هل تريد تنفيذ فتح على السيارة المختارة؟","Unlock the selected car?"))},
     confirmButton={
      TextButton(onClick={
       pendingAction=null
       if(selected=="start"){
        if(!vm.authorizedStart())Toast.makeText(this,JourneyI18n.pick(this@MainActivity,"تعذر تنفيذ التشغيل؛ تأكد من اتصال البورد","Could not start; check the board connection"),Toast.LENGTH_LONG).show()
       }
       else if(vm.demoEnabled.value)vm.setDemoLocked(selected=="lock")
       else {
        val ok=vm.send(selected)
        if(!ok)Toast.makeText(this,JourneyI18n.pick(this@MainActivity,"السيارة غير متصلة؛ لم يُرسل الأمر","Car not connected; command not sent"),Toast.LENGTH_SHORT).show()
       }
      }){Text(JourneyI18n.pick(this@MainActivity,"تأكيد","Confirm"))}
     },
     dismissButton={TextButton(onClick={pendingAction=null}){Text(JourneyI18n.pick(this@MainActivity,"إلغاء","Cancel"))}}
    )
   }
  }
  if(!vm.demoEnabled.value)requestBle()
 }

 override fun onDestroy(){
  vm.requestBlePermission={}
  JourneyCore.release(isChangingConfigurations)
  super.onDestroy()
 }

 override fun onNewIntent(intent:Intent){
  super.onNewIntent(intent)
  setIntent(intent)
  handleIntent(intent)
 }

 private fun handleIntent(intent:Intent?){
  val refuelTs=intent?.getLongExtra(RefuelPrompt.TS,0L)?:0L
  if(refuelTs!=0L)RefuelPrompt.request.value=RefuelRequest(intent?.getStringExtra(RefuelPrompt.CAR)?:"",refuelTs)
  intent?.removeExtra(RefuelPrompt.TS)
  val requested=intent?.getStringExtra(JourneyHomeWidget.EXTRA_ACTION)
  if(requested in listOf("lock","unlock","start"))pendingAction=requested
  if(requested=="find")LastPos.load(this,vm.selectedDeviceID.value)?.let{walkToCar(this,it.first,it.second)}
  intent?.removeExtra(JourneyHomeWidget.EXTRA_ACTION)
 }

 fun requestAction(action:String){
  if(action in listOf("lock","unlock","start"))pendingAction=action
 }

 private fun requestBle(){
  val p=mutableListOf<String>()
  if(Build.VERSION.SDK_INT>=31){
   p+=Manifest.permission.BLUETOOTH_SCAN;p+=Manifest.permission.BLUETOOTH_CONNECT
  }else if(Build.VERSION.SDK_INT>=23)p+=Manifest.permission.ACCESS_FINE_LOCATION
  if(Build.VERSION.SDK_INT>=33)p+=Manifest.permission.POST_NOTIFICATIONS
  if(p.isEmpty())vm.connect()else permissions.launch(p.toTypedArray())
 }
}

/** 2.4.138: set by MainActivity; read by the ViewModel's cloud watch. */
object JourneyForeground { @Volatile var active=false; /** Android Auto is showing the app. */ @Volatile var car=false }
