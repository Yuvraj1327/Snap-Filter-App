package com.newlooks.hairbeard.customar

/**
 * Turning a camera frame upright. CameraX reports `rotationDegrees`: the CLOCKWISE rotation that makes the sensor image upright.
 *
 * The first version handed that number to MediaPipe's `ImageProcessingOptions.setRotationDegrees` and let MediaPipe rotate. On a
 * real face (emulator, phase 4) that returned landmarks and a pose matrix in a frame that was turned by 90 degrees against the
 * upright image: the mesh landed in the wrong place and the head looked rolled by about 85 degrees (the centre of the mesh was the
 * real face centre rotated 90 degrees about the image centre). Rotating the bitmap ourselves, and passing rotation 0, gives
 * upright landmarks and a matching matrix; it is also what MediaPipe's own camera samples do. So this is the one place that
 * decides how a frame is rotated.
 *
 * Pure maths (no Android types) so it is unit-tested on the JVM.
 */
internal object UprightFrame {
    /** Width and height of the frame after the clockwise [rotationDegrees] (a multiple of 90). */
    fun uprightSize(width: Int, height: Int, rotationDegrees: Int): Pair<Int, Int> =
        if (swapsAxes(rotationDegrees)) height to width else width to height

    fun swapsAxes(rotationDegrees: Int): Boolean = Math.floorMod(rotationDegrees, 360).let { it == 90 || it == 270 }

    /**
     * The 3x3 affine matrix (row-major, `android.graphics.Matrix.setValues` order: MSCALE_X, MSKEW_X, MTRANS_X, MSKEW_Y, MSCALE_Y,
     * MTRANS_Y, persp...) that maps a source pixel to its place in the upright frame.
     *
     *     90 cw  : (x, y) -> (srcH - y, x)
     *     180    : (x, y) -> (srcW - x, srcH - y)
     *     270 cw : (x, y) -> (y, srcW - x)
     */
    fun matrixValues(srcWidth: Int, srcHeight: Int, rotationDegrees: Int): FloatArray {
        val w = srcWidth.toFloat()
        val h = srcHeight.toFloat()
        return when (Math.floorMod(rotationDegrees, 360)) {
            90 -> floatArrayOf(0f, -1f, h, 1f, 0f, 0f, 0f, 0f, 1f)
            180 -> floatArrayOf(-1f, 0f, w, 0f, -1f, h, 0f, 0f, 1f)
            270 -> floatArrayOf(0f, 1f, 0f, -1f, 0f, w, 0f, 0f, 1f)
            else -> floatArrayOf(1f, 0f, 0f, 0f, 1f, 0f, 0f, 0f, 1f)
        }
    }

    /** Applies [matrixValues] to a point (for tests and for mapping debug points). */
    fun map(m: FloatArray, x: Float, y: Float): Pair<Float, Float> = (m[0] * x + m[1] * y + m[2]) to (m[3] * x + m[4] * y + m[5])
}
