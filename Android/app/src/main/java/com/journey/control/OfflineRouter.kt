package com.journey.control

import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * 2.4.288: routes without the internet, over a governorate's road graph made by
 * maps/build.py (see there for the file format). [words] gives the words of a
 * turn from its kind and roundabout exit.
 */
class OfflineRouter private constructor(private val data: ByteBuffer) {
    private val nodes = data.getInt(8)
    private val edges = data.getInt(12)
    private val firstAt = 20 + nodes * 8
    private val edgeAt = firstAt + (nodes + 1) * 4

    companion object {
        private const val EDGE = 14
        fun open(buffer: ByteBuffer): OfflineRouter? {
            val data = buffer.order(ByteOrder.LITTLE_ENDIAN)
            if (data.limit() < 20 || data.getInt(0) != 0x47514953 || data.getInt(4) != 1) return null
            val router = OfflineRouter(data)
            return if (router.nodes > 0 && router.edgeAt + router.edges.toLong() * EDGE <= data.limit()) router else null
        }
    }

    private fun lat(n: Int) = data.getInt(20 + n * 8) / 1e6
    private fun lon(n: Int) = data.getInt(24 + n * 8) / 1e6
    private fun point(n: Int) = lat(n) to lon(n)
    private fun first(n: Int) = data.getInt(firstAt + n * 4)
    private fun last(n: Int) = data.getInt(firstAt + n * 4 + 4)
    private fun to(e: Int) = data.getInt(edgeAt + e * EDGE)
    private fun meters(e: Int) = data.getInt(edgeAt + e * EDGE + 4) / 10.0
    private fun kmh(e: Int) = data.get(edgeAt + e * EDGE + 8).toInt() and 0xFF
    private fun flags(e: Int) = data.get(edgeAt + e * EDGE + 9).toInt()
    private fun carOut(n: Int) = (first(n) until last(n)).any { flags(it) and 1 != 0 }

    private fun distance(a: Pair<Double, Double>, b: Pair<Double, Double>): Double {
        val y = Math.toRadians(b.first - a.first)
        val x = Math.toRadians(b.second - a.second) * Math.cos(Math.toRadians((a.first + b.first) / 2))
        return 6_371_000 * Math.hypot(x, y)
    }

    private fun bearing(a: Pair<Double, Double>, b: Pair<Double, Double>): Double {
        val east = (b.second - a.second) * Math.cos(Math.toRadians(a.first))
        return Math.toDegrees(Math.atan2(east, b.first - a.first))
    }

    /** The nearest road node, no farther than 2 km. */
    private fun nearest(at: Pair<Double, Double>, walking: Boolean): Int? {
        var best: Int? = null
        var bestMeters = 2000.0
        for (n in 0 until nodes) {
            if (Math.abs(lat(n) - at.first) > 0.02 || Math.abs(lon(n) - at.second) > 0.025) continue
            val d = distance(point(n), at)
            if (d < bestMeters && (walking || carOut(n))) {
                best = n
                bestMeters = d
            }
        }
        return best
    }

    /** A binary heap of (cost, node). */
    private class Heap {
        private var costs = DoubleArray(1024)
        private var items = IntArray(1024)
        var size = 0
            private set
        private fun swap(a: Int, b: Int) {
            costs[a] = costs[b].also { costs[b] = costs[a] }
            items[a] = items[b].also { items[b] = items[a] }
        }
        fun push(cost: Double, node: Int) {
            if (size == items.size) { costs = costs.copyOf(size * 2); items = items.copyOf(size * 2) }
            var i = size++
            costs[i] = cost; items[i] = node
            while (i > 0 && costs[(i - 1) / 2] > costs[i]) { swap(i, (i - 1) / 2); i = (i - 1) / 2 }
        }
        fun pop(): Int {
            val top = items[0]
            size--
            costs[0] = costs[size]; items[0] = items[size]
            var i = 0
            while (true) {
                var least = i
                if (2 * i + 1 < size && costs[2 * i + 1] < costs[least]) least = 2 * i + 1
                if (2 * i + 2 < size && costs[2 * i + 2] < costs[least]) least = 2 * i + 2
                if (least == i) break
                swap(i, least); i = least
            }
            return top
        }
    }

    fun route(from: Pair<Double, Double>, to: Pair<Double, Double>, walking: Boolean, words: (String, Int) -> String): NavRoute? {
        val start = nearest(from, walking) ?: return null
        val goal = nearest(to, walking) ?: return null
        if (start == goal) return null
        val end = point(goal)
        val fastest = if (walking) 5 / 3.6 else 130 / 3.6
        val cost = DoubleArray(nodes) { Double.MAX_VALUE }
        val came = IntArray(nodes) { -1 }
        val used = IntArray(nodes) { -1 }
        val done = BooleanArray(nodes)
        val queue = Heap()
        cost[start] = 0.0
        queue.push(0.0, start)
        while (queue.size > 0) {
            val at = queue.pop()
            if (at == goal) break
            if (done[at]) continue
            done[at] = true
            for (e in first(at) until last(at)) {
                if (!walking && flags(e) and 1 == 0) continue
                val next = to(e)
                val c = cost[at] + meters(e) / (if (walking) 5 / 3.6 else kmh(e) / 3.6)
                if (c < cost[next]) {
                    cost[next] = c
                    came[next] = at
                    used[next] = e
                    queue.push(c + distance(point(next), end) / fastest, next)
                }
            }
        }
        if (came[goal] < 0) return null
        val path = ArrayList<Int>()
        var n = goal
        while (n != start) { path.add(n); n = came[n] }
        path.add(start)
        path.reverse()
        val points = path.map { point(it) }
        var length = 0.0
        for (i in 1 until path.size) length += meters(used[path[i]])
        val steps = if (walking) mutableListOf() else turns(path, points, used, words)
        steps.add(RouteStep(words("DestinationReached", 0), points.size - 1))
        return NavRoute(points, length, cost[goal], steps)
    }

    /** A turn is said where roads meet and the way bends; a roundabout with its exit. */
    private fun turns(path: List<Int>, points: List<Pair<Double, Double>>, used: IntArray, words: (String, Int) -> String): MutableList<RouteStep> {
        val steps = mutableListOf<RouteStep>()
        fun round(i: Int) = flags(used[path[i + 1]]) and 2 != 0
        // A point about 15 m before or after, so a tiny kink is not a turn.
        fun far(i: Int, step: Int): Pair<Double, Double> {
            var j = i + step
            while (j + step in points.indices && distance(points[i], points[j]) < 15) j += step
            return points[j]
        }
        var i = 1
        while (i < path.size - 1) {
            if (round(i) && !round(i - 1)) {
                var exits = 0
                var j = i + 1
                while (j < path.size - 1 && round(j)) {
                    if ((first(path[j]) until last(path[j])).any { flags(it) and 2 == 0 && flags(it) and 1 != 0 }) exits++
                    j++
                }
                steps.add(RouteStep(words("Roundabout", exits + 1), i))
                i = j + 1
                continue
            }
            if (!round(i) && !round(i - 1) && last(path[i]) - first(path[i]) > 2) {
                var angle = bearing(points[i], far(i, 1)) - bearing(far(i, -1), points[i])
                while (angle > 180) angle -= 360
                while (angle < -180) angle += 360
                val side = if (angle > 0) "Right" else "Left"
                val size = Math.abs(angle)
                val kind = when {
                    size < 30 -> null
                    size < 55 -> "Slight$side"
                    size < 130 -> side
                    size < 165 -> "Sharp$side"
                    else -> "TurnAround$side"
                }
                if (kind != null) steps.add(RouteStep(words(kind, 0), i))
            }
            i++
        }
        return steps
    }
}
