package com.journey.control

import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties

/** The icon on the home screen takes the theme's colours: one alias per theme. */
internal object ThemeAppIcon {
    private fun prefs(c: Context) = c.getSharedPreferences("home_theme", Context.MODE_PRIVATE)
    fun follows(c: Context) = prefs(c).getBoolean("iconFollows", true)
    fun setFollows(c: Context, on: Boolean) = prefs(c).edit().putBoolean("iconFollows", on).apply()

    private val names = listOf("Classic", "Calm", "Light", "Sport", "Gold", "Carbon", "Glass", "Silver", "Ocean", "Sunset", "Forest",
        "Cluster", "Uconnect", "Neon", "Desert", "Violet")

    fun apply(c: Context) {
        val theme = ThemeState.picked
        val wanted = when {
            // Automatic changes by the hour; an icon that did too would keep interrupting.
            !follows(c) || theme == HomeTheme.CLASSIC || theme == HomeTheme.AUTO -> "Classic"
            theme == HomeTheme.MAP -> "Sport"
            else -> theme.name.lowercase().replaceFirstChar { it.uppercase() }
        }
        val pm = c.packageManager
        fun set(name: String, on: Boolean) = runCatching {
            pm.setComponentEnabledSetting(ComponentName(c.packageName, "com.journey.control.Icon$name"),
                if (on) PackageManager.COMPONENT_ENABLED_STATE_ENABLED else PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
                PackageManager.DONT_KILL_APP)
        }
        // The new one first, so there is never a moment with no icon.
        set(wanted, true)
        names.filter { it != wanted }.forEach { set(it, false) }
    }
}

/** The themes as pictures on their own page. */
@Composable internal fun ThemePickerDialog(onClose: () -> Unit) {
    val ctx = LocalContext.current
    var follows by remember { mutableStateOf(ThemeAppIcon.follows(ctx)) }
    val close = { ThemeAppIcon.apply(ctx.applicationContext); onClose() }
    Dialog(close, DialogProperties(usePlatformDefaultWidth = false)) {
        val theme = ThemeState.current
        Column(Modifier.fillMaxSize().background(if (theme == HomeTheme.CLASSIC) androidx.compose.ui.graphics.SolidColor(MaterialTheme.colorScheme.background) else theme.brush)
            .drawBehind { themePattern(theme) }.padding(12.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(L("ثيم التطبيق", "App theme"), Modifier.weight(1f), fontWeight = FontWeight.Bold, fontSize = 20.sp, color = MaterialTheme.colorScheme.onBackground)
                IconButton(close) { Icon(Icons.Default.Close, L("إغلاق", "Close"), tint = MaterialTheme.colorScheme.onBackground) }
            }
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(L("أيقونة التطبيق بلون الثيم", "App icon in the theme's colour"), Modifier.weight(1f), color = MaterialTheme.colorScheme.onBackground)
                Switch(follows, { follows = it; ThemeAppIcon.setFollows(ctx, it) })
            }
            Spacer(Modifier.height(8.dp))
            LazyVerticalGrid(GridCells.Fixed(3), horizontalArrangement = Arrangement.spacedBy(10.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                items(HomeTheme.values().toList()) { ThemeTile(it, it == ThemeState.picked) { ThemeState.set(ctx, it) } }
            }
        }
    }
}

@Composable private fun ThemeTile(item: HomeTheme, chosen: Boolean, pick: () -> Unit) {
    // Automatic is drawn as whichever theme it means right now.
    val t = item.resolved
    val ink = if (t.dark) Color(0xFFF2F6FA) else Color(0xFF12232D)
    val shape = RoundedCornerShape(t.corner / 2)
    Column(Modifier.clickable { pick() }, horizontalAlignment = Alignment.CenterHorizontally) {
        Box(Modifier.fillMaxWidth().height(160.dp).clip(RoundedCornerShape(16.dp)).background(t.brush).drawBehind { themePattern(t) }
            .border(if (chosen) 3.dp else 1.dp, if (chosen) t.accent else Color.Gray.copy(alpha = .4f), RoundedCornerShape(16.dp))) {
            Column(Modifier.align(Alignment.Center), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Box(Modifier.size(44.dp, 5.dp).clip(CircleShape).background(t.accent))
                Box(Modifier.size(84.dp, 62.dp).clip(shape).background(t.card).border(t.edgeWidth, t.edge(ink), shape), contentAlignment = Alignment.Center) {
                    Icon(if (t == HomeTheme.CLUSTER) Icons.Default.Speed else Icons.Default.DirectionsCar, null, Modifier.size(34.dp), tint = t.accent)
                }
                Row(horizontalArrangement = Arrangement.spacedBy(7.dp)) {
                    for (icon in listOf(Icons.Default.Lock, Icons.Default.LockOpen, Icons.Default.PowerSettingsNew)) {
                        Box(Modifier.size(23.dp).clip(CircleShape).background(t.card).border(1.dp, t.accent.copy(alpha = .6f), CircleShape), contentAlignment = Alignment.Center) {
                            Icon(icon, null, Modifier.size(12.dp), tint = t.accent)
                        }
                    }
                }
                Box(Modifier.size(74.dp, 9.dp).clip(CircleShape).background(t.accent.copy(alpha = .35f)))
            }
            if (chosen) Icon(Icons.Default.CheckCircle, null, Modifier.align(Alignment.TopEnd).padding(5.dp).size(22.dp), tint = t.accent)
        }
        Text(if (item == HomeTheme.AUTO) L("تلقائي", "Automatic") else L(item.ar, item.en), fontSize = 11.sp, maxLines = 1, overflow = TextOverflow.Ellipsis,
            fontWeight = if (chosen) FontWeight.Bold else FontWeight.Normal, color = MaterialTheme.colorScheme.onBackground)
    }
}
