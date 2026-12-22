package com.newlooks.hairbeard.customar

/**
 * Process-wide guard that keeps the native AR camera sessions mutually exclusive (Camera Kit, the custom
 * face-tracking session). The Dart controller already closes one camera before opening the next; this is the
 * native backstop, so a Dart bug can never leave two sessions fighting over the camera.
 *
 * The Flutter `camera` plugin (2D engine) owns its camera inside the plugin and is not part of this registry.
 */
object ArSessionRegistry {
    const val CAMERA_KIT = "camerakit"
    const val FACE_TRACKING = "face_tracking"

    private val lock = Any()
    private var owner: String? = null

    /** Takes the camera for [who]. False when another owner holds it. Re-acquiring as the same owner succeeds. */
    fun tryAcquire(who: String): Boolean = synchronized(lock) {
        if (owner == null || owner == who) {
            owner = who
            true
        } else {
            false
        }
    }

    /** Releases the camera if [who] holds it; a no-op otherwise (so a late release can never free someone else's session). */
    fun release(who: String) = synchronized(lock) {
        if (owner == who) owner = null
    }

    fun currentOwner(): String? = synchronized(lock) { owner }
}
