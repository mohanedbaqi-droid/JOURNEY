package com.journey.control

import androidx.compose.ui.draw.drawBehind

import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.*
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.animation.core.*
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.graphics.graphicsLayer
import kotlinx.coroutines.launch
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.*
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.testTag
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.*
import org.json.JSONArray
import org.json.JSONObject

// Follows the theme; classic is the cyan it always was.
internal val Cyan:Color get()=ThemeState.current.accent
internal val English=staticCompositionLocalOf{false}
internal val Language=staticCompositionLocalOf{"ar"}
@Composable internal fun L(ar:String,en:String):String{val code=Language.current;return if(code=="ar")ar else JourneyI18n.tr(code,en)}
@Composable fun JourneyApp(vm:JourneyViewModel){
 val s by vm.state.collectAsState();val en by vm.english.collectAsState();val language by vm.language.collectAsState();val dark by vm.dark.collectAsState();var tab by rememberSaveable{mutableIntStateOf(2)}
 // 2.4.114: Back returns to the home page instead of closing the app.
 androidx.activity.compose.BackHandler(enabled=tab!=2){tab=2}
 val appCtx=LocalContext.current
 remember{ThemeState.load(appCtx);true}
 val theme=ThemeState.current
 val themed=theme!=HomeTheme.CLASSIC
 val letters=androidx.compose.material3.Typography().withFont(theme.font)
 CompositionLocalProvider(English provides en,Language provides language,LocalLayoutDirection provides if(JourneyI18n.isRtl(language))LayoutDirection.Rtl else LayoutDirection.Ltr){
  MaterialTheme(typography=letters,colorScheme=if(themed)themeColors(theme) else if(dark)darkColorScheme(
   primary=Cyan,onPrimary=Color.Black,primaryContainer=Color(0xFF082D3B),onPrimaryContainer=Cyan,
   background=Color(0xFF02070C),onBackground=Color(0xFFF2F6FA),surface=Color(0xFF09141F),onSurface=Color(0xFFF2F6FA),
   surfaceVariant=Color(0xFF122330),onSurfaceVariant=Color(0xFF98ADB9),outline=Color(0xFF254353),secondary=Cyan,tertiary=Cyan,secondaryContainer=Color(0xFF133C4A),onSecondaryContainer=Cyan,surfaceTint=Color.Transparent,surfaceContainer=Color(0xFF09141F),surfaceContainerLow=Color(0xFF09141F),surfaceContainerHighest=Color(0xFF122330)
  )else lightColorScheme(primary=Color(0xFF006E88),onPrimary=Color.White,primaryContainer=Color(0xFFE0F4FB),onPrimaryContainer=Color(0xFF006078),background=Color(0xFFF2F7FA),surface=Color.White,onSurface=Color(0xFF12232D),surfaceVariant=Color(0xFFE4EEF3),onSurfaceVariant=Color(0xFF536876),outline=Color(0xFFCEDFE7))){
   Box(Modifier.fillMaxSize().background(if(themed)theme.brush else androidx.compose.ui.graphics.SolidColor(MaterialTheme.colorScheme.background)).drawBehind{themePattern(theme)}){
   Scaffold(containerColor=Color.Transparent,contentColor=MaterialTheme.colorScheme.onBackground,topBar={Header(vm,s,{tab=5},{tab=6})},bottomBar={Nav(tab){tab=it}}){pad->Box(Modifier.padding(pad).fillMaxSize()){when(tab){0->About(s);1->Obd(vm,s);2->Home(vm,s,{tab=it});3->MyCarPage(vm,s);4->MapPage(vm,s);6->Page{BoardHero(s);EspHealth(vm,s);OtaSettings(vm,s)};7->HudPage(vm,s);8->NfcPage(s);else->Settings(vm,s)}}}
   }
  }
 }
}
private fun androidx.compose.material3.Typography.withFont(f:androidx.compose.ui.text.font.FontFamily)=copy(
 titleLarge=titleLarge.copy(fontFamily=f),titleMedium=titleMedium.copy(fontFamily=f),titleSmall=titleSmall.copy(fontFamily=f),
 bodyLarge=bodyLarge.copy(fontFamily=f),bodyMedium=bodyMedium.copy(fontFamily=f),bodySmall=bodySmall.copy(fontFamily=f),
 labelLarge=labelLarge.copy(fontFamily=f),labelMedium=labelMedium.copy(fontFamily=f),labelSmall=labelSmall.copy(fontFamily=f))
private fun themeColors(t:HomeTheme):ColorScheme{
 val ink=if(t.dark)Color(0xFFF2F6FA) else Color(0xFF12232D)
 val muted=if(t.dark)Color(0xFFB4C2CE) else Color(0xFF536876)
 val base=if(t.dark)darkColorScheme() else lightColorScheme()
 return base.copy(primary=t.accent,onPrimary=if(t.dark)Color.Black else Color.White,primaryContainer=t.card,onPrimaryContainer=ink,
  background=t.bottom,onBackground=ink,surface=t.top,onSurface=ink,surfaceVariant=t.card,onSurfaceVariant=muted,outline=muted.copy(alpha=.4f),
  secondary=t.accent,tertiary=t.accent,secondaryContainer=t.card,onSecondaryContainer=ink,surfaceTint=Color.Transparent,
  surfaceContainer=t.card,surfaceContainerLow=t.card,surfaceContainerHigh=t.card,surfaceContainerHighest=t.card)
}
@Composable private fun Header(vm:JourneyViewModel,s:VehicleState,settings:()->Unit,esp:()->Unit){
 val status by vm.status.collectAsState()
 val device by vm.selectedDeviceID.collectAsState()
 // 2.4.114: same header as the iPhone: network gauge, title, battery gauge.
 val phoneRssi=s.bluetoothRssi
 val linkRssi=if(phoneRssi<0&&phoneRssi>-120&&s.espSeenRssi!=null)minOf(phoneRssi,s.espSeenRssi) else phoneRssi
 val netActive=s.cloudConnected||(s.cellularRegistered&&s.cellularDataAttached)
 var showLog by remember{mutableStateOf(false)}
 val demo by vm.demoEnabled.collectAsState()
 val logContext=LocalContext.current
 val logRevision=NotificationLog.revision.value
 val unread=remember(logRevision){NotificationLog.unread(logContext)}
 if(showLog)NotificationCenterDialog{showLog=false}
 RefuelDialog()
 Column(Modifier.fillMaxWidth().background(MaterialTheme.colorScheme.background).padding(horizontal=16.dp,vertical=6.dp)){
  CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr){
   Row(Modifier.fillMaxWidth(),Arrangement.SpaceBetween,Alignment.CenterVertically){
    JourneyDuoGauge(
     ringLevel=JourneyGaugeMath.bluetoothBars(if(s.online)linkRssi else 0)/4f,
     dots=JourneyGaugeMath.cellularBars(s.cellularSignalDbm,s.cellularRegistered&&s.cellularDataAttached),
     label=JourneyGaugeMath.networkLabel(s),labelActive=netActive,description=L("الإعدادات","Settings"),onClick=settings,modifier=Modifier.testTag("settings"))
    Column(Modifier.clickable{showLog=true},horizontalAlignment=Alignment.CenterHorizontally){
     Text(if(unread>0)"SAYARTI IQ •" else "SAYARTI IQ",fontWeight=FontWeight.Black,fontSize=21.sp,letterSpacing=2.sp)
     Text(if(demo)"DEMO" else vm.cars.collectAsState().value.firstOrNull{it.device==device}?.name?:device.ifEmpty{L("سيارتي","My car")},fontWeight=FontWeight.Bold,style=MaterialTheme.typography.titleMedium)
     Text(if(s.online)(if(s.cloudConnected&&status=="MQTT_CONNECTED")"ONLINE • 4G" else device.ifEmpty{"BLE"}) else L("غير متصل","Disconnected"),
      color=if(s.cloudConnected)Color(0xFF40D89C).copy(alpha=.82f) else MaterialTheme.colorScheme.onSurfaceVariant,style=MaterialTheme.typography.labelMedium)
    }
    JourneyDuoGauge(
     ringLevel=JourneyGaugeMath.carLevel(s.battery),dots=JourneyGaugeMath.espDots(if(s.online)s.espBatteryPercent else null),
     label=JourneyGaugeMath.carLabel(s.battery),labelActive=s.battery in 6.0..18.0,description=L("البورد","Board"),onClick=esp)
   }
  }
  if(!s.online&&!demo)Row(Modifier.fillMaxWidth().padding(top=4.dp),Arrangement.SpaceBetween,Alignment.CenterVertically){
   Text(statusText(status),color=MaterialTheme.colorScheme.onSurfaceVariant,style=MaterialTheme.typography.labelSmall,modifier=Modifier.widthIn(max=240.dp),maxLines=2)
   TextButton({vm.connect()},contentPadding=PaddingValues(horizontal=10.dp,vertical=0.dp)){Text(L("ربط البورد","Connect board"),style=MaterialTheme.typography.labelMedium)}
  }
 }
}
@Composable private fun statusText(s:String):String=when(s){"MQTT_CONNECTED"->L("إنترنت متصل عبر MQTT","Internet MQTT connected");"MQTT_CONNECTING"->L("جاري ربط MQTT","Connecting MQTT");"DEMO"->"DEMO • "+L("محاكاة آمنة","Safe simulation");"CONNECTED"->L("BLE متصل","BLE connected");"SEARCHING"->L("جاري البحث عن البورد","Searching for the board");"CONNECTING"->L("جاري الربط","Connecting");"SENT_WAITING_ESP"->L("تم الإرسال؛ بانتظار رد البورد","Sent; waiting for the board");"BLE_PERMISSION"->L("اسمح بالبلوتوث من إعدادات التطبيق","Allow Bluetooth in app settings");"BLE_DISABLED"->L("فعّل البلوتوث","Enable Bluetooth");"NOT_FOUND"->L("لم نجد البورد؛ أعد البحث","Board not found; search again");"NO_CONNECTION","DISCONNECTED"->L("غير متصل","Disconnected");else->s}
// 2.4.114: iPhone liquid tab bar. Glass capsule, big home circle in the middle
// sticking out above and below, a glass droplet that slides to the selected
// tab and follows the finger when dragged. Order matches the iPhone:
// Arabic  Map · Car · Home · OBD · About, English the mirror image.
@Composable private fun Nav(sel:Int,set:(Int)->Unit){
 val en=English.current
 val order=if(!JourneyI18n.isRtl(Language.current))listOf(0,1,2,3,4) else listOf(4,3,2,1,0)
 val labels=mapOf(0 to L("معلومات","About"),1 to L("الفحص","Diagnostics"),2 to L("الرئيسية","Home"),3 to L("سيارتي","My car"),4 to L("الخريطة","Map"))
 val icons=mapOf(0 to Icons.Default.Info,1 to Icons.Default.MedicalServices,2 to Icons.Default.Home,3 to Icons.Default.DirectionsCar,4 to Icons.Default.Map)
 val ink=MaterialTheme.colorScheme.onSurface
 var dragX by remember{mutableStateOf<Float?>(null)}
 Box(Modifier.fillMaxWidth().navigationBarsPadding().padding(horizontal=14.dp).padding(bottom=2.dp)){
  CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr){
   BoxWithConstraints(Modifier.fillMaxWidth().height(84.dp).pointerInput(order){
    detectHorizontalDragGestures(onDragEnd={dragX=null},onDragCancel={dragX=null}){change,_->
     dragX=change.position.x
     val slotPx=(size.width-12.dp.toPx())/order.size
     val i=((change.position.x-6.dp.toPx())/slotPx).toInt().coerceIn(0,order.size-1)
     if(order[i]!=sel)set(order[i])
    }
   },contentAlignment=Alignment.Center){
    val inset=6.dp
    val slot=(maxWidth-inset*2)/order.size
    val index=order.indexOf(sel).coerceAtLeast(0)
    val density=androidx.compose.ui.platform.LocalDensity.current
    val dragging=dragX!=null
    val target=dragX?.let{with(density){it.toDp()}}?:(inset+slot*(index+0.5f))
    val x by animateDpAsState(target.coerceIn(inset+slot/2,maxWidth-inset-slot/2),spring(dampingRatio=.62f,stiffness=380f),label="drop")
    val dw by animateDpAsState(if(dragging)slot+18.dp else slot-4.dp,spring(dampingRatio=.66f),label="dw")
    val dh by animateDpAsState(if(dragging)80.dp else 56.dp,spring(dampingRatio=.66f),label="dh")
    // glass bar
    Box(Modifier.fillMaxWidth().height(64.dp).clip(CircleShape)
     .background(Brush.verticalGradient(listOf(MaterialTheme.colorScheme.surfaceVariant.copy(alpha=.86f),MaterialTheme.colorScheme.surface.copy(alpha=.80f))))
     .border(1.dp,Brush.linearGradient(listOf(ink.copy(alpha=.24f),Cyan.copy(alpha=.22f))),CircleShape))
    // droplet (hidden under the home circle unless dragging)
    if(sel!=2||dragging)Box(Modifier.align(Alignment.CenterStart).offset(x=x-dw/2).size(dw,dh).clip(CircleShape)
     .background(Brush.verticalGradient(listOf(Color.White.copy(alpha=if(dragging).22f else .13f),Cyan.copy(alpha=.10f))))
     .border(1.dp,Brush.linearGradient(listOf(Color.White.copy(alpha=.45f),Cyan.copy(alpha=.25f))),CircleShape))
    Row(Modifier.fillMaxWidth().padding(horizontal=inset),verticalAlignment=Alignment.CenterVertically){
     for(tag in order){
      val selected=sel==tag
      if(tag==2){
       val scale by animateFloatAsState(if(selected)1f else .94f,spring(dampingRatio=.62f),label="home")
       Box(Modifier.weight(1f),contentAlignment=Alignment.Center){
        Column(Modifier.size(84.dp).graphicsLayer{scaleX=scale;scaleY=scale}.clip(CircleShape)
         .background(if(selected)Brush.verticalGradient(listOf(Cyan,Color(0xFF0A8FB5))) else Brush.verticalGradient(listOf(MaterialTheme.colorScheme.surfaceVariant,MaterialTheme.colorScheme.surface)))
         .border(1.5.dp,Cyan.copy(alpha=if(selected).9f else .5f),CircleShape).clickable{set(2)}.testTag("nav_2"),
         horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.Center){
         Icon(Icons.Default.Home,labels[2],Modifier.size(28.dp),tint=if(selected)Color.White else Cyan)
         Text(labels[2]!!,fontSize=11.sp,fontWeight=FontWeight.Black,maxLines=1,color=if(selected)Color.White else Cyan)
        }
       }
      }else{
       val scale by animateFloatAsState(if(selected)(if(dragging)1.28f else 1.12f) else 1f,spring(dampingRatio=.7f),label="tab$tag")
       Column(Modifier.weight(1f).height(54.dp).clip(RoundedCornerShape(27.dp)).clickable{set(tag)}.testTag("nav_$tag"),
        horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.spacedBy(4.dp,Alignment.CenterVertically)){
        Icon(icons[tag]!!,labels[tag],Modifier.size(20.dp).graphicsLayer{scaleX=scale;scaleY=scale},tint=if(selected)Cyan else ink.copy(alpha=.62f))
        Text(labels[tag]!!,fontSize=10.sp,fontWeight=FontWeight.Bold,maxLines=1,color=if(selected)Cyan else ink.copy(alpha=.62f))
       }
      }
     }
    }
   }
  }
 }
}
@Composable internal fun Page(content:@Composable ColumnScope.()->Unit)=Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal=16.dp,vertical=10.dp),verticalArrangement=Arrangement.spacedBy(16.dp),content=content)
@Composable internal fun CardX(title:String,content:@Composable ColumnScope.()->Unit)=GlassCard{Text(title,color=MaterialTheme.colorScheme.primary,fontWeight=FontWeight.Bold,style=MaterialTheme.typography.titleMedium);content()}
@Composable internal fun VehicleHero(vm:JourneyViewModel,s:VehicleState){
 val angled by vm.angled.collectAsState()
 val device by vm.selectedDeviceID.collectAsState()
 val ctx=LocalContext.current
 val cars by vm.cars.collectAsState()
 val car=cars.firstOrNull{it.device==device}
 val photoRevision=CarPhoto.revision.value
 val photo=remember(device,photoRevision){CarPhoto.file(ctx,device).takeIf{it.exists()}?.let{android.graphics.BitmapFactory.decodeFile(it.path)}?.asImageBitmap()}
 Box(Modifier.fillMaxWidth()){
  if(photo!=null)androidx.compose.foundation.Image(photo,null,Modifier.fillMaxWidth().aspectRatio(1920f/1200f),contentScale=androidx.compose.ui.layout.ContentScale.Fit)
  else if(CarList.hasJourneyPhoto(device)||vm.demoEnabled.collectAsState().value)JourneyCarVisual(s,angled)
  else{
   // The drawing made for this make, model and year, when there is one.
   val figure=remember(car?.shape){CarFigure.load(ctx,car?.shape?:"")}
   if(figure!=null)FigureCarVisual(s,car!!.shape,figure,car.color,car.plate)
   else GenericCarVisual(s,car?.color?:"",car?.plate?:"")
  }
  TireTempOverlay(s,Modifier.matchParentSize())
  if(s.online&&s.gpsValid&&s.roadLimit>0)RoadLimitSign(s.roadLimit,Modifier.align(Alignment.TopStart))
 }
}
@Composable internal fun RoadLimitSign(limit:Int,modifier:Modifier=Modifier)=Box(
 modifier.padding(8.dp).size(44.dp).background(Color.White,androidx.compose.foundation.shape.CircleShape)
  .border(5.dp,Color.Red,androidx.compose.foundation.shape.CircleShape),contentAlignment=Alignment.Center){
 Text("$limit",color=Color.Black,fontWeight=FontWeight.Bold,fontSize=15.sp)
}
// iPhone status strip: three capsules, cyan when active.
@Composable private fun StatusStrip(s:VehicleState){
 Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(8.dp)){
  val lockKnown=s.online&&s.canLockValid
  StatusPill(if(lockKnown){if(s.canLocked)L("مقفلة","Locked")else L("مفتوحة","Unlocked")}else L("القفل ؟","Lock ?"),if(lockKnown&&!s.canLocked)Icons.Default.LockOpen else if(lockKnown)Icons.Default.Lock else Icons.Default.HelpOutline,lockKnown&&!s.canLocked,Modifier.weight(1f))
  StatusPill(engineText(s),Icons.Default.PrecisionManufacturing,s.online&&s.engineRunning,Modifier.weight(1f))
  StatusPill(if(s.online&&s.gpsValid)L("GPS متصل","GPS on")else L("بدون GPS","No GPS"),Icons.Default.NearMe,s.online&&s.gpsValid,Modifier.weight(1f))
 }
}
@Composable private fun StatusPill(text:String,icon:ImageVector,active:Boolean,m:Modifier){
 val ink=MaterialTheme.colorScheme.onSurface
 val c=if(active)Cyan else ink.copy(alpha=.65f)
 Row(m.clip(CircleShape).background(if(active)Cyan.copy(alpha=.13f)else ink.copy(alpha=.055f)).border(1.dp,if(active)Cyan.copy(alpha=.30f)else ink.copy(alpha=.07f),CircleShape).padding(horizontal=8.dp,vertical=9.dp),horizontalArrangement=Arrangement.spacedBy(4.dp,Alignment.CenterHorizontally),verticalAlignment=Alignment.CenterVertically){
  Icon(icon,null,Modifier.size(14.dp),tint=c);Text(text,fontSize=11.sp,lineHeight=13.sp,fontWeight=FontWeight.SemiBold,maxLines=2,textAlign=androidx.compose.ui.text.style.TextAlign.Center,color=c)
 }
}
// iPhone quick navigation: OBD · ESP · NFC · HUD in one glass bar.
@Composable private fun QuickNav(go:(Int)->Unit){
 val ink=MaterialTheme.colorScheme.onSurface
 Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(25.dp)).background(MaterialTheme.colorScheme.surfaceVariant.copy(alpha=.55f)).border(1.dp,Brush.linearGradient(listOf(ink.copy(alpha=.22f),Cyan.copy(alpha=.24f))),RoundedCornerShape(25.dp))){
  val items=listOf(Triple(L("الفحص","Diagnostics"),Icons.Default.Hub,1),Triple(L("البورد","Board"),Icons.Default.Memory,6),Triple(L("الكارت","Card"),Icons.Default.Nfc,8),Triple(L("الشاشة","Display"),Icons.Default.Monitor,7))
  items.forEachIndexed{i,(t,icon,tab)->
   Column(Modifier.weight(1f).clickable{go(tab)}.padding(vertical=12.dp),horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.spacedBy(5.dp)){
    Icon(icon,t,Modifier.size(22.dp),tint=Cyan);Text(t,fontSize=12.sp,fontWeight=FontWeight.Bold,color=ink.copy(alpha=.85f))
   }
   if(i<items.size-1)Box(Modifier.width(1.dp).height(56.dp).align(Alignment.CenterVertically).background(Cyan.copy(alpha=.18f)))
  }
 }
}
@Composable private fun Home(vm:JourneyViewModel,s:VehicleState,go:(Int)->Unit){
 val demo by vm.demoEnabled.collectAsState()
 Page{
  QuickNav(go)
  if(demo||ThemeState.current==HomeTheme.CLASSIC){
   VehicleHero(vm,s)
   StatusStrip(s)
   if(demo)DemoControls(vm) else Controls(vm,s)
   Telemetry(s)
  }else{
   ThemedHome(vm,s,go)
   // Every theme shows the readings card.
   Telemetry(s)
  }
  KeylessCard(s)
  HealthCard(s)
  OwnerCard(vm,s)
  Text("SAYARTI IQ CONNECTED CONTROL",Modifier.fillMaxWidth().padding(vertical=8.dp),textAlign=androidx.compose.ui.text.style.TextAlign.Center,fontSize=11.sp,fontWeight=FontWeight.Bold,letterSpacing=2.sp,color=MaterialTheme.colorScheme.onSurface.copy(alpha=.34f))
 }
}
@Composable private fun engineText(s:VehicleState)=if(!s.online||!s.rpmValid)L("غير متاح","Unavailable")else if(s.engineRunning)L("تعمل","Running")else L("متوقفة","Stopped")
// iPhone controls: 2×2 large buttons, then remote power the full width.
@Composable private fun Controls(vm:JourneyViewModel,s:VehicleState){
 val context=LocalContext.current
 Column(verticalArrangement=Arrangement.spacedBy(12.dp)){
  Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(12.dp)){
   BigControl(L("قفل","Lock"),"Lock",Icons.Default.Lock,Color(0xFF3B82F6),s.feedbackLock,Modifier.weight(1f)){vm.send("lock")}
   BigControl(L("فتح","Unlock"),"Unlock",Icons.Default.LockOpen,Color(0xFF22C55E),s.feedbackUnlock,Modifier.weight(1f)){vm.send("unlock")}
  }
  Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(12.dp)){
   BigControl(L("تشغيل","Start"),"Remote start",Icons.Default.PowerSettingsNew,Color(0xFFF97316),s.feedbackStart,Modifier.weight(1f)){(context as? MainActivity)?.requestAction("start")}
   BigControl(L("إنذار","Alarm"),"Alarm",Icons.Default.NotificationsActive,Color(0xFFEF4444),s.feedbackAlarm,Modifier.weight(1f)){vm.send("horn")}
  }
  BigControl(
   if(s.remotePowered)L("إطفاء طاقة الريموت","Turn remote power off")else L("تشغيل طاقة الريموت","Turn remote power on"),
   if(!s.online)L("البورد غير متصل","Board disconnected")else if(s.remotePowered)L("مشتغل الآن • اضغط للإطفاء","On now • Tap to turn off")else L("طافي • اضغط للتشغيل","Off • Tap to turn on"),
   Icons.Default.VpnKey,if(s.remotePowered)Color(0xFF22C55E)else Color(0xFFF97316),s.online&&s.remotePowered,Modifier.fillMaxWidth(),
   status=if(!s.online)L("غير متاح","Unavailable")else if(s.remotePowered)L("مشتغل","On")else L("طافي","Off")
  ){vm.send(if(s.remotePowered)"remote_power_off" else "remote_power_on")}
 }
}
@Composable private fun BigControl(title:String,subtitle:String,icon:ImageVector,tint:Color,active:Boolean,m:Modifier,status:String?=null,on:()->Unit){
 val ink=MaterialTheme.colorScheme.onSurface
 val accent=if(active)Color(0xFF22C55E)else Cyan
 var pressed by remember{mutableStateOf(false)}
 val scale by animateFloatAsState(if(pressed).975f else 1f,tween(120),label="press")
 val haptic=androidx.compose.ui.platform.LocalHapticFeedback.current
 val scope=rememberCoroutineScope()
 Row(m.heightIn(min=78.dp).graphicsLayer{scaleX=scale;scaleY=scale}.clip(RoundedCornerShape(18.dp))
  .background(accent.copy(alpha=if(active).16f else .07f)).border(1.dp,accent.copy(alpha=.55f),RoundedCornerShape(18.dp))
  .clickable{haptic.performHapticFeedback(androidx.compose.ui.hapticfeedback.HapticFeedbackType.LongPress);pressed=true;scope.launch{kotlinx.coroutines.delay(320);pressed=false};on()}
  .padding(13.dp),horizontalArrangement=Arrangement.spacedBy(13.dp),verticalAlignment=Alignment.CenterVertically){
  Box(Modifier.size(44.dp).clip(CircleShape).background(tint.copy(alpha=.16f)),contentAlignment=Alignment.Center){Icon(icon,null,Modifier.size(24.dp),tint=accent)}
  Column(Modifier.weight(1f),verticalArrangement=Arrangement.spacedBy(2.dp)){
   Text(title,fontWeight=FontWeight.Bold,fontSize=17.sp,maxLines=1,color=accent)
   Text(subtitle,fontSize=11.sp,maxLines=1,color=if(active)Color(0xFF22C55E)else ink.copy(alpha=.50f))
  }
  if(status!=null)Text(status,Modifier.clip(CircleShape).background(if(active)Color(0xFF22C55E).copy(alpha=.14f)else ink.copy(alpha=.07f)).padding(horizontal=8.dp,vertical=5.dp),fontSize=11.sp,fontWeight=FontWeight.Bold,color=if(active)Color(0xFF22C55E)else ink.copy(alpha=.55f))
 }
}
// iPhone "smart entry" card. Keyless runs on the ESP; the app only shows it.
@Composable private fun KeylessCard(s:VehicleState)=GlassCard{
 Row(horizontalArrangement=Arrangement.spacedBy(12.dp),verticalAlignment=Alignment.CenterVertically){
  Box(Modifier.size(42.dp).clip(CircleShape).background(Cyan.copy(alpha=.14f)),contentAlignment=Alignment.Center){Icon(Icons.Default.Key,null,tint=Cyan)}
  Column(Modifier.weight(1f)){
   Text(L("الدخول الذكي","Smart entry"),fontWeight=FontWeight.Bold)
   Text(L("فتح عند الاقتراب وقفل عند الابتعاد — يقرر البورد","Unlock nearby and lock on departure — decided by the board"),fontSize=12.sp,color=MaterialTheme.colorScheme.onSurface.copy(alpha=.5f))
  }
 }
}
@Composable private fun HealthCard(s:VehicleState)=GlassCard{
 val ink=MaterialTheme.colorScheme.onSurface
 val age=if(s.lastPacket>0)(android.os.SystemClock.elapsedRealtime()-s.lastPacket)/1000 else -1
 val update=if(age<0)(if(s.online)L("بانتظار قراءة","Waiting for a reading")else L("غير متصل","Disconnected"))else if(age<60)L("الآن","Now")else L("قبل ${age/60} د","${age/60} min ago")
 Row(verticalAlignment=Alignment.CenterVertically){
  Icon(Icons.Default.Shield,null,tint=Cyan);Spacer(Modifier.width(8.dp));Text(L("سلامة ومتابعة","Safety and monitoring"),fontWeight=FontWeight.Bold,modifier=Modifier.weight(1f))
  Icon(Icons.Default.NotificationsActive,null,Modifier.size(16.dp),tint=Color(0xFFF97316));Spacer(Modifier.width(4.dp));Text(L("الإنذار جاهز","Alarm ready"),fontSize=12.sp,fontWeight=FontWeight.Bold,color=Color(0xFFF97316))
 }
 Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(10.dp)){
  HealthMetric(L("البطارية","Battery"),if(s.battery>0)"%.1f V".format(java.util.Locale.US,s.battery)else "—",Icons.Default.BatteryFull,if(s.battery>=12)Color(0xFF22C55E)else Color(0xFFF97316),Modifier.weight(1f))
  HealthMetric(L("آخر تحديث","Last update"),update,Icons.Default.Update,if(s.online)Cyan else Color(0xFFF97316),Modifier.weight(1f))
 }
 Text(if(s.online&&s.lastEvent.isNotBlank()&&s.lastEvent!="waiting")s.lastEvent else L("لا توجد أوامر بعد","No commands yet"),fontSize=11.sp,maxLines=1,color=ink.copy(alpha=.55f))
}
@Composable private fun HealthMetric(title:String,value:String,icon:ImageVector,tint:Color,m:Modifier){
 val ink=MaterialTheme.colorScheme.onSurface
 Row(m.clip(RoundedCornerShape(14.dp)).background(ink.copy(alpha=.05f)).padding(11.dp),horizontalArrangement=Arrangement.spacedBy(9.dp),verticalAlignment=Alignment.CenterVertically){
  Icon(icon,null,tint=tint);Column{Text(title,fontSize=11.sp,color=ink.copy(alpha=.48f));Text(value,fontWeight=FontWeight.Bold,fontSize=14.sp,maxLines=1)}
 }
}
@Composable private fun OwnerCard(vm:JourneyViewModel,s:VehicleState)=GlassCard{
 Row(verticalAlignment=Alignment.CenterVertically){
  Icon(Icons.Default.ManageAccounts,null,tint=Cyan);Spacer(Modifier.width(8.dp));Text(L("أجهزة المالك","Owner devices"),fontWeight=FontWeight.Bold,modifier=Modifier.weight(1f))
  Text("${s.ownerCount} / 10",fontSize=12.sp,fontWeight=FontWeight.Bold,color=Cyan)
 }
 val isAdmin=s.adminPhone.isNotBlank()&&s.adminPhone==vm.phoneId
 val small=MaterialTheme.colorScheme.onSurface.copy(alpha=.6f)
 when{
  !s.ownerKnown->Text(L("جاري التحقق من المدير المحفوظ في البورد…","Checking the administrator saved on the board…"),fontSize=12.sp,color=small)
  s.ownerCount==0->{Text(L("لا يوجد مالك مسجّل. سجّل هذا الهاتف كمدير.","No registered owner. Register this phone as administrator."),fontSize=12.sp,color=Color(0xFFF97316));Button({vm.send("owner_register")},enabled=s.online){Text(L("تسجيل هذا الهاتف كمدير","Register this phone as administrator"))}}
  isAdmin->{
   Text(L("هذا الهاتف هو المدير. الأجهزة الجديدة تحتاج موافقتك.","This phone is the administrator. New devices require your approval."),fontSize=12.sp,color=small)
   if(s.pendingPhone.isNotBlank()){
    Text(L("طلب جديد: ${s.pendingPhone.take(8)}…","New request: ${s.pendingPhone.take(8)}…"),fontSize=12.sp,color=Color(0xFFF97316))
    Row(horizontalArrangement=Arrangement.spacedBy(8.dp)){Button({vm.send("owner_approve",JSONObject().put("ownerTarget",s.pendingPhone))}){Text(L("موافقة","Approve"))};OutlinedButton({vm.send("owner_reject",JSONObject().put("ownerTarget",s.pendingPhone))}){Text(L("رفض","Reject"))}}
   }
   OwnerDeviceList(vm,s.ownerList)
  }
  else->{
   var sent by remember{mutableStateOf<Boolean?>(null)}
   Text(L("الهاتف الإداري يوافق على ربط هذا الجهاز قبل تفعيل الأوامر.","The administrator phone must approve this device before commands are enabled."),fontSize=12.sp,color=small)
   OutlinedButton({sent=vm.send("owner_request")}){Text(L("إرسال طلب ربط","Request pairing"))}
   if(sent==true)Text(L("انرسل الطلب؛ وافق عليه من الآيفون (أجهزة المالك).","Request sent; approve it on the iPhone (Owner devices)."),fontSize=12.sp,color=Color(0xFF22C55E))
   if(sent==false)Text(L("ما انرسل: البلوتوث مو جاهز. انتظر ثواني وأعد.","Not sent: Bluetooth not ready. Wait a moment and retry."),fontSize=12.sp,color=Color(0xFFF97316))
  }
 }
}
@Composable internal fun GlassCard(content:@Composable ColumnScope.()->Unit){
 val ink=MaterialTheme.colorScheme.onSurface
 val t=ThemeState.current
 val shape=RoundedCornerShape(t.corner)
 Column(Modifier.fillMaxWidth().clip(shape).background(MaterialTheme.colorScheme.surfaceVariant.copy(alpha=.45f)).border(t.edgeWidth,t.edge(ink),shape).padding(15.dp),verticalArrangement=Arrangement.spacedBy(12.dp),content=content)
}

@Composable private fun DemoControls(vm:JourneyViewModel)=CardX(L("التحكم بالديمو تحت صورة الجورني","Demo controls below Journey image")){
 val d by vm.demoState.collectAsState()
 val context=LocalContext.current
 Text(L("كل الأزرار محاكاة فقط — ماكو إرسال إلى البورد.","All buttons are local only — no board commands are sent."),style=MaterialTheme.typography.bodySmall,color=Color(0xFFFFB05C))
 Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(8.dp)){
  Action(L("فتح","Unlock"),Icons.Default.LockOpen,true,!d.locked,Modifier.weight(1f)){vm.setDemoLocked(false)}
  Action(L("قفل","Lock"),Icons.Default.Lock,true,d.locked,Modifier.weight(1f)){vm.setDemoLocked(true)}
  Action(if(d.engine)L("إطفاء","Stop")else L("تشغيل","Start"),Icons.Default.PowerSettingsNew,true,d.engine,Modifier.weight(1f)){
   (context as? MainActivity)?.requestAction("start")
  }
 }
 Text(L("البيبان والصندوق والبنيد","Doors, liftgate and hood"),fontWeight=FontWeight.SemiBold)
 Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(6.dp)){
  DemoSwitch(L("باب السائق","Driver"),d.driverDoor,Modifier.weight(1f)){vm.toggleDemo("driverDoor")}
  DemoSwitch(L("باب الراكب","Passenger"),d.passengerDoor,Modifier.weight(1f)){vm.toggleDemo("passengerDoor")}
 }
 Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(6.dp)){
  DemoSwitch(L("خلف السائق","Rear driver"),d.rearDriverDoor,Modifier.weight(1f)){vm.toggleDemo("rearDriverDoor")}
  DemoSwitch(L("خلف الراكب","Rear passenger"),d.rearPassengerDoor,Modifier.weight(1f)){vm.toggleDemo("rearPassengerDoor")}
 }
 Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(6.dp)){
  DemoSwitch(L("الصندوق","Liftgate"),d.trunk,Modifier.weight(1f)){vm.toggleDemo("trunk")}
  DemoSwitch(L("البنيد","Hood"),d.hood,Modifier.weight(1f)){vm.toggleDemo("hood")}
 }
 Text(L("الأيتات والبروجكتر والإشارات","Lights, projectors and turns"),fontWeight=FontWeight.SemiBold)
 Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(6.dp)){
  DemoSwitch(L("أيت / بروجكتر","Headlights"),d.lowBeam,Modifier.weight(1f)){vm.toggleDemo("lowBeam")}
  DemoSwitch(L("إشارة يسار","Left signal"),d.leftTurn,Modifier.weight(1f)){vm.toggleDemo("leftTurn")}
 }
 Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(6.dp)){
  DemoSwitch(L("إشارة يمين","Right signal"),d.rightTurn,Modifier.weight(1f)){vm.toggleDemo("rightTurn")}
  DemoSwitch(L("فلشر","Hazards"),d.leftTurn&&d.rightTurn,Modifier.weight(1f)){vm.toggleDemo("hazards")}
 }
}
@Composable private fun DemoSwitch(title:String,checked:Boolean,modifier:Modifier=Modifier,onClick:()->Unit){
 val color=MaterialTheme.colorScheme
 OutlinedButton(onClick=onClick,modifier=modifier.heightIn(min=52.dp),shape=RoundedCornerShape(14.dp),
  border=BorderStroke(1.dp,if(checked)Color(0xFF48EAB5)else color.outline),
  contentPadding=PaddingValues(5.dp),
  colors=ButtonDefaults.outlinedButtonColors(containerColor=if(checked)Color(0xFF113D36)else color.surfaceVariant.copy(alpha=.45f))){
  Column(horizontalAlignment=Alignment.CenterHorizontally){
   Text(title,maxLines=2,style=MaterialTheme.typography.labelMedium)
   Text(if(checked)L("مفتوح / شغّال","ON")else L("مسدود / مطفأ","OFF"),
    style=MaterialTheme.typography.labelSmall,color=if(checked)Color(0xFF48EAB5)else color.onSurfaceVariant)
  }
 }
}
@Composable private fun Action(t:String,i:ImageVector,enabled:Boolean,active:Boolean,m:Modifier=Modifier,compact:Boolean=false,on:()->Unit){
 val scheme=MaterialTheme.colorScheme
 OutlinedButton(onClick=on,modifier=m.heightIn(min=if(compact)64.dp else 88.dp),enabled=enabled,shape=RoundedCornerShape(20.dp),border=BorderStroke(1.dp,if(active)Color(0xFF43D79D)else scheme.primary.copy(alpha=if(enabled).6f else .22f)),contentPadding=PaddingValues(horizontal=12.dp,vertical=12.dp),colors=ButtonDefaults.outlinedButtonColors(containerColor=if(active)Color(0xFF0B4737)else scheme.primaryContainer.copy(alpha=.45f),contentColor=scheme.primary,disabledContainerColor=scheme.surface,disabledContentColor=scheme.onSurfaceVariant.copy(alpha=.65f))){
  if(compact){Icon(i,null,Modifier.size(25.dp));Spacer(Modifier.width(12.dp));Text(t,fontWeight=FontWeight.SemiBold,style=MaterialTheme.typography.titleSmall)}
  else Column(horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.spacedBy(6.dp)){Icon(i,null,Modifier.size(27.dp));Text(t,fontWeight=FontWeight.Bold,style=MaterialTheme.typography.titleMedium)}
 }
}
@Composable private fun telemetryStatus(s:VehicleState)=when{!s.online->L("البورد غير متصل","Board disconnected");!s.rpmValid->L("قراءة المحرك غير متاحة","Engine reading unavailable");s.obdConnected&&s.engineRunning->L("OBD مباشر • المحرك شغال","Live OBD • Engine running");s.obdConnected->L("OBD مباشر","Live OBD");else->L("بانتظار OBD","Waiting for OBD")}
// iPhone vehicle data card: 3 + 3 values, then GPS / OBD and the source note.
@Composable private fun Telemetry(s:VehicleState){
 // 2.4.210 parity: before a car is added, example figures, clearly marked.
 if(CarList.load(LocalContext.current).isEmpty())SampleTelemetry() else LiveTelemetry(s)
}
@Composable private fun SampleTelemetry()=GlassCard{
 Row(verticalAlignment=Alignment.CenterVertically){Text(L("بيانات السيارة","Vehicle data"),fontWeight=FontWeight.Bold,fontSize=17.sp,modifier=Modifier.weight(1f));Text(L("مثال للعرض","Example"),fontSize=12.sp,fontWeight=FontWeight.Bold,color=Color(0xFFFF9F43))}
 HorizontalDivider(color=MaterialTheme.colorScheme.onSurface.copy(alpha=.08f))
 listOf("RPM" to "850",L("السرعة","Speed") to "0 km/h",L("الحرارة","Temperature") to "90°C",L("فولت البطارية","Battery voltage") to "14.10 V",L("بنزين","Fuel") to "65%",L("الكير","Gear") to "P").chunked(3).forEach{row->
  Row(Modifier.fillMaxWidth()){row.forEach{(label,value)->Metric(label,value,Modifier.weight(1f))}}
 }
 Text(L("هذي أرقام للعرض فقط. بعد ربط البورد تطلع قراءات سيارتك، والمتوفر منها يختلف حسب نوع السيارة.","These are example figures. Once the board is connected you see your own car's readings; what is available depends on the car."),fontSize=12.sp,color=Cyan)
}
@Composable private fun LiveTelemetry(s:VehicleState)=GlassCard{
 val ink=MaterialTheme.colorScheme.onSurface
 Row(verticalAlignment=Alignment.CenterVertically){Text(L("بيانات السيارة","Vehicle data"),fontWeight=FontWeight.Bold,fontSize=17.sp,modifier=Modifier.weight(1f));Text(telemetryStatus(s),fontSize=12.sp,color=Cyan.copy(alpha=.75f))}
 HorizontalDivider(color=ink.copy(alpha=.08f))
 // 2.4.167: only what this car has ever reported.
 val ctx=LocalContext.current
 val items=buildList{
  if(CarPresence.has(ctx,"rpm"))add("RPM" to if(s.online&&s.rpmValid)"${s.rpm}"else "0")
  if(CarPresence.has(ctx,"speed"))add(L("السرعة","Speed") to "${if(s.online&&s.speedValid)s.speed else 0} km/h")
  CarPresence.coolant(ctx,s)?.let{add(L("الحرارة","Temperature") to "$it°C")}
  CarPresence.volts(ctx,s)?.let{add(L("فولت البطارية","Battery voltage") to "%.2f V".format(java.util.Locale.US,it))}
  CarPresence.fuel(ctx)?.let{add(L("بنزين","Fuel") to "$it%")}
  CarPresence.gear(ctx,s)?.let{add(L("الكير","Gear") to it)}
 }
 items.chunked(3).forEach{row->
  Row(Modifier.fillMaxWidth()){
   row.forEach{(label,value)->Metric(label,value,Modifier.weight(1f))}
   repeat(3-row.size){Spacer(Modifier.weight(1f))}
  }
 }
 Row(Modifier.fillMaxWidth(),Arrangement.SpaceBetween){
  Row(verticalAlignment=Alignment.CenterVertically){Icon(Icons.Default.NearMe,null,Modifier.size(14.dp),tint=ink.copy(alpha=.47f));Spacer(Modifier.width(4.dp));Text(if(s.online&&s.gpsValid)L("GPS متصل","GPS connected")else L("بانتظار GPS","Waiting for GPS"),fontSize=12.sp,color=ink.copy(alpha=.47f))}
  Row(verticalAlignment=Alignment.CenterVertically){Icon(Icons.Default.Hub,null,Modifier.size(14.dp),tint=ink.copy(alpha=.47f));Spacer(Modifier.width(4.dp));Text(if(s.online&&s.obdConnected)L("OBD متصل","OBD connected")else L("OBD غير متصل","OBD disconnected"),fontSize=12.sp,color=ink.copy(alpha=.47f))}
 }
 Row(verticalAlignment=Alignment.Top){Icon(Icons.Default.Info,null,Modifier.size(14.dp),tint=Cyan);Spacer(Modifier.width(4.dp));Text(L("RPM والحرارة والأبواب واللايت والإشارات والسرعة والبانزين من إطارات CAN عبر OBD؛ البانزين بعد المعايرة","RPM, coolant, doors, lights, signals, speed and fuel come from CAN frames through OBD; fuel after calibration."),fontSize=12.sp,color=Cyan)}
}
@Composable private fun Metric(label:String,value:String,m:Modifier=Modifier){
 Column(m,verticalArrangement=Arrangement.spacedBy(4.dp)){
  Text(label,fontSize=11.sp,color=MaterialTheme.colorScheme.onSurface.copy(alpha=.5f),maxLines=1)
  CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr){Text(value,fontWeight=FontWeight.Bold,fontSize=17.sp,maxLines=1)}
 }
}
// iPhone vehicle page: controls, status, smart entry, data.
@Composable private fun Car(vm:JourneyViewModel,s:VehicleState){
 val demo by vm.demoEnabled.collectAsState()
 Page{
  if(demo)DemoControls(vm)else Controls(vm,s)
  StatusStrip(s)
  KeylessCard(s)
  Telemetry(s)
 }
}
// HUD page: same local settings as the iPhone HUD screen.
@Composable private fun HudPage(vm:JourneyViewModel,s:VehicleState)=Page{
 val ctx=LocalContext.current
 val prefs=remember{ctx.getSharedPreferences("hud",android.content.Context.MODE_PRIVATE)}
 var enabled by remember{mutableStateOf(prefs.getBoolean("enabled",true))}
 var mode by remember{mutableStateOf(prefs.getString("mode","auto")?:"auto")}
 var brightness by remember{mutableFloatStateOf(prefs.getFloat("brightness",5f))}
 var tempAlert by remember{mutableFloatStateOf(prefs.getInt("tempAlert",105).toFloat())}
 var rpmAlert by remember{mutableFloatStateOf(prefs.getInt("rpmAlert",4000).toFloat())}
 val modes=listOf("auto" to L("تلقائي","Automatic"),"speed" to L("سرعة","Speed"),"temp" to L("حرارة","Temperature"),"rpm" to "RPM","gear" to L("الكير","Gear"))
 val value=when(mode){"speed"->if(s.speedValid)"${s.speed}" else "—";"temp"->if(s.coolantValid)"${s.coolant}°" else "—";"rpm"->if(s.rpmValid)"${s.rpm}" else "—";"gear"->if(s.gearValid)s.gear else "—";else->if(s.speedValid&&s.speed>0)"${s.speed}" else if(s.rpmValid)"${s.rpm}" else "—"}
 GlassCard{
  Box(Modifier.fillMaxWidth().height(130.dp).clip(RoundedCornerShape(20.dp)).background(Color.Black),contentAlignment=Alignment.Center){
   Text(if(enabled)value else "OFF",fontSize=64.sp,fontWeight=FontWeight.Black,color=Color(0xFF35FF9A).copy(alpha=(0.35f+brightness/10f*0.65f).coerceIn(0f,1f)))
  }
 }
 GlassCard{
  Row(verticalAlignment=Alignment.CenterVertically){Text(L("تشغيل الشاشة","Display on"),fontWeight=FontWeight.Bold,modifier=Modifier.weight(1f));Switch(enabled,{enabled=it;prefs.edit().putBoolean("enabled",it).apply()})}
  Text(L("السطوع","Brightness")+": ${brightness.toInt()}",fontSize=13.sp)
  Slider(brightness,{brightness=it},onValueChangeFinished={prefs.edit().putFloat("brightness",brightness).apply()},valueRange=1f..10f,steps=8)
 }
 GlassCard{
  Text(L("المعلومة المعروضة","Displayed information"),fontWeight=FontWeight.Bold)
  Row(Modifier.horizontalScroll(rememberScrollState()),horizontalArrangement=Arrangement.spacedBy(8.dp)){for((k,t) in modes)FilterChip(mode==k,{mode=k;prefs.edit().putString("mode",k).apply()},{Text(t)})}
 }
 GlassCard{
  Text(L("ترتيب الوضع التلقائي","Automatic mode order"),fontWeight=FontWeight.Bold)
  Text(L("حرارة الماء فوق","Coolant above")+" ${tempAlert.toInt()}°C",fontSize=13.sp)
  Slider(tempAlert,{tempAlert=it},onValueChangeFinished={prefs.edit().putInt("tempAlert",tempAlert.toInt()).apply()},valueRange=90f..120f)
  Text(L("الدوران فوق","RPM above")+" ${rpmAlert.toInt()}",fontSize=13.sp)
  Slider(rpmAlert,{rpmAlert=it},onValueChangeFinished={prefs.edit().putInt("rpmAlert",rpmAlert.toInt()).apply()},valueRange=2500f..6500f)
 }
}
// NFC page: the reader is on the main ESP board.
@Composable private fun NfcPage(s:VehicleState)=Page{
 GlassCard{
  Row(verticalAlignment=Alignment.CenterVertically){Icon(Icons.Default.Nfc,null,Modifier.size(32.dp),tint=Cyan);Spacer(Modifier.width(10.dp));Text(L("بطاقة NFC","NFC card"),fontWeight=FontWeight.Bold,fontSize=18.sp)}
  Text(L("قارئ NFC موجود على لوحة البورد الرئيسية. قرّب البطاقة أو الهاتف من القارئ حتى يفتح أو يقفل.","The NFC reader is on the main board. Hold the card or phone near the reader to unlock or lock."),fontSize=13.sp,color=MaterialTheme.colorScheme.onSurface.copy(alpha=.65f))
  Text(if(s.online)L("البورد متصل","Board connected")else L("البورد غير متصل","Board disconnected"),fontSize=12.sp,color=if(s.online)Color(0xFF22C55E)else Color(0xFFF97316))
 }
}
@Composable internal fun Segments(items:List<String>,sel:Int,set:(Int)->Unit){
 val ink=MaterialTheme.colorScheme.onSurface
 Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(ink.copy(alpha=.07f)).padding(3.dp)){
  items.forEachIndexed{i,t->
   Box(Modifier.weight(1f).clip(RoundedCornerShape(11.dp)).background(if(i==sel)MaterialTheme.colorScheme.surface else Color.Transparent).clickable{set(i)}.padding(vertical=8.dp),contentAlignment=Alignment.Center){
    Text(t,fontSize=13.sp,fontWeight=if(i==sel)FontWeight.Bold else FontWeight.Medium,color=if(i==sel)ink else ink.copy(alpha=.6f),maxLines=1)
   }
  }
 }
}
@Composable internal fun Row2(label:String,value:String){
 Row(Modifier.fillMaxWidth().padding(vertical=3.dp),horizontalArrangement=Arrangement.SpaceBetween,verticalAlignment=Alignment.CenterVertically){
  Text(label,color=MaterialTheme.colorScheme.onSurface.copy(alpha=.6f),fontSize=14.sp)
  Spacer(Modifier.width(10.dp))
  Text(value,fontSize=13.sp,textAlign=androidx.compose.ui.text.style.TextAlign.End)
 }
}
@Composable internal fun SectionTitle(t:String,icon:ImageVector?=null){
 Row(verticalAlignment=Alignment.CenterVertically){if(icon!=null){Icon(icon,null,tint=Cyan,modifier=Modifier.size(20.dp));Spacer(Modifier.width(8.dp))};Text(t,fontWeight=FontWeight.Bold,style=MaterialTheme.typography.titleMedium)}
}
private fun fmtTime(t:Long)=java.text.SimpleDateFormat("d/M HH:mm",java.util.Locale.US).format(java.util.Date(t))
private fun fmtSpan(ms:Long):String{val m=ms/60000;return if(m>=60)"${m/60}h ${m%60}m" else "${m}m"}

// ---------------- Map (iPhone: الخريطة / الرحلات / التوقفات / الإحصائيات) ----------------
@Composable private fun MapPage(vm:JourneyViewModel,s:VehicleState){
 if(!OwnerEntry.mapsAllowed(s.ownerList,vm.phoneId)){
  Box(Modifier.fillMaxSize().padding(30.dp),contentAlignment=Alignment.Center){Text(L("المدير أوقف الخرائط لهذا الجهاز","The administrator turned maps off for this device"),fontWeight=FontWeight.Bold)}
  return
 }
 val ctx=LocalContext.current
 var section by rememberSaveable{mutableIntStateOf(0)}
 var follow by rememberSaveable{mutableStateOf(true)}
 var refresh by remember{mutableIntStateOf(0)}
 val pts=remember(JourneyHistory.revision.intValue,refresh){JourneyHistory.load(ctx)}
 val trips=remember(pts){JourneyHistory.trips(pts)}
 val stops=remember(trips){JourneyHistory.stops(trips)}
 var shownTrip by remember{mutableStateOf<HistTrip?>(null)}
 val savedCars by vm.cars.collectAsState()
 val onScreen by vm.selectedDeviceID.collectAsState()
 val others=remember(savedCars,onScreen,vm.otherCars.intValue){savedCars.filter{it.device!=onScreen}.mapNotNull{car->LastPos.load(ctx,car.device)?.let{Triple(car.name,it.first,it.second)}}}
 LaunchedEffect(Unit){if(others.isNotEmpty())follow=false}
 val (dot,stateText)=when{
  !s.online->Color.Gray to L("غير متصل","Offline")
  !s.rpmValid->Color.Gray to L("حالة المحرك غير معروفة","Engine state unknown")
  s.engineRunning->Color(0xFF22C55E) to L("المحرك يعمل","Engine running")
  else->Color(0xFFEAB308) to L("المحرك متوقف","Engine stopped")
 }
 val ink=MaterialTheme.colorScheme.onSurface
 Column(Modifier.fillMaxSize()){
  Row(Modifier.fillMaxWidth().background(MaterialTheme.colorScheme.surfaceVariant.copy(alpha=.5f)).padding(horizontal=16.dp,vertical=10.dp),verticalAlignment=Alignment.CenterVertically){
   Box(Modifier.size(11.dp).clip(CircleShape).background(dot));Spacer(Modifier.width(10.dp))
   Text(stateText,fontWeight=FontWeight.Bold,fontSize=14.sp,modifier=Modifier.weight(1f))
   if(s.online&&s.speedValid){Text("${s.speed} "+L("كم/س","km/h"),fontSize=14.sp);Spacer(Modifier.width(10.dp))}
   Icon(if(s.online&&s.gpsValid)Icons.Default.LocationOn else Icons.Default.LocationOff,null,tint=if(s.online&&s.gpsValid)Color(0xFF22C55E)else ink.copy(alpha=.45f))
  }
  Box(Modifier.padding(horizontal=10.dp,vertical=8.dp)){Segments(listOf(L("الخريطة","Map"),L("الرحلات","Trips"),L("التوقفات","Stops"),L("الإحصائيات","Statistics")),section){section=it;shownTrip=null;refresh++}}
  when(section){
   0->Column(Modifier.fillMaxSize()){
    val midnight=java.util.Calendar.getInstance().apply{set(java.util.Calendar.HOUR_OF_DAY,0);set(java.util.Calendar.MINUTE,0);set(java.util.Calendar.SECOND,0)}.timeInMillis
    val today=trips.filter{it.start.t>=midnight}
    Box(Modifier.padding(horizontal=12.dp)){BigStats(listOf(
     "${if(s.online&&s.speedValid)s.speed else 0}" to L("كم/س","km/h"),
     "%.1f ".format(java.util.Locale.US,today.sumOf{it.km})+L("كم","km") to L("اليوم","Today"),
     "${today.size}" to L("الرحلات","Trips"),
     fmtSpan(today.sumOf{it.end.t-it.start.t}) to L("وقت القيادة","Driving")))}
    Row(Modifier.fillMaxWidth().padding(horizontal=12.dp,vertical=4.dp),horizontalArrangement=Arrangement.spacedBy(10.dp)){
     Button({vm.send("unlock")},Modifier.weight(1f),enabled=s.online,colors=ButtonDefaults.buttonColors(containerColor=Color(0xFF22C55E))){Icon(Icons.Default.LockOpen,null);Spacer(Modifier.width(6.dp));Text(L("فتح","Unlock"))}
     Button({vm.send("lock")},Modifier.weight(1f),enabled=s.online,colors=ButtonDefaults.buttonColors(containerColor=Color(0xFF3B82F6))){Icon(Icons.Default.Lock,null);Spacer(Modifier.width(6.dp));Text(L("قفل","Lock"))}
    }
    Box(Modifier.fillMaxSize().padding(bottom=96.dp)){
     val live=s.online&&s.gpsValid
     val track=remember(shownTrip,trips){(shownTrip?.points?:trips.firstOrNull()?.points.orEmpty()).map{it.lat to it.lon}}
     // 2.4.278: search and a road route on the shared map.
     var searching by remember{mutableStateOf(false)}
     var destination by remember{mutableStateOf<MapPlace?>(null)}
     var route by remember{mutableStateOf<NavRoute?>(null)}
     var routedAt by remember{mutableLongStateOf(0L)}
     var me by remember{mutableStateOf<Pair<Double,Double>?>(null)}
     var meRequest by remember{mutableIntStateOf(0)}
     var driving by remember{mutableStateOf(false)}
     NavigationUpdates(driving){me=it}
     LaunchedEffect(Unit){while(true){me=phonePosition(ctx);kotlinx.coroutines.delay(4000)}}
     // Where the driver is: the phone, or the car without a phone position.
     val here=me?:if(live)s.latitude to s.longitude else null
     LaunchedEffect(destination,here){
      val to=destination?:return@LaunchedEffect
      val from=here?:return@LaunchedEffect
      val now=System.currentTimeMillis()
      val old=route
      // A new route after leaving the old one, at most every 30 seconds.
      if(old!=null&&(old.nearest(from.first,from.second).second<70||now-routedAt<30_000))return@LaunchedEffect
      routedAt=now
      PlaceService.route(ctx,from,to.lat to to.lon)?.let{NavigationVoice.reset();route=it}
     }
     // 2.4.283: says the turn ahead while driving.
     LaunchedEffect(driving,here,route){
      val to=destination?:return@LaunchedEffect
      val at=here?:return@LaunchedEffect
      if(!driving)return@LaunchedEffect
      if(JourneyHistory.meters(at.first,at.second,to.lat,to.lon)<40)NavigationVoice.say(ctx,"arrived",if(JourneyI18n.current=="ar")"وصلت" else "You have arrived")
      else route?.next(at.first,at.second)?.let{NavigationVoice.turn(ctx,it.first,it.second,it.third)}
     }
     JourneyLiveMap(s.latitude,s.longitude,live,follow,track,savedCars.firstOrNull{it.device==onScreen}?.name?:"Sayarti IQ",Modifier.fillMaxSize(),others,onUserMove={follow=false;driving=false},
      driver=if(driving)here else null,heading=if(driving)here?.let{route?.heading(it.first,it.second)}?:0.0 else 0.0,
      dark=MaterialTheme.colorScheme.background.luminance()<.5f,route=route?.points.orEmpty(),destination=destination,me=me,meRequest=meRequest)
     if(searching)PlaceSearchDialog(if(live)s.latitude to s.longitude else me,{searching=false}){place->searching=false;driving=false;destination=place;route=null;follow=false}
     Column(Modifier.align(Alignment.TopEnd).padding(12.dp),verticalArrangement=Arrangement.spacedBy(10.dp)){
      FilledTonalIconButton({searching=true}){Icon(Icons.Default.Search,L("بحث عن مكان","Search for a place"))}
      FilledTonalIconButton({driving=false;follow=false;me=phonePosition(ctx);meRequest++}){Icon(Icons.Default.PersonPinCircle,L("موقعي","My location"))}
     }
     destination?.let{NavigationCard(it,route,here,Modifier.align(Alignment.BottomCenter).padding(start=10.dp,end=10.dp,bottom=64.dp),
      driving,{on->driving=on;if(on)follow=false else NavigationVoice.reset()}){driving=false;NavigationVoice.reset();destination=null;route=null;follow=true}}
     Column(Modifier.align(Alignment.TopStart).padding(12.dp).clip(RoundedCornerShape(14.dp)).background(Color.Black.copy(alpha=.62f)).padding(10.dp)){
      Text(if(live)L("الموقع الحي","Live location")else L("بانتظار GPS","Waiting for GPS"),color=Color.White,fontWeight=FontWeight.Bold,fontSize=13.sp)
      if(live)Text("%.5f, %.5f".format(java.util.Locale.US,s.latitude,s.longitude),color=Color.White.copy(alpha=.8f),fontSize=11.sp)
     }
     FilledTonalButton({follow=!follow},Modifier.align(Alignment.BottomEnd).padding(12.dp)){
      Icon(if(follow)Icons.Default.MyLocation else Icons.Default.LocationSearching,null);Spacer(Modifier.width(6.dp));Text(if(follow)L("يتبع السيارة","Following")else L("تتبع السيارة","Follow car"),fontSize=12.sp)
     }
    }
   }
   1->Page{
    if(trips.isEmpty())GlassCard{SectionTitle(L("لا توجد رحلات بعد","No trips yet"),Icons.Default.Route);Text(L("الرحلات تجي من سجل السيارة نفسها، حتى لو التطبيق مسدود، وتنحفظ 7 أيام.","Trips come from the car's own record, also while the app was closed, and are kept for 7 days."),fontSize=12.sp,color=ink.copy(alpha=.6f))}
    trips.forEach{tr->GlassCard{
     Row(verticalAlignment=Alignment.CenterVertically){Icon(Icons.Default.Route,null,tint=Cyan);Spacer(Modifier.width(8.dp));Text(fmtTime(tr.start.t),fontWeight=FontWeight.Bold,modifier=Modifier.weight(1f));Text("%.1f ".format(java.util.Locale.US,tr.km)+L("كم","km"),color=Cyan,fontWeight=FontWeight.Bold)}
     Row2(L("المدة","Duration"),fmtSpan(tr.end.t-tr.start.t))
     Row2(L("نقاط المسار","Track points"),"${tr.points.size}")
     Row2(L("الكلفة التقريبية","Estimated cost"),CarCare.money(ctx,CarGuard.cost(tr)))
     OutlinedButton({shownTrip=tr;section=0;follow=false}){Text(L("عرض على الخريطة","Show on map"))}
    }}
   }
   2->Page{
    if(stops.isEmpty())GlassCard{SectionTitle(L("لا توجد توقفات بعد","No stops yet"),Icons.Default.LocalParking);Text(L("التوقف يتسجل إذا السيارة وكفت أكثر من 5 دقايق بين رحلتين.","A stop is recorded when the car is parked over 5 minutes between two trips."),fontSize=12.sp,color=ink.copy(alpha=.6f))}
    stops.forEach{st->GlassCard{
     Row(verticalAlignment=Alignment.CenterVertically){Icon(Icons.Default.LocalParking,null,tint=Color(0xFFEAB308));Spacer(Modifier.width(8.dp));Text(fmtTime(st.from),fontWeight=FontWeight.Bold,modifier=Modifier.weight(1f));Text(fmtSpan(st.to-st.from),color=Cyan,fontWeight=FontWeight.Bold)}
     Row2(L("الموقع","Location"),"%.5f, %.5f".format(java.util.Locale.US,st.at.lat,st.at.lon))
     val idle=CarCare.idleMillis(st.from,st.to)
     if(idle>=60_000){
      Row2(L("المحرك شغال","Engine on"),fmtSpan(idle))
      val used=CarCare.idleLiters(idle)
      if(used>0)Row2(L("كلفة الوكفة","Idling cost"),CarCare.money(ctx,used*CarCare.price))
     }
     OutlinedButton({runCatching{ctx.startActivity(Intent(Intent.ACTION_VIEW,Uri.parse("geo:${st.at.lat},${st.at.lon}?q=${st.at.lat},${st.at.lon}")))}}){Text(L("فتح بالخرائط","Open in Maps"))}
    }}
   }
   else->Page{
    GlassCard{
     SectionTitle(L("معلومات السيارة المباشرة","Live vehicle information"),Icons.Default.BarChart)
     Row2(L("سرعة CAN","CAN speed"),if(s.online&&s.speedValid)"${s.speed} "+L("كم/س","km/h")else L("غير متاحة","Unavailable"))
     Row2(L("حالة GPS","GPS status"),if(s.online&&s.gpsValid)L("متاح","Available")else L("غير متاح","Unavailable"))
     Row2(L("حالة المحرك","Engine state"),stateText)
     HorizontalDivider(color=ink.copy(alpha=.1f))
     Row2(L("رحلات الأسبوع","Trips this week"),"${trips.size}")
     Row2(L("المسافة المسجلة","Recorded distance"),"%.1f ".format(java.util.Locale.US,trips.sumOf{it.km})+L("كم","km"))
     Row2(L("نقاط GPS المسجلة","Recorded GPS points"),"${pts.size}")
     Text(L("المسافة المسجلة محلياً خلال أسبوع. التسجيل قد يتوقف عند إغلاق التطبيق.","Distance recorded locally over a week. Recording may stop when the app is closed."),fontSize=12.sp,color=ink.copy(alpha=.55f))
     OutlinedButton({JourneyHistory.clear(ctx);refresh++}){Text(L("مسح السجل","Clear history"))}
    }
   }
  }
 }
}

// ---------------- OBD (iPhone OBDStatusView) ----------------
@Composable private fun obdStatusText(raw:String)=when(raw){
 "waiting_for_saved_adapter","waiting"->L("بانتظار القطعة الأساسية","Waiting for primary adapter")
 "connecting_saved_adapter","connecting"->L("جاري الاتصال بـ KONNWEI","Connecting to KONNWEI")
 "initializing_elm327"->L("تهيئة ELM327","Initializing ELM327")
 "connecting_ecu"->L("الاتصال بكمبيوتر السيارة","Connecting to vehicle ECU")
 "reading_vin"->L("قراءة رقم الشاصي VIN","Reading VIN")
 "scanning_supported_pids"->L("فحص PIDs المدعومة","Scanning supported PIDs")
 "reading_standard_pids"->L("قراءة بيانات السيارة","Reading vehicle data")
 "reading_dtc_stored"->L("فحص الأخطاء المخزنة","Scanning stored codes")
 "reading_dtc_pending"->L("فحص الأخطاء المعلقة","Scanning pending codes")
 "reading_dtc_permanent"->L("فحص الأخطاء الدائمة","Scanning permanent codes")
 "dtc_scan_complete"->L("اكتمل فحص الأخطاء","Code scan complete")
 "adapter_not_found"->L("لم يتم العثور على القطعة","Adapter not found")
 "obd_waiting_reply"->L("بانتظار رد OBD","Waiting for OBD response")
 "waiting_for_can"->L("KONNWEI متصلة — بانتظار CAN","KONNWEI connected — Waiting for CAN")
 "probing_can"->L("فحص استيقاظ CAN","Checking CAN wake-up")
 "can_awake_reading_vin"->L("CAN اشتغل — قراءة VIN","CAN awake — Reading VIN")
 "obd_live"->L("متصل — قراءة مباشرة","Connected — Live readings")
 "dtc_scan_requested"->L("بدء فحص الأخطاء","Starting code scan")
 "obd_adapter_no_response_reconnecting","obd_no_response_reconnecting"->L("انقطع رد القطعة — إعادة اتصال","Adapter stopped responding — Reconnecting")
 else->raw.replace('_',' ')
}
@Composable private fun ignitionText(raw:String)=when(raw){
 "ENGINE_RUNNING"->L("المحرك شغال","Engine running")
 "IGN_ON"->L("IGN/ACC صاحي — المحرك طافي","IGN/ACC awake — Engine off")
 "OFF_OR_SLEEP"->L("طافي / CAN نايم","Off / CAN asleep")
 else->L("غير معروف","Unknown")
}
/** How many times a code is in the history. */
private fun timesSeen(history:String,code:String)=history.split(";").count{it.split("|").let{p->p.size>=4&&p[1]==code}}

/** One code that went away: "end|code|since|c or s". */
@Composable private fun FaultRow(entry:String,times:Int){
 val p=entry.split("|");if(p.size<4)return
 val ink=MaterialTheme.colorScheme.onSurface
 fun date(v:String)=v.toLongOrNull()?.takeIf{it>0}?.let{java.text.DateFormat.getDateTimeInstance(java.text.DateFormat.MEDIUM,java.text.DateFormat.SHORT).format(java.util.Date(it*1000))}
 val e=TroubleCodes.describe(English.current,p[1])
 Column(Modifier.padding(bottom=8.dp)){
  Text("${e.code} • ${e.title}",fontWeight=FontWeight.Bold,fontSize=13.sp)
  if(times>1)Text(L("تكرر $times مرات","$times times in the history"),fontSize=12.sp,fontWeight=FontWeight.Bold,color=Color(0xFFF97316))
  date(p[2])?.let{Text(L("ظهر","First seen")+" $it",fontSize=12.sp,color=ink.copy(alpha=.7f))}
  Text((if(p[3]=="c")L("انمسح","Cleared")else L("راح وحده","Went by itself"))+" "+date(p[0]).orEmpty(),fontSize=12.sp,color=if(p[3]=="c")ink.copy(alpha=.7f)else Color(0xFF22C55E))
 }
}

/** The date a code was first seen, from "P0365=epoch,…". */
private fun codeSeen(list:String,code:String):String?=list.split(",").firstOrNull{it.substringBefore("=")==code}
 ?.substringAfter("=")?.toLongOrNull()?.takeIf{it>0}
 ?.let{java.text.DateFormat.getDateTimeInstance(java.text.DateFormat.MEDIUM,java.text.DateFormat.SHORT).format(java.util.Date(it*1000))}

@Composable private fun Obd(vm:JourneyViewModel,s:VehicleState)=Page{
 val ink=MaterialTheme.colorScheme.onSurface
 var clearOk by remember{mutableStateOf(false)}
 var confirmClear by remember{mutableStateOf(false)}
 var msg by remember{mutableStateOf("")}
 val on=s.online
 HealthHero(s){msg=if(vm.send("obd_scan_dtc"))"ok_scan" else "fail"}
 CodeCards(s)
 if(s.dtcSince.isNotBlank())GlassCard{
  s.dtcSince.split(",").forEach{item->val c=item.substringBefore("=")
   codeSeen(s.dtcSince,c)?.let{Row2(c,L("موجود من","Since")+" $it")}
   timesSeen(s.dtcHist,c).takeIf{it>0}?.let{Text(L("رجع! مسجل قبل $it مرة","Back again: $it earlier in the history"),fontSize=12.sp,fontWeight=FontWeight.Bold,color=Color(0xFFF97316))}}
 }
 WorkshopReportButton(s)
 GlassCard{
  s.dtcAuto?.let{auto->
   Row(verticalAlignment=Alignment.CenterVertically){Switch(auto,{msg=if(vm.send("obd_dtc_auto",JSONObject().put("dtcAutoClear",it)))"" else "fail"});Spacer(Modifier.width(8.dp));Text(L("امسح الأخطاء وحدها من تنطفي السيارة","Clear codes by themselves when the engine stops"),fontSize=12.sp)}
   Text(L("قبل المسح تنحفظ الأكواد هنا ويوصلك إشعار.","The codes are recorded here first and you get a notification."),fontSize=12.sp,color=ink.copy(alpha=.6f))
  }
  Folded(L("المسح اليدوي","Clear by hand")){
  Row(verticalAlignment=Alignment.CenterVertically){Checkbox(clearOk,{clearOk=it});Text(L("أفهم أن المسح قد يطفي اللمبة مؤقتاً","I understand clearing may temporarily turn off the warning lamp"),fontSize=12.sp)}
  Button({confirmClear=true},enabled=on&&s.rpmValid&&!s.engineRunning&&clearOk&&!s.obdClearing,colors=ButtonDefaults.buttonColors(containerColor=Color(0xFFEF4444))){
   Text(if(s.obdClearing)L("جاري مسح الأخطاء…","Clearing trouble codes…")else L("مسح أخطاء السيارة","Clear vehicle trouble codes"))
  }
  if(s.engineRunning)Text(L("أطفئ المحرك أولاً؛ المسح مقفول أثناء التشغيل.","Stop the engine first. Clearing is blocked while running."),fontSize=12.sp,color=Color(0xFFF97316))
  }
  if(msg.isNotEmpty())Text(when(msg){
   "ok_fuel"->L("انحفظت نقطة البانزين.","Fuel point saved.")
   "ok_sweep"->L("بدأ البحث (40 ثانية). بعدها اسحب التشخيص.","Sweep started (40 s). Then pull diagnostics.")
   "ok_scan"->L("بدأ فحص أخطاء OBD.","OBD trouble code scan started.")
   "ok_clear"->L("أُرسل طلب المسح؛ سيتم فحص الأكواد من جديد.","Clear request sent. Codes will be scanned again.")
   else->L("تعذر الإرسال؛ تأكد من الاتصال.","Could not send; check the connection.")
  },fontSize=12.sp,color=Cyan)
 }
 GlassCard{
  Row2(L("البانزين","Fuel"),if(s.fuelValid)"${s.fuel}% · ${(s.fuel/100.0*CarCare.tankLiters).toInt()} L" else L("ينقرا أول ما يشتغل المحرك","Read once the engine runs"))
  Row2(L("البطارية","Battery"),if(s.battery>0)"%.1f V".format(java.util.Locale.US,s.battery)else "—")
  Row2(L("قطعة OBD","OBD adapter"),if(on&&s.obdConnected)L("متصلة","Connected")else L("بانتظار الاتصال","Waiting"))
 }
 GlassCard{
  Folded(L("سجل الأخطاء","Fault history")){
   if(s.dtcHist.isNotBlank())s.dtcHist.split(";").forEach{FaultRow(it,timesSeen(s.dtcHist,it.split("|").getOrNull(1).orEmpty()))}
   else{
   if(s.dtcLog.isBlank())Text(L("ماكو سجل","Nothing yet"),fontSize=12.sp,color=ink.copy(alpha=.6f))
  // 2.4.244: what was cleared, newest first ("epoch|stored|pending;...").
  s.dtcLog.split(";").forEach{entry->val p=entry.split("|");if(p.size>=3){
   val at=p[0].toLongOrNull()?.takeIf{it>0}?.let{java.text.DateFormat.getDateTimeInstance(java.text.DateFormat.MEDIUM,java.text.DateFormat.SHORT).format(java.util.Date(it*1000))}.orEmpty()
   Text(L("انمسحت","Cleared")+" $at",fontWeight=FontWeight.Bold,fontSize=13.sp)
   (p[1].codes()+p[2].codes()).distinct().forEach{c->val e=TroubleCodes.describe(English.current,c);Text("${e.code} • ${e.title}",fontSize=12.sp,color=ink.copy(alpha=.8f))
    p.getOrNull(3)?.let{codeSeen(it,c)}?.let{Text(L("ظهر","First seen")+" $it",fontSize=11.sp,color=ink.copy(alpha=.55f))}}
  }}
   }
  }
 }
 GlassCard{
  Folded(L("تفاصيل فنية","Technical details")){
 Text(L("البورد يرسل طلبات OBD القياسية للقراءة فقط عبر BLE؛ أوامر التحكم غير مستخدمة، ومسح الأخطاء لا يتم إلا بتأكيدك.","The board sends standard read-only OBD requests over BLE. Control commands are not used. Clearing codes requires your confirmation."),fontSize=12.sp,color=ink.copy(alpha=.6f))
 GlassCard{
  Row2(L("الحالة","Status"),if(on)obdStatusText(s.obdStatus)else "—")
  Row2(L("الردود بالثانية","Responses per second"),"${s.obdRate}")
  Row2(L("فحص PIDs","PID scan"),if(s.obdScanDone)L("اكتمل: ${s.obdSupported} مدعوم","Complete: ${s.obdSupported} supported")else "${s.obdProgress}% — ${s.obdScanned}/${s.obdSupported}")
  Row2(L("PID الحالي","Current PID"),s.obdPid.ifBlank{"—"})
  Row2(L("مجموع الردود","Total responses"),"${s.obdTotal}")
  Row2(L("صلاحية المحرك","Engine reading"),if(on&&s.rpmValid)L("صالحة","Valid")else L("غير متاحة","Unavailable"))
  Row2(L("الأبواب","Doors"),if(on&&s.doorsValid)(if(s.doorsOpen)L("مفتوحة","Open")else L("مغلقة","Closed"))else "—")
  Row2(L("الإضاءة","Lights"),if(on&&s.lightsValid)(if(s.headlightsOn)"ON" else "OFF")else "—")
  Row2(L("الإشارات","Turn signals"),if(on&&s.turnsValid)"L:${if(s.leftSignal)1 else 0} R:${if(s.rightSignal)1 else 0}" else "—")
  if(s.diagnostics.isNotBlank())Text(s.diagnostics,fontFamily=androidx.compose.ui.text.font.FontFamily.Monospace,fontSize=11.sp,color=ink.copy(alpha=.7f))
  Row2("RPM",if(on&&s.rpmValid)"${s.rpm}" else "—")
  Row2(L("الكير","Gear"),if(on&&s.gearValid)s.gear else "—")
  Row2(L("السرعة","Speed"),if(on&&s.speedValid)"${s.speed} km/h" else "—")
  Row2(L("فولت البطارية","Battery voltage"),if(s.battery>0)"%.2f V".format(java.util.Locale.US,s.battery)else "—")
  Row2(L("حالة السويتش / ACC","Ignition / ACC status"),ignitionText(s.ignitionState))
  Row2(L("حالة CAN","CAN status"),if(s.canAwake)L("صاحي","Awake")else L("نايم / بانتظار الاستيقاظ","Asleep / Waiting to wake"))
  Row2(L("آخر رد","Last response"),s.obdLastReply.ifBlank{"—"})
 }
 GlassCard{
  SectionTitle(L("قطعة OBD المعتمدة","Assigned OBD adapter"),Icons.Default.Bluetooth)
  Text(L("يتصل البورد مباشرة بقطعة KONNWEI المحفوظة تلقائياً، بدون بحث أو اختيار من التطبيق.","The board automatically connects to its saved KONNWEI adapter. No app-side scanning or selection."),fontSize=12.sp,color=ink.copy(alpha=.6f))
  Row2(L("القطعة","Adapter"),s.obdAdapterName.ifBlank{"KONNWEI"})
  Row2(L("الاتصال","Connection"),if(on&&s.obdConnected)L("متصل","Connected")else L("بانتظار الاتصال التلقائي","Waiting for automatic connection"))
 }
 GlassCard{
  SectionTitle(L("البانزين","Fuel"),Icons.Default.LocalGasStation)
  Row2(L("القراءة الخام","Raw reading"),s.fuelRaw?.toString()?:"—")
  Row2(L("النسبة","Level"),if(s.fuelValid)"${s.fuel}%" else L("تحتاج معايرة النص أو الممتلئ","Needs the half or full point"))
  Text(L("الفارغ مسجّل (63). عبّي للنص واضغط «نص الخزان الآن»، وبعدين عبّي فول واضغط «الخزان ممتلئ الآن». السيارة لازم تكون شغالة والقراءة الخام ظاهرة.","Empty is recorded (63). Fill to half and tap “Half tank now”, then fill up and tap “Tank is full now”. The car must be on with the raw reading showing."),fontSize=12.sp,color=ink.copy(alpha=.6f))
  val canCal=on&&s.fuelRaw!=null
  fun cal(p:String){msg=if(vm.send("fuel_calibrate",JSONObject().put("fuelPoint",p)))"ok_fuel" else "fail"}
  Row(horizontalArrangement=Arrangement.spacedBy(8.dp)){
   Button({cal("half")},Modifier.weight(1f),enabled=canCal){Text(L("نص الخزان الآن","Half tank now"),fontSize=12.sp)}
   Button({cal("full")},Modifier.weight(1f),enabled=canCal){Text(L("الخزان ممتلئ الآن","Tank is full now"),fontSize=12.sp)}
  }
  OutlinedButton({cal("empty")},enabled=canCal){Text(L("الخزان فارغ الآن","Tank is empty now"),fontSize=12.sp)}
  HorizontalDivider(color=ink.copy(alpha=.1f))
  Text(L("البحث بكل رسائل CAN ياخذ حوالي 7 دقايق.","The full CAN sweep takes about 7 minutes."),fontSize=12.sp,color=ink.copy(alpha=.6f))
  OutlinedButton({msg=if(vm.send("can_sniff"))"ok_sweep" else "fail"},enabled=on&&s.obdConnected){Icon(Icons.Default.Search,null);Spacer(Modifier.width(6.dp));Text(L("بحث بكل رسائل CAN","Sweep all CAN messages"))}
 }
  }
 }
 Spacer(Modifier.height(90.dp))
 if(confirmClear)AlertDialog({confirmClear=false},title={Text(L("تأكيد مسح الأعطال","Confirm clearing codes"))},text={Text(L("يمسح رموز الأعطال وقد يصفر جاهزية فحص الانبعاثات.","Clears trouble codes and may reset emissions readiness."))},
  confirmButton={TextButton({confirmClear=false;msg=if(vm.send("obd_clear_dtc",JSONObject().put("obdClearConfirmed",true)))"ok_clear" else "fail"}){Text(L("مسح","Clear"))}},
  dismissButton={TextButton({confirmClear=false}){Text(L("إلغاء","Cancel"))}})
}

// ---------------- Keyless settings (iPhone KeylessEntrySettingsView) ----------------
@Composable private fun KeylessSettings(vm:JourneyViewModel,s:VehicleState)=GlassCard{
 val ctx=LocalContext.current
 val p=remember{ctx.getSharedPreferences("journey.keyless",android.content.Context.MODE_PRIVATE)}
 var enabled by remember{mutableStateOf(p.getBoolean("enabled",false))}
 var unlockD by remember{mutableFloatStateOf(p.getFloat("unlock",1.5f))}
 var lockD by remember{mutableFloatStateOf(p.getFloat("lock",4f))}
 var hold by remember{mutableFloatStateOf(p.getFloat("hold",3f))}
 var delay by remember{mutableFloatStateOf(p.getFloat("delay",20f))}
 var keepRemote by remember{mutableStateOf(p.getBoolean("keepRemote",true))}
 var result by remember{mutableStateOf<Boolean?>(null)}
 val ink=MaterialTheme.colorScheme.onSurface
 val effLock=maxOf(lockD,unlockD+1.5f)
 SectionTitle(L("الدخول الذكي","Smart entry"),Icons.Default.Key)
 Row(Modifier.fillMaxWidth(),Arrangement.SpaceBetween,Alignment.CenterVertically){Text(L("تفعيل الدخول الذكي","Enable smart entry"),modifier=Modifier.weight(1f));Switch(enabled,{enabled=it;result=null})}
 Text(L("عند الاتصال الآمن بالبورد: يفتح عند الاقتراب ويقفل بعد الابتعاد. القرار داخل البورد حتى لو التطبيق مسدود.","With a secure board connection it unlocks when you approach and locks after you leave. The board decides, even with the app closed."),fontSize=12.sp,color=ink.copy(alpha=.6f))
 @Composable fun slider(title:String,v:Float,range:ClosedFloatingPointRange<Float>,steps:Int,suffix:String,tint:Color,set:(Float)->Unit){
  Row(Modifier.fillMaxWidth(),Arrangement.SpaceBetween){Text(title,fontSize=14.sp);Text((if(suffix==L(" م"," m"))"%.1f" else "%.0f").format(java.util.Locale.US,v)+suffix,color=tint,fontWeight=FontWeight.Bold)}
  Slider(v,{set(it);result=null},valueRange=range,steps=steps,colors=SliderDefaults.colors(thumbColor=tint,activeTrackColor=tint))
 }
 Text(L("مسافات تقريبية","Approximate distances"),fontWeight=FontWeight.Bold,fontSize=13.sp,color=Cyan)
 slider(L("مسافة الفتح","Unlock distance"),unlockD,0.5f..3f,4,L(" م"," m"),Color(0xFF22C55E)){unlockD=it}
 slider(L("مسافة القفل","Lock distance"),lockD,2f..8f,11,L(" م"," m"),Color(0xFFF97316)){lockD=it}
 Text(L("القفل مضبوط على %.1f م أو أكثر حتى لا يفتح ويقفل بسرعة.","Lock is set to %.1f m or more so it does not flip quickly.").format(java.util.Locale.US,effLock),fontSize=12.sp,color=ink.copy(alpha=.6f))
 Text(L("ثبات الإشارة","Signal stability"),fontWeight=FontWeight.Bold,fontSize=13.sp,color=Cyan)
 slider(L("تثبيت القرب قبل الفتح","Confirm proximity before unlock"),hold,2f..8f,5,L(" ث"," s"),Cyan){hold=it}
 slider(L("تأخير القفل بعد الابتعاد","Lock delay after departure"),delay,5f..45f,7,L(" ث"," s"),Cyan){delay=it}
 Text(L("ريموت السيارة الاحتياطي","Spare vehicle remote"),fontWeight=FontWeight.Bold,fontSize=13.sp,color=Cyan)
 Row(Modifier.fillMaxWidth(),Arrangement.SpaceBetween,Alignment.CenterVertically){Text(L("يبقى الريموت مفعّل أثناء وجود الهاتف","Keep remote powered while the phone is nearby"),modifier=Modifier.weight(1f),fontSize=14.sp);Switch(keepRemote,{keepRemote=it;result=null})}
 Text(L("المسافة تقديرية لأن BLE تقيس قوة الإشارة، وتتأثر بالجدران ومكان الهاتف.","Distance is an estimate: BLE measures signal strength, which walls and phone position affect."),fontSize=12.sp,color=ink.copy(alpha=.6f))
 Button({
  p.edit().putBoolean("enabled",enabled).putFloat("unlock",unlockD).putFloat("lock",effLock).putFloat("hold",hold).putFloat("delay",delay).putBoolean("keepRemote",keepRemote).apply()
  lockD=effLock
  result=vm.send("keyless_config",JSONObject().put("keyless",JSONObject().put("enabled",enabled).put("unlockDistanceMeters",unlockD.toDouble()).put("lockDistanceMeters",effLock.toDouble())
   .put("unlockHoldSeconds",hold.toInt()).put("lockDelaySeconds",delay.toInt()).put("keepRemotePoweredWhilePresent",keepRemote).put("remoteWakeDelaySeconds",1).put("remotePowerOffDelaySeconds",2)))
 },enabled=s.online){Text(L("حفظ وإرسال","Save and send"))}
 if(result==true)Text(L("انرسلت الإعدادات للبورد.","Settings sent to the board."),fontSize=12.sp,color=Color(0xFF22C55E))
 if(result==false)Text(L("ما انرسلت؛ تأكد من الاتصال.","Not sent; check the connection."),fontSize=12.sp,color=Color(0xFFF97316))
}

// ---------------- About (iPhone JourneyAppInfoView) ----------------
@Composable private fun About(s:VehicleState)=Page{
 val ctx=LocalContext.current
 val ink=MaterialTheme.colorScheme.onSurface
 Column(Modifier.fillMaxWidth().padding(top=12.dp),horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.spacedBy(8.dp)){
  androidx.compose.foundation.Image(androidx.compose.ui.res.painterResource(R.drawable.about_logo),null,Modifier.size(150.dp))
  Text(L("سيارتي العراق","SAYARTI IQ"),fontWeight=FontWeight.Black,fontSize=30.sp,letterSpacing=if(English.current)4.sp else 0.sp)
  Text(L("نظام التحكم والتشخيص الذكي للسيارة","Smart vehicle control and diagnostics"),fontSize=14.sp,color=ink.copy(alpha=.62f))
 }
 GlassCard{
  Text(L("عن البرنامج","About the app"),fontSize=12.sp,fontWeight=FontWeight.Bold,color=Cyan)
  Text(L("سيارتي العراق أول برنامج من نوعه في العراق والعالم يجمع التحكم بالسيارة ومتابعتها وتشخيص أعطالها في مكان واحد، ويعمل على سيارتك الحالية بإضافة قطعة ذكية صغيرة. من تلفونك تعرف حالة سيارتك وتتحكم بها، قريب منها أو بعيد عنها.","Sayarti IQ is the first app of its kind in Iraq and the world to bring vehicle control, monitoring and diagnostics together in one place, working with the car you already own through a small smart module. From your phone you can see how your car is and control it, near or far."),fontSize=14.sp)
  Text(L("الميزات","Features"),fontWeight=FontWeight.Bold,fontSize=14.sp)
  listOf(L("قفل وفتح وتشغيل عن بعد وإنذار","Remote lock, unlock, start and alarm"),L("الدخول الذكي بقرب التلفون و NFC","Keyless entry by phone proximity and NFC"),L("موقع السيارة على الخريطة وسجل الرحلات","Car location on the map and trip history"),L("قراءة أعطال السيارة وشرحها","Fault codes read and explained"),L("البانزين والحرارة والبطارية وضغط التايرات حسب ما تدعمه السيارة","Fuel, temperatures, battery and tyre pressure, as your car supports them"),L("إشعارات وتنبيهات فورية","Instant notifications and alerts")).forEach{Text("✓ $it",fontSize=12.sp)}
 }
 GlassCard{
  Row(verticalAlignment=Alignment.CenterVertically){Icon(Icons.Default.Brush,null,tint=Cyan,modifier=Modifier.size(16.dp));Spacer(Modifier.width(6.dp));Text(L("تصميم وتطوير","Design and development"),fontSize=12.sp,fontWeight=FontWeight.Bold,color=Cyan)}
  Text(L("مهند الربيعي","Mohaned Al-Rubaie"),fontWeight=FontWeight.Bold,style=MaterialTheme.typography.titleLarge)
  Text(L("مطور عراقي من البصرة، صمم البرنامج وقطعته الإلكترونية وطورهما بنفسه، من فكرة لسيارته الشخصية إلى نظام يخدم كل صاحب سيارة.","An Iraqi developer from Basra who designed and built both the app and its electronics, taking an idea for a personal car to a system for every car owner."),fontSize=12.sp,color=ink.copy(alpha=.62f))
 }
 GlassCard{
  @Composable fun link(title:String,value:String,icon:ImageVector,url:String){
   Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).clickable{runCatching{ctx.startActivity(Intent(Intent.ACTION_VIEW,Uri.parse(url)))}}.padding(8.dp),verticalAlignment=Alignment.CenterVertically){
    Icon(icon,null,tint=Cyan,modifier=Modifier.size(24.dp));Spacer(Modifier.width(12.dp))
    Column(Modifier.weight(1f)){Text(title,fontSize=12.sp,color=ink.copy(alpha=.52f));Text(value,fontSize=14.sp,fontWeight=FontWeight.SemiBold)}
    Icon(Icons.Default.OpenInNew,null,tint=ink.copy(alpha=.42f),modifier=Modifier.size(18.dp))
   }
  }
  link(L("البريد الإلكتروني","Email"),"mohaned_baqi@yahoo.com",Icons.Default.Email,"mailto:mohaned_baqi@yahoo.com")
  link(L("اتصال","Call"),"07811119127",Icons.Default.Phone,"tel:07811119127")
  link("WhatsApp","07811119127",Icons.Default.Chat,"https://wa.me/9647811119127")
  link("Instagram","@h0k38",Icons.Default.PhotoCamera,"https://instagram.com/h0k38")
 }
 GlassCard{
  Text(L("شنو الجديد","What's new"),fontWeight=FontWeight.Bold,color=Cyan)
  listOf(L("ثيم دوج وثيمات جديدة بصفحة صور","The Dodge theme and new themes on a picture page"),
   L("تنبيهات وخريطة كل السيارات","Alerts and a map for every car"),
   L("السنوية وتقرير المصلّح وكلفة المشوار","Car papers, mechanic report and trip cost"),
   L("وضع الصف وتنبيه البطارية الضعيفة","Valet mode and weak battery alert")).forEach{Text("• $it",fontSize=13.sp)}
 }
 AboutContent(s)
 Text("© 2026 Sayarti IQ • Designed by Mohaned Al‑Rubaie",fontSize=11.sp,color=ink.copy(alpha=.38f),modifier=Modifier.fillMaxWidth(),textAlign=androidx.compose.ui.text.style.TextAlign.Center)
 Spacer(Modifier.height(90.dp))
}

@Composable private fun Field(label:String,value:String,on:(String)->Unit)=OutlinedTextField(value,on,label={Text(label)},modifier=Modifier.fillMaxWidth(),singleLine=true)
@Composable private fun SecretField(label:String,value:String,on:(String)->Unit)=OutlinedTextField(value,on,label={Text(label)},modifier=Modifier.fillMaxWidth(),singleLine=true,visualTransformation=PasswordVisualTransformation())
@Composable private fun Settings(vm:JourneyViewModel,s:VehicleState)=Page{
 var group by rememberSaveable{mutableStateOf("")}
 var search by remember{mutableStateOf("")}
 CarsCard(vm)
 if(group.isEmpty()){
  OutlinedTextField(search,{search=it},label={Text(L("دوّر بالإعدادات","Search settings"))},modifier=Modifier.fillMaxWidth(),singleLine=true)
  val groups=listOf(
   Triple("look",L("الشكل واللغة","Look and language"),"ثيم مظهر خط لغة خلفية ويدجت theme language widget"),
   Triple("car",L("السيارة والقراءات","Vehicle and readings"),"سرعة حرارة وحدة فولت نسخة احتياطية speed temperature backup keyless"),
   Triple("alerts",L("التنبيهات","Alerts"),"اشعارات إشعارات تنبيه محرك قفل سرقة تقرير notifications theft valet"),
   Triple("board",L("القطعة والاتصال","Module and connection"),"شريحة انترنت إنترنت سيرفر تحديث APN SIM PIN MQTT cellular server update"))
  groups.filter{search.isBlank()||(it.second+" "+it.third).contains(search.trim(),ignoreCase=true)}.forEach{(key,title,_)->
   OutlinedButton({group=key;search=""},Modifier.fillMaxWidth()){Text(title,Modifier.weight(1f));Icon(Icons.Default.ExpandMore,null)}
  }
 }else TextButton({group=""}){Text(L("‹ كل الإعدادات","‹ All settings"))}
 if(group=="look")ThemeCard()
 if(group=="alerts"){
  AlertsCard(vm,s)
  val watched by vm.selectedDeviceID.collectAsState()
  CarGuardCard(watched)
 }
 val language by vm.language.collectAsState();val dark by vm.dark.collectAsState()
 val demo by vm.demoEnabled.collectAsState()
 val lockStatus by vm.lockStatusEnabled.collectAsState()
 if(group=="look"){
 CardX(L("الويدجت وشاشة القفل","Widgets and Lock Screen")){
  Text(L("أضف Sayarti IQ أو Sayarti IQ Large من قائمة ويدجت الشاشة الرئيسية. أوامر السيارة تفتح التطبيق للتحقق منها.","Add Sayarti IQ or Sayarti IQ Large from the home screen widget gallery. Car controls open the app for confirmation."),style=MaterialTheme.typography.bodySmall)
  Row(Modifier.fillMaxWidth(),Arrangement.SpaceBetween,Alignment.CenterVertically){
   Text(L("حالة السيارة بإشعار شاشة القفل","Vehicle status notification on Lock Screen"),modifier=Modifier.weight(1f))
   Switch(lockStatus,{vm.setLockStatusEnabled(it)})
  }
  Text(L("أندرويد يحدد شكل وحجم الإشعار على شاشة القفل، ولا يعرض قراءة حيّة إذا توقف التطبيق عن استقبالها.","Android controls the lock-screen notification size. It does not show fresh readings after the app stops receiving them."),style=MaterialTheme.typography.bodySmall,color=MaterialTheme.colorScheme.onSurfaceVariant)
 }
 CardX(L("واجهة التطبيق","Appearance")){
  LanguagePicker(language){vm.setLanguage(it)}
  Row(Modifier.fillMaxWidth(),Arrangement.SpaceBetween,Alignment.CenterVertically){Text(L("الوضع الداكن","Dark mode"));Switch(dark,{vm.setDark(it)})}
  }
 }
 if(group=="car"){
 KeylessSettings(vm,s)
 CareSettingsCard()
 }
 if(group=="board"){
 OwnerCard(vm,s)
 GlassCard{
  Text(L("الربط بالبورد","Board connection"),color=MaterialTheme.colorScheme.primary,fontWeight=FontWeight.Bold,style=MaterialTheme.typography.titleMedium)
  Text(L("التحكم عبر البلوتوث محلياً، والإنترنت عبر شريحة البورد.","Local control over Bluetooth; internet through the board SIM."),fontSize=12.sp,color=MaterialTheme.colorScheme.onSurface.copy(alpha=.6f))
  var showSearch by remember{mutableStateOf(false)}
  Row(horizontalArrangement=Arrangement.spacedBy(8.dp)){
   Button({showSearch=true}){Text(L("بحث عن الأجهزة","Search devices"))}
   OutlinedButton({vm.connect()}){Text(L("إعادة ربط","Reconnect"))}
  }
  if(showSearch)DeviceSearchDialog(vm,s){showSearch=false}
  Text(L("معرّف هذا الهاتف: ","This phone ID: ")+vm.phoneId.take(8)+"…",fontSize=12.sp,color=MaterialTheme.colorScheme.onSurface.copy(alpha=.6f))
 }
 MqttSettings(vm,s)
 EspHealth(vm,s)
 CellularSettings(vm,s)
 OtaSettings(vm,s)
 }
 if(group.isEmpty())AboutContent(s)
 Spacer(Modifier.height(90.dp))
}
/** 152: like the iPhone "Devices" page: search, see signal, pick one. */
@Composable private fun DeviceSearchDialog(vm:JourneyViewModel,s:VehicleState,onClose:()->Unit){
 var found by remember{mutableStateOf<List<JourneyBleManager.Found>>(emptyList())}
 var scanning by remember{mutableStateOf(true)}
 var round by remember{mutableIntStateOf(0)}
 DisposableEffect(round){scanning=true;vm.startDiscovery{found=it};onDispose{vm.stopDiscovery()}}
 LaunchedEffect(round){kotlinx.coroutines.delay(30000);scanning=false}
 androidx.compose.material3.AlertDialog(onDismissRequest=onClose,
  title={Text(L("الأجهزة","Devices"))},
  text={Column(verticalArrangement=Arrangement.spacedBy(8.dp)){
   Text(L("إضافة من البلوتوث","Add via Bluetooth"),color=MaterialTheme.colorScheme.primary,fontWeight=FontWeight.Bold)
   val problem=remember(round){vm.searchProblem()}
   val ctx=androidx.compose.ui.platform.LocalContext.current
   if(problem!=null){
    Text(when(problem){
     "PERMISSION"->L("التطبيق ما عنده صلاحية البلوتوث (الأجهزة القريبة).","The app has no Bluetooth (Nearby devices) permission.")
     "BLE_OFF"->L("البلوتوث طافي. شغّله وارجع ابحث.","Bluetooth is off. Turn it on and search again.")
     "LOCATION_OFF"->L("هذا الأندرويد يحتاج الموقع شغّال حتى يبحث بالبلوتوث.","This Android needs Location on to search Bluetooth.")
     else->L("هذا الجهاز ما بيه بلوتوث.","This device has no Bluetooth.")},color=Color(0xFFFF9C51))
    if(problem=="PERMISSION")Row(horizontalArrangement=Arrangement.spacedBy(8.dp)){
     Button({vm.requestBlePermission()}){Text(L("طلب الصلاحية","Grant permission"))}
     OutlinedButton({ctx.startActivity(android.content.Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS,android.net.Uri.parse("package:"+ctx.packageName)).addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK))}){Text(L("إعدادات التطبيق","App settings"))}
    }
   }
   if(found.isEmpty()&&problem==null)Row(verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(10.dp)){
    if(scanning)CircularProgressIndicator(Modifier.size(18.dp),strokeWidth=2.dp)
    Text(if(scanning)L("جاري البحث عن البوردات…","Searching for boards…")else L("ما لكيت أجهزة. اضغط بحث مرة ثانية","No boards found. Tap Search again"),color=MaterialTheme.colorScheme.onSurfaceVariant)
   }
   found.forEach{d->
    Surface(onClick={vm.connectTo(d.address);onClose()},shape=RoundedCornerShape(14.dp),color=MaterialTheme.colorScheme.surfaceVariant.copy(alpha=.5f)){
     Row(Modifier.fillMaxWidth().padding(12.dp),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(10.dp)){
      Icon(Icons.Default.Bluetooth,null,tint=MaterialTheme.colorScheme.primary)
      Column(Modifier.weight(1f)){
       Text(d.name,fontWeight=FontWeight.SemiBold)
       Text(if(d.rssi==0)L("متصل بهذا الهاتف / محفوظ","Linked to this phone / saved")+" · "+d.address else "${d.rssi} dBm · ${d.address}",fontSize=12.sp,color=MaterialTheme.colorScheme.onSurfaceVariant)
      }
      Icon(Icons.Default.AddCircle,null,tint=MaterialTheme.colorScheme.primary)
     }
    }
   }
   if(scanning&&found.isNotEmpty())LinearProgressIndicator(Modifier.fillMaxWidth())
  }},
  confirmButton={TextButton({round++}){Text(L("بحث بالبلوتوث","Search Bluetooth"))}},
  dismissButton={TextButton(onClose){Text(L("تم","Done"))}})
}
@Composable private fun EspHealth(vm:JourneyViewModel,s:VehicleState)=CardX(L("صحة البورد","Board health")){
 InfoRow(L("فيرموير البورد","Board firmware"),if(s.online)s.firmwareVersion.ifBlank{"—"}else "—")
 val fresh=s.online && s.espTemperature!=null
 InfoRow(L("حرارة شريحة البورد","Board chip temperature"),if(fresh)"%.1f °C".format(java.util.Locale.US,s.espTemperature)else "—")
 InfoRow(L("بطارية البورد","Board battery"),if(s.online&&s.espBatteryPercent!=null)"%.0f%% · %.2f V".format(java.util.Locale.US,s.espBatteryPercent,s.espBatteryVoltage)else L("غير متاحة — تحتاج حساس بطارية","Unavailable — battery gauge required"))
 val diagnosis=when{!fresh->L("بانتظار قراءة حرارة فعلية","Waiting for a live temperature reading");s.espThermalLevel>=2->L("حرارة مرتفعة جداً؛ افحص التهوية والتغذية","Very high temperature; check ventilation and power");s.espThermalLevel==1->L("حرارة مرتفعة؛ افحص التهوية","High temperature; check ventilation");else->L("الحرارة دون حد التنبيه","Temperature below warning threshold")}
 Text(diagnosis,color=if(fresh&&s.espThermalLevel>0)Color(0xFFFF9C51)else MaterialTheme.colorScheme.onSurfaceVariant)
 var warning by rememberSaveable{mutableFloatStateOf(50f)}
 var dirty by rememberSaveable{mutableStateOf(false)}
 var pending by remember{mutableStateOf<Int?>(null)}
 var saveState by remember{mutableIntStateOf(0)}
 LaunchedEffect(s.espTempWarningC,s.lastHealth){
  val saved=s.espTempWarningC
  if(saved!=null){
   if(pending==saved){pending=null;dirty=false;saveState=2}
   if(!dirty&&pending==null)warning=saved.toFloat()
  }
 }
 LaunchedEffect(pending){if(pending!=null){kotlinx.coroutines.delay(10000);if(pending!=null){pending=null;saveState=3}}}
 InfoRow(L("حد التنبيه المحفوظ","Saved warning threshold"),s.espTempWarningC?.let{"$it °C"}?:L("بانتظار البورد v12.78","Waiting for the board v12.78"))
 InfoRow(L("بداية تنبيه الحرارة","Temperature warning starts at"),"${warning.toInt()} °C")
 Slider(value=warning,onValueChange={warning=it;dirty=true;saveState=0},valueRange=35f..75f,steps=39,enabled=s.online&&s.espTempWarningC!=null&&pending==null)
 Button({
  val target=warning.toInt()
  if(vm.send("esp_settings",JSONObject().put("espSettings",JSONObject().put("espTempWarningC",target)))){pending=target;saveState=1}else saveState=3
 },enabled=s.online&&s.espTempWarningC!=null&&pending==null&&warning.toInt()!=s.espTempWarningC){Text(L("حفظ حد التنبيه على البورد","Save warning threshold to the board"))}
 when(saveState){
  1->Text(L("تم الإرسال؛ بانتظار تأكيد البورد","Sent; waiting for board confirmation"))
  2->Text(L("أكد البورد حفظ حد التنبيه","The board confirmed the saved warning threshold"))
  3->Text(L("لم يصل تأكيد؛ تحقق من الاتصال وأعد المحاولة","No confirmation received; check the connection and retry"))
 }
 Text(L("الافتراضي 50°C؛ التصعيد عند 80°C. حرارة الشريحة لا تقيس حرارة البطارية أو المقصورة.","Default 50°C; escalation at 80°C. Chip temperature does not measure battery or cabin temperature."),style=MaterialTheme.typography.bodySmall)
 if(s.online&&s.espResetReason==9)Text(L("آخر إعادة تشغيل: هبوط تغذية (Brownout)، وليس إثباتاً لعطل حراري.","Last reset: brownout; this does not prove a thermal fault."),color=Color(0xFFFF9C51))
}

@Composable private fun MqttSettings(vm:JourneyViewModel,s:VehicleState)=CardX(L("التحكم بالإنترنت MQTT / 4G","Internet control: MQTT / 4G")){
 val demo by vm.demoEnabled.collectAsState()
 val mqttStatus by vm.mqttStatus.collectAsState()
 var host by rememberSaveable{mutableStateOf(vm.mqttHost.value)}
 var port by rememberSaveable{mutableStateOf(vm.mqttPort.value.toString())}
 var user by rememberSaveable{mutableStateOf(vm.mqttUsername.value)}
 var device by rememberSaveable{mutableStateOf(vm.selectedDeviceID.value)}
 var password by remember{mutableStateOf("")}
 Text(L("الخادم يستخدم TLS؛ نفس مواضيع الآيفون: journey/DEVICE/state و journey/DEVICE/commands/control. اكتب Device ID الحقيقي للبورد.","The broker uses TLS and the same iPhone MQTT topics. Enter the exact board Device ID."),style=MaterialTheme.typography.bodySmall)
 InfoRow(L("الحالة","Status"),mqttStatus)
 Field(L("خادم MQTT","MQTT broker hostname"),host){host=it}
 Field(L("منفذ TLS","TLS port"),port){port=it.filter{ch->ch.isDigit()}.take(5)}
 Field(L("اسم المستخدم","Username"),user){user=it}
 SecretField(L("كلمة مرور الخادم","Broker password"),password){password=it}
 Field(L("هوية الجهاز Device ID","Board Device ID"),device){device=it}
 Button({vm.configureMqtt(host,port.toIntOrNull()?:8883,user,password,device);password=""},enabled=!demo&&host.isNotBlank()&&device.isNotBlank()&&(port.toIntOrNull()?:0) in 1..65535){
  Text(L("حفظ والاتصال بالإنترنت","Save and connect via Internet"))
 }
 OutlinedButton({vm.disconnectMqtt()},enabled=!demo){Text(L("قطع اتصال MQTT","Disconnect MQTT"))}
 Text(L("كلمة المرور تُخزن مشفّرة في Android Keystore على Android 6+، ولا تُعرض بالويدجت. Android 5 يحتاج إدخالها مجدداً بعد إعادة التشغيل.","Broker password is encrypted using Android Keystore on Android 6+. Android 5 requires re-entry after restart."),style=MaterialTheme.typography.bodySmall,color=MaterialTheme.colorScheme.onSurfaceVariant)
 if(demo)Text(L("MQTT متوقف أثناء الديمو لحماية السيارة.","MQTT is disconnected in Demo Mode."),color=Color(0xFFFFB05C))
}
@Composable private fun CellularSettings(vm:JourneyViewModel,s:VehicleState)=CardX(L("الشريحة و4G","SIM and 4G")){
 var apn by remember{mutableStateOf("internet")}
 Text("${s.cellularNetwork} • ${s.cellularStatus}");Field("APN",apn){apn=it}
 Button({vm.send("cellular_config",JSONObject().put("cellularSettings",JSONObject().put("enabled",true).put("apn",apn).put("username","").put("password","").put("simPin","").put("hotspotEnabled",s.hotspotEnabled)))},enabled=s.online){Text(L("حفظ وتشغيل الشريحة","Save and enable SIM"))}
 OutlinedButton({vm.send("cellular_config",JSONObject().put("cellularSettings",JSONObject().put("enabled",false)))},enabled=s.online){Text(L("إطفاء الشريحة","Disable SIM"))}
}
@Composable private fun OtaSettings(vm:JourneyViewModel,s:VehicleState)=CardX(L("تحديث البورد عبر الإنترنت","Board internet update")){
 var url by remember{mutableStateOf("https://raw.githubusercontent.com/mohanedbaqi-droid/JOURNEY/main/firmware/v12.78/firmware.bin")};var confirm by remember{mutableStateOf(false)}
 Field(L("رابط firmware.bin","firmware.bin URL"),url){url=it}
 Button({confirm=true},enabled=s.online&&url.startsWith("https://")&&url.endsWith(".bin")){Text(L("تحديث البورد","Update board"))}
 Text(L("البورد يحتاج إنترنت عبر Wi-Fi أو شريحة حتى ينزل الملف.","The board needs internet through Wi-Fi or SIM to download the file."),style=MaterialTheme.typography.bodySmall)
 if(confirm)AlertDialog({confirm=false},title={Text(L("تثبيت الفيرموير","Install firmware"))},text={Text(url)},confirmButton={TextButton({confirm=false;vm.send("ota_url",JSONObject().put("firmwareURL",url))}){Text(L("تحديث","Update"))}},dismissButton={TextButton({confirm=false}){Text(L("إلغاء","Cancel"))}})
}
@Composable private fun InfoRow(label:String,value:String){
 Row(Modifier.fillMaxWidth().padding(vertical=8.dp),horizontalArrangement=Arrangement.SpaceBetween,verticalAlignment=Alignment.CenterVertically){Text(label,style=MaterialTheme.typography.bodyMedium);Text(value,fontWeight=FontWeight.SemiBold,color=MaterialTheme.colorScheme.primary,style=MaterialTheme.typography.bodyMedium)}
}
@Composable private fun AboutContent(s:VehicleState)=CardX(L("النظام والإصدار","System and version")){
 InfoRow(L("إصدار التطبيق","App version"),"${BuildConfig.VERSION_NAME} (${BuildConfig.VERSION_CODE})")
 HorizontalDivider(color=MaterialTheme.colorScheme.outline.copy(alpha=.5f))
 InfoRow(L("فيرموير البورد","Board firmware"),if(!s.online)L("غير متصل","Disconnected")else s.firmwareVersion.ifBlank{L("لم يرسل الجهاز الإصدار","Not reported by device")})
 if(s.online&&s.firmwareVersion.isBlank())Text(L("الرقم يظهر إذا الفيرموير يرسله، بدون افتراض إصدار ثابت.","The version appears when firmware reports it."),style=MaterialTheme.typography.bodySmall,color=MaterialTheme.colorScheme.onSurfaceVariant)
}

@Composable private fun LanguagePicker(selected:String,onPick:(String)->Unit){
 var open by remember{mutableStateOf(false)}
 Row(Modifier.fillMaxWidth(),Arrangement.SpaceBetween,Alignment.CenterVertically){
  Text(L("اللغة","Language"))
  Box{
   TextButton(onClick={open=true}){Text(JourneyI18n.names.firstOrNull{it.first==selected}?.second?:selected)}
   DropdownMenu(open,{open=false}){JourneyI18n.names.forEach{(code,name)->DropdownMenuItem(text={Text(name)},onClick={open=false;onPick(code)})}}
  }
 }
}
