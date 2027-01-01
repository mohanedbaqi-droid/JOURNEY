package com.journey.control

import org.eclipse.paho.client.mqttv3.*
import org.eclipse.paho.client.mqttv3.persist.MemoryPersistence
import java.util.UUID

/**
 * TLS-only Android cloud transport compatible with the iPhone app:
 * journey/+/telemetry/state and journey/<deviceId>/cmd.
 *
 * Cloud commands are sent only when the selected ESP has produced a fresh,
 * non-retained state packet and the broker connection is established.
 * A broker ACK means message delivery, not physical button feedback.
 */
class JourneyMqttManager(
 private val onPacket:(String,String)->Unit,
 private val onStatus:(Boolean,String)->Unit,
 private val onEvent:(String,String)->Unit={_,_->},
 private val onCare:(String,String)->Unit={_,_->},
 private val onTrack:(String,String)->Unit={_,_->}
) {
 @Volatile private var client:MqttAsyncClient?=null
 @Volatile private var running=false

 fun connect(host:String,port:Int,username:String,password:String,deviceID:String,others:List<String> = emptyList()) {
  stop()
  val trimmed=host.trim()
  if(trimmed.isEmpty()||port !in 1..65535||trimmed.contains("/")||trimmed.contains(":")){
   onStatus(false,"MQTT_CONFIG_INVALID")
   return
  }
  try {
   val m=MqttAsyncClient("ssl://$trimmed:$port","journey-android-${UUID.randomUUID()}",MemoryPersistence())
   client=m;running=true
   m.setCallback(object:MqttCallbackExtended {
    override fun connectComplete(reconnect:Boolean,serverURI:String) {
     if(!running||client!==m)return
     // 2.4.167: subscribe to this car only, like the iPhone. A wildcard over
     // all cars can be refused by the broker's access rules.
     onStatus(true,"MQTT_CONNECTED")
     runCatching{m.subscribe(arrayOf("journey/$deviceID/telemetry/state","journey/$deviceID/telemetry/events","journey/$deviceID/track/care","journey/$deviceID/track/chunk"),intArrayOf(1,1,1,1),null,object:IMqttActionListener{
       override fun onSuccess(token:IMqttToken?) {
        if(client===m&&token?.grantedQos?.any{it==128}==true)onStatus(false,"MQTT_SUBSCRIBE_FAILED")
       }
       override fun onFailure(token:IMqttToken?,exception:Throwable?) {
        if(client===m)onStatus(false,"MQTT_SUBSCRIBE_FAILED")
       }
      })}
      .onFailure{onStatus(false,"MQTT_SUBSCRIBE_FAILED")}
     // The board's report, asked for from the settings; apart, as a refusal must not matter.
     runCatching{m.subscribe("journey/$deviceID/diagnostics/chunk",0)}
     // A second car that the broker refuses must not disturb the first.
     for(other in others.filter{it.isNotBlank()&&it!=deviceID&&it.none{ch->ch=='/'||ch=='#'||ch=='+'}})
      runCatching{m.subscribe(arrayOf("journey/$other/telemetry/state","journey/$other/telemetry/events"),intArrayOf(1,1))}
    }
    override fun connectionLost(cause:Throwable?) {
     if(running&&client===m)onStatus(false,"MQTT_DISCONNECTED")
    }
    override fun messageArrived(topic:String,message:MqttMessage) {
     if(!running || client!==m || message.isRetained)return
     val parts=topic.split("/")
     if(parts.size==4&&parts[0]=="journey"&&parts[1]==deviceID&&parts[2]=="diagnostics"&&parts[3]=="chunk"&&message.payload.size<=8192){
      BoardReport.receive(String(message.payload,Charsets.UTF_8));return
     }
     if(parts.size==4&&parts[0]=="journey"&&parts[2]=="track"&&parts[3]=="care"&&message.payload.size<=8192){
      onCare(parts[1],String(message.payload,Charsets.UTF_8));return
     }
     if(parts.size==4&&parts[0]=="journey"&&parts[2]=="track"&&parts[3]=="chunk"&&message.payload.size<=8192){
      onTrack(parts[1],String(message.payload,Charsets.UTF_8));return
     }
     if(parts.size==4&&parts[0]=="journey"&&parts[2]=="telemetry"&&parts[3]=="events"&&message.payload.size<=8192){
      onEvent(parts[1],String(message.payload,Charsets.UTF_8));return
     }
     if(parts.size!=4||parts[0]!="journey"||parts[1].isBlank()||parts[2]!="telemetry"||parts[3]!="state")return
     if(message.payload.size>32768)return
     onPacket(parts[1],String(message.payload,Charsets.UTF_8))
    }
    override fun deliveryComplete(token:IMqttDeliveryToken?) {}
   })
   val options=MqttConnectOptions().apply {
    isCleanSession=true
    isAutomaticReconnect=true
    connectionTimeout=12
    keepAliveInterval=30
    if(username.isNotBlank())userName=username
    if(password.isNotEmpty())this.password=password.toCharArray()
   }
   onStatus(false,"MQTT_CONNECTING")
   m.connect(options,null,object:IMqttActionListener{
    override fun onSuccess(asyncActionToken:IMqttToken?) {}
    override fun onFailure(asyncActionToken:IMqttToken?,exception:Throwable?) {
     if(running&&client===m)onStatus(false,"MQTT_CONNECTION_FAILED")
    }
   })
  } catch(_:Exception) {
   onStatus(false,"MQTT_CONNECTION_FAILED")
  }
 }

 fun isConnected():Boolean=runCatching{running&&client?.isConnected==true}.getOrDefault(false)

 fun publish(deviceID:String,payload:String,qos:Int=1):Boolean {
  if(!isConnected() || deviceID.isBlank() ||
     deviceID.any{it=='/'||it=='#'||it=='+'} || payload.length>8192)return false
  val m=client?:return false
  return runCatching{
   m.publish("journey/$deviceID/commands/control",MqttMessage(payload.toByteArray(Charsets.UTF_8)).apply{
    this.qos=qos
    isRetained=false
   })
   true
  }.getOrDefault(false)
 }

 /** Phone diagnostics, same topic as the iPhone app. */
 fun publishLog(deviceID:String,text:String):Boolean {
  if(!isConnected() || deviceID.isBlank() || deviceID.any{it=='/'||it=='#'||it=='+'})return false
  val m=client?:return false
  return runCatching{m.publish("journey/$deviceID/debug/live/app",MqttMessage(text.toByteArray(Charsets.UTF_8)).apply{qos=1;isRetained=false});true}.getOrDefault(false)
 }

 fun stop() {
  running=false
  val old=client
  client=null
  if(old!=null){
   runCatching{old.disconnectForcibly()}
   runCatching{old.close()}
  }
  onStatus(false,"MQTT_DISCONNECTED")
 }
}
