package com.journey.control

import android.Manifest
import android.annotation.SuppressLint
import android.bluetooth.*
import android.bluetooth.le.*
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.ParcelUuid
import java.util.UUID
import java.util.ArrayDeque

/** All GATT operations are serialized; a successful write is never actuator feedback. */
@SuppressLint("MissingPermission")
class JourneyBleManager(private val context:Context, private val onState:(String)->Unit, private val onStatus:(Boolean,String)->Unit, private val onRssi:(Int)->Unit={}){
 private val handler=Handler(Looper.getMainLooper())
 private val manager=context.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
 private val adapter=manager?.adapter
 private val prefs=context.getSharedPreferences("journey.ble",Context.MODE_PRIVATE)
 // 2.4.114: the ESP also advertises HID, so Android itself connects to it
 // (bonded gamepad) and the ESP stops advertising once two phones hold a link.
 // A scan then never finds it. Try the already-connected / last known device
 // directly first, and scan only if none of them is the JOURNEY ESP.
 private val candidates=ArrayDeque<BluetoothDevice>()
 private var directTimeout:Runnable?=null
 private var gatt:BluetoothGatt?=null
 private var cmd:BluetoothGattCharacteristic?=null
 private var scan:ScanCallback?=null
 private val queue=ArrayDeque<ByteArray>()
 private var busy=false
 private var mtu=23
 private var phoneId=""
 /** 2.4.168: with several cars, the only board allowed ("" = none). */
 @Volatile var only:String?=null
 private var active=false
 private var ready=false
 private var discovering=false
 private var scanTimeout:Runnable?=null
 private var unfiltered=false
 private var writeTimeout:Runnable?=null
 private val service=UUID.fromString(JourneyProtocol.SERVICE_UUID)
 private val command=UUID.fromString(JourneyProtocol.COMMAND_UUID)
 private val state=UUID.fromString(JourneyProtocol.STATE_UUID)
 fun permitted():Boolean=Build.VERSION.SDK_INT<31 || (context.checkSelfPermission(Manifest.permission.BLUETOOTH_SCAN)==PackageManager.PERMISSION_GRANTED && context.checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT)==PackageManager.PERMISSION_GRANTED)
 fun start(id:String){handler.post{
  if(!permitted()){onStatus(false,"BLE_PERMISSION");return@post}
  if(adapter?.isEnabled!=true){onStatus(false,"BLE_DISABLED");return@post}
  stopScan();closeGatt();phoneId=id;active=true
  onStatus(false,"SEARCHING")
  candidates.clear()
  prefs.getString("address",null)?.let{a->runCatching{adapter?.getRemoteDevice(a)}.getOrNull()?.let{candidates.add(it)}}
  runCatching{manager?.getConnectedDevices(BluetoothProfile.GATT)}.getOrNull()?.forEach{d->if(candidates.none{it.address==d.address})candidates.add(d)}
  only?.let{a->candidates.removeAll{it.address!=a}
   if(a.isEmpty()){onStatus(false,"NOT_FOUND");return@post}}
  if(tryNextCandidate())return@post
  scanForEsp()
 }}
 /** Connects to the next known device; false when none are left. */
 private fun tryNextCandidate():Boolean{
  val d=candidates.pollFirst()?:return false
  onStatus(false,"CONNECTING")
  gatt=if(Build.VERSION.SDK_INT>=23)d.connectGatt(context,false,callback,BluetoothDevice.TRANSPORT_LE) else d.connectGatt(context,false,callback)
  armTimeout(9000)
  return true
 }
 /** 2.4.167: every attempt has a time limit, so a silent link cannot hang forever. */
 private fun armTimeout(ms:Long){
  directTimeout?.let{handler.removeCallbacks(it)}
  directTimeout=Runnable{if(!ready&&active){closeGatt();if(!tryNextCandidate())scanForEsp()}}.also{handler.postDelayed(it,ms)}
 }
 private fun scanForEsp(){
  if(!active)return
  onStatus(false,"SEARCHING")
  val scanner=adapter?.bluetoothLeScanner ?: return
  val callback=object:ScanCallback(){
   override fun onScanResult(type:Int,r:ScanResult){handler.post{
    if(scan===this&&(only==null||only==r.device.address)&&r.scanRecord?.serviceUuids?.any{it.uuid==service}==true){stopScan();connect(r.device)}}}
   override fun onScanFailed(error:Int){handler.post{stopScan();onStatus(false,"SCAN_ERROR_$error");retryLater(10000)}}
  };scan=callback
  // Some phones drop 128-bit UUID filters and find nothing: every other try
  // scans without one and checks the board's service here instead.
  val filters=if(unfiltered)null else listOf(ScanFilter.Builder().setServiceUuid(ParcelUuid(service)).build())
  runCatching{scanner.startScan(filters,ScanSettings.Builder().setScanMode(ScanSettings.SCAN_MODE_LOW_LATENCY).build(),callback)}.onFailure{stopScan();onStatus(false,"SCAN_ERROR");retryLater(10000)}
  scanTimeout=Runnable{if(scan!=null){stopScan();unfiltered=!unfiltered;onStatus(false,"NOT_FOUND");retryLater(5000)}}.also{handler.postDelayed(it,20000)}
 }
 /** 151: keep looking for the ESP instead of stopping after one 20 s scan. */
 private fun retryLater(ms:Long){if(active)handler.postDelayed({if(active&&gatt==null&&scan==null)start(phoneId)},ms)}
 private fun stopScan(){scanTimeout?.let{handler.removeCallbacks(it)};scan?.let{if(permitted())runCatching{adapter?.bluetoothLeScanner?.stopScan(it)}};scan=null}
 private fun closeGatt(){directTimeout?.let{handler.removeCallbacks(it)};directTimeout=null;ready=false;cmd=null;queue.clear();busy=false;discovering=false;mtu=23;writeTimeout?.let{handler.removeCallbacks(it)};if(permitted())runCatching{gatt?.disconnect();gatt?.close()};gatt=null}
 fun stop(){handler.post{active=false;stopScan();closeGatt();onStatus(false,"DISCONNECTED")}}
 /** 152: device search page, like the iPhone. Lists every Sayarti IQ board in range. */
 data class Found(val address:String,val name:String,val rssi:Int)
 private var discoverCb:ScanCallback?=null
 /** Why a search cannot run, or null when it can. */
 fun searchProblem():String?=when{
  adapter==null->"NO_BLE"
  !permitted()->"PERMISSION"
  Build.VERSION.SDK_INT<31&&context.checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION)!=PackageManager.PERMISSION_GRANTED->"PERMISSION"
  adapter.isEnabled!=true->"BLE_OFF"
  Build.VERSION.SDK_INT<31&&runCatching{(context.getSystemService(Context.LOCATION_SERVICE) as android.location.LocationManager).isLocationEnabled}.getOrDefault(true)==false->"LOCATION_OFF"
  else->null}
 fun startDiscovery(onUpdate:(List<Found>)->Unit){handler.post{
  stopDiscovery()
  if(searchProblem()!=null){onUpdate(emptyList());return@post}
  val seen=LinkedHashMap<String,Found>()
  // 154: boards paired in Android Bluetooth settings (system pairing works even
  // when the app scan sees nothing).
  runCatching{adapter?.bondedDevices}.getOrNull()?.forEach{d->
   if(d.type==BluetoothDevice.DEVICE_TYPE_LE||d.type==BluetoothDevice.DEVICE_TYPE_DUAL||d.type==BluetoothDevice.DEVICE_TYPE_UNKNOWN)
    seen[d.address]=Found(d.address,runCatching{d.name}.getOrNull()?:d.address,0)}
  // A board already linked to this phone (HID) does not advertise to us: list it too.
  runCatching{manager?.getConnectedDevices(BluetoothProfile.GATT)}.getOrNull()?.forEach{d->
   seen[d.address]=Found(d.address,runCatching{d.name}.getOrNull()?:d.address,0)}
  prefs.getString("address",null)?.let{a->if(!seen.containsKey(a))seen[a]=Found(a,L2("آخر جهاز متصل","Last connected device"),0)}
  onUpdate(seen.values.toList())
  val scanner=adapter?.bluetoothLeScanner?:return@post
  val cb=object:ScanCallback(){
   override fun onScanResult(type:Int,r:ScanResult){handler.post{if(discoverCb!==this)return@post
    val uuids=r.scanRecord?.serviceUuids?.map{it.uuid}?:emptyList()
    val known=seen.containsKey(r.device.address)
    if(!known&&service !in uuids)return@post   // not a Sayarti IQ board
    val name=r.scanRecord?.deviceName?:runCatching{r.device.name}.getOrNull()?:r.device.address
    seen[r.device.address]=Found(r.device.address,name,r.rssi)
    onUpdate(seen.values.sortedByDescending{if(it.rssi==0)-200 else it.rssi})}}
  };discoverCb=cb
  // No hardware filter: some phones drop 128-bit UUID filters and return nothing.
  runCatching{scanner.startScan(null,ScanSettings.Builder().setScanMode(ScanSettings.SCAN_MODE_LOW_LATENCY).build(),cb)}
  handler.postDelayed({if(discoverCb===cb)stopDiscovery()},30000)
 }}
 fun stopDiscovery(){discoverCb?.let{cb->if(permitted())runCatching{adapter?.bluetoothLeScanner?.stopScan(cb)}};discoverCb=null}
 fun connectTo(address:String,id:String){handler.post{
  stopDiscovery();stopScan();closeGatt();phoneId=id;active=true
  prefs.edit().putString("address",address).apply()
  candidates.clear()
  runCatching{adapter?.getRemoteDevice(address)}.getOrNull()?.let{candidates.add(it)}
  if(!tryNextCandidate())scanForEsp()
 }}
 private fun L2(ar:String,en:String)=if(java.util.Locale.getDefault().language=="ar")ar else en
 private fun connect(device:BluetoothDevice){onStatus(false,"CONNECTING");gatt=if(Build.VERSION.SDK_INT>=23)device.connectGatt(context,false,callback,BluetoothDevice.TRANSPORT_LE) else device.connectGatt(context,false,callback);armTimeout(15000)}
 private fun discover(g:BluetoothGatt){if(!discovering){discovering=true;if(!g.discoverServices())fail(g,"DISCOVERY_FAILED")}}
 private fun fail(g:BluetoothGatt,message:String){if(g!==gatt)return;closeGatt();onStatus(false,message);if(active)handler.postDelayed({if(active&&gatt==null&&scan==null)start(phoneId)},6000)}
 private val callback=object:BluetoothGattCallback(){
  override fun onConnectionStateChange(g:BluetoothGatt,status:Int,newState:Int){handler.post{
   if(g!==gatt){g.close();return@post}
   if(status==BluetoothGatt.GATT_SUCCESS && newState==BluetoothProfile.STATE_CONNECTED){
    armTimeout(20000)
    if(permitted()&&g.device.bondState==BluetoothDevice.BOND_NONE)runCatching{g.device.createBond()}
    if(!g.requestMtu(517))discover(g) else handler.postDelayed({if(g===gatt&&!discovering)discover(g)},3000)}
   else if(newState==BluetoothProfile.STATE_DISCONNECTED||status!=BluetoothGatt.GATT_SUCCESS)fail(g,"DISCONNECTED")
  }}
  override fun onMtuChanged(g:BluetoothGatt,newMtu:Int,status:Int){handler.post{if(g===gatt){if(status==BluetoothGatt.GATT_SUCCESS)mtu=newMtu;discover(g)}}}
  override fun onServicesDiscovered(g:BluetoothGatt,status:Int){handler.post{
   if(g!==gatt)return@post
   val svc=g.getService(service);cmd=svc?.getCharacteristic(command);val st=svc?.getCharacteristic(state)
   if(status!=BluetoothGatt.GATT_SUCCESS||cmd==null||st==null){
    if(candidates.isNotEmpty()||directTimeout!=null){closeGatt();if(!tryNextCandidate())scanForEsp();return@post}
    fail(g,"SERVICE_MISSING");return@post}
   val descriptor=st.getDescriptor(UUID.fromString("00002902-0000-1000-8000-00805f9b34fb"))
   if(descriptor==null||!g.setCharacteristicNotification(st,true)){fail(g,"NOTIFICATIONS_FAILED");return@post}
   val ok=if(Build.VERSION.SDK_INT>=33)g.writeDescriptor(descriptor,BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE)==BluetoothStatusCodes.SUCCESS else {descriptor.value=BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE;g.writeDescriptor(descriptor)}
   if(!ok)fail(g,"NOTIFICATIONS_FAILED")
  }}
  override fun onDescriptorWrite(g:BluetoothGatt,d:BluetoothGattDescriptor,status:Int){handler.post{
   if(g!==gatt)return@post
   if(status!=BluetoothGatt.GATT_SUCCESS){fail(g,"NOTIFICATIONS_FAILED");return@post}
   ready=true;directTimeout?.let{handler.removeCallbacks(it)};directTimeout=null
   prefs.edit().putString("address",g.device.address).apply()
   onStatus(true,"CONNECTED");send(JourneyProtocol.command(phoneId,"owner_status"));pollRssi(g)
  }}
  @Deprecated("Deprecated in Java") override fun onCharacteristicChanged(g:BluetoothGatt,c:BluetoothGattCharacteristic){val bytes=c.value?.clone()?:return;deliver(g,c.uuid,bytes)}
  override fun onCharacteristicChanged(g:BluetoothGatt,c:BluetoothGattCharacteristic,value:ByteArray){deliver(g,c.uuid,value.clone())}
  override fun onReadRemoteRssi(g:BluetoothGatt,rssi:Int,status:Int){handler.post{if(g===gatt&&status==BluetoothGatt.GATT_SUCCESS)onRssi(rssi)}}
  override fun onCharacteristicWrite(g:BluetoothGatt,c:BluetoothGattCharacteristic,status:Int){handler.post{if(g===gatt){writeTimeout?.let{handler.removeCallbacks(it)};busy=false;if(status!=BluetoothGatt.GATT_SUCCESS){queue.clear();onStatus(true,"WRITE_FAILED")}else drain()}}}
 }
 // 2.4.114: Bluetooth strength for the header gauge, read every 2 s.
 private fun pollRssi(g:BluetoothGatt){handler.postDelayed({if(g===gatt&&ready){if(!busy&&permitted())runCatching{g.readRemoteRssi()};pollRssi(g)}},2000)}
 private fun deliver(g:BluetoothGatt,id:UUID,value:ByteArray){handler.post{if(g===gatt&&id==state)onState(value.toString(Charsets.UTF_8))}}
 fun isLinked()=ready
 fun send(payload:String):Boolean {
  if(!ready||!permitted())return false
  val bytes=payload.toByteArray(Charsets.UTF_8)
  if(bytes.size>512||bytes.size>mtu-3){onStatus(true,"MTU_TOO_SMALL");return false}
  if(queue.size>=12){onStatus(true,"COMMAND_QUEUE_FULL");return false}
  queue.add(bytes);drain();return true
 }
 private fun drain(){
  if(busy||queue.isEmpty()||!ready)return
  val g=gatt?:return;val c=cmd?:return;val bytes=queue.removeFirst();busy=true
  val ok=if(Build.VERSION.SDK_INT>=33)g.writeCharacteristic(c,bytes,BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT)==BluetoothStatusCodes.SUCCESS else {c.value=bytes;c.writeType=BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT;g.writeCharacteristic(c)}
  if(!ok){busy=false;queue.clear();onStatus(true,"WRITE_FAILED");return}
  writeTimeout=Runnable{if(g===gatt&&busy)fail(g,"WRITE_TIMEOUT")}.also{handler.postDelayed(it,5000)}
 }
}
