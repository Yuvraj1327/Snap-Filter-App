package com.newlooks.hairbeard.customar.render

import com.newlooks.hairbeard.customar.PoseMath
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.sin
import org.junit.Assert.assertEquals
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test

class PosePredictorTest {
    private fun yawPose(yawDeg: Double, tx: Float = 0f, tz: Float = -50f): FloatArray {
        val y = Math.toRadians(yawDeg)
        val c = cos(y).toFloat(); val s = sin(y).toFloat()
        return floatArrayOf(c, 0f, -s, 0f, 0f, 1f, 0f, 0f, s, 0f, c, 0f, tx, 0f, tz, 1f)
    }

    private fun yawOf(m: FloatArray) = PoseMath.poseOf(m).yaw

    /** Feeds a head turning at [degPerSec] for [steps] samples at 30 fps; returns the last pose and time. */
    private fun turn(p: PosePredictor, degPerSec: Double, steps: Int, tx: (Int) -> Float = { 0f }): Pair<FloatArray, Double> {
        var last = yawPose(0.0)
        var t = 0.0
        for (i in 0 until steps) {
            t = i / 30.0
            last = yawPose(degPerSec * t, tx(i))
            p.update(t, last)
        }
        return last to t
    }

    @Test
    fun aStillHeadIsNeverPredicted() {
        val p = PosePredictor()
        val (m, _) = turn(p, 0.0, 20)
        assertSame("no velocity, nothing to extrapolate", m, p.predict(0.05, m))
    }

    @Test
    fun noPredictionBeforeTwoSamplesOrWithoutAHorizon() {
        val p = PosePredictor()
        val m = yawPose(10.0)
        assertSame(m, p.predict(0.05, m))
        p.update(0.0, m)
        assertSame(m, p.predict(0.05, m))
        p.update(0.033, yawPose(12.0))
        assertSame(m, p.predict(0.0, m))
        assertSame(m, p.predict(-1.0, m))
    }

    @Test
    fun aTurningHeadIsCarriedForwardByTheHorizon() {
        val p = PosePredictor()
        val rate = 120.0 // a quick turn, deg/s
        val (m, _) = turn(p, rate, 30)
        val horizon = 0.04
        val predicted = p.predict(horizon, m)
        val gained = yawOf(predicted) - yawOf(m)
        // 120 deg/s * 40 ms = 4.8 deg: the smoothed velocity has converged after 30 samples.
        assertEquals(rate * horizon, gained, 0.6)
        assertTrue("same turning direction", gained > 0)
    }

    @Test
    fun turningTheOtherWayPredictsTheOtherWay() {
        val p = PosePredictor()
        val (m, _) = turn(p, -120.0, 30)
        assertTrue(yawOf(p.predict(0.04, m)) < yawOf(m) - 3.0)
    }

    @Test
    fun aSlowDriftBelowTheDeadBandIsLeftAlone() {
        val p = PosePredictor()
        val (m, _) = turn(p, 4.0, 30) // 4 deg/s is hand tremor, not a turn
        assertSame(m, p.predict(0.05, m))
    }

    @Test
    fun theRotationPredictionIsCappedWhateverTheVelocity() {
        val p = PosePredictor()
        val (m, _) = turn(p, 900.0, 12) // an absurd velocity (a tracking glitch)
        val gained = abs(yawOf(p.predict(0.5, m)) - yawOf(m))
        assertTrue("never more than the cap, was $gained", gained <= 10.5)
    }

    @Test
    fun aMovingHeadIsCarriedForwardAndCapped() {
        val p = PosePredictor()
        val (m, _) = turn(p, 0.0, 30) { it * 0.5f } // 15 cm/s sideways
        val moved = p.predict(0.04, m)
        assertEquals(15.0 * 0.04, (moved[12] - m[12]).toDouble(), 0.15)
        val far = p.predict(5.0, m)
        assertTrue("shift capped at 3 cm, was ${far[12] - m[12]}", far[12] - m[12] <= 3.01f)
        assertEquals("depth and height are untouched by a sideways move", m[14], moved[14], 1e-3f)
    }

    @Test
    fun theInputMatrixIsNeverModified() {
        val p = PosePredictor()
        val (m, _) = turn(p, 120.0, 30)
        val copy = m.copyOf()
        p.predict(0.04, m)
        assertTrue(copy.contentEquals(m))
    }

    @Test
    fun aGapInSamplesForgetsTheVelocity() {
        val p = PosePredictor()
        val (m, t) = turn(p, 120.0, 30)
        val after = yawPose(200.0)
        p.update(t + 1.0, after) // a second later: the old velocity says nothing about now
        assertSame(after, p.predict(0.04, after))
    }

    @Test
    fun resetForgetsEverything() {
        val p = PosePredictor()
        val (m, _) = turn(p, 120.0, 30)
        p.reset()
        assertSame(m, p.predict(0.04, m))
        assertEquals(0, p.sampleCount)
    }

    @Test
    fun theQuaternionSignFlipDoesNotCreateAFakeSpin() {
        val p = PosePredictor()
        // Turning through yaw 180 deg: the quaternion's sign can flip there; the rotation must stay continuous.
        var t = 0.0
        var m = yawPose(170.0)
        for (i in 0 until 12) {
            t = i / 30.0
            m = yawPose(170.0 + 20.0 * t)
            p.update(t, m)
        }
        val predicted = p.predict(0.04, m)
        val a = PoseMath.quaternionOf(m)
        val b = PoseMath.quaternionOf(predicted)
        val dot = abs(a[0] * b[0] + a[1] * b[1] + a[2] * b[2] + a[3] * b[3])
        assertTrue("a tiny step, not a flip (dot=$dot)", dot > 0.9999)
    }

    /**
     * SYNTHETIC benchmark, not a measurement on a device: a head turning at a constant 100 deg/s is observed with a 55 ms pipeline
     * delay; compare the angular error of the displayed pose with and without extrapolation. It only shows that the maths removes
     * the lag it models; the real latency and the real gain must be measured on physical devices.
     */
    @Test
    fun syntheticLagIsReducedByPrediction() {
        val rate = 100.0
        val latencyMs = 55.0
        val previewLatencyMs = 45.0
        val p = PosePredictor()
        var errPlain = 0.0
        var errPredicted = 0.0
        var n = 0
        val frame = 1.0 / 30.0
        for (i in 0 until 40) {
            val t = i * frame
            val analysedAt = t + latencyMs / 1e3
            // The sample describes the head at time t, and arrives at analysedAt.
            val sample = yawPose(rate * t)
            p.update(analysedAt, sample)
            if (i < 15) continue
            // Drawn 10 ms later: the age of the sample is 10 ms + the analysis delay; the picture on screen is previewLatencyMs old.
            val drawAt = analysedAt + 0.010
            val truthNow = rate * (drawAt - previewLatencyMs / 1e3)
            val horizon = ((drawAt - analysedAt) * 1e3 + latencyMs - previewLatencyMs).coerceIn(0.0, 70.0) / 1e3
            errPlain += abs(yawOf(sample) - truthNow)
            errPredicted += abs(yawOf(p.predict(horizon, sample)) - truthNow)
            n++
        }
        val plain = errPlain / n
        val predicted = errPredicted / n
        println("synthetic lag benchmark: mean yaw error without prediction %.2f deg, with prediction %.2f deg".format(plain, predicted))
        assertTrue("prediction reduces the synthetic lag error ($plain -> $predicted)", predicted < plain * 0.5)
    }
}
