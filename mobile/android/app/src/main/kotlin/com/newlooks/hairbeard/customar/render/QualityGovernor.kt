package com.newlooks.hairbeard.customar.render

/**
 * Keeps the 3D overlay smooth on weak phones by lowering its anti-aliasing when the render thread cannot keep up. Multisampling
 * (4x at first) is the most expensive setting for the alpha-blended hair and beard cards on a tile-based mobile GPU; FXAA stays on
 * at every step, so edges never become jagged, they just stop being supersampled.
 *
 * Steps: 4x -> 2x -> off. Going down needs [windows] consecutive slow windows (a model loading must not trigger it) and it never
 * goes back up within a surface's life (flip-flopping would be worse than a steady lower setting). A thermal warning from the
 * system steps down at once.
 *
 * Pure logic, unit-tested (QualityGovernorTest). The budget is a starting value: it must be tuned on physical devices.
 */
internal class QualityGovernor(
    start: Int = DEFAULT_START,
    private val budgetMs: Double = 11.0,
    private val windows: Int = 2,
) {
    var samples: Int = start
        private set
    private var slow = 0

    /** One closed statistics window. Returns the new sample count when it changed, else null. */
    fun onWindow(avgFrameMs: Double, frames: Int, thermalSevere: Boolean = false): Int? {
        if (samples <= 0) return null
        if (thermalSevere) return stepDown()
        // A window with almost no frames says nothing (idle, loading): it neither counts as slow nor resets the streak.
        if (frames < MIN_FRAMES) return null
        if (avgFrameMs > budgetMs) slow++ else slow = 0
        return if (slow >= windows) stepDown() else null
    }

    private fun stepDown(): Int? {
        slow = 0
        val next = when {
            samples >= 4 -> 2
            samples >= 2 -> 0
            else -> 0
        }
        if (next == samples) return null
        samples = next
        return next
    }

    /** A fresh surface starts again from the best setting. */
    fun reset(start: Int = DEFAULT_START) {
        samples = start
        slow = 0
    }

    companion object {
        const val DEFAULT_START = 4
        const val MIN_FRAMES = 15
    }
}
