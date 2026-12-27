package com.newlooks.hairbeard.customar

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class StillPhotoMathTest {
    @Test
    fun exifOrientationsMapToTheOperationsThatMakeThemUpright() {
        assertEquals(StillPhotoMath.Upright(0, false, false), StillPhotoMath.uprightFor(1))
        assertEquals(StillPhotoMath.Upright(0, false, false), StillPhotoMath.uprightFor(0))
        assertEquals(StillPhotoMath.Upright(0, false, false), StillPhotoMath.uprightFor(99))
        assertEquals(StillPhotoMath.Upright(0, true, false), StillPhotoMath.uprightFor(2))
        assertEquals(StillPhotoMath.Upright(180, false, false), StillPhotoMath.uprightFor(3))
        assertEquals(StillPhotoMath.Upright(0, false, true), StillPhotoMath.uprightFor(4))
        assertEquals(StillPhotoMath.Upright(270, true, false), StillPhotoMath.uprightFor(5))
        assertEquals(StillPhotoMath.Upright(90, false, false), StillPhotoMath.uprightFor(6))
        assertEquals(StillPhotoMath.Upright(90, true, false), StillPhotoMath.uprightFor(7))
        assertEquals(StillPhotoMath.Upright(270, false, false), StillPhotoMath.uprightFor(8))
    }

    @Test
    fun quarterTurnsSwapTheAxes() {
        assertTrue(StillPhotoMath.uprightFor(6).swapsAxes)
        assertTrue(StillPhotoMath.uprightFor(8).swapsAxes)
        assertTrue(StillPhotoMath.uprightFor(5).swapsAxes)
        assertFalse(StillPhotoMath.uprightFor(3).swapsAxes)
        assertFalse(StillPhotoMath.uprightFor(1).swapsAxes)
    }

    @Test
    fun aBigPhotoIsShrunkKeepingItsAspectAndASmallOneIsLeftAlone() {
        assertEquals(1600 to 1200, StillPhotoMath.fitLongSide(4000, 3000))
        assertEquals(1200 to 1600, StillPhotoMath.fitLongSide(3000, 4000))
        assertEquals(800 to 600, StillPhotoMath.fitLongSide(800, 600))
        assertEquals("exactly at the limit", 1600 to 900, StillPhotoMath.fitLongSide(1600, 900))
        assertEquals("a thin panorama keeps at least one pixel", 1600 to 1, StillPhotoMath.fitLongSide(100000, 1))
    }

    @Test(expected = IllegalArgumentException::class)
    fun anEmptyImageIsRefused() {
        StillPhotoMath.fitLongSide(0, 100)
    }

    @Test
    fun decodingSkipsPixelsInPowersOfTwoButNeverBelowTheTarget() {
        assertEquals(1, StillPhotoMath.sampleSizeFor(1200, 900))
        assertEquals(1, StillPhotoMath.sampleSizeFor(3000, 2000))
        assertEquals(2, StillPhotoMath.sampleSizeFor(4000, 3000))
        assertEquals(4, StillPhotoMath.sampleSizeFor(8000, 6000))
        for ((w, h) in listOf(4000 to 3000, 8000 to 6000, 12000 to 9000, 2000 to 1500)) {
            val s = StillPhotoMath.sampleSizeFor(w, h)
            assertTrue("$w x $h sampled by $s keeps >= 1600", maxOf(w, h) / s >= 1600)
        }
    }
}
