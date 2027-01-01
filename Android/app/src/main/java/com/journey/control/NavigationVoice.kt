package com.journey.control

import android.content.Context
import android.speech.tts.TextToSpeech
import java.util.Locale

/**
 * 2.4.283: the turns, spoken in the app. The routing service has no Arabic,
 * so the words are made here from the kind of each turn.
 */
object NavigationVoice {
    private fun words(ar: String, en: String) = JourneyI18n.current.let { if (it == "ar") ar else JourneyI18n.tr(it, en) }

    fun turnWords(type: String, exit: Int): String = when (type) {
        "SlightRight" -> words("ميّل لليمين", "Bear right")
        "Right" -> words("لف يمين", "Turn right")
        "SharpRight" -> words("لف يمين حاد", "Turn sharp right")
        "SlightLeft" -> words("ميّل لليسار", "Bear left")
        "Left" -> words("لف يسار", "Turn left")
        "SharpLeft" -> words("لف يسار حاد", "Turn sharp left")
        "TurnAroundRight", "TurnAroundLeft" -> words("استدير وارجع", "Make a U-turn")
        "ExitRight" -> words("اطلع من المخرج على اليمين", "Take the exit on the right")
        "ExitLeft" -> words("اطلع من المخرج على اليسار", "Take the exit on the left")
        "StayRight" -> words("خليك على اليمين", "Keep right")
        "StayLeft" -> words("خليك على اليسار", "Keep left")
        "Merge", "MergeRight", "MergeLeft" -> words("ادخل على الشارع", "Merge")
        "Roundabout" -> if (exit > 0) words("بالفلكة اطلع من المخرج رقم", "At the roundabout take exit") + " $exit" else words("ادخل الفلكة", "Enter the roundabout")
        "FerryEnter", "FerryExit" -> words("العبّارة", "Ferry")
        "DestinationReached", "DestinationReachedRight", "DestinationReachedLeft" -> words("توصل وجهتك", "You reach your destination")
        else -> words("استمر للأمام", "Continue straight")
    }

    private var engine: TextToSpeech? = null
    private var ready = false
    private var waiting: String? = null
    private val said = mutableSetOf<String>()

    private fun prefs(c: Context) = c.getSharedPreferences("journey.places", Context.MODE_PRIVATE)
    fun muted(c: Context) = prefs(c).getBoolean("muted", false)
    fun setMuted(c: Context, value: Boolean) {
        prefs(c).edit().putBoolean("muted", value).apply()
        if (value) engine?.stop()
    }

    fun reset() {
        said.clear()
        engine?.stop()
    }

    /** Said once well before a turn and once at it. */
    fun turn(c: Context, text: String, meters: Double, step: Int) {
        if (meters <= 45) {
            say(c, "$step-near", text)
            said.add("$step-far")
        } else if (meters <= 320) {
            val rounded = maxOf(50, Math.round(meters / 50).toInt() * 50)
            say(c, "$step-far", words("بعد", "In") + " $rounded " + words("متر،", "metres,") + " " + text)
        }
    }

    fun say(c: Context, key: String, text: String) {
        if (!said.add(key) || muted(c)) return
        val speaker = engine
        if (speaker != null && ready) { speaker.speak(text, TextToSpeech.QUEUE_ADD, null, key); return }
        waiting = text
        if (speaker != null) return
        engine = TextToSpeech(c.applicationContext) { status ->
            if (status != TextToSpeech.SUCCESS) { engine = null; return@TextToSpeech }
            ready = true
            engine?.language = Locale(if (JourneyI18n.current == "ar") "ar" else "en")
            waiting?.let { engine?.speak(it, TextToSpeech.QUEUE_ADD, null, "first") }
            waiting = null
        }
    }
}
