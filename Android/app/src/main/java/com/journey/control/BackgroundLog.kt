package com.journey.control

import android.content.Context
import android.os.SystemClock
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/** Background diagnostics, like the iPhone: when the app leaves the screen, wakes,
 *  and when its links come and go. Kept on the phone and uploaded when the server is up. */
object BackgroundLog {
    private var unsent = ArrayList<String>()
    private var loaded = false
    private var lastUpload = 0L
    private var lastAlive = 0L
    private fun p(c: Context) = c.getSharedPreferences("journey.bglog", Context.MODE_PRIVATE)
    private fun load(c: Context) {
        if (loaded) return
        loaded = true
        unsent = ArrayList(p(c).getString("unsent", "")!!.split('\n').filter { it.isNotBlank() })
    }
    @Synchronized fun add(c: Context, message: String) {
        runCatching {
            load(c)
            val line = SimpleDateFormat("HH:mm:ss", Locale.US).format(Date()) + " [AND " + (if (JourneyForeground.active) "fg" else "bg") + "] " + message
            val file = File(c.filesDir, "background-log.txt")
            val lines = if (file.exists()) file.readLines() else emptyList()
            file.writeText((lines + line).takeLast(800).joinToString("\n", postfix = "\n"))
            unsent.add(line)
            while (unsent.size > 400) unsent.removeAt(0)
            p(c).edit().putString("unsent", unsent.joinToString("\n")).apply()
        }
    }
    /** Called from the app's loop: a line every 5 minutes in the background, upload once a minute. */
    @Synchronized fun tick(c: Context, connected: Boolean, publish: (String) -> Boolean) {
        val now = SystemClock.elapsedRealtime()
        if (!JourneyForeground.active && now - lastAlive >= 300_000) { lastAlive = now; add(c, "alive server=" + if (connected) "up" else "down") }
        load(c)
        if (!connected || unsent.isEmpty() || now - lastUpload < 60_000) return
        lastUpload = now
        while (unsent.isNotEmpty()) {
            val chunk = unsent.take(40)
            if (!publish(chunk.joinToString("\n"))) break
            repeat(chunk.size) { unsent.removeAt(0) }
        }
        p(c).edit().putString("unsent", unsent.joinToString("\n")).apply()
    }
}
