package com.journey.control

import org.json.JSONObject

data class VehicleState(
    val espTempWarningC:Int?=null, val espTemperature:Double?=null, val espBatteryVoltage:Double?=null, val espBatteryPercent:Double?=null, val espThermalLevel:Int=-1, val espResetReason:Int=0, val lastHealth:Long=0,
    val online:Boolean=false, val locked:Boolean=true, val engineRunning:Boolean=false, val doorsOpen:Boolean=false,
    val doorOpenMask:Int=0, val doorKnownMask:Int=0, val doorsValid:Boolean=false,
    val headlightsOn:Boolean=false, val parkingLightsOn:Boolean=false, val parkingLightsValid:Boolean=false,
    val lightsValid:Boolean=false, val turnsValid:Boolean=false, val leftSignal:Boolean=false, val rightSignal:Boolean=false,
    val rpmValid:Boolean=false, val speedValid:Boolean=false, val coolantValid:Boolean=false, val fuelValid:Boolean=false,
    val feedbackLock:Boolean=false, val feedbackUnlock:Boolean=false, val feedbackStart:Boolean=false, val feedbackAlarm:Boolean=false,
    val firmwareVersion:String="", val remotePowered:Boolean=false, val rpm:Int=0, val speed:Int=0, val coolant:Int=0, val fuel:Int=0,
    val battery:Double=0.0, val obdConnected:Boolean=false, val obdStatus:String="waiting", val diagnostics:String="",
    val wifiEnabled:Boolean=false, val wifiConnected:Boolean=false, val wifiSsid:String="", val wifiStatus:String="off",
    val cellularEnabled:Boolean=false, val cellularStatus:String="off", val cellularNetwork:String="",
    val hotspotEnabled:Boolean=false, val hotspotRunning:Boolean=false, val internetRoute:String="NONE",
    val latitude:Double=0.0, val longitude:Double=0.0, val gpsValid:Boolean=false,
    // Firmware 13.66: recorded speed limit of the road, 0 = unknown.
    val roadLimit:Int=0, val hornActive:Boolean=false,
    val remotePulseMs:Int?=null, val remoteWakeDelayMs:Int?=null, val remotePowerOffDelayMs:Int?=null, val hudBrightness:Int?=null,
    val maintenanceMode:Boolean?=null, val powerSaveMode:Int?=null, val powerSaveIdleMinutes:Int?=null, val gpsSpeed:Double=0.0, val gpsCourse:Double=0.0, val eventAgeSec:Int?=null,
    val ownerKnown:Boolean=false, val ownerCount:Int=0, val adminPhone:String="", val pendingPhone:String="", val ownerList:String="", val lastEvent:String="waiting",
    val connectionPriority:String="CELLULAR,WIFI,BLE", val dtc:String="", val adapterList:String="", val wifiList:String="",
    val lastPacket:Long=0, val lastObd:Long=0, val lastBody:Long=0, val lastFeedback:Long=0,
    // 2.4.114 parity with the iPhone app
    val cellularRegistered:Boolean=false, val cellularDataAttached:Boolean=false, val cellularSignalDbm:Int=-120,
    val cloudConnected:Boolean=false, val espBatteryPowerState:Int=-1, val espSeenRssi:Int?=null, val bluetoothRssi:Int=0,
    val canLockValid:Boolean=false, val canLocked:Boolean=false, val gear:String="", val gearValid:Boolean=false,
    val obdRate:Int=0, val obdTotal:Int=0, val obdScanned:Int=0, val obdSupported:Int=0, val obdProgress:Int=0, val obdScanDone:Boolean=false,
    val obdPid:String="", val obdLastReply:String="", val obdAdapterName:String="", val ignitionState:String="", val canAwake:Boolean=false,
    val fuelRaw:Int?=null, val obdClearing:Boolean=false,
    // 2.4.137 parity: fault codes by type, vehicle events, tyres, outside temperature, cluster range
    val pendingCodes:String="", val permanentCodes:String="", val dtcBusy:Boolean=false, val dtcResult:String="",
    val dtcLog:String="", val dtcSince:String="", val dtcHist:String="", val dtcAuto:Boolean?=null,
    val eventId:String="", val eventType:String="", val eventText:String="",
    val tirePsi:List<Double> = emptyList(), val outsideTemp:Int?=null, val cabinTemp:Double?=null, val rangeKm:Int?=null
) {
    fun doorKnown(bit:Int)=online && doorsValid && doorKnownMask.and(bit)!=0
    fun doorOpen(bit:Int)=doorKnown(bit) && doorOpenMask.and(bit)!=0
    val drl get()=online && rpmValid && engineRunning
    val lowBeam get()=online && lightsValid && headlightsOn
    val projectors get()=online && lightsValid && (headlightsOn || (parkingLightsValid && parkingLightsOn))
    val leftTurn get()=online && turnsValid && leftSignal
    val rightTurn get()=online && turnsValid && rightSignal
    fun expire(now:Long):VehicleState {
        val linked=online && now-lastPacket<=12000
        val obdFresh=linked && now-lastObd<=4000
        val bodyFresh=linked && now-lastBody<=4000
        val feedbackFresh=linked && now-lastFeedback<=1500
        return copy(espTemperature=espTemperature.takeIf{linked&&now-lastHealth<=10000},espBatteryVoltage=espBatteryVoltage.takeIf{linked&&now-lastHealth<=10000},espBatteryPercent=espBatteryPercent.takeIf{linked&&now-lastHealth<=10000},espThermalLevel=if(linked&&now-lastHealth<=10000)espThermalLevel else -1,online=linked,rpmValid=rpmValid&&obdFresh,speedValid=speedValid&&obdFresh,coolantValid=coolantValid&&obdFresh,
            engineRunning=engineRunning&&obdFresh,fuelValid=fuelValid&&obdFresh,doorsValid=doorsValid&&bodyFresh,lightsValid=lightsValid&&bodyFresh,turnsValid=turnsValid&&bodyFresh,
            feedbackLock=feedbackLock&&feedbackFresh,feedbackUnlock=feedbackUnlock&&feedbackFresh,feedbackStart=feedbackStart&&feedbackFresh,feedbackAlarm=feedbackAlarm&&feedbackFresh)
    }
}

/** Typed partial packets preserve independent telemetry and owner state. */
object JourneyStateDecoder {
    fun merge(old:VehicleState, j:JSONObject, now:Long):VehicleState {
        fun b(full:String, compact:String="", fallback:Boolean=false):Boolean {
            val key=if(j.has(full))full else if(compact.isNotEmpty()&&j.has(compact))compact else return fallback
            return when(val v=j.opt(key)){is Boolean->v;is Number->v.toInt()!=0;else->fallback}
        }
        fun i(full:String, compact:String="", fallback:Int=0)=when{j.has(full)->j.optInt(full,fallback);compact.isNotEmpty()&&j.has(compact)->j.optInt(compact,fallback);else->fallback}
        fun t(full:String, compact:String="", fallback:String="")=when{j.has(full)->j.optString(full,fallback);compact.isNotEmpty()&&j.has(compact)->j.optString(compact,fallback);else->fallback}
        val full=!b("partialState") && !j.has("p") && !j.has("ot") && !j.has("bp") && !b("wifiStatePacket") && !b("cellularStatePacket")
        val body=j.optInt("bp")==1 || full
        val obd=j.optInt("ot")==1 || b("obdTelemetryPacket") || full
        val health=j.has("espTemperatureValid") || j.has("espBatteryValid")
        fun healthNumber(key:String):Double? = if(j.has(key)&&!j.isNull(key))j.optDouble(key).takeIf{it.isFinite()}else null
        val feedback=j.has("feedbackLock") || j.has("feedbackUnlock") || j.has("feedbackStart") || j.has("feedbackAlarm")
        val rv=if(obd)b("rpmValid","rv") else old.rpmValid
        val rpm=i("rpm","r",old.rpm)
        val result=old.copy(
            online=true,lastPacket=now,lastBody=if(body)now else old.lastBody,lastObd=if(obd)now else old.lastObd,lastFeedback=if(feedback)now else old.lastFeedback,
            lastHealth=if(health)now else old.lastHealth,
            espTemperature=if(health&&b("espTemperatureValid"))healthNumber("espTemperatureC") else if(health)null else old.espTemperature,
            espBatteryVoltage=if(health&&b("espBatteryValid"))healthNumber("espBatteryVoltage") else if(health)null else old.espBatteryVoltage,
            espBatteryPercent=if(health&&b("espBatteryValid"))healthNumber("espBatteryPercent") else if(health)null else old.espBatteryPercent,
            espThermalLevel=if(health)i("espThermalLevel",fallback=-1) else old.espThermalLevel,
            espTempWarningC=if(j.has("espTempWarningC"))i("espTempWarningC").takeIf{it in 35..75}else old.espTempWarningC,
            espResetReason=i("espResetReason",fallback=old.espResetReason),
            firmwareVersion=t("firmwareVersion","fw",old.firmwareVersion),
            locked=b("simulatedLocked","lk",old.locked),remotePowered=b("remotePowered","rp",old.remotePowered),
            doorsOpen=if(body)b("simulatedDoorsOpen","do") else old.doorsOpen,
            doorOpenMask=if(body)i("doorOpenMask","dm") else old.doorOpenMask,doorKnownMask=if(body)i("doorKnownMask","dk") else old.doorKnownMask,
            doorsValid=if(body)b("doorsValid","dv") else old.doorsValid,
            headlightsOn=if(body)b("headlightsOn","lo") else old.headlightsOn,parkingLightsOn=if(body)b("parkingLightsOn","pl") else old.parkingLightsOn,
            parkingLightsValid=if(body)b("parkingLightsValid","pv") else old.parkingLightsValid,lightsValid=if(body)b("lightsValid","lv") else old.lightsValid,
            turnsValid=if(body)b("turnsValid","iv") else old.turnsValid,leftSignal=if(body)b("leftSignalOn","il") else old.leftSignal,rightSignal=if(body)b("rightSignalOn","ir") else old.rightSignal,
            rpm=if(obd)rpm else old.rpm,rpmValid=rv,engineRunning=if(obd)rv&&rpm>0 else old.engineRunning,
            speed=if(obd)i("speedKph","v",old.speed) else old.speed,speedValid=if(obd)b("speedValid","sv") else old.speedValid,
            coolant=if(obd)i("coolantC","t",old.coolant) else old.coolant,coolantValid=if(obd)b("coolantValid","tv") else old.coolantValid,
            fuel=i("fuelLevelPercent","fl",old.fuel),fuelValid=b("fuelLevelValid","fv",old.fuelValid),
            battery=if(j.has("bv"))j.optDouble("bv",old.battery) else j.optDouble("batteryVoltage",old.battery),
            obdConnected=b("obdConnected","oc",old.obdConnected),obdStatus=t("obdStatus","os",old.obdStatus),diagnostics=t("readDiagnostics","dg",old.diagnostics),
            feedbackLock=b("feedbackLock",fallback=old.feedbackLock),feedbackUnlock=b("feedbackUnlock",fallback=old.feedbackUnlock),feedbackStart=b("feedbackStart",fallback=old.feedbackStart),feedbackAlarm=b("feedbackAlarm",fallback=old.feedbackAlarm),
            wifiEnabled=b("wifiEnabled",fallback=old.wifiEnabled),wifiConnected=b("wifiConnected",fallback=old.wifiConnected),wifiSsid=t("wifiSSID",fallback=old.wifiSsid),wifiStatus=t("wifiStatus",fallback=old.wifiStatus),
            cellularEnabled=b("cellularEnabled",fallback=old.cellularEnabled),cellularStatus=t("cellularStatus",fallback=old.cellularStatus),cellularNetwork=t("cellularNetwork",fallback=old.cellularNetwork),hotspotEnabled=b("hotspotEnabled",fallback=old.hotspotEnabled),hotspotRunning=b("hotspotRunning",fallback=old.hotspotRunning),internetRoute=t("internetRoute",fallback=old.internetRoute),
            gpsValid=b("gpsValid",fallback=old.gpsValid),latitude=j.optDouble("latitude",old.latitude),longitude=j.optDouble("longitude",old.longitude),
            roadLimit=if(j.has("gpsValid"))j.optInt("roadLimit",0) else old.roadLimit,
            hornActive=b("hornActive",fallback=old.hornActive),
            remotePulseMs=if(j.has("remotePulseMs"))j.optInt("remotePulseMs") else old.remotePulseMs,
            remoteWakeDelayMs=if(j.has("remoteWakeDelayMs"))j.optInt("remoteWakeDelayMs") else old.remoteWakeDelayMs,
            remotePowerOffDelayMs=if(j.has("remotePowerOffDelayMs"))j.optInt("remotePowerOffDelayMs") else old.remotePowerOffDelayMs,
            hudBrightness=if(j.has("hudBrightness"))j.optInt("hudBrightness") else old.hudBrightness,
            maintenanceMode=if(j.has("maintenanceMode"))j.optBoolean("maintenanceMode") else old.maintenanceMode,
            powerSaveMode=if(j.has("powerSaveMode"))j.optInt("powerSaveMode") else old.powerSaveMode,
            powerSaveIdleMinutes=if(j.has("powerSaveIdleMinutes"))j.optInt("powerSaveIdleMinutes") else old.powerSaveIdleMinutes,
            gpsSpeed=j.optDouble("gpsSpeed",old.gpsSpeed),gpsCourse=j.optDouble("gpsCourse",old.gpsCourse),
            eventAgeSec=if(j.has("vehicleEventAgeSeconds"))j.optInt("vehicleEventAgeSeconds") else null,
            ownerKnown=old.ownerKnown||j.optInt("p")==1||j.has("authorizedPhoneCount"),ownerCount=i("authorizedPhoneCount","ac",old.ownerCount),adminPhone=t("ownerAdminPhone","oa",old.adminPhone),pendingPhone=if(j.optInt("p")==1)t("pendingOwnerPhone","po")else t("pendingOwnerPhone","po",old.pendingPhone),ownerList=t("ownerList","ol",old.ownerList),
            lastEvent=t("lastEvent","ev",old.lastEvent),connectionPriority=t("connectionPriority",fallback=old.connectionPriority),
            dtc=if(j.has("diagnosticCodes"))j.opt("diagnosticCodes").toString() else old.dtc,
            adapterList=t("obdDiscoveredAdapters",fallback=old.adapterList),wifiList=t("wifiDiscoveredNetworks",fallback=old.wifiList),
            cellularRegistered=b("cellularRegistered",fallback=old.cellularRegistered),cellularDataAttached=b("cellularDataAttached",fallback=old.cellularDataAttached),
            cellularSignalDbm=i("cellularSignalDBm",fallback=old.cellularSignalDbm),cloudConnected=b("cloudConnected","cl",old.cloudConnected),
            espBatteryPowerState=if(j.has("espBatteryPowerState"))i("espBatteryPowerState",fallback=-1).takeIf{it in 0..2}?:-1 else old.espBatteryPowerState,
            espSeenRssi=if(j.has("espSeenRssi"))i("espSeenRssi").takeIf{it in -126..-1} else old.espSeenRssi,
            canLockValid=b("canLockValid",fallback=old.canLockValid),canLocked=b("canLocked",fallback=old.canLocked),
            gear=t("gearSelector","gs",old.gear),gearValid=if(j.has("gearSelectorValid")||j.has("gsv"))b("gearSelectorValid","gsv") else old.gearValid,
            obdRate=i("obdResponseRate","rr",old.obdRate),obdTotal=i("obdTotalResponses","tr",old.obdTotal),obdScanned=i("obdScannedPids","sp",old.obdScanned),
            obdSupported=i("obdSupportedPids","su",old.obdSupported),obdProgress=i("obdScanProgress","pg",old.obdProgress),obdScanDone=b("obdStandardScanComplete","sc",old.obdScanDone),
            obdPid=t("obdCurrentPid","cp",old.obdPid),obdLastReply=t("obdLastReply",fallback=old.obdLastReply),obdAdapterName=t("obdAdapterName","an",old.obdAdapterName),
            ignitionState=t("ignitionState",fallback=old.ignitionState),canAwake=b("canAwake","ca",old.canAwake),
            fuelRaw=if(j.has("fcr")||j.has("fuelCandidateRaw")){if(b("fuelCandidateValid","fcv",true))i("fuelCandidateRaw","fcr") else null} else old.fuelRaw,
            obdClearing=b("obdClearInProgress",fallback=old.obdClearing),
            pendingCodes=t("obdPendingDiagnosticCodes",fallback=old.pendingCodes),permanentCodes=t("obdPermanentDiagnosticCodes",fallback=old.permanentCodes),
            dtcBusy=b("obdDtcBusy",fallback=old.dtcBusy),dtcResult=t("obdDtcResult",fallback=old.dtcResult),
            dtcLog=t("dtcLog",fallback=old.dtcLog),dtcSince=t("dtcSince",fallback=old.dtcSince),dtcHist=t("dtcHist",fallback=old.dtcHist),dtcAuto=if(j.has("dtcAuto"))j.optBoolean("dtcAuto") else old.dtcAuto,
            eventId=t("vehicleEventId"),eventType=t("vehicleEventType"),eventText=t("vehicleEventText"),
            tirePsi=if(obd)(j.optJSONArray("tp")?.let{a->(0 until a.length()).map{a.optDouble(it)}.takeIf{it.size==4}}?:old.tirePsi.takeIf{!j.has("ot")}.orEmpty()) else old.tirePsi,
            outsideTemp=if(obd)(if(j.has("oat"))j.optInt("oat") else old.outsideTemp.takeIf{!j.has("ot")}) else old.outsideTemp,
            cabinTemp=if(j.has("cab"))j.optDouble("cab").takeIf{it.isFinite()} else old.cabinTemp,
            rangeKm=if(obd)(if(j.has("rg"))j.optInt("rg") else old.rangeKm.takeIf{!j.has("ot")}) else old.rangeKm
        )
        return result
    }
}
