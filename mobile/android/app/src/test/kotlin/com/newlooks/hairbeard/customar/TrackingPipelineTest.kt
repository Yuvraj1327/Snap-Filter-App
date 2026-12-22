package com.newlooks.hairbeard.customar

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.abs
import kotlin.random.Random

class TrackingPipelineTest {
    private val n = 478

    private fun face(dx: Float = 0f, matrix: FloatArray? = PoseMath.matrixOf(0.0, 0.0, 0.0, 1.0, 0.0, 0.0, -50.0), noise: Float = 0f, rnd: Random = Random(1)) =
        RawFace(
            landmarks = FloatArray(n * 3) { i -> 0.5f + dx + (if (i % 3 == 2) 0f else (rnd.nextFloat() - 0.5f) * noise) },
            blendshapes = mapOf("jawOpen" to 0.2f, "mouthSmileLeft" to 0.1f),
            matrix = matrix,
        )

    @Test fun noFaceBeforeAnyFaceIsSearching() {
        val p = TrackingPipeline(TrackingConfig())
        val out = p.process(0.0, null)
        assertEquals(TrackingStatus.SEARCHING, out.status)
        assertFalse(out.faceFound)
        assertNull(out.rawLandmarks); assertNull(out.smoothedLandmarks)
    }

    @Test fun aFaceIsTrackedAndRawStaysSeparateFromSmoothed() {
        val p = TrackingPipeline(TrackingConfig())
        p.process(0.0, face(0f))
        val out = p.process(0.033, face(0.05f))
        assertEquals(TrackingStatus.TRACKING, out.status)
        assertTrue(out.faceFound)
        assertEquals(0.55f, out.rawLandmarks!![0], 1e-6f)          // raw is exactly what MediaPipe said
        assertTrue(out.smoothedLandmarks!![0] < 0.55f)               // smoothed lags a jump
        assertNotNull(out.rawPose); assertNotNull(out.smoothedPose)
    }

    @Test fun smoothingReducesJitterOnAStillFace() {
        val cfg = TrackingConfig()
        val p = TrackingPipeline(cfg)
        val rnd = Random(7)
        val raw = ArrayList<Double>(); val sm = ArrayList<Double>()
        for (i in 0 until 90) {
            val out = p.process(i / 30.0, face(noise = 0.01f, rnd = rnd))
            if (i >= 15) { raw += out.rawLandmarks!![0].toDouble(); sm += out.smoothedLandmarks!![0].toDouble() }
        }
        fun sd(v: List<Double>): Double { val m = v.average(); return Math.sqrt(v.sumOf { (it - m) * (it - m) } / v.size) }
        assertTrue("smoothed ${sd(sm)} should be well below raw ${sd(raw)}", sd(sm) < sd(raw) * 0.6)
    }

    @Test fun smoothingFollowsFastMovementWithBoundedLag() {
        val p = TrackingPipeline(TrackingConfig())
        var out: TrackingOutput? = null
        for (i in 0 until 30) out = p.process(i / 30.0, face(dx = i * 0.01f)) // 0.3 units/s steady motion
        val lag = abs(out!!.rawLandmarks!![0] - out.smoothedLandmarks!![0])
        assertTrue("lag $lag", lag < 0.08f)
    }

    @Test fun smoothingCanBeDisabledSoSmoothedEqualsRaw() {
        val p = TrackingPipeline(TrackingConfig(smoothingEnabled = false))
        p.process(0.0, face(0f))
        val out = p.process(0.033, face(0.05f))
        assertEquals(out.rawLandmarks!![0], out.smoothedLandmarks!![0], 0f)
    }

    @Test fun faceLossHoldsDuringGraceThenLostAndResets() {
        val p = TrackingPipeline(TrackingConfig(graceMs = 250))
        val seen = p.process(1.0, face(0f))
        val held = p.process(1.1, null)
        assertEquals(TrackingStatus.HELD, held.status)
        assertFalse(held.faceFound)
        assertNull(held.rawLandmarks)                              // nothing raw is invented
        assertSame(seen.smoothedLandmarks, held.smoothedLandmarks) // the last smoothed result is held
        val lost = p.process(1.4, null)
        assertEquals(TrackingStatus.LOST, lost.status)
        assertNull(lost.smoothedLandmarks); assertNull(lost.smoothedPose)
        assertEquals(TrackingStatus.LOST, p.process(2.0, null).status) // stays lost, no flapping
    }

    @Test fun aReturningFaceStartsFreshWithoutGlidingFromTheOldPosition() {
        val p = TrackingPipeline(TrackingConfig(graceMs = 100))
        p.process(0.0, face(0f)); p.process(0.033, face(0f))
        p.process(1.0, null); p.process(2.0, null) // lost
        val back = p.process(2.1, face(0.3f))
        assertEquals(TrackingStatus.TRACKING, back.status)
        assertEquals(back.rawLandmarks!![0], back.smoothedLandmarks!![0], 1e-6f)
    }

    @Test fun nonFiniteLandmarksAreCountedAndTreatedAsNoFace() {
        val p = TrackingPipeline(TrackingConfig())
        val bad = RawFace(FloatArray(n * 3) { Float.NaN }, emptyMap(), null)
        assertEquals(TrackingStatus.SEARCHING, p.process(0.0, bad).status)
        assertEquals(1, p.invalidFrames)
        p.process(0.033, face(0f))
        val held = p.process(0.066, bad)
        assertEquals(TrackingStatus.HELD, held.status)
        assertEquals(2, p.invalidFrames)
    }

    @Test fun anInvalidMatrixKeepsLandmarksButHasNoPose() {
        val p = TrackingPipeline(TrackingConfig())
        val out = p.process(0.0, face(matrix = FloatArray(16) { Float.NaN }))
        assertEquals(TrackingStatus.TRACKING, out.status)
        assertNotNull(out.rawLandmarks)
        assertNull(out.rawMatrix); assertNull(out.rawPose); assertNull(out.smoothedPose)
    }

    @Test fun smoothedRotationNeverFlipsAtTheQuaternionSignBoundary() {
        val p = TrackingPipeline(TrackingConfig())
        var last = 0.0
        for (i in 0 until 40) {
            val yaw = 170.0 + i * 0.5 // crosses 180 degrees where q and -q are the same rotation
            val out = p.process(i / 30.0, face(matrix = PoseMath.matrixOf(yaw, 0.0, 0.0, 1.0, 0.0, 0.0, -50.0)))
            val y = out.smoothedPose!!.yaw
            if (i > 0) assertTrue("jump at $i: $last -> $y", abs(((y - last + 540) % 360) - 180) < 20)
            last = y
        }
    }

    @Test fun configParsingUsesDefaultsAndClampsBadValues() {
        val d = TrackingConfig.fromMap(null)
        assertEquals("cpu", d.delegate)
        val c = TrackingConfig.fromMap(mapOf("delegate" to "GPU", "analysisLongSide" to 99999, "graceMs" to -5, "landmarks" to mapOf("beta" to 3.5), "x" to 1))
        assertEquals("gpu", c.delegate); assertEquals(1280, c.analysisLongSide); assertEquals(0L, c.graceMs)
        assertEquals(3.5, c.landmarks.beta, 0.0); assertEquals(d.landmarks.minCutoff, c.landmarks.minCutoff, 0.0)
        assertEquals("cpu", TrackingConfig.fromMap(mapOf("delegate" to "tpu")).delegate)
    }

    @Test fun registryAllowsOnlyOneOwnerAtATime() {
        ArSessionRegistry.release(ArSessionRegistry.FACE_TRACKING); ArSessionRegistry.release(ArSessionRegistry.CAMERA_KIT)
        assertTrue(ArSessionRegistry.tryAcquire(ArSessionRegistry.CAMERA_KIT))
        assertFalse(ArSessionRegistry.tryAcquire(ArSessionRegistry.FACE_TRACKING))
        ArSessionRegistry.release(ArSessionRegistry.FACE_TRACKING) // a non-owner cannot free it
        assertFalse(ArSessionRegistry.tryAcquire(ArSessionRegistry.FACE_TRACKING))
        ArSessionRegistry.release(ArSessionRegistry.CAMERA_KIT)
        assertTrue(ArSessionRegistry.tryAcquire(ArSessionRegistry.FACE_TRACKING))
        ArSessionRegistry.release(ArSessionRegistry.FACE_TRACKING)
    }

    @Test fun frameEventCarriesTheDocumentedKeys() {
        val p = TrackingPipeline(TrackingConfig())
        val out = p.process(0.0, face())
        val info = FrameInfo(1234L, 480, 640, 270, true, "front")
        val e = TrackingEvents.frame(info, out, FrameStats(30.0, 29.0, 12.5, 2, 0), "cpu")
        for (k in listOf("type", "schema", "timestampMs", "frameWidth", "frameHeight", "rotationDegrees", "mirrored", "facing", "status", "faceFound", "confidence", "delegate", "raw", "smoothed", "stats"))
            assertTrue("missing $k", e.containsKey(k))
        assertEquals("frame", e["type"]); assertEquals(true, e["mirrored"]); assertNull(e["confidence"])
        val lost = TrackingEvents.frame(info, TrackingPipeline(TrackingConfig()).process(0.0, null), FrameStats(0.0, 0.0, 0.0, 0, 0), "cpu")
        assertNull(lost["raw"]); assertNull(lost["smoothed"]); assertEquals("searching", lost["status"])
    }
}
