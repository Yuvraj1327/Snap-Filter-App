package com.newlooks.hairbeard.customar.render

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Test

class RenderMathTest {
    private fun scaleMatrix(s: Float) = RenderMath.identity().also {
        it[0] = s
        it[5] = s
        it[10] = s
    }

    @Test
    fun identityIsValidAndMultiplyByIdentityIsNoOp() {
        val t = RenderMath.translation(1f, 2f, -3f)
        assertArrayEquals(t, RenderMath.multiply(RenderMath.identity(), t), 1e-6f)
        assertArrayEquals(t, RenderMath.multiply(t, RenderMath.identity()), 1e-6f)
        assertNotNull(RenderMath.validated(t))
    }

    @Test
    fun multiplyAppliesRightOperandFirst() {
        // scale 2 then translate (1,0,0): the point (1,0,0) ends at x = 3.
        val m = RenderMath.multiply(RenderMath.translation(1f, 0f, 0f), scaleMatrix(2f))
        val x = m[0] * 1f + m[12]
        assertEquals(3f, x, 1e-6f)
    }

    @Test
    fun rejectsNonFiniteWrongSizeAndPerspectiveMatrices() {
        assertNull(RenderMath.validated(null))
        assertNull(RenderMath.validated(FloatArray(15)))
        assertNull(RenderMath.validated(RenderMath.identity().also { it[12] = Float.NaN }))
        assertNull(RenderMath.validated(RenderMath.identity().also { it[5] = Float.POSITIVE_INFINITY }))
        assertNull(RenderMath.validated(RenderMath.identity().also { it[3] = 0.5f }))
        assertNull(RenderMath.validated(RenderMath.identity().also { it[15] = 2f }))
    }

    @Test
    fun rejectsCollapsedAndExplodingScale() {
        assertNull(RenderMath.validated(scaleMatrix(0f)))
        assertNull(RenderMath.validated(scaleMatrix(1e-6f)))
        assertNull(RenderMath.validated(scaleMatrix(1e6f)))
        assertNotNull(RenderMath.validated(scaleMatrix(0.5f)))
    }

    @Test
    fun validatedReturnsACopy() {
        val m = RenderMath.identity()
        val v = RenderMath.validated(m)!!
        v[12] = 9f
        assertEquals(0f, m[12], 0f)
    }

    @Test
    fun facePoseCentimetresBecomeMetresKeepingRotationAndScale() {
        // yaw 90 degrees about +Y, scale 1.1, translation (10, 20, -50) cm.
        val m = RenderMath.identity()
        m[0] = 0f; m[2] = -1.1f
        m[5] = 1.1f
        m[8] = 1.1f; m[10] = 0f
        m[12] = 10f; m[13] = 20f; m[14] = -50f
        val out = RenderMath.facePoseCmToMetres(m)!!
        assertEquals(0.10f, out[12], 1e-6f)
        assertEquals(0.20f, out[13], 1e-6f)
        assertEquals(-0.50f, out[14], 1e-6f)
        // The rotation/scale block is untouched.
        for (i in listOf(0, 1, 2, 4, 5, 6, 8, 9, 10)) assertEquals(m[i], out[i], 0f)
        // The input was not modified.
        assertEquals(10f, m[12], 0f)
    }

    @Test
    fun facePoseConversionRejectsGarbage() {
        assertNull(RenderMath.facePoseCmToMetres(null))
        assertNull(RenderMath.facePoseCmToMetres(FloatArray(16)))
        assertNull(RenderMath.facePoseCmToMetres(RenderMath.identity().also { it[13] = Float.NaN }))
    }

    @Test
    fun toFloatArrayAcceptsTheChannelContainers() {
        assertArrayEquals(floatArrayOf(1f, 2f), toFloatArray(doubleArrayOf(1.0, 2.0)), 0f)
        assertArrayEquals(floatArrayOf(1f, 2f), toFloatArray(floatArrayOf(1f, 2f)), 0f)
        assertArrayEquals(floatArrayOf(1f, 2f), toFloatArray(listOf(1, 2.0)), 0f)
        assertNull(toFloatArray(listOf(1, "x")))
        assertNull(toFloatArray("nope"))
        assertNull(toFloatArray(null))
    }
}
