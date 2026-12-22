package com.newlooks.hairbeard.customar

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class PoseMathTest {
    private fun near(expected: Double, actual: Double, tol: Double = 1e-3) = assertEquals(expected, actual, tol)

    @Test fun identityMatrixHasZeroAngles() {
        val m = PoseMath.matrixOf(0.0, 0.0, 0.0, 1.0, 0.0, 0.0, -50.0)
        val p = PoseMath.poseOf(PoseMath.normalizeMatrix(m)!!)
        near(0.0, p.yaw); near(0.0, p.pitch); near(0.0, p.roll); near(1.0, p.scale); near(-50.0, p.tz)
    }

    @Test fun anglesRoundTripForCombinedRotations() {
        for (yaw in listOf(-60.0, -20.0, 0.0, 15.0, 55.0))
            for (pitch in listOf(-35.0, 0.0, 25.0))
                for (roll in listOf(-30.0, 0.0, 40.0)) {
                    val m = PoseMath.matrixOf(yaw, pitch, roll, 1.2, 3.0, -4.0, -45.0)
                    val p = PoseMath.poseOf(PoseMath.normalizeMatrix(m)!!)
                    near(yaw, p.yaw, 1e-2); near(pitch, p.pitch, 1e-2); near(roll, p.roll, 1e-2)
                    near(1.2, p.scale, 1e-3); near(3.0, p.tx); near(-4.0, p.ty); near(-45.0, p.tz)
                }
    }

    @Test fun turningTheNoseTowardsImageRightIsPositiveYaw() {
        // Canonical +Z (the nose direction) must point to camera +X for a positive yaw.
        val m = PoseMath.matrixOf(30.0, 0.0, 0.0, 1.0, 0.0, 0.0, -40.0)
        assertTrue(m[8] > 0f) // column 2, x component
        assertTrue(PoseMath.poseOf(m).yaw > 29.0)
    }

    @Test fun lookingUpIsPositivePitch() {
        val m = PoseMath.matrixOf(0.0, 20.0, 0.0, 1.0, 0.0, 0.0, -40.0)
        assertTrue(m[9] > 0f) // forward axis gains +Y
        near(20.0, PoseMath.poseOf(m).pitch, 1e-2)
    }

    @Test fun rowMajorInputIsDetectedAndTransposed() {
        val col = PoseMath.matrixOf(25.0, -10.0, 15.0, 1.0, 2.0, 3.0, -60.0)
        val row = FloatArray(16) { i -> col[(i % 4) * 4 + i / 4] } // transpose: row-major packing
        val n = PoseMath.normalizeMatrix(row)
        assertNotNull(n)
        for (i in 0 until 16) assertEquals(col[i], n!![i], 1e-6f)
    }

    @Test fun invalidMatricesAreRejected() {
        assertNull(PoseMath.normalizeMatrix(null))
        assertNull(PoseMath.normalizeMatrix(FloatArray(15)))
        assertNull(PoseMath.normalizeMatrix(FloatArray(16) { Float.NaN }))
        assertNull(PoseMath.normalizeMatrix(FloatArray(16) { 1f })) // last row is not [0 0 0 1]
        assertNull(PoseMath.normalizeMatrix(FloatArray(16).also { it[15] = 1f })) // zero scale
    }

    @Test fun quaternionRoundTripPreservesTheRotation() {
        val m = PoseMath.matrixOf(40.0, 15.0, -25.0, 0.9, 1.0, 2.0, -55.0)
        val q = PoseMath.quaternionOf(m)
        val back = PoseMath.matrixFrom(q, 0.9, 1.0, 2.0, -55.0)
        for (i in 0 until 16) assertEquals(m[i], back[i], 1e-4f)
    }
}
