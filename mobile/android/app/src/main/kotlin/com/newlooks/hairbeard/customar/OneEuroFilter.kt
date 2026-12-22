package com.newlooks.hairbeard.customar

import kotlin.math.PI
import kotlin.math.abs

/**
 * The One Euro filter (Casiez et al., CHI 2012): a low-pass filter whose cut-off rises with the signal's speed, so a still
 * face does not jitter and a fast head turn does not lag. Same maths as the Dart `OneEuroFilter` in the 2D engine; kept
 * native so the future renderer can use smoothed poses without a channel hop.
 *
 * Time is in seconds (monotonic).
 */
class OneEuroFilter(
    private val minCutoff: Double,
    private val beta: Double,
    private val dCutoff: Double = 1.0,
) {
    private var x: Double? = null
    private var dx = 0.0
    private var t = 0.0

    private fun alpha(cutoff: Double, dt: Double): Double {
        val tau = 1.0 / (2.0 * PI * cutoff)
        return 1.0 / (1.0 + tau / dt)
    }

    fun filter(value: Double, time: Double): Double {
        val prev = x
        if (prev == null) {
            x = value
            t = time
            dx = 0.0
            return value
        }
        val dt = time - t
        if (dt <= 1e-6) return prev // same instant: nothing new to learn
        val rawSpeed = (value - prev) / dt
        dx += alpha(dCutoff, dt) * (rawSpeed - dx)
        val cutoff = minCutoff + beta * abs(dx)
        val out = prev + alpha(cutoff, dt) * (value - prev)
        x = out
        t = time
        return out
    }

    fun reset() {
        x = null
        dx = 0.0
    }
}
