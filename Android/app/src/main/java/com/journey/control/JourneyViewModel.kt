package com.journey.control

import android.app.Application
import android.content.Context
import android.os.SystemClock
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.launch
import org.json.JSONObject
import java.util.UUID

class JourneyViewModel(app:Application):AndroidViewModel(app){
 private val prefs=app.getSharedPreferences("journey",Context.MODE_PRIVATE)
 val phoneId:String=prefs.getString("phoneID",null)?:UUID.randomUUID().toString().also{
  prefs.edit().putString("phoneID",it).apply()
 }
 private val _realState=MutableStateFlow(VehicleState())
 private val _state=MutableStateFlow(VehicleState())
 val state:StateFlow<VehicleState> = _state
 private val _status=MutableStateFlow("DISCONNECTED")
 val status:StateFlow<String> = _status
 val language=MutableStateFlow(JourneyI18n.code(app))
 val english=MutableStateFlow(language.value!="ar")
 val angled=MutableStateFlow(false)
 val dark=MutableStateFlow(prefs.getBoolean("dark",true))
 val demoEnabled=MutableStateFlow(false.also{prefs.edit().putBoolean(JourneyDemoStore.ENABLED,false).apply()})
 val demoState=MutableStateFlow(JourneyDemoStore.read(prefs))
 val lockStatusEnabled=MutableStateFlow(prefs.getBoolean("lockStatus.enabled",false))
 val mqttHost=MutableStateFlow((prefs.getString("mqtt.host","")?:"").ifBlank{"jcff3170.ala.us-east-1.emqxsl.com"})
 val mqttPort=MutableStateFlow(prefs.getInt("mqtt.port",8883))
 val mqttUsername=MutableStateFlow(prefs.getString("mqtt.username","")?:"")
 val selectedDeviceID=MutableStateFlow(prefs.getString("mqtt.deviceID","")?:"")
 val mqttStatus=MutableStateFlow("MQTT_DISCONNECTED")
 // 2.4.168: saved cars. A phone set up before this gets its one car listed.
 val cars=MutableStateFlow(CarList.load(app).ifEmpty{
  val id=prefs.getString("mqtt.deviceID","")?:""
  if(id.isBlank())emptyList() else listOf(SavedCar(id,"Dodge Journey",app.getSharedPreferences("journey.ble",0).getString("address","")?:"")).also{CarList.save(app,it)}
 })
 private var lastCloudPacketAt=0L
 private val mqtt:JourneyMqttManager=JourneyMqttManager({device,packet->
  viewModelScope.launch {
   if(device!=selectedDeviceID.value)runCatching{otherCar(device,packet)}
   else if(!demoEnabled.value && device.isNotBlank()){
    val j=runCatching{JSONObject(packet)}.getOrNull()
    if(j!=null && j.optBoolean("cloudConnected",true)){
     lastCloudPacketAt=SystemClock.elapsedRealtime()
     mergeState(packet,"MQTT")
    }
   }
  }
 },{connected,message->
  viewModelScope.launch{
   if(mqttStatus.value!=message)BackgroundLog.add(getApplication(),"server $message")
   mqttStatus.value=message
   if(connected)_status.value="MQTT_CONNECTED"
   else if(!demoEnabled.value && _status.value=="MQTT_CONNECTED")_status.value="DISCONNECTED"
   // 2.4.239: after the subscription is in place, take the car book.
   if(connected&&!demoEnabled.value){delay(3000);runCatching{CareSync.sync(getApplication(),selectedDeviceID.value,::sendCare)};syncTrack()}
  }
 },{device,payload->
  viewModelScope.launch{
   // Over Bluetooth the same events arrive inside the state packet.
   if(!demoEnabled.value && (device!=selectedDeviceID.value || !ble.isLinked())){
    val j=runCatching{JSONObject(payload)}.getOrNull()
    if(j!=null)VehicleEvents.handle(getApplication(),"",j.optString("event"),j.optString("text"),true,device,0,j.optInt("coolantC",0))
   }
  }
 },{device,payload->
  viewModelScope.launch{
   if(!demoEnabled.value && device==selectedDeviceID.value)runCatching{CareSync.receive(getApplication(),device,payload,::sendCare)}
  }
 },{device,payload->
  viewModelScope.launch{
   if(!demoEnabled.value && device==selectedDeviceID.value)runCatching{TrackSync.receive(getApplication(),device,payload,::sendTrack)}
  }
 })
 // 2.4.277: the path the board recorded, also while the app was closed.
 private fun sendTrack(extras:JSONObject):String?{
  if(!OwnerEntry.mapsAllowed(_realState.value.ownerList,phoneId))return null
  val packet=JourneyProtocol.command(phoneId,"track_get",extras)
  return if(mqtt.publish(selectedDeviceID.value,packet))JSONObject(packet).getString("id") else null
 }
 private fun syncTrack(){
  if(!demoEnabled.value&&mqtt.isConnected())runCatching{TrackSync.request(getApplication(),selectedDeviceID.value,::sendTrack)}
 }
 init{JourneyHistory.car=prefs.getString("mqtt.deviceID","")?:""}
 private fun sendCare(packet:String):Boolean=mqtt.publish(selectedDeviceID.value,packet)
 /** Bumped when a car that is not on screen moves, so the map redraws. */
 val otherCars=androidx.compose.runtime.mutableIntStateOf(0)
 private val otherStates=HashMap<String,VehicleState>()
 private fun otherCar(device:String,packet:String){
  if(demoEnabled.value||cars.value.none{it.device==device})return
  val j=JSONObject(packet)
  if(!j.optBoolean("cloudConnected",true))return
  val app=getApplication<Application>()
  val old=otherStates[device]?:VehicleState()
  var next=JourneyStateDecoder.merge(old,j,SystemClock.elapsedRealtime())
  if(!OwnerEntry.mapsAllowed(next.ownerList,phoneId))next=next.copy(gpsValid=false,latitude=0.0,longitude=0.0)
  otherStates[device]=next
  if(next.gpsValid){LastPos.save(app,device,next.latitude,next.longitude);otherCars.intValue++}
  CarAlerts.check(app,device,next,false){false}
  CarGuard.check(app,device,next,false)
  if(next.eventType.isNotBlank())VehicleEvents.handle(app,next.eventId,next.eventType,next.eventText,true,device,next.eventAgeSec,if(old.coolantValid)old.coolant else 0)
 }
 // 2.4.241: an edit reaches the other phone within seconds, also while the car sends nothing.
 init{TroubleCodes.app=getApplication();TroubleCodes.device={selectedDeviceID.value}}
 init{viewModelScope.launch{while(true){delay(3000);if(!demoEnabled.value&&mqtt.isConnected())runCatching{CareSync.tick(getApplication(),selectedDeviceID.value,::sendCare)}}}}
 val ble:JourneyBleManager=JourneyBleManager(app,{json->mergeState(json)},{connected,message->
  if(!demoEnabled.value){
   if(_status.value!=message&&message!="SEARCHING")BackgroundLog.add(getApplication(),"ble $message")
   _status.value=message
   if(!connected && !cloudFresh()){
    _realState.value=_realState.value.copy(
     online=false,feedbackLock=false,feedbackUnlock=false,
     feedbackStart=false,feedbackAlarm=false
    )
    publish(_realState.value)
   }
  }
 },{rssi->
  // 2.4.114: header ring. Only the screen state; widgets do not need 2 s updates.
  _realState.value=_realState.value.copy(bluetoothRssi=rssi)
  if(!demoEnabled.value)_state.value=_state.value.copy(bluetoothRssi=rssi)
 })

 init{
  BackgroundLog.add(app,"LAUNCH "+BuildConfig.VERSION_NAME)
  runCatching{CarPapers.arm(app)}
  if(demoEnabled.value){
   _state.value=demoState.value.toVehicleState()
   _status.value="DEMO"
  } else if(mqttHost.value.isNotBlank() && selectedDeviceID.value.isNotBlank()){
   connectMqtt()
  }
  viewModelScope.launch {
   while(true){
    delay(500)
    val enabled=prefs.getBoolean(JourneyDemoStore.ENABLED,false)
    if(enabled!=demoEnabled.value) {
     setDemo(enabled,store=false)
    }
    if(demoEnabled.value){
     val updated=JourneyDemoStore.read(prefs)
     if(updated!=demoState.value) {
      demoState.value=updated
      publish(updated.toVehicleState())
     }
    } else {
     keepCloudWatch()
     val nowW=SystemClock.elapsedRealtime()
     if(nowW-lastCarWatchAt>=15000){
      lastCarWatchAt=nowW
      if(JourneyForeground.active&&cloudFresh())syncTrack()
      runCatching{CarWatch.tick(getApplication(),mqtt.isConnected(),if(lastAnyStateAt==0L)-1L else nowW-lastAnyStateAt,_realState.value)}
      // Alerts and the scheduled start, only on a fresh reading of the selected car.
      if(lastAnyStateAt!=0L&&nowW-lastAnyStateAt<120000&&!demoEnabled.value)
       {
        runCatching{CarAlerts.check(getApplication(),selectedDeviceID.value,_realState.value){authorizedStart()}}
        runCatching{CarGuard.check(getApplication(),selectedDeviceID.value,_realState.value,true)}
       }
      if(lastAnyStateAt!=0L&&nowW-lastAnyStateAt<120000&&!demoEnabled.value)runCatching{syncAlertLimits()}
     }
     BackgroundLog.tick(getApplication(),mqtt.isConnected()){mqtt.publishLog(selectedDeviceID.value,it)}
     val expired=_realState.value.expire(SystemClock.elapsedRealtime())
     if(expired!=_realState.value){
      _realState.value=expired
      publish(expired)
     }
    }
   }
  }
 }

 private val sentAlertLimits=HashMap<String,String>()
 /** The board keeps the alert limits, so it needs them once after a change. */
 private fun syncAlertLimits(){
  val id=selectedDeviceID.value
  val wanted=CarAlerts.wantedLimits(getApplication(),id)?:return
  if(sentAlertLimits[id]==wanted||!_realState.value.online)return
  if(send("alert_limits",JSONObject().put("ownerTarget",wanted)))sentAlertLimits[id]=wanted
 }

 private var lastHousekeepingAt=0L
 private fun publish(next:VehicleState){
  _state.value=next
  if(!demoEnabled.value){
   val app=getApplication<Application>()
   runCatching{
    CarCare.ingest(app,selectedDeviceID.value,next)
    if(mqtt.isConnected())CareSync.tick(app,selectedDeviceID.value,::sendCare)
    CarPresence.note(app,next)
    if(next.online&&next.gpsValid)JourneyHistory.record(app,next.latitude,next.longitude,kph=next.gpsSpeed.toInt(),
     rpm=if(next.rpmValid)next.rpm else 0,temp=if(next.coolantValid)next.coolant else 0)
    if(next.online)CarSeen.note(app,selectedDeviceID.value)
    if(next.gpsValid)LastPos.save(app,selectedDeviceID.value,next.latitude,next.longitude)
    LeaveReminder.ingest(app,next)
    val now=SystemClock.elapsedRealtime()
    if(now-lastHousekeepingAt>600_000){lastHousekeepingAt=now;CarCare.autoBackup(app);CarCare.monthlyIfDue(app)}
   }
  }
  JourneyHomeWidget.storeRealState(getApplication(),next)
  JourneyHomeWidget.refreshAll(getApplication())
  if(lockStatusEnabled.value)JourneyStatusNotification.update(getApplication(),next,demoEnabled.value)
 }

 fun setLanguage(value:String){JourneyI18n.current=value;language.value=value;english.value=value!="ar";prefs.edit().putString("language",value).putBoolean("english",value!="ar").apply();JourneyHomeWidget.refreshAll(getApplication())}
 fun setAppearance(value:Boolean){angled.value=value;prefs.edit().putBoolean("angled",value).apply()}
 fun setDark(value:Boolean){dark.value=value;prefs.edit().putBoolean("dark",value).apply()}

 fun setLockStatusEnabled(value:Boolean){
  lockStatusEnabled.value=value
  prefs.edit().putBoolean("lockStatus.enabled",value).apply()
  if(value)JourneyStatusNotification.update(getApplication(),_state.value,demoEnabled.value)
  else JourneyStatusNotification.cancel(getApplication())
 }

 fun setDemo(value:Boolean,store:Boolean=true){
  if(store)prefs.edit().putBoolean(JourneyDemoStore.ENABLED,value).apply()
  if(demoEnabled.value==value)return
  demoEnabled.value=value
  if(value){
   // Stop scanning, disconnect GATT and drop the write queue before we
   // render or accept simulated commands.
   ble.stop()
   mqtt.stop()
   lastCloudPacketAt=0L
   demoState.value=JourneyDemoStore.read(prefs)
   _status.value="DEMO"
   publish(demoState.value.toVehicleState())
  } else {
   _status.value="DISCONNECTED"
   // Old physical packets cannot be presented as a new connection.
   _realState.value=VehicleState()
   publish(_realState.value)
   connect()
   connectMqtt()
  }
 }
 fun toggleDemo(key:String){
  if(!demoEnabled.value)return
  val changed=demoState.value.toggle(key)
  if(changed==demoState.value)return
  JourneyDemoStore.save(prefs,changed)
  demoState.value=changed
  publish(changed.toVehicleState())
 }

 fun setDemoLocked(value:Boolean){
  if(!demoEnabled.value)return
  val next=demoState.value.copy(locked=value)
  JourneyDemoStore.save(prefs,next)
  demoState.value=next
  publish(next.toVehicleState())
 }

 fun connect(){
  ble.only=CarList.allowedAddress(getApplication(),selectedDeviceID.value)
  if(demoEnabled.value)return
  ble.start(phoneId)
 }
 fun startDiscovery(onUpdate:(List<JourneyBleManager.Found>)->Unit)=ble.startDiscovery(onUpdate)
 fun stopDiscovery()=ble.stopDiscovery()
 fun searchProblem()=ble.searchProblem()
 var requestBlePermission:()->Unit={}
 fun connectTo(address:String){
  if(demoEnabled.value)return
  // The board picked in the search belongs to the selected car from now on.
  val id=selectedDeviceID.value
  setCars(cars.value.map{if(it.device==id)it.copy(address=address) else if(it.address==address)it.copy(address="") else it})
  ble.only=CarList.allowedAddress(getApplication(),id)
  ble.connectTo(address,phoneId)
 }

 // 2.4.138: the ESP sends its full state every second only while an app on
 // screen asks for it (cloud_watch); otherwise once a minute. A broker session
 // can carry commands even between those packets.
 private fun cloudFresh()=mqtt.isConnected() &&
   SystemClock.elapsedRealtime()-lastCloudPacketAt in 0..75000 &&
   selectedDeviceID.value.isNotBlank()
 private var lastCloudWatchAt=0L
 private fun keepCloudWatch(){
  val now=SystemClock.elapsedRealtime()
  if(!(JourneyForeground.active || JourneyForeground.car) || !mqtt.isConnected() || ble.isLinked() || selectedDeviceID.value.isBlank()){lastCloudWatchAt=0L;return}
  if(lastCloudWatchAt!=0L && now-lastCloudWatchAt<20000)return
  if(mqtt.publish(selectedDeviceID.value,JourneyProtocol.command(phoneId,"cloud_watch",JSONObject()).toString(),0))lastCloudWatchAt=now
 }

 fun configureMqtt(host:String,port:Int,user:String,password:String,deviceID:String){
  val safeHost=host.trim()
  val safeDevice=deviceID.trim()
  if(port !in 1..65535 || safeHost.length>200 || safeDevice.length>120 ||
     safeDevice.any{it=='/'||it=='#'||it=='+'}){
   mqttStatus.value="MQTT_CONFIG_INVALID"
   return
  }
  mqttHost.value=safeHost
  mqttPort.value=port
  mqttUsername.value=user.trim()
  selectedDeviceID.value=safeDevice
  JourneyHistory.car=safeDevice
  if(safeDevice.isNotBlank()&&cars.value.none{it.device==safeDevice})setCars(cars.value+SavedCar(safeDevice,safeDevice))
  ble.only=CarList.allowedAddress(getApplication(),safeDevice)
  prefs.edit().putString("mqtt.host",safeHost).putInt("mqtt.port",port)
   .putString("mqtt.username",user.trim()).putString("mqtt.deviceID",safeDevice).apply()
  if(password.isNotEmpty())JourneyMqttSecrets.save(getApplication(),password)
  connectMqtt(password)
 }

 private fun setCars(list:List<SavedCar>){cars.value=list;CarList.save(getApplication(),list)}
 /** Adds a car or renames it; false when the Device ID is not usable. */
 fun saveCar(device:String,name:String,color:String="",plate:String="",make:String="",model:String="",year:Int=0,shape:String=""):Boolean{
  val id=device.trim()
  if(id.isEmpty()||id.length>120||id.any{it=='/'||it=='#'||it=='+'})return false
  val old=cars.value.firstOrNull{it.device==id}
  val car=SavedCar(id,name.trim().ifEmpty{"$make $model".trim().ifEmpty{id}},old?.address?:"",color,plate.trim(),make,model,year,shape)
  setCars(if(old==null)cars.value+car else cars.value.map{if(it.device==id)car else it})
  if(selectedDeviceID.value.isBlank()||cars.value.size==1)selectCar(id)
  else{ble.only=CarList.allowedAddress(getApplication(),selectedDeviceID.value);if(old==null)connectMqtt()}
  return true
 }
 fun removeCar(device:String){
  setCars(cars.value.filter{it.device!=device})
  CarPhoto.delete(getApplication(),device)
  if(selectedDeviceID.value==device)selectCar(cars.value.firstOrNull()?.device?:"")
 }
 fun selectCar(device:String){
  if(demoEnabled.value)return
  ble.stop();mqtt.stop();lastCloudPacketAt=0L
  selectedDeviceID.value=device
  JourneyHistory.car=device
  lastAnyStateAt=0L
  prefs.edit().putString("mqtt.deviceID",device).apply()
  ble.only=CarList.allowedAddress(getApplication(),device)
  _realState.value=VehicleState()
  publish(_realState.value)
  if(device.isNotBlank()){ble.start(phoneId);connectMqtt()}
 }

 fun connectMqtt(password:String?=null){
  if(demoEnabled.value)return
  if(mqttHost.value.isBlank() || selectedDeviceID.value.isBlank()){
   mqttStatus.value="MQTT_NOT_CONFIGURED"
   return
  }
  mqtt.connect(mqttHost.value,mqttPort.value,mqttUsername.value,
   password?:JourneyMqttSecrets.read(getApplication()),selectedDeviceID.value,cars.value.map{it.device})
 }
 fun disconnectMqtt(){
  mqtt.stop()
  lastCloudPacketAt=0L
  mqttStatus.value="MQTT_DISCONNECTED"
 }

 private fun dispatch(action:String,extras:JSONObject,allowStart:Boolean):Boolean {
  if(demoEnabled.value || (action=="remote_start"&&!allowStart))return false
  // 155: a phone that is not an owner yet gets no vehicle state from the ESP,
  // so "online" stays false. Pairing requests go straight over Bluetooth.
  if(action=="owner_request"||action=="owner_status"){
   val ok=ble.send(JourneyProtocol.command(phoneId,action,extras))
   _status.value=if(ok)"SENT_WAITING_ESP"else "NO_CONNECTION"
   return ok
  }
  if(!_realState.value.online){
   _status.value="NO_CONNECTION"
   return false
  }
  val payload=JourneyProtocol.command(phoneId,action,extras)
  // 2.4.192: same as the iPhone. Send over every path that is up at once;
  // the ESP runs each command id once. Keyless stays on Bluetooth only.
  val bleSent=ble.isLinked() && ble.send(payload)
  val cloudSent=!action.startsWith("keyless_") && cloudFresh() &&
   mqtt.publish(selectedDeviceID.value,payload)
  val sent=bleSent || cloudSent
  _status.value=if(sent)"SENT_WAITING_ESP"else "NO_CONNECTION"
  return sent
 }

 /** All normal app commands are forbidden in demo; remote start goes through
  * the confirm dialog in MainActivity (2.4.139: no biometric prompt). */
 fun send(action:String,extras:JSONObject=JSONObject()):Boolean =
  dispatch(action,extras,false)

 /** Called after the user confirms remote start in MainActivity. */
 fun authorizedStart():Boolean {
  if(demoEnabled.value){
   toggleDemo("engine")
   return true
  }
  return dispatch("remote_start",JSONObject(),true)
 }

 private var lastAnyStateAt=0L
 private var lastCarWatchAt=0L
 private fun mergeState(packet:String,source:String="BLE"){
  if(demoEnabled.value)return
  lastAnyStateAt=SystemClock.elapsedRealtime()
  runCatching {
   val old=_realState.value
   var next=JourneyStateDecoder.merge(old,JSONObject(packet),SystemClock.elapsedRealtime())
   // A phone without the maps right never keeps the car's position.
   if(!OwnerEntry.mapsAllowed(next.ownerList,phoneId))next=next.copy(gpsValid=false,latitude=0.0,longitude=0.0)
   if(next.lastHealth!=old.lastHealth&&next.espTemperature!=null&&next.espThermalLevel>0&&next.espThermalLevel>old.espThermalLevel)
    EspHealthNotifications.show(getApplication(),next,english.value)
   if(old.online&&next.online)runCatching{VehicleChanges.notify(getApplication(),old,next,selectedDeviceID.value)}
   _realState.value=next
   publish(next)
   if(next.eventType.isNotBlank()){
    val shown=VehicleEvents.handle(getApplication(),next.eventId,next.eventType,next.eventText,source=="MQTT",selectedDeviceID.value,next.eventAgeSec,if(old.coolantValid)old.coolant else 0)
    if(shown&&next.eventId.isNotBlank()&&source!="MQTT")ble.send(JourneyProtocol.command(phoneId,"event_ack",JSONObject().put("ownerTarget",next.eventId)))
   }
   _status.value=if(source=="MQTT")"MQTT_CONNECTED"else "CONNECTED"
  }.onFailure{_status.value="INVALID_PACKET"}
 }

 override fun onCleared(){
  CarCare.save()
  JourneyHistory.flush()
  ble.stop()
  mqtt.stop()
  super.onCleared()
 }
}
