package com.journey.control

import android.content.Context
import org.json.JSONObject

/** Languages beyond Arabic and English. The English text is the key in assets/i18n.json;
 *  {0}, {1}… stand for values inside a sentence. A missing translation falls back to English. */
object JourneyI18n {
    val names = listOf("ar" to "العربية", "en" to "English", "ckb" to "کوردی", "fa" to "فارسی",
        "tr" to "Türkçe", "es" to "Español", "de" to "Deutsch", "fr" to "Français")
    private val order = listOf("ckb", "fa", "tr", "es", "de", "fr")
    private var table: Map<String, List<String>> = emptyMap()
    private var patterns: List<Pair<Regex, String>> = emptyList()
    private val slot = Regex("""\{(\d)\}""")

    /** The chosen language, for text built where there is no Context. */
    @Volatile var current = "ar"

    fun t(english: String) = tr(current, english)

    fun isRtl(code: String) = code == "ar" || code == "ckb" || code == "fa"

    fun code(c: Context): String {
        val p = c.getSharedPreferences("journey", Context.MODE_PRIVATE)
        val code = p.getString("language", null) ?: if (p.getBoolean("english", false)) "en" else "ar"
        current = code
        load(c)
        return code
    }

    fun load(c: Context) {
        if (table.isNotEmpty()) return
        runCatching {
            val json = JSONObject(c.applicationContext.assets.open("i18n.json").bufferedReader().use { it.readText() })
            val map = HashMap<String, List<String>>()
            json.keys().forEach { k -> val a = json.getJSONArray(k); map[k] = List(a.length()) { a.getString(it) } }
            table = map
            patterns = map.keys.filter { slot.containsMatchIn(it) }.sortedByDescending { it.length }.map { key ->
                var at = 0
                val out = StringBuilder()
                slot.findAll(key).forEach { m ->
                    out.append(Regex.escape(key.substring(at, m.range.first))).append("(.*?)")
                    at = m.range.last + 1
                }
                out.append(Regex.escape(key.substring(at)))
                Regex(out.toString(), RegexOption.DOT_MATCHES_ALL) to key
            }
        }
    }

    fun tr(code: String, english: String): String {
        val i = order.indexOf(code)
        if (i < 0) return english
        table[english]?.getOrNull(i)?.takeIf { it.isNotEmpty() }?.let { return it }
        for ((regex, key) in patterns) {
            val match = regex.matchEntire(english) ?: continue
            var result = table[key]?.getOrNull(i)?.takeIf { it.isNotEmpty() } ?: continue
            slot.findAll(key).forEachIndexed { n, m -> result = result.replace(m.value, match.groupValues[n + 1]) }
            return result
        }
        return english
    }

    fun pick(c: Context, ar: String, en: String): String {
        val code = code(c)
        if (code == "ar") return ar
        load(c)
        return tr(code, en)
    }
}
