package com.newlooks.hairbeard.customar.render

import java.nio.ByteOrder
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class OccluderGlbTest {
    private val head = Ellipsoid(floatArrayOf(0f, 0f, 0f), floatArrayOf(0.078f, 0.115f, 0.095f), minYM = -0.02f, scale = 0.985f)

    private fun json(e: Ellipsoid): String {
        val b = OccluderGlb.build(e).order(ByteOrder.LITTLE_ENDIAN)
        val len = b.getInt(12)
        val bytes = ByteArray(len)
        for (i in 0 until len) bytes[i] = b.get(20 + i)
        return String(bytes, Charsets.UTF_8)
    }

    @Test
    fun isAStructurallyValidGlbThatTheModelPipelineAccepts() {
        val b = OccluderGlb.build(head)
        val arr = ByteArray(b.remaining()).also { b.duplicate().get(it) }
        val r = GlbValidator.validate(arr)
        assertTrue(r.problem?.name ?: "", r.ok)
        assertEquals(arr.size, r.declaredLength)
        assertEquals(0, arr.size % 4)
    }

    @Test
    fun isUnlitOpaqueAndHasNoTextures() {
        val j = json(head)
        assertTrue(j.contains("KHR_materials_unlit"))
        assertTrue(j.contains("\"alphaMode\":\"OPAQUE\""))
        assertTrue(!j.contains("\"textures\"") && !j.contains("\"images\""))
    }

    @Test
    fun theLowerPartIsFlattenedAtMinY() {
        val j = json(head)
        // accessor 0 min: [minX, minY, minZ]
        val min = Regex("\"min\":\\[([^\\]]+)\\]").find(j)!!.groupValues[1].split(',').map { it.toFloat() }
        assertEquals(-0.02f, min[1], 1e-6f)
        val max = Regex("\"max\":\\[([^\\]]+)\\]").find(j)!!.groupValues[1].split(',').map { it.toFloat() }
        assertEquals(0.115f * 0.985f, max[1], 1e-5f)
        assertEquals(0.078f * 0.985f, max[0], 1e-5f)
        assertEquals(0.095f * 0.985f, max[2], 1e-5f)
    }

    @Test
    fun theScaleShrinksTheOccluderSoTheModelStaysOnTop() {
        val a = Regex("\"max\":\\[([^\\]]+)\\]").find(json(head.copy(scale = 1f)))!!.groupValues[1].split(',').map { it.toFloat() }
        val b = Regex("\"max\":\\[([^\\]]+)\\]").find(json(head.copy(scale = 0.9f)))!!.groupValues[1].split(',').map { it.toFloat() }
        assertTrue(b[0] < a[0])
    }
}
