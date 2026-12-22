package com.newlooks.hairbeard.customar.render

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class RenderStatsTest {
    @Test
    fun reportsFpsAndFrameTimeOncePerWindow() {
        val s = RenderStats(windowNs = 1_000_000_000L)
        var snap: RenderStats.Snapshot? = null
        // 60 frames spaced 16.67 ms apart, 4 ms of CPU each.
        for (i in 0..60) {
            val r = s.frame(i * 16_666_667L, 4.0, true)
            if (r != null) snap = r
        }
        assertNotNull(snap)
        assertEquals(60.0, snap!!.fps, 1.5)
        assertEquals(4.0, snap.avgFrameMs, 1e-9)
        assertEquals(4.0, snap.maxFrameMs, 1e-9)
    }

    @Test
    fun noSnapshotBeforeTheWindowCloses() {
        val s = RenderStats()
        assertNull(s.frame(0, 1.0, true))
        assertNull(s.frame(500_000_000L, 1.0, true))
    }

    @Test
    fun skippedFramesAreCountedButNotAveraged() {
        val s = RenderStats(windowNs = 100L)
        s.frame(0, 2.0, true)
        s.frame(50, 99.0, false)
        val snap = s.frame(120, 4.0, true)!!
        assertEquals(2, snap.frames)
        assertEquals(1, snap.skipped)
        assertEquals(3.0, snap.avgFrameMs, 1e-9)
        assertEquals(2L, snap.totalFrames)
    }

    @Test
    fun maxFrameTimeAndResetBehave() {
        val s = RenderStats(windowNs = 100L)
        s.frame(0, 2.0, true)
        s.frame(50, 30.0, true)
        val snap = s.frame(120, 4.0, true)!!
        assertEquals(30.0, snap.maxFrameMs, 1e-9)
        // A new window starts clean.
        s.reset()
        assertNull(s.frame(1000, 1.0, true))
        val next = s.frame(1200, 1.0, true)!!
        assertEquals(2, next.frames)
        assertEquals(1.0, next.maxFrameMs, 1e-9)
    }

    @Test
    fun loadTrackerIsLatestWins() {
        val t = LoadTracker()
        val a = t.next()
        assertTrue(t.isCurrent(a))
        val b = t.next()
        assertFalse(t.isCurrent(a))
        assertTrue(t.isCurrent(b))
        t.cancelAll()
        assertFalse(t.isCurrent(b))
    }
}
