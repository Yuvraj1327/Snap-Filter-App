package com.newlooks.hairbeard.customar.render

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class QualityGovernorTest {
    @Test
    fun startsAtTheBestSetting() {
        assertEquals(4, QualityGovernor().samples)
    }

    @Test
    fun aFastDeviceNeverStepsDown() {
        val g = QualityGovernor()
        repeat(50) { assertNull(g.onWindow(6.0, 30)) }
        assertEquals(4, g.samples)
    }

    @Test
    fun oneSlowWindowIsForgivenTwoConsecutiveAreNot() {
        val g = QualityGovernor()
        assertNull(g.onWindow(15.0, 30))
        assertNull("a fast window resets the streak", g.onWindow(6.0, 30))
        assertNull(g.onWindow(15.0, 30))
        assertEquals(2, g.onWindow(15.0, 30))
        assertEquals(2, g.samples)
    }

    @Test
    fun keepsSteppingDownToOffAndThenStops() {
        val g = QualityGovernor()
        g.onWindow(20.0, 30); g.onWindow(20.0, 30)
        assertEquals(2, g.samples)
        g.onWindow(20.0, 30)
        assertEquals(0, g.onWindow(20.0, 30))
        repeat(10) { assertNull(g.onWindow(30.0, 30)) }
        assertEquals(0, g.samples)
    }

    @Test
    fun neverStepsBackUp() {
        val g = QualityGovernor()
        g.onWindow(20.0, 30); g.onWindow(20.0, 30)
        repeat(30) { assertNull(g.onWindow(2.0, 30)) }
        assertEquals(2, g.samples)
    }

    @Test
    fun windowsWithTooFewFramesCountForNothing() {
        val g = QualityGovernor()
        // A model loading starves the render thread: those windows must not cost the user their anti-aliasing.
        repeat(20) { assertNull(g.onWindow(80.0, 3)) }
        assertEquals(4, g.samples)
        assertNull(g.onWindow(15.0, 30))
        assertNull("sparse window between slow ones does not reset or advance", g.onWindow(80.0, 2))
        assertEquals(2, g.onWindow(15.0, 30))
    }

    @Test
    fun aSevereThermalStateStepsDownAtOnce() {
        val g = QualityGovernor()
        assertEquals(2, g.onWindow(5.0, 30, thermalSevere = true))
        assertEquals(0, g.onWindow(5.0, 30, thermalSevere = true))
        assertNull(g.onWindow(5.0, 30, thermalSevere = true))
    }

    @Test
    fun aNewSurfaceStartsOverFromTheBest() {
        val g = QualityGovernor()
        g.onWindow(20.0, 30); g.onWindow(20.0, 30)
        g.reset()
        assertEquals(4, g.samples)
    }
}
