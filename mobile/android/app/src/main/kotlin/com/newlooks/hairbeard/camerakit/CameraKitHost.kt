package com.newlooks.hairbeard.camerakit

import android.app.Activity
import android.graphics.Bitmap
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.view.ViewStub
import androidx.lifecycle.LifecycleOwner
import com.newlooks.hairbeard.customar.ArSessionRegistry
import com.snap.camerakit.Session
import com.snap.camerakit.common.Consumer
import com.snap.camerakit.invoke
import com.snap.camerakit.lenses.LensesComponent
import com.snap.camerakit.lenses.LensesComponent.Repository.QueryCriteria.Available
import com.snap.camerakit.lenses.LensesComponent.Repository.QueryCriteria.ById
import com.snap.camerakit.lenses.apply
import com.snap.camerakit.lenses.clear
import com.snap.camerakit.lenses.get
import com.snap.camerakit.support.camerax.CameraXImageProcessorSource
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.Executors

/**
 * Owns the one Camera Kit [Session] of the app: the live camera input, the rendered preview, Lens
 * queries, Lens switching and photo capture. It has no Flutter types, so the plugin only forwards.
 *
 * Exactly one session exists at a time. It is created when the Flutter preview view is created
 * ([attach]) and fully released when that view goes away or the camera is closed ([release]), so no
 * camera, GL or network resource outlives the camera screen.
 *
 * Everything here runs on the main thread; Camera Kit callbacks that arrive elsewhere are re-posted.
 */
internal class CameraKitHost(
    private val activity: Activity,
    private val lensGroupIds: Set<String>,
    private val emit: (Map<String, Any?>) -> Unit,
) {
    private val main = Handler(Looper.getMainLooper())
    private val io = Executors.newSingleThreadExecutor()

    private var session: Session? = null
    private var source: CameraXImageProcessorSource? = null
    private var owner: Any? = null
    private var lensCache: List<LensesComponent.Lens>? = null

    /** Lens the app asked for before the session was ready; applied as soon as it is. */
    private var pendingLens: LensRef? = null

    /** Work waiting for a session to exist (the preview view is built a moment after `prepare`). */
    private val waiters = mutableListOf<(Session?) -> Unit>()

    var facingFront: Boolean = true

    private data class LensRef(val id: String, val groupId: String?)

    // ------------------------------------------------------------------ session

    /** Creates the session on [stub] (the preview's output) and starts the camera. [owner] is the view. */
    fun attach(stub: ViewStub, owner: Any) {
        release()
        // Native backstop: never open Camera Kit while another AR session (face tracking) holds the camera.
        if (!ArSessionRegistry.tryAcquire(ArSessionRegistry.CAMERA_KIT)) {
            fail("session_busy", fatal = true)
            return
        }
        this.owner = owner
        val lifecycleOwner = activity as? LifecycleOwner
        if (lifecycleOwner == null) {
            fail("no_lifecycle_owner", fatal = true)
            return
        }
        try {
            val imageSource = CameraXImageProcessorSource(context = activity, lifecycleOwner = lifecycleOwner)
            val created = Session(activity) {
                imageProcessorSource(imageSource)
                attachTo(stub)
                // Without a handler an SDK error would crash the app. Only the class name is reported:
                // exception messages can carry the API token.
                handleErrorsWith(Consumer<Throwable> { error -> main.post { fail(error.javaClass.simpleName, fatal = true) } })
            }
            session = created
            source = imageSource
            imageSource.startPreview(facingFront) { started ->
                main.post {
                    if (!started) fail("preview_failed", fatal = true) else emit(mapOf("type" to "previewStarted"))
                }
            }
        } catch (e: Throwable) {
            release()
            fail(e.javaClass.simpleName, fatal = true)
            return
        }
        emit(mapOf("type" to "sessionReady"))
        val waiting = waiters.toList()
        waiters.clear()
        waiting.forEach { it(session) }
        pendingLens?.let { pending ->
            pendingLens = null
            applyLens(pending.id, pending.groupId) {}
        }
    }

    /** Releases the camera, the lens renderer and every Camera Kit resource. Safe to call repeatedly. */
    fun release() {
        ArSessionRegistry.release(ArSessionRegistry.CAMERA_KIT)
        pendingApply?.invoke(false)
        applySeq++
        val waiting = waiters.toList()
        waiters.clear()
        waiting.forEach { it(null) }
        val oldSource = source
        val oldSession = session
        source = null
        session = null
        owner = null
        lensCache = null
        try {
            oldSource?.stopPreview()
        } catch (e: Throwable) {
            Log.w(TAG, "stopPreview failed: ${e.javaClass.simpleName}")
        }
        try {
            oldSession?.close()
        } catch (e: Throwable) {
            Log.w(TAG, "session close failed: ${e.javaClass.simpleName}")
        }
    }

    /** The preview view calls this when it is destroyed; ignored if a newer view already took over. */
    fun detach(view: Any) {
        if (owner === view) release()
    }

    /** Switches the camera in place when a session is already running. */
    fun setFacing(front: Boolean) {
        facingFront = front
        source?.startPreview(front) { started -> if (!started) main.post { fail("preview_failed", fatal = true) } }
    }

    /** Runs [block] once a session exists, or with null if it is released / does not appear in time. */
    private fun whenSession(timeoutMs: Long = SESSION_TIMEOUT_MS, block: (Session?) -> Unit) {
        session?.let { block(it); return }
        var done = false
        val waiter: (Session?) -> Unit = { s ->
            if (!done) {
                done = true
                block(s)
            }
        }
        waiters.add(waiter)
        main.postDelayed({
            if (!done) {
                waiters.remove(waiter)
                waiter(null)
            }
        }, timeoutMs)
    }

    // ------------------------------------------------------------------- lenses

    /** The Lenses of the configured Lens Groups (Snap returns the ones that are currently available). */
    fun listLenses(callback: (List<Map<String, Any?>>?) -> Unit) {
        if (lensGroupIds.isEmpty()) {
            callback(emptyList())
            return
        }
        whenSession { s ->
            if (s == null) {
                callback(null)
                return@whenSession
            }
            s.lenses.repository.get(Available(lensGroupIds)) { result ->
                main.post {
                    Log.i(TAG, "Lens query returned ${(result as? LensesComponent.Repository.Result.Some)?.lenses?.size ?: 0} Lens(es)")
                    when (result) {
                        is LensesComponent.Repository.Result.Some -> {
                            lensCache = result.lenses
                            callback(
                                result.lenses.map { lens ->
                                    mapOf(
                                        "id" to lens.id,
                                        "groupId" to lens.groupId,
                                        "name" to (lens.name ?: lens.id),
                                        "iconUrl" to lens.iconUri,
                                    )
                                },
                            )
                        }
                        else -> callback(emptyList())
                    }
                }
            }
        }
    }

    /** Applies a Lens to the live camera. [callback] gets whether Camera Kit rendered it. */
    fun applyLens(id: String, groupId: String?, callback: (Boolean) -> Unit) {
        if (session == null) {
            // The preview view is still being created: remember the choice, answer "ok".
            pendingLens = LensRef(id, groupId)
            callback(true)
            return
        }
        whenSession { s ->
            if (s == null) {
                callback(false)
                return@whenSession
            }
            val cached = lensCache?.firstOrNull { it.id == id }
            if (cached != null) {
                applyResolved(s, cached, callback)
                return@whenSession
            }
            val group = groupId ?: lensGroupIds.firstOrNull()
            if (group == null) {
                callback(false)
                return@whenSession
            }
            s.lenses.repository.get(ById(id, group)) { result ->
                main.post {
                    if (result is LensesComponent.Repository.Result.Some && result.lenses.isNotEmpty()) {
                        applyResolved(s, result.lenses.first(), callback)
                    } else {
                        callback(false)
                    }
                }
            }
        }
    }

    /** Answer of the Lens apply that is still waiting for Camera Kit; superseded by the next one. */
    private var pendingApply: ((Boolean) -> Unit)? = null
    private var applySeq = 0

    private fun applyResolved(s: Session, lens: LensesComponent.Lens, callback: (Boolean) -> Unit) {
        // Camera Kit drops an apply that is still loading when the next one starts, and then never calls
        // back. Answer the older request "no" right away so nothing waits forever (the app keeps only the
        // latest tap), and give a stalled load a deadline.
        pendingApply?.invoke(false)
        val seq = ++applySeq
        var done = false
        var self: ((Boolean) -> Unit)? = null
        val finish: (Boolean) -> Unit = { ok ->
            if (!done) {
                done = true
                if (pendingApply === self) pendingApply = null
                callback(ok)
            }
        }
        self = finish
        pendingApply = finish
        main.postDelayed({ if (seq == applySeq) finish(false) }, APPLY_TIMEOUT_MS)
        Log.i(TAG, "Applying Lens id=${lens.id} name=${lens.name}")
        s.lenses.processor.apply(lens) { ok ->
            main.post {
                Log.i(TAG, "Lens apply finished id=${lens.id} success=$ok superseded=${seq != applySeq}")
                if (seq != applySeq) return@post // a newer Lens was requested meanwhile
                finish(ok)
                emit(mapOf("type" to if (ok) "lensApplied" else "lensFailed", "id" to lens.id))
            }
        }
    }

    fun clearLens(callback: (Boolean) -> Unit) {
        pendingLens = null
        pendingApply?.invoke(false)
        applySeq++
        val s = session
        if (s == null) {
            callback(true)
            return
        }
        s.lenses.processor.clear { ok -> main.post { callback(ok) } }
    }

    // ------------------------------------------------------------------ capture

    /**
     * Captures what the preview shows, with the active Lens rendered in, as a JPEG in the cache
     * directory. [callback] gets the file path, or null on failure / timeout.
     *
     * A snapshot (the processed output frame) is used rather than a separate full-resolution still,
     * because it is guaranteed to match the preview's orientation and mirroring. Its resolution is
     * Camera Kit's processing size.
     */
    fun capture(callback: (String?) -> Unit) {
        val src = source
        if (src == null) {
            callback(null)
            return
        }
        var done = false
        fun finish(path: String?) {
            main.post {
                if (!done) {
                    done = true
                    callback(path)
                }
            }
        }
        main.postDelayed({ finish(null) }, CAPTURE_TIMEOUT_MS)
        src.takeSnapshot { bitmap: Bitmap ->
            io.execute {
                try {
                    val file = File(activity.cacheDir, "camerakit_${System.currentTimeMillis()}.jpg")
                    FileOutputStream(file).use { out -> bitmap.compress(Bitmap.CompressFormat.JPEG, JPEG_QUALITY, out) }
                    finish(file.absolutePath)
                } catch (e: Throwable) {
                    Log.w(TAG, "snapshot save failed: ${e.javaClass.simpleName}")
                    finish(null)
                } finally {
                    bitmap.recycle()
                }
            }
        }
    }

    // ------------------------------------------------------------------- errors

    private fun fail(code: String, fatal: Boolean) {
        Log.w(TAG, "Camera Kit error: $code (fatal=$fatal)")
        emit(mapOf("type" to "error", "code" to code, "fatal" to fatal))
    }

    fun dispose() {
        release()
        io.shutdown()
    }

    companion object {
        private const val TAG = "CameraKitHost"
        private const val SESSION_TIMEOUT_MS = 10_000L
        private const val CAPTURE_TIMEOUT_MS = 8_000L
        private const val APPLY_TIMEOUT_MS = 45_000L
        private const val JPEG_QUALITY = 95
    }
}
