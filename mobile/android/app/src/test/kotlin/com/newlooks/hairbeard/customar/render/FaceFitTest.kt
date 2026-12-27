package com.newlooks.hairbeard.customar.render

import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.sin
import kotlin.math.tan
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class FaceFitTest {
    private val vfov = CanonicalFace.POSE_VFOV_DEG
    private val aspect = 0.75f

    /** A pose matrix (column-major, cm): uniform [scale], yaw about +Y, translation. */
    private fun pose(scale: Float = 1f, yawDeg: Double = 0.0, pitchDeg: Double = 0.0, tx: Float = 0f, ty: Float = 0f, tz: Float = -50f): FloatArray {
        val y = Math.toRadians(yawDeg)
        val p = Math.toRadians(pitchDeg)
        val cy = cos(y).toFloat(); val sy = sin(y).toFloat()
        val cp = cos(p).toFloat(); val sp = sin(p).toFloat()
        // R = Ry * Rx
        val r = floatArrayOf(
            cy, 0f, -sy, 0f,
            sy * sp, cp, cy * sp, 0f,
            sy * cp, -sp, cy * cp, 0f,
            0f, 0f, 0f, 1f,
        )
        for (i in 0 until 3) { r[i] *= scale; r[4 + i] *= scale; r[8 + i] *= scale }
        r[12] = tx; r[13] = ty; r[14] = tz
        return r
    }

    private fun mul(m: FloatArray, x: Float, y: Float, z: Float) = floatArrayOf(
        m[0] * x + m[4] * y + m[8] * z + m[12],
        m[1] * x + m[5] * y + m[9] * z + m[13],
        m[2] * x + m[6] * y + m[10] * z + m[14],
    )

    /** What MediaPipe would report for a canonical-frame point: normalised x/y of the image, z relative to the face depth. */
    private fun landmarkOf(m: FloatArray, x: Float, y: Float, z: Float): FloatArray {
        val c = mul(m, x, y, z)
        val tanV = tan(Math.toRadians(vfov / 2)).toFloat()
        val tanH = tanV * aspect
        val d = -c[2]
        val d0 = -m[14]
        return floatArrayOf((c[0] / (tanH * d) + 1f) / 2f, (1f - c[1] / (tanV * d)) / 2f, (d - d0) / (2f * tanH * d0))
    }

    /** Landmark array with the three points the fitter reads, at their canonical positions, placed by [m] and optionally widened. */
    private fun face(m: FloatArray, widen: Float = 1f, chinDy: Float = 0f, foreheadDy: Float = 0f): FloatArray {
        val lm = FloatArray(478 * 3)
        fun put(i: Int, x: Float, y: Float, z: Float) {
            val l = landmarkOf(m, x, y, z)
            lm[i * 3] = l[0]; lm[i * 3 + 1] = l[1]; lm[i * 3 + 2] = l[2]
        }
        put(CanonicalFace.CHEEK_L, -CanonicalFace.CHEEK_HALF_WIDTH_CM * widen, 0f, 1f)
        put(CanonicalFace.CHEEK_R, CanonicalFace.CHEEK_HALF_WIDTH_CM * widen, 0f, 1f)
        put(CanonicalFace.CHIN, 0f, CanonicalFace.CHIN_Y_CM + chinDy, 5f)
        put(CanonicalFace.FOREHEAD, 0f, CanonicalFace.FOREHEAD_Y_CM + foreheadDy, CanonicalFace.FOREHEAD_Z_CM)
        return lm
    }

    @Test
    fun unprojectionRoundTripsForAnyPose() {
        for ((yaw, pitch, scale, tz) in listOf(
            listOf(0.0, 0.0, 1.0, -50.0), listOf(25.0, 0.0, 1.0, -40.0), listOf(-30.0, 10.0, 1.1, -60.0), listOf(0.0, -20.0, 0.9, -35.0),
        )) {
            val m = pose(scale.toFloat(), yaw, pitch, 2f, -1f, tz.toFloat())
            for ((x, y, z) in listOf(Triple(-7.6f, 0f, 1f), Triple(0f, -9.4f, 5f), Triple(3f, 8f, 4f))) {
                val lm = FloatArray(3 * 3)
                val l = landmarkOf(m, x, y, z)
                lm[3] = l[0]; lm[4] = l[1]; lm[5] = l[2]
                val back = FaceFit.landmarkInCanonical(lm, 1, m, aspect)
                assertNotNull(back)
                assertEquals("x for yaw $yaw", x, back!![0], 0.02f)
                assertEquals("y for yaw $yaw", y, back[1], 0.02f)
                assertEquals("z for yaw $yaw", z, back[2], 0.05f)
            }
        }
    }

    @Test
    fun degeneratePosesAndOutOfRangeLandmarksGiveNull() {
        val lm = FloatArray(30)
        assertNull("index outside the array", FaceFit.landmarkInCanonical(lm, 10, pose(), aspect))
        assertNull("face behind the camera", FaceFit.landmarkInCanonical(lm, 1, pose(tz = 5f), aspect))
        assertNull("zero scale", FaceFit.landmarkInCanonical(lm, 1, pose(scale = 0f), aspect))
        assertNull(FaceFit.measure(lm, pose(tz = -0.5f), aspect))
    }

    @Test
    fun theCanonicalFaceMeasuresAsTheCanonicalFace() {
        val m = pose(tx = 3f, ty = 2f, tz = -45f, yawDeg = 8.0)
        val measure = FaceFit.measure(face(m), m, aspect)!!
        assertEquals(CanonicalFace.CHEEK_HALF_WIDTH_CM, measure.halfWidthCm, 0.05f)
        assertEquals(CanonicalFace.CHIN_Y_CM, measure.chinYCm, 0.05f)
    }

    private val hair = FitProfile(kind = "hair", offsetCm = floatArrayOf(0f, 2.7f, -4.2f), adaptRange = 0.10f)
    private val beard = FitProfile(
        kind = "beard", offsetCm = floatArrayOf(0f, 2.45f, -3.9f), adaptChin = true, chinModelYCm = -11.8f, adaptRange = 0.10f,
    )

    @Test
    fun aWiderFaceWidensTheHairAndIsClamped() {
        val m = pose()
        val f = FaceFit.factors(hair, FaceFit.measure(face(m, widen = 1.06f), m, aspect))
        assertEquals(1.06f, f.sx, 0.01f)
        assertEquals(1f, f.sy, 1e-6f)
        assertEquals(f.sx, f.sz, 1e-6f)
        val huge = FaceFit.factors(hair, FaceFit.measure(face(m, widen = 1.4f), m, aspect))
        assertEquals("clamped to 1 + range", 1.10f, huge.sx, 1e-5f)
        val tiny = FaceFit.factors(hair, FaceFit.measure(face(m, widen = 0.6f), m, aspect))
        assertEquals("clamped to 1 - range", 0.90f, tiny.sx, 1e-5f)
    }

    @Test
    fun theBeardChinFollowsTheMeasuredChin() {
        val m = pose()
        val canonical = FaceFit.factors(beard, FaceFit.measure(face(m), m, aspect))
        // offset 2.45 - (-9.403) = 11.853 over 11.8
        assertEquals(1.0045f, canonical.sy, 0.01f)
        val longer = FaceFit.factors(beard, FaceFit.measure(face(m, chinDy = -0.8f), m, aspect))
        assertTrue("a longer face stretches the beard", longer.sy > canonical.sy + 0.04f)
        // The chin point of the model (y = -11.8 cm) lands on the measured chin when not clamped.
        val chinY = CanonicalFace.CHIN_Y_CM - 0.8f
        val landed = beard.offsetCm[1] + longer.sy * beard.chinModelYCm
        assertEquals(chinY, landed, 0.1f)
    }

    @Test
    fun aHigherForeheadLengthensTheHairAndALowerOneShortensIt() {
        val m = pose()
        val canonical = FaceFit.factors(hair, FaceFit.measure(face(m), m, aspect))
        assertEquals("the template forehead needs no change", 1f, canonical.sy, 0.01f)
        val high = FaceFit.factors(hair, FaceFit.measure(face(m, foreheadDy = 0.5f), m, aspect))
        val low = FaceFit.factors(hair, FaceFit.measure(face(m, foreheadDy = -0.5f), m, aspect))
        assertTrue("higher forehead stretches the hair", high.sy > 1.02f)
        assertTrue("lower forehead shrinks the hair", low.sy < 0.98f)
        // The model hairline (template forehead height) lands on the measured one.
        val measured = CanonicalFace.FOREHEAD_Y_CM + 0.5f
        val landed = hair.offsetCm[1] + high.sy * (CanonicalFace.FOREHEAD_Y_CM - hair.offsetCm[1])
        assertEquals(measured, landed, 0.1f)
        val huge = FaceFit.factors(hair, FaceFit.measure(face(m, foreheadDy = 4f), m, aspect))
        assertEquals("clamped to 1 + range", 1.10f, huge.sy, 1e-5f)
    }

    @Test
    fun hairlineAdaptationCanBeSwitchedOffPerProfile() {
        val m = pose()
        val off = hair.copy(adaptHairline = false)
        val f = FaceFit.factors(off, FaceFit.measure(face(m, foreheadDy = 0.6f), m, aspect))
        assertEquals(1f, f.sy, 1e-6f)
    }

    @Test
    fun aMissingForeheadLeavesTheHairHeightAlone() {
        val f = FaceFit.factors(hair, FaceMeasure(CanonicalFace.CHEEK_HALF_WIDTH_CM, CanonicalFace.CHIN_Y_CM))
        assertEquals(1f, f.sy, 1e-6f)
    }

    @Test
    fun theShapeAdapterSmoothsTheForeheadAndIgnoresTurnedHeads() {
        val a = ShapeAdapter()
        a.update(FaceMeasure(7.6f, -9.4f, 8.0f), 0f, 0f, 33f)
        assertEquals(8.0f, a.current()!!.foreheadYCm, 1e-6f)
        a.update(FaceMeasure(7.6f, -9.4f, 9.0f), 0f, 0f, 33f)
        val f = a.current()!!.foreheadYCm
        assertTrue("moved towards the new value, not all the way", f > 8.0f && f < 9.0f)
        a.update(FaceMeasure(7.6f, -9.4f, 12.0f), 40f, 0f, 33f)
        assertEquals("a turned head is not measured", f, a.current()!!.foreheadYCm, 1e-6f)
    }

    @Test
    fun noMeasurementMeansNoChange() {
        assertEquals(ShapeFactors.IDENTITY, FaceFit.factors(hair, null))
        assertEquals(ShapeFactors.IDENTITY, FaceFit.factors(beard, null))
    }

    @Test
    fun theModelMatrixPutsTheModelOriginAtTheOffsetInTheFaceFrame() {
        val m = pose(tx = 1f, ty = 2f, tz = -50f)
        val out = FaceFit.modelMatrixMetres(m, hair, ShapeFactors.IDENTITY)
        // origin of the model -> face frame (0, 2.7, -4.2) cm -> camera (1, 4.7, -54.2) cm -> metres
        assertEquals(0.01f, out[12], 1e-6f)
        assertEquals(0.047f, out[13], 1e-6f)
        assertEquals(-0.542f, out[14], 1e-6f)
        // a model point 0.1 m along +x is 0.1 m along the face's x
        val p = mul(out, 0.1f, 0f, 0f)
        assertEquals(0.01f + 0.1f, p[0], 1e-5f)
    }

    @Test
    fun theMatrixKeepsTheFaceRotationAndAppliesTheUserFactors() {
        val m = pose(yawDeg = 30.0, tz = -40f)
        val out = FaceFit.modelMatrixMetres(m, beard, ShapeFactors(1.1f, 0.95f, 1.02f))
        // The x basis vector has length sx * (face scale 1) in metres per model metre.
        val bx = kotlin.math.sqrt(out[0] * out[0] + out[1] * out[1] + out[2] * out[2])
        val by = kotlin.math.sqrt(out[4] * out[4] + out[5] * out[5] + out[6] * out[6])
        val bz = kotlin.math.sqrt(out[8] * out[8] + out[9] * out[9] + out[10] * out[10])
        assertEquals(1.1f, bx, 1e-4f)
        assertEquals(0.95f, by, 1e-4f)
        assertEquals(1.02f, bz, 1e-4f)
        // the yaw is preserved: x axis direction turned by 30 degrees
        assertEquals(cos(Math.toRadians(30.0)).toFloat(), out[0] / bx, 1e-4f)
    }

    @Test
    fun aFaceTwiceAsBigGivesAModelTwiceAsBig() {
        val a = FaceFit.modelMatrixMetres(pose(scale = 1f), hair, ShapeFactors.IDENTITY)
        val b = FaceFit.modelMatrixMetres(pose(scale = 2f), hair, ShapeFactors.IDENTITY)
        assertEquals(2f * a[0], b[0], 1e-5f)
        assertEquals(2f * a[5], b[5], 1e-5f)
    }

    @Test
    fun theVisibleFovAccountsForTheCoverCrop() {
        // The view has the image's aspect: the whole 63 degrees are visible.
        assertEquals(63.0, FaceFit.visibleVfovDeg(480, 640, 1080, 1440), 1e-6)
        // A taller phone (9:19.5) than the 3:4 image: height fits, width is cropped: still the full vertical field.
        assertEquals(63.0, FaceFit.visibleVfovDeg(480, 640, 1080, 2340), 1e-6)
        // A wider view (landscape-ish 1:1) than the image: the image is scaled to the width and the top/bottom are cropped.
        val square = FaceFit.visibleVfovDeg(480, 640, 1000, 1000)
        assertTrue("cropped vertically => smaller field ($square)", square < 63.0 && square > 40.0)
        val expected = Math.toDegrees(2 * Math.atan(Math.tan(Math.toRadians(31.5)) * (480.0 / 640.0)))
        assertEquals(expected, square, 1e-6)
        assertEquals(63.0, FaceFit.visibleVfovDeg(0, 640, 1000, 1000), 1e-9)
    }

    @Test
    fun projectionPutsTheOpticalAxisInTheMiddleAndRespectsTheFov() {
        val ident = FloatArray(16).also { it[0] = 1f; it[5] = 1f; it[10] = 1f; it[15] = 1f; it[14] = -0.5f }
        val c = FaceFit.projectToView(ident, 0f, 0f, 0f, 63.0, 0.75f)!!
        assertEquals(0.5f, c[0], 1e-6f)
        assertEquals(0.5f, c[1], 1e-6f)
        // a point at the top edge of the field of view lands at y = 0
        val half = (0.5 * tan(Math.toRadians(31.5))).toFloat()
        val top = FaceFit.projectToView(ident, 0f, half, 0f, 63.0, 0.75f)!!
        assertEquals(0f, top[1], 1e-5f)
        assertNull("behind the camera", FaceFit.projectToView(ident, 0f, 0f, 1f, 63.0, 0.75f))
    }

    @Test
    fun jawWeightIsScaledAndClamped() {
        assertEquals(0f, FaceFit.jawWeight(null, 1.2f), 0f)
        assertEquals(0.6f, FaceFit.jawWeight(0.5f, 1.2f), 1e-6f)
        assertEquals(1f, FaceFit.jawWeight(0.9f, 1.2f), 0f)
        assertEquals(0f, FaceFit.jawWeight(-1f, 1.2f), 0f)
    }

    @Test
    fun theShapeAdapterIgnoresTurnedHeadsAndSmooths() {
        val a = ShapeAdapter()
        assertNull(a.current())
        a.update(FaceMeasure(7.7f, -9.4f), yawDeg = 40f, pitchDeg = 0f, dtMs = 33f)
        assertNull(a.current())
        assertEquals(0, a.samples)
        a.update(FaceMeasure(7.0f, -9.0f), 0f, 0f, 33f)
        assertEquals(7.0f, a.current()!!.halfWidthCm, 1e-6f)
        for (i in 0 until 200) a.update(FaceMeasure(8.0f, -10.0f), 5f, 5f, 33f)
        val c = a.current()!!
        assertTrue("converges towards the new measurement (${c.halfWidthCm})", abs(c.halfWidthCm - 8.0f) < 0.02f)
        // one outlier moves it only a little
        a.update(FaceMeasure(12f, -10f), 0f, 0f, 33f)
        assertTrue(a.current()!!.halfWidthCm < 8.4f)
        a.update(FaceMeasure(8f, -10f), 0f, 30f, 33f)
        // -19deg (the reference's "looking down" pose) used to pass the old 25deg gate and bias the chin by +28%
        val chinBefore = a.current()!!.chinYCm
        a.update(FaceMeasure(8f, -13f), 0f, -19f, 33f)
        assertEquals("a head tipped 19deg is not measured", chinBefore, a.current()!!.chinYCm, 1e-6f)
        a.reset()
        assertNull(a.current())
        assertEquals(0, a.samples)
    }
}
