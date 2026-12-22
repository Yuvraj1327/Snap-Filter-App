package com.newlooks.hairbeard.customar.render

import android.content.Context
import android.view.Surface
import android.view.TextureView
import android.view.View
import com.google.android.filament.android.UiHelper
import io.flutter.plugin.platform.PlatformView

/**
 * The transparent 3D surface. A [TextureView] (which composes reliably inside a Flutter platform view and can be transparent)
 * shows the Filament output; Flutter stacks it over the camera preview view. It never touches a camera.
 *
 * Mirroring: the renderer always draws in the upright, UN-mirrored image space (the space the tracker reports in). When the
 * front camera is shown mirrored, the whole overlay is flipped horizontally here, exactly like the preview, so the two
 * stay in step without any extra maths in the renderer.
 */
internal class FilamentOverlayView(
    context: Context,
    val renderer: FilamentRenderer,
    private val onDisposed: (FilamentOverlayView) -> Unit,
) : PlatformView {
    internal val textureView = TextureView(context).apply { isOpaque = false }
    var mirrored = false
        private set
    private val ui = UiHelper(UiHelper.ContextErrorPolicy.DONT_CHECK)
    private var disposed = false

    init {
        ui.isOpaque = false
        ui.renderCallback = object : UiHelper.RendererCallback {
            override fun onNativeWindowChanged(surface: Surface) {
                renderer.attachSurface(surface, ui.swapChainFlags, textureView.width, textureView.height)
            }

            override fun onDetachedFromSurface() {
                renderer.detachSurface()
            }

            override fun onResized(width: Int, height: Int) {
                renderer.resize(width, height)
            }
        }
        ui.attachTo(textureView)
    }

    override fun getView(): View = textureView

    fun setMirrored(mirrored: Boolean) {
        this.mirrored = mirrored
        textureView.scaleX = if (mirrored) -1f else 1f
    }

    override fun dispose() {
        if (disposed) return
        disposed = true
        ui.detach() // calls onDetachedFromSurface, which waits for the SwapChain to be destroyed
        renderer.dispose()
        onDisposed(this)
    }
}
