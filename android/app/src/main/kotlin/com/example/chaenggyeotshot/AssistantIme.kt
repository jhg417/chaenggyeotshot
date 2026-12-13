package com.example.chaenggyeotshot

import android.animation.ValueAnimator
import android.app.Activity
import android.os.Build
import android.provider.Settings
import android.view.View
import android.view.WindowInsets
import android.view.WindowInsetsAnimation
import io.flutter.plugin.common.EventChannel

/** Observe the IME beside FlutterView, without replacing its own insets callback. */
internal class AssistantIme(private val activity: Activity) : EventChannel.StreamHandler {
    private var observer: View? = null

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        if (Build.VERSION.SDK_INT < 30) {
            events.endOfStream()
            return
        }
        detach()
        val content = activity.findViewById<android.view.ViewGroup>(android.R.id.content)
        val view = View(activity)
        view.importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
        view.setWindowInsetsAnimationCallback(Motion(view, events))
        content.addView(view, 0, 0)
        observer = view
    }

    override fun onCancel(arguments: Any?) = detach()

    fun detach() {
        val view = observer ?: return
        observer = null
        if (Build.VERSION.SDK_INT >= 30) view.setWindowInsetsAnimationCallback(null)
        (view.parent as? android.view.ViewGroup)?.removeView(view)
    }

    @android.annotation.TargetApi(30)
    private class Motion(
        private val view: View,
        private val events: EventChannel.EventSink,
    ) : WindowInsetsAnimation.Callback(DISPATCH_MODE_CONTINUE_ON_SUBTREE) {
        private val ime = WindowInsets.Type.ime()
        private var current: WindowInsetsAnimation? = null

        override fun onStart(
            animation: WindowInsetsAnimation,
            bounds: WindowInsetsAnimation.Bounds,
        ): WindowInsetsAnimation.Bounds {
            if (animation.typeMask and ime == 0) return bounds
            // Interactive gestures and floating keyboards do not have a known
            // trajectory. Flutter continues to receive their live insets.
            val curve = animation.interpolator ?: return bounds
            val target = view.rootWindowInsets ?: return bounds
            val low = bounds.lowerBound.bottom
            val high = bounds.upperBound.bottom
            if (animation.durationMillis <= 0 || high <= low || !ValueAnimator.areAnimatorsEnabled()) {
                return bounds
            }
            val scale = if (Build.VERSION.SDK_INT >= 33) ValueAnimator.getDurationScale() else
                Settings.Global.getFloat(view.context.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f)
            val duration = (animation.durationMillis * scale).toLong()
            if (duration <= 0) return bounds
            val showing = target.isVisible(ime)
            val start = if (showing) low else high
            val end = if (showing) high else low
            // One message per transition. No stream of per-frame platform calls.
            val samples = DoubleArray(61) { i ->
                (start + (end - start) * curve.getInterpolation(i / 60f)).toDouble()
            }
            current = animation
            events.success(listOf(System.currentTimeMillis(), duration, samples))
            return bounds
        }

        override fun onProgress(
            insets: WindowInsets,
            runningAnimations: MutableList<WindowInsetsAnimation>,
        ) = insets

        override fun onEnd(animation: WindowInsetsAnimation) {
            if (animation === current) {
                current = null
                events.success(null)
            }
        }
    }
}
