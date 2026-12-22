package com.newlooks.hairbeard.customar

import android.content.Context
import android.graphics.Color
import android.view.View
import androidx.camera.view.PreviewView
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory

/**
 * The debug preview: CameraX's [PreviewView] (TextureView implementation, which composes reliably inside a Flutter
 * platform view) fed by the SAME camera session that feeds the tracker. It never opens a camera of its own.
 */
internal class FaceTrackingPreviewView(
    context: Context,
    private val onCreated: (PreviewView) -> Unit,
    private val onDisposed: (PreviewView) -> Unit,
) : PlatformView {
    private val view = PreviewView(context).apply {
        implementationMode = PreviewView.ImplementationMode.COMPATIBLE
        scaleType = PreviewView.ScaleType.FILL_CENTER // cover-fit, matching the Dart overlay mapping
        setBackgroundColor(Color.BLACK)
    }

    init {
        onCreated(view)
    }

    override fun getView(): View = view

    override fun dispose() {
        onDisposed(view)
    }
}

internal class FaceTrackingPreviewFactory(
    private val onCreated: (PreviewView) -> Unit,
    private val onDisposed: (PreviewView) -> Unit,
) : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView =
        FaceTrackingPreviewView(context, onCreated, onDisposed)
}
