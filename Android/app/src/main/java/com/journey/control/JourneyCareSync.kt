package com.journey.control

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.util.UUID
import kotlin.math.abs

/**
 * 2.4.239: the shared "car book" kept by the main board (firmware 13.70+), so
 * every phone of the same car shows the same data. Same records as the iPhone
 * app (CareSync.swift): a record is (key, edit time u, deleted, value) and the
 * newest edit wins.
 */
object CareSync {
    private class Flight(val id: String, val device: String, val at: Long, val sent: Map<String, Long>) {
        val items = ArrayList<JSONObject>()
    }

    private var flight: Flight? = null
    private var lastSyncAt = 0L
    private var lastRevision = -1
    private var watched = ""
    private var pullAgain = false

    private fun folder(c: Context) = File(c.filesDir, "care-sync").apply { mkdirs() }
    private fun file(c: Context, id: String) = File(folder(c), id.filter { it.isLetterOrDigit() || it == '-' || it == '_' } + ".json")
    private fun load(c: Context, id: String): JSONObject =
        runCatching { JSONObject(file(c, id).readText()) }.getOrElse { fresh("") }
    private fun fresh(epoch: String) = JSONObject().put("epoch", epoch).put("since", 0).put("synced", false).put("base", JSONObject())
    private fun save(c: Context, id: String, state: JSONObject) { runCatching { file(c, id).writeText(state.toString()) } }

    /** After restoring a backup: merge with the board again. */
    fun reset(c: Context) { flight = null; folder(c).listFiles()?.forEach { it.delete() } }

    /** Syncs at once after an edit, within a minute for the odometer and battery, else every 10 min. */
    fun tick(c: Context, id: String, send: (String) -> Boolean) {
        watched = id
        val age = System.currentTimeMillis() - lastSyncAt
        if (age >= 600_000 || (CarCare.revision != lastRevision && age >= 60_000) ||
            (age >= 3_000 && (pullAgain || hasEdits(c, id)))) sync(c, id, send)
    }

    /** A refuel, maintenance, setting, car detail or place was changed here. */
    private fun hasEdits(c: Context, id: String): Boolean {
        val state = load(c, id)
        if (!state.optBoolean("synced")) return false
        stamp(c, id, state)
        val base = state.getJSONObject("base")
        return base.keys().asSequence().any {
            (it.startsWith("f:") || it.startsWith("m:") || it.startsWith("s:") || it.startsWith("p:") || it == "c") &&
                base.getJSONObject(it).optBoolean("dirty")
        }
    }

    fun sync(c: Context, id: String, send: (String) -> Boolean) {
        if (id.isBlank()) return
        watched = id
        val now = System.currentTimeMillis()
        flight?.let { if (now - it.at < 15_000) return }
        val state = load(c, id)
        stamp(c, id, state)
        save(c, id, state)

        val request = UUID.randomUUID().toString()
        val put = JSONArray()
        val sent = HashMap<String, Long>()
        var size = 0
        // The first exchange only reads, so a second phone takes the car's data first.
        if (state.optBoolean("synced")) {
            val base = state.getJSONObject("base")
            for (key in base.keys().asSequence().toList().sorted()) {
                val rec = base.getJSONObject(key)
                if (!rec.optBoolean("dirty")) continue
                val item = JSONObject().put("k", key).put("u", rec.getLong("u")).put("d", if (rec.optBoolean("d")) 1 else 0).put("v", rec.getJSONObject("v"))
                val bytes = item.toString().toByteArray().size
                if (put.length() > 0 && (size + bytes > 2400 || put.length() >= 40)) break
                size += bytes
                put.put(item)
                sent[key] = rec.getLong("u")
            }
        }
        val packet = JSONObject().put("schema", 1).put("action", "care_sync").put("id", request)
            .put("phoneID", phoneId(c)).put("since", state.optInt("since")).put("e", state.optString("epoch")).put("put", put)
        if (!send(packet.toString())) return
        pullAgain = false
        flight = Flight(request, id, now, sent)
        lastSyncAt = now
        lastRevision = CarCare.revision
    }

    private fun phoneId(c: Context) = c.getSharedPreferences("journey", Context.MODE_PRIVATE).getString("phoneID", "") ?: ""

    fun receive(c: Context, device: String, payload: String, send: (String) -> Boolean) {
        val json = runCatching { JSONObject(payload) }.getOrNull() ?: return
        // Another phone saved something in the car book: fetch it now.
        if (json.optString("id") != flight?.id && json.optBoolean("done") && json.optInt("ack") > 0 && device == watched) {
            pullAgain = true
            if (flight == null) sync(c, device, send)
            return
        }
        val f = flight ?: return
        if (f.device != device || json.optString("id") != f.id) return
        json.optJSONArray("items")?.let { a -> for (i in 0 until a.length()) f.items += a.getJSONObject(i); return }
        if (!json.optBoolean("done")) return
        flight = null
        // A lost message: keep the old mark and ask again later.
        val epoch = json.optString("e")
        if (epoch.isEmpty() || f.items.size < json.optInt("n")) return

        var state = load(c, device)
        var sent = f.sent
        if (state.optString("epoch") != epoch) { state = fresh(epoch); sent = emptyMap() }
        apply(c, device, f.items, state)
        val base = state.getJSONObject("base")
        for ((key, u) in sent) base.optJSONObject(key)?.let { if (it.optLong("u") == u) it.put("dirty", false) }
        state.put("since", json.optInt("s", state.optInt("since")))
        val firstTime = !state.optBoolean("synced")
        state.put("synced", true)
        stamp(c, device, state)
        save(c, device, state)
        lastRevision = CarCare.revision

        val more = base.keys().asSequence().any { base.getJSONObject(it).optBoolean("dirty") }
        if ((more && (firstTime || json.optInt("ack") > 0)) || pullAgain) sync(c, device, send)
    }

    private fun apply(c: Context, id: String, items: List<JSONObject>, state: JSONObject) {
        if (items.isEmpty()) return
        val (records, defaults) = CarCare.careRecords(c, id)
        val base = state.getJSONObject("base")
        var changed = false
        for (item in items) {
            val key = item.optString("k")
            val v = item.optJSONObject("v") ?: continue
            val u = item.optLong("u")
            val deleted = item.optInt("d") == 1
            val mine = base.optJSONObject(key)
            if (mine != null && mine.optBoolean("dirty") && mine.optLong("u") > u) continue
            // First exchange: untouched defaults on the board lose to real data here.
            if (!state.optBoolean("synced") && u <= 1 && key in records && key !in defaults) continue
            CarCare.careApply(c, id, key, v, deleted)
            changed = true
            base.put(key, JSONObject().put("u", u).put("d", deleted).put("v", v).put("dirty", false))
        }
        if (changed) CarCare.careFinishApply(c)
    }

    /** Marks what was edited on this phone since the last look. */
    private fun stamp(c: Context, id: String, state: JSONObject) {
        if (!state.optBoolean("synced")) return
        val now = System.currentTimeMillis()
        val (records, defaults) = CarCare.careRecords(c, id)
        val base = state.getJSONObject("base")
        for ((key, value) in records) {
            val old = base.optJSONObject(key)
            if (old == null) {
                base.put(key, JSONObject().put("u", if (key in defaults) 1L else now).put("d", false).put("v", value).put("dirty", true))
                continue
            }
            if (key.startsWith("b:") || key.startsWith("st:")) continue
            val stored = old.getJSONObject("v")
            if (!old.optBoolean("d") && !differs(value, stored)) continue
            value.keys().forEach { stored.put(it, value.get(it)) }
            base.put(key, JSONObject().put("u", now).put("d", false).put("v", stored).put("dirty", true))
        }
        val gone = base.keys().asSequence().toList().filter {
            (it.startsWith("f:") || it.startsWith("p:")) && !base.getJSONObject(it).optBoolean("d") && it !in records
        }
        if (gone.size > 5) {
            // Many at once is lost data, not the driver deleting: put them back.
            gone.forEach { CarCare.careApply(c, id, it, base.getJSONObject(it).getJSONObject("v"), false) }
            CarCare.careFinishApply(c)
        } else gone.forEach { base.getJSONObject(it).put("u", now).put("d", true).put("dirty", true) }
    }

    private fun differs(mine: JSONObject, theirs: JSONObject): Boolean = mine.keys().asSequence().any { name ->
        val value = mine.get(name)
        if (value is Number) {
            val other = theirs.opt(name) as? Number
            other == null || abs(value.toDouble() - other.toDouble()) > (if (name == "la" || name == "lo") 0.000001 else 0.006)
        } else value.toString() != theirs.optString(name)
    }
}
