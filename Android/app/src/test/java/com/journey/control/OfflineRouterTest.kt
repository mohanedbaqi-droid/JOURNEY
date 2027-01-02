package com.journey.control

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.nio.ByteBuffer
import java.nio.ByteOrder

class OfflineRouterTest {
    /** A west to east road with a side road north from its middle; the side road is one way, southward. */
    private fun graph(): ByteBuffer {
        val nodes = listOf(30.500 to 47.800, 30.500 to 47.801, 30.500 to 47.802, 30.501 to 47.801)
        // to, flags
        val edges = listOf(
            listOf(1 to 1),
            listOf(0 to 1, 2 to 1, 3 to 0),
            listOf(1 to 1),
            listOf(1 to 1),
        )
        val count = edges.sumOf { it.size }
        val out = ByteBuffer.allocate(20 + nodes.size * 8 + (nodes.size + 1) * 4 + count * 14 + 2).order(ByteOrder.LITTLE_ENDIAN)
        out.put("SIQG".toByteArray()).putInt(1).putInt(nodes.size).putInt(count).putInt(1)
        nodes.forEach { out.putInt(Math.round(it.first * 1e6).toInt()).putInt(Math.round(it.second * 1e6).toInt()) }
        var at = 0
        edges.forEach { out.putInt(at); at += it.size }
        out.putInt(at)
        edges.flatten().forEach { out.putInt(it.first).putInt(1000).put(40.toByte()).put(it.second.toByte()).putInt(0) }
        out.putShort(0)
        out.position(0)
        return out
    }

    @Test fun turnsAreSaidAtJunctions() {
        val router = OfflineRouter.open(graph())!!
        val route = router.route(30.500 to 47.800, 30.501 to 47.801, false) { kind, _ -> kind }
        assertNull("the side road is one way", route)
        val walk = router.route(30.500 to 47.800, 30.501 to 47.801, true) { kind, _ -> kind }!!
        assertEquals(3, walk.points.size)
        val back = router.route(30.501 to 47.801, 30.500 to 47.802, true) { kind, _ -> kind }!!
        assertTrue(back.meters > 150)
        val east = router.route(30.500 to 47.800, 30.500 to 47.802, false) { kind, _ -> kind }!!
        assertEquals(listOf("DestinationReached"), east.steps.map { it.text })
    }
}
