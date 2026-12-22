package com.newlooks.hairbeard.customar

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class UprightFrameTest {
    private fun m(w: Int, h: Int, rot: Int, x: Float, y: Float) = UprightFrame.map(UprightFrame.matrixValues(w, h, rot), x, y)

    @Test
    fun sizeSwapsForQuarterTurnsOnly() {
        assertEquals(640 to 480, UprightFrame.uprightSize(640, 480, 0))
        assertEquals(480 to 640, UprightFrame.uprightSize(640, 480, 90))
        assertEquals(640 to 480, UprightFrame.uprightSize(640, 480, 180))
        assertEquals(480 to 640, UprightFrame.uprightSize(640, 480, 270))
        assertTrue(UprightFrame.swapsAxes(-90))
        assertFalse(UprightFrame.swapsAxes(360))
    }

    @Test
    fun aQuarterTurnClockwiseMovesTheSensorTopLeftToTheUprightTopRight() {
        // sensor 640x480 (landscape); rotating 90 clockwise gives 480x640 (portrait)
        assertEquals(480f to 0f, m(640, 480, 90, 0f, 0f))
        assertEquals(480f to 640f, m(640, 480, 90, 640f, 0f))
        assertEquals(0f to 640f, m(640, 480, 90, 640f, 480f))
        assertEquals(0f to 0f, m(640, 480, 90, 0f, 480f))
    }

    @Test
    fun threeQuartersAndHalfTurns() {
        assertEquals(0f to 640f, m(640, 480, 270, 0f, 0f))
        assertEquals(0f to 0f, m(640, 480, 270, 640f, 0f))
        assertEquals(480f to 0f, m(640, 480, 270, 640f, 480f))
        assertEquals(640f to 480f, m(640, 480, 180, 0f, 0f))
        assertEquals(0f to 0f, m(640, 480, 180, 640f, 480f))
    }

    @Test
    fun theCentreStaysTheCentreAndTheIdentityIsTheIdentity() {
        for (rot in listOf(0, 90, 180, 270)) {
            val (uw, uh) = UprightFrame.uprightSize(640, 480, rot)
            val c = m(640, 480, rot, 320f, 240f)
            assertEquals(uw / 2f, c.first, 1e-4f)
            assertEquals(uh / 2f, c.second, 1e-4f)
        }
        assertEquals(12f to 34f, m(640, 480, 0, 12f, 34f))
    }

    @Test
    fun fourQuarterTurnsAreAFullTurn() {
        var p = 100f to 50f
        var w = 640
        var h = 480
        repeat(4) {
            p = m(w, h, 90, p.first, p.second)
            val s = UprightFrame.uprightSize(w, h, 90)
            w = s.first
            h = s.second
        }
        assertEquals(100f, p.first, 1e-3f)
        assertEquals(50f, p.second, 1e-3f)
    }
}
