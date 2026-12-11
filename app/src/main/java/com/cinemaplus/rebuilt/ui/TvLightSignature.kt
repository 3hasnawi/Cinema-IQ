package com.cinemaplus.rebuilt.ui

import android.net.Uri
import android.provider.Settings
import android.widget.VideoView
import androidx.activity.compose.BackHandler
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.viewinterop.AndroidView
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import com.cinemaplus.rebuilt.R
import kotlinx.coroutines.delay

@Composable
internal fun TvLightSignature(onFinished: (completed: Boolean) -> Unit) {
    val finish by rememberUpdatedState(onFinished)
    val context = LocalContext.current
    val animationsEnabled = remember(context) {
        Settings.Global.getFloat(context.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) > 0f
    }
    LaunchedEffect(Unit) {
        // A TV that cannot prepare or finish decoding must still reach the app.
        if (animationsEnabled) delay(5_000)
        finish(false)
    }
    if (!animationsEnabled) return

    BackHandler { finish(false) }
    LifecycleEventEffect(Lifecycle.Event.ON_PAUSE) { finish(false) }
    Box(Modifier.fillMaxSize().background(Color(0xFF090E15)), contentAlignment = Alignment.Center) {
        AndroidView(
            modifier = Modifier.aspectRatio(16f / 9f),
            factory = { tvContext ->
                VideoView(tvContext).apply {
                    isFocusable = false
                    isFocusableInTouchMode = false
                    setOnCompletionListener { finish(true) }
                    setOnErrorListener { _, _, _ -> finish(false); true }
                    setVideoURI(Uri.parse("android.resource://${tvContext.packageName}/${R.raw.tv_light_signature}"))
                    start()
                }
            },
            onRelease = { video ->
                video.setOnCompletionListener(null)
                video.setOnErrorListener(null)
                video.stopPlayback()
            }
        )
    }
}

/** Fade the last frame into the live home or profile picker without taking input focus. */
@Composable
internal fun TvLightSignatureReveal(onFinished: () -> Unit) {
    val opacity = remember { Animatable(1f) }
    LaunchedEffect(Unit) {
        opacity.animateTo(0f, tween(190))
        onFinished()
    }
    Canvas(Modifier.fillMaxSize()) {
        drawRect(Color(0xFFFDB442), alpha = opacity.value)
    }
}
