package com.newlooks.hairbeard.camerakit

import android.content.Context
import android.graphics.Color
import android.view.View
import android.view.ViewGroup
import android.view.ViewStub
import android.widget.FrameLayout
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory

/**
 * The Flutter-embedded Camera Kit preview. Camera Kit renders into the [ViewStub] it is attached to;
 * the stub fills this view. Creating the view starts the camera session, disposing it releases it.
 */
internal class CameraKitPreviewView(context: Context, private val host: CameraKitHost?) : PlatformView {
    private val root = FrameLayout(context).apply {
        setBackgroundColor(Color.BLACK)
        val stub = ViewStub(context).apply {
            id = View.generateViewId()
            layoutParams = FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
        }
        addView(stub)
        host?.attach(stub, this@CameraKitPreviewView)
    }

    override fun getView(): View = root

    override fun dispose() {
        host?.detach(this)
    }
}

internal class CameraKitPreviewFactory(private val hostProvider: () -> CameraKitHost?) :
    PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView =
        CameraKitPreviewView(context, hostProvider())
}
