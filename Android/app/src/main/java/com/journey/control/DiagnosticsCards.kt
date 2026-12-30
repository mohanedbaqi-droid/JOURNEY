package com.journey.control

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

/** 2.4.251: "is the car all right?" at the top of the diagnostics page. */
@Composable internal fun HealthHero(s: VehicleState, onScan: () -> Unit) {
    val codes = faultCodes(s)
    val scanned = s.dtcResult.isNotBlank()
    val color = if (codes.isNotEmpty()) Color(0xFFF97316) else if (scanned) Color(0xFF22C55E) else Color(0xFF64748B)
    val title = when {
        s.dtcBusy -> L("جاري الفحص…", "Scanning…")
        codes.size == 1 -> L("أكو عطل واحد", "1 fault")
        codes.size == 2 -> L("أكو عطلين", "2 faults")
        codes.size > 2 -> L("أكو", "Faults:") + " ${codes.size} " + L("أعطال", "")
        scanned -> L("السيارة سليمة", "The car is fine")
        else -> L("ما صار فحص بعد", "Not scanned yet")
    }
    val note = when {
        s.dtcResult == "no_reply" -> L("كمبيوتر السيارة ما رد. شغّل السويج وعيد الفحص.", "The car computer did not reply. Turn the ignition on and scan again.")
        s.dtcResult == "timeout" -> L("انتهى الوقت بدون رد. عيد الفحص.", "Timed out. Scan again.")
        s.dtcResult == "link_lost" -> L("انقطعت قطعة OBD أثناء الفحص.", "The OBD adapter disconnected during the scan.")
        !s.online -> L("البورد غير متصل", "Board disconnected")
        !s.obdConnected -> L("بانتظار قطعة OBD", "Waiting for the OBD adapter")
        else -> ""
    }
    Column(
        Modifier.fillMaxWidth().clip(RoundedCornerShape(22.dp)).background(Color(0xFF10141C))
            .background(Brush.linearGradient(listOf(color.copy(alpha = .75f), color.copy(alpha = .35f)))).padding(18.dp),
        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Box(Modifier.size(56.dp).clip(CircleShape).background(Color.White.copy(alpha = .16f)), contentAlignment = Alignment.Center) {
            Text(if (codes.isNotEmpty()) "!" else if (scanned) "✓" else "?", color = Color.White, fontSize = 28.sp, fontWeight = FontWeight.Black)
        }
        Text(title, color = Color.White, fontSize = 22.sp, fontWeight = FontWeight.Bold)
        if (note.isNotEmpty()) Text(note, color = Color.White.copy(alpha = .85f), fontSize = 12.sp, textAlign = TextAlign.Center)
        Button(onScan, Modifier.fillMaxWidth(), enabled = s.online && !s.dtcBusy,
            colors = ButtonDefaults.buttonColors(containerColor = Color.White, contentColor = Color.Black)) {
            Text(L("افحص هسه", "Scan now"), fontWeight = FontWeight.Bold)
        }
    }
}

/** Every code once; a tap shows what to do about it. */
@Composable internal fun CodeCards(s: VehicleState) {
    val stored = faultCodes(s.copy(pendingCodes = "", permanentCodes = ""))
    var open by remember { mutableStateOf(setOf<String>()) }
    faultCodes(s).forEach { raw ->
        val e = TroubleCodes.describe(English.current, raw)
        val tint = when (e.severity) { 2 -> Color(0xFFEF4444); 1 -> Color(0xFFF97316); else -> Color(0xFF3B82F6) }
        val kinds = listOfNotNull(
            if (raw in stored) L("مخزن", "Stored") else null,
            if (raw in s.pendingCodes.codes()) L("معلق", "Pending") else null,
            if (raw in s.permanentCodes.codes()) L("دائم", "Permanent") else null,
        ).joinToString(" · ")
        Box(Modifier.clickable { open = if (raw in open) open - raw else open + raw }) {
            GlassCard {
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    Box(Modifier.size(10.dp).clip(CircleShape).background(tint))
                    Spacer(Modifier.width(8.dp))
                    Text(e.code, fontWeight = FontWeight.Bold, fontSize = 16.sp, modifier = Modifier.weight(1f))
                    Text(kinds, color = tint, fontSize = 11.sp, fontWeight = FontWeight.Bold)
                    Icon(if (raw in open) Icons.Default.ExpandLess else Icons.Default.ExpandMore, null)
                }
                Text(e.title, fontSize = 13.sp)
                if (raw in open) Text(e.advice, fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurface.copy(alpha = .65f))
            }
        }
    }
}

/** A title that opens to show the rest. */
@Composable internal fun Folded(title: String, content: @Composable ColumnScope.() -> Unit) {
    var open by remember { mutableStateOf(false) }
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Row(Modifier.fillMaxWidth().clickable { open = !open }.padding(vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
            Text(title, Modifier.weight(1f), fontWeight = FontWeight.Bold)
            Icon(if (open) Icons.Default.ExpandLess else Icons.Default.ExpandMore, null)
        }
        if (open) content()
    }
}
