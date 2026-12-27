package com.newlooks.hairbeard.customar.render

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Matrix
import android.graphics.Paint
import android.os.Handler
import android.os.Looper
import android.view.TextureView
import com.newlooks.hairbeard.customar.ArViews
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.Executors

/**
 * Builds the saved photo: the camera preview exactly as the user sees it, with the 3D overlay composited on top.
 *
 * Both layers are read from the live views at the moment of the shutter (the preview's cover-fitted, mirrored frame and the
 * transparent Filament surface), so the photo is by construction what was on screen, in the same crop and orientation.
 * The resolution is the on-screen size of the preview; see docs/CUSTOM_AR_PROTOTYPE.md for the consequence. Nothing leaves the
 * device.
 */
internal object CompositeCapture {
    private val io = Executors.newSingleThreadExecutor { r -> Thread(r, "customar-capture").apply { isDaemon = true } }
    private val main = Handler(Looper.getMainLooper())

    /** `PreviewView.getBitmap()` already applies the front camera's mirroring (verified on the emulator, see the doc). */
    const val PREVIEW_BITMAP_IS_MIRRORED = true

    class Result(val path: String?, val errorCode: String?, val width: Int = 0, val height: Int = 0, val overlayDrawn: Boolean = false)

    /**
     * Must be called on the main thread (views are read here). [done] is called on the main thread. The JPEG is written under
     * [cacheDir]; the caller (Dart) deletes it after saving it to the gallery.
     */
    fun capture(overlay: TextureView?, overlayMirrored: Boolean, cacheDir: File, done: (Result) -> Unit) {
        val preview = ArViews.previewBitmap()
        if (preview == null) {
            done(Result(null, "no_preview"))
            return
        }
        // TextureView.getBitmap returns the latest surface frame with its alpha (the view is non-opaque).
        val overlayBitmap = try {
            overlay?.takeIf { it.isAvailable && it.width > 0 && it.height > 0 }?.getBitmap(preview.width, preview.height)
        } catch (_: Throwable) {
            null
        }
        io.execute {
            val result = try {
                val out = Bitmap.createBitmap(preview.width, preview.height, Bitmap.Config.ARGB_8888)
                val canvas = Canvas(out)
                val paint = Paint(Paint.FILTER_BITMAP_FLAG)
                canvas.drawBitmap(preview, 0f, 0f, paint)
                var drawn = false
                if (overlayBitmap != null) {
                    // The Filament surface is drawn un-mirrored and flipped by the view for the front camera; a bitmap read
                    // from the TextureView does not carry that view transform, so it is flipped here.
                    val m = Matrix()
                    if (overlayMirrored) m.postScale(-1f, 1f, preview.width / 2f, 0f)
                    canvas.drawBitmap(overlayBitmap, m, paint)
                    drawn = true
                }
                val file = File(cacheDir, "customar_${System.currentTimeMillis()}.jpg")
                FileOutputStream(file).use { out.compress(Bitmap.CompressFormat.JPEG, 94, it) }
                Result(file.absolutePath, null, out.width, out.height, drawn)
            } catch (t: Throwable) {
                Result(null, "capture_failed")
            } finally {
                overlayBitmap?.recycle()
            }
            main.post { done(result) }
        }
    }

    /**
     * The saved preview of a still gallery photo: the (already upright, bounded) photo at [photoPath] with the 3D overlay on top, at
     * the photo's own resolution. Nothing is mirrored (a gallery photo is shown as it is), and the overlay surface has the photo's
     * aspect, so the two layers line up exactly. Must be called on the main thread; [done] is called on the main thread.
     */
    fun captureOverPhoto(overlay: TextureView?, photoPath: String, cacheDir: File, done: (Result) -> Unit) {
        val photo = try {
            android.graphics.BitmapFactory.decodeFile(photoPath)
        } catch (_: Throwable) {
            null
        }
        if (photo == null) {
            done(Result(null, "no_photo"))
            return
        }
        val overlayBitmap = try {
            overlay?.takeIf { it.isAvailable && it.width > 0 && it.height > 0 }?.getBitmap(photo.width, photo.height)
        } catch (_: Throwable) {
            null
        }
        io.execute {
            val result = try {
                val out = Bitmap.createBitmap(photo.width, photo.height, Bitmap.Config.ARGB_8888)
                val canvas = Canvas(out)
                val paint = Paint(Paint.FILTER_BITMAP_FLAG)
                canvas.drawBitmap(photo, 0f, 0f, paint)
                var drawn = false
                if (overlayBitmap != null) {
                    canvas.drawBitmap(overlayBitmap, 0f, 0f, paint)
                    drawn = true
                }
                val file = File(cacheDir, "customar_still_look_${System.currentTimeMillis()}.jpg")
                FileOutputStream(file).use { out.compress(Bitmap.CompressFormat.JPEG, 94, it) }
                Result(file.absolutePath, null, out.width, out.height, drawn)
            } catch (t: Throwable) {
                Result(null, "capture_failed")
            } finally {
                overlayBitmap?.recycle()
                photo.recycle()
            }
            main.post { done(result) }
        }
    }
}
