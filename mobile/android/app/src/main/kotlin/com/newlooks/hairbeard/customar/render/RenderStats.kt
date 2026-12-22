package com.newlooks.hairbeard.customar.render

/**
 * Rolling render statistics: frames per second and the CPU time spent per frame on the render thread, over fixed windows.
 * The clock is injected so the maths is testable. NOT thread-safe: it lives on the render thread.
 */
internal class RenderStats(private val windowNs: Long = 1_000_000_000L) {
    data class Snapshot(
        val fps: Double,
        val avgFrameMs: Double,
        val maxFrameMs: Double,
        val frames: Int,
        val skipped: Int,
        val totalFrames: Long,
    )

    private var windowStart = -1L
    private var frames = 0
    private var skipped = 0
    private var sumMs = 0.0
    private var maxMs = 0.0
    private var total = 0L

    /** Records one finished frame. Returns a snapshot when a window just closed, else null. */
    fun frame(nowNs: Long, cpuMs: Double, rendered: Boolean): Snapshot? {
        if (windowStart < 0) windowStart = nowNs
        if (rendered) {
            frames++
            total++
            sumMs += cpuMs
            if (cpuMs > maxMs) maxMs = cpuMs
        } else {
            skipped++
        }
        val elapsed = nowNs - windowStart
        if (elapsed < windowNs) return null
        val snap = Snapshot(
            fps = frames * 1e9 / elapsed,
            avgFrameMs = if (frames == 0) 0.0 else sumMs / frames,
            maxFrameMs = maxMs,
            frames = frames,
            skipped = skipped,
            totalFrames = total,
        )
        windowStart = nowNs
        frames = 0
        skipped = 0
        sumMs = 0.0
        maxMs = 0.0
        return snap
    }

    fun reset() {
        windowStart = -1
        frames = 0
        skipped = 0
        sumMs = 0.0
        maxMs = 0.0
    }
}

/** Latest-wins token for model loads: a newer request makes every older, still-running one stale. */
internal class LoadTracker {
    private var current = 0L

    @Synchronized
    fun next(): Long = ++current

    @Synchronized
    fun isCurrent(token: Long): Boolean = token == current

    /** Invalidates every outstanding request (unload / dispose). */
    @Synchronized
    fun cancelAll() {
        current++
    }
}
