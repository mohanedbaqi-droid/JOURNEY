package com.journey.control

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import android.widget.RemoteViews
import androidx.compose.ui.graphics.toArgb
import org.json.JSONObject

/** Plain Android RemoteViews: no Apple-style App Group, no Keychain and no
 * background BLE control from a widget process. The demo buttons change
 * local preferences directly; real controls ask the foreground app to act.
 */
open class JourneyHomeWidget : AppWidgetProvider() {
    override fun onUpdate(context:Context,manager:AppWidgetManager,ids:IntArray) {
        ids.forEach { id -> update(context,manager,id,this::class.java) }
    }
    override fun onReceive(context:Context,intent:Intent) {
        super.onReceive(context,intent)
        when(intent.action) {
            ACTION_DEMO_LOCK,ACTION_DEMO_UNLOCK -> {
                if(JourneyDemoStore.enabled(context)) {
                    val p=JourneyDemoStore.preferences(context)
                    JourneyDemoStore.save(
                        p,JourneyDemoStore.read(p).copy(locked=intent.action==ACTION_DEMO_LOCK)
                    )
                    refreshAll(context)
                }
            }
            ACTION_REFRESH -> refreshAll(context)
        }
    }

    companion object {
        const val ACTION_DEMO_LOCK="com.journey.control.DEMO_LOCK"
        const val ACTION_DEMO_UNLOCK="com.journey.control.DEMO_UNLOCK"
        const val ACTION_REFRESH="com.journey.control.WIDGET_REFRESH"
        const val EXTRA_ACTION="journey.widget.action"
        private const val LAST_STATE="widget.lastState"
        private const val LAST_STATE_AT="widget.lastStateAt"
        private val classes=arrayOf(JourneyHomeWidget::class.java,JourneyLargeWidget::class.java)

        fun storeRealState(context:Context,s:VehicleState) {
            if(JourneyDemoStore.enabled(context)) return
            val v=JSONObject()
            v.put("online",s.online)
            v.put("locked",s.locked)
            v.put("engine",s.engineRunning)
            v.put("rpm",if(s.rpmValid)s.rpm else JSONObject.NULL)
            v.put("coolant",if(s.coolantValid)s.coolant else JSONObject.NULL)
            v.put("battery",if(s.battery>0)s.battery else JSONObject.NULL)
            v.put("doors",if(s.doorsValid)s.doorOpenMask else JSONObject.NULL)
            v.put("doorKnown",if(s.doorsValid)s.doorKnownMask else JSONObject.NULL)
            v.put("parking",if(s.parkingLightsValid)s.parkingLightsOn else JSONObject.NULL)
            v.put("remotePower",s.remotePowered)
            v.put("fuel",if(s.fuelValid)CarCare.shownPercent(s.fuel) else JSONObject.NULL)
            v.put("espTemperature",s.espTemperature?:JSONObject.NULL)
            v.put("espBattery",s.espBatteryPercent?:JSONObject.NULL)
            v.put("lowBeam",if(s.lightsValid)s.headlightsOn else JSONObject.NULL)
            v.put("leftTurn",if(s.turnsValid)s.leftSignal else JSONObject.NULL)
            v.put("rightTurn",if(s.turnsValid)s.rightSignal else JSONObject.NULL)
            // Last observation is for freshness, not a claim that the car is
            // presently connected while Android has stopped the app.
            val prefs=JourneyDemoStore.preferences(context)
            prefs.edit().putString(LAST_STATE,v.toString())
                .putLong(LAST_STATE_AT,System.currentTimeMillis()).apply()
            refreshAll(context)
        }

        fun refreshAll(context:Context) {
            val manager=AppWidgetManager.getInstance(context)
            classes.forEach { kind ->
                val ids=manager.getAppWidgetIds(ComponentName(context,kind))
                ids.forEach { id -> update(context,manager,id,kind) }
            }
        }

        private fun update(ctx:Context,manager:AppWidgetManager,id:Int,kind:Class<*>) {
            val large=kind==JourneyLargeWidget::class.java
            val p=JourneyDemoStore.preferences(ctx)
            val demo=p.getBoolean(JourneyDemoStore.ENABLED,false)
            val status:VehicleState
            val fresh:Boolean
            if(demo) {
                status=JourneyDemoStore.read(p).toVehicleState()
                fresh=true
            } else {
                val elapsed=System.currentTimeMillis()-p.getLong(LAST_STATE_AT,0L)
                fresh=elapsed in 0..12000
                val j=runCatching{JSONObject(p.getString(LAST_STATE,"{}")?:"{}")}.getOrDefault(JSONObject())
                status=VehicleState(
                    online=fresh && j.optBoolean("online"),
                    locked=j.optBoolean("locked",true),
                    engineRunning=fresh && j.optBoolean("engine"),
                    rpm=j.optInt("rpm",0),
                    rpmValid=fresh && !j.isNull("rpm") && j.has("rpm"),
                    coolant=j.optInt("coolant",0),
                    coolantValid=fresh && !j.isNull("coolant") && j.has("coolant"),
                    battery=if(fresh)j.optDouble("battery",0.0)else 0.0,
                    doorOpenMask=j.optInt("doors",0),
                    doorKnownMask=j.optInt("doorKnown",0),
                    doorsValid=fresh && !j.isNull("doors") && j.has("doors"),
                    headlightsOn=j.optBoolean("lowBeam"),
                    lightsValid=fresh && !j.isNull("lowBeam") && j.has("lowBeam"),
                    parkingLightsOn=j.optBoolean("parking"),
                    parkingLightsValid=fresh && !j.isNull("parking") && j.has("parking"),
                    remotePowered=j.optBoolean("remotePower"),
                    turnsValid=fresh && !j.isNull("leftTurn") && j.has("leftTurn"),
                    leftSignal=j.optBoolean("leftTurn"),
                    rightSignal=j.optBoolean("rightTurn"),
                    fuel=j.optInt("fuel",0),
                    fuelValid=fresh && !j.isNull("fuel") && j.has("fuel"),
                    espTemperature=if(fresh)j.optDouble("espTemperature").takeIf{it.isFinite()}else null,
                    espBatteryPercent=if(fresh)j.optDouble("espBattery").takeIf{it.isFinite()}else null
                )
            }
            val remote=RemoteViews(ctx.packageName,
                if(large)R.layout.journey_widget_large else R.layout.journey_widget_small)
            // The widget takes the theme's colours; the classic look keeps its own.
            ThemeState.load(ctx)
            val theme=ThemeState.current
            val art=art(theme)
            val ink=if(art==null)0xFFD8EDF4.toInt() else if(theme.dark)0xFFF2F6FA.toInt() else 0xFF12232D.toInt()
            val accent=if(art==null)0xFF35D9FF.toInt() else theme.accent.toArgb()
            remote.setInt(R.id.widget_root,"setBackgroundResource",art?.first?:R.drawable.widget_panel)
            listOf(R.id.widget_title,R.id.widget_reading,R.id.widget_details,R.id.w_engine_t,R.id.w_doors_t,R.id.w_trunk_t,R.id.w_hood_t,
                R.id.w_low_t,R.id.w_park_t,R.id.w_left_t,R.id.w_right_t).forEach{remote.setTextColor(it,ink)}
            remote.setTextColor(R.id.widget_status,if(art==null||theme.dark)0xFFFFB15D.toInt() else 0xFF9A4D00.toInt())
            listOf(R.id.widget_lock,R.id.widget_unlock).forEach{
                remote.setInt(it,"setBackgroundResource",art?.second?:R.drawable.widget_btn)
                remote.setTextColor(it,if(art!=null&&!theme.dark)ink else accent)
            }
            remote.setTextColor(R.id.widget_start,if(art==null||theme.dark)0xFFFFC07A.toInt() else 0xFF8A4300.toInt())
            remote.setTextViewText(R.id.widget_title,"Sayarti IQ")
            remote.setImageViewBitmap(R.id.widget_car,JourneyCarBitmap.render(ctx,status,if(large)480 else 360))
            remote.setTextViewText(R.id.widget_status,if(demo)"DEMO" else if(status.online)"● LIVE" else "OFFLINE")
            val rpm=if(status.online&&status.rpmValid) status.rpm.toString() else "0"
            val coolant=if(status.online&&status.coolantValid)"${status.coolant}°C" else "—"
            remote.setTextViewText(R.id.widget_reading,
                "RPM $rpm   •   "+JourneyI18n.pick(ctx,"حرارة","Temp")+" $coolant")
            if(large) {
                val on=0xFF40D89C.toInt(); val warn=0xFFFFA53D.toInt(); val off=0xFF8A99A3.toInt(); val unknown=0xFF4C5A64.toInt(); val closed=accent
                fun cell(icon:Int,label:Int,drawable:Int,color:Int,text:String){
                    remote.setImageViewResource(icon,drawable); remote.setInt(icon,"setColorFilter",color); remote.setTextViewText(label,text)
                }
                // No RPM reading counts as off, like the iPhone widget.
                val running=status.online&&status.rpmValid&&status.engineRunning
                cell(R.id.w_engine,R.id.w_engine_t,R.drawable.ic_w_engine,if(running)on else off,if(running)JourneyI18n.pick(ctx,"شغال","Running") else JourneyI18n.pick(ctx,"طافي","Off"))
                // Unknown doors stay "—": a door is never reported closed without a reading.
                fun part(icon:Int,label:Int,shut:Int,opened:Int,bits:List<Int>){
                    val open=bits.any{status.doorOpen(it)}
                    val known=bits.all{status.doorKnown(it)}
                    cell(icon,label,if(open)opened else shut,if(open)warn else if(known)closed else unknown,if(open)JourneyI18n.pick(ctx,"مفتوح","Open") else if(known)JourneyI18n.pick(ctx,"مسدود","Shut") else "—")
                }
                part(R.id.w_doors,R.id.w_doors_t,R.drawable.ic_w_door_closed,R.drawable.ic_w_door_open,listOf(2,4,8,16))
                part(R.id.w_trunk,R.id.w_trunk_t,R.drawable.ic_w_trunk_closed,R.drawable.ic_w_trunk_open,listOf(64))
                part(R.id.w_hood,R.id.w_hood_t,R.drawable.ic_w_hood_closed,R.drawable.ic_w_hood_open,listOf(32))
                fun light(icon:Int,label:Int,drawable:Int,valid:Boolean,lit:Boolean,color:Int,name:String)=
                    cell(icon,label,drawable,if(!status.online||!valid)unknown else if(lit)color else off,name)
                light(R.id.w_low,R.id.w_low_t,R.drawable.ic_w_lowbeam,status.lightsValid,status.headlightsOn,on,JourneyI18n.pick(ctx,"الواطي","Low"))
                light(R.id.w_park,R.id.w_park_t,R.drawable.ic_w_parking,status.parkingLightsValid,status.parkingLightsOn,on,JourneyI18n.pick(ctx,"السكن","Park"))
                light(R.id.w_left,R.id.w_left_t,R.drawable.ic_w_left,status.turnsValid,status.leftSignal,warn,JourneyI18n.pick(ctx,"يسار","Left"))
                light(R.id.w_right,R.id.w_right_t,R.drawable.ic_w_right,status.turnsValid,status.rightSignal,warn,JourneyI18n.pick(ctx,"يمين","Right"))
                val lock=if(status.online)if(status.locked)JourneyI18n.pick(ctx,"مقفلة","Locked") else JourneyI18n.pick(ctx,"مفتوحة","Unlocked") else "—"
                val battery=if(status.online&&status.battery>0)"%.1fV".format(java.util.Locale.US,status.battery) else "—"
                remote.setTextViewText(R.id.widget_details,JourneyI18n.pick(ctx,"قفل: ","Lock: ")+lock+" • "+JourneyI18n.pick(ctx,"فولت: ","Volts: ")+battery)
            }
            remote.setOnClickPendingIntent(R.id.widget_car,open(ctx,id,"open"))
            remote.setOnClickPendingIntent(R.id.widget_title,open(ctx,id,"open"))
            remote.setOnClickPendingIntent(R.id.widget_start,open(ctx,id,"start"))
            if(demo){
                remote.setOnClickPendingIntent(R.id.widget_lock,broadcast(ctx,id,ACTION_DEMO_LOCK))
                remote.setOnClickPendingIntent(R.id.widget_unlock,broadcast(ctx,id,ACTION_DEMO_UNLOCK))
            }else{
                remote.setOnClickPendingIntent(R.id.widget_lock,open(ctx,id,"lock"))
                remote.setOnClickPendingIntent(R.id.widget_unlock,open(ctx,id,"unlock"))
            }
            manager.updateAppWidget(id,remote)
        }

        private fun art(t:HomeTheme):Pair<Int,Int>? = mapOf(
        HomeTheme.CALM to (R.drawable.widget_panel_calm to R.drawable.widget_btn_calm),
        HomeTheme.LIGHT to (R.drawable.widget_panel_light to R.drawable.widget_btn_light),
        HomeTheme.SPORT to (R.drawable.widget_panel_sport to R.drawable.widget_btn_sport),
        HomeTheme.GOLD to (R.drawable.widget_panel_gold to R.drawable.widget_btn_gold),
        HomeTheme.CARBON to (R.drawable.widget_panel_carbon to R.drawable.widget_btn_carbon),
        HomeTheme.GLASS to (R.drawable.widget_panel_glass to R.drawable.widget_btn_glass),
        HomeTheme.MAP to (R.drawable.widget_panel_map to R.drawable.widget_btn_map),
        HomeTheme.SILVER to (R.drawable.widget_panel_silver to R.drawable.widget_btn_silver),
        HomeTheme.OCEAN to (R.drawable.widget_panel_ocean to R.drawable.widget_btn_ocean),
        HomeTheme.SUNSET to (R.drawable.widget_panel_sunset to R.drawable.widget_btn_sunset),
        HomeTheme.FOREST to (R.drawable.widget_panel_forest to R.drawable.widget_btn_forest),
        HomeTheme.CLUSTER to (R.drawable.widget_panel_cluster to R.drawable.widget_btn_cluster),
        HomeTheme.UCONNECT to (R.drawable.widget_panel_uconnect to R.drawable.widget_btn_uconnect),
        HomeTheme.NEON to (R.drawable.widget_panel_neon to R.drawable.widget_btn_neon),
        HomeTheme.DESERT to (R.drawable.widget_panel_desert to R.drawable.widget_btn_desert),
        HomeTheme.VIOLET to (R.drawable.widget_panel_violet to R.drawable.widget_btn_violet)
        )[t]

        private fun open(ctx:Context,id:Int,action:String):PendingIntent {
            val intent=Intent(ctx,MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                .putExtra(EXTRA_ACTION,action)
            return PendingIntent.getActivity(ctx,id*17+action.hashCode(),intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        }
        private fun broadcast(ctx:Context,id:Int,action:String):PendingIntent {
            val intent=Intent(ctx,JourneyHomeWidget::class.java).setAction(action)
            return PendingIntent.getBroadcast(ctx,id*17+action.hashCode(),intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        }
    }
}
class JourneyLargeWidget:JourneyHomeWidget()
