package com.cinemaplus.rebuilt.ui

import android.graphics.ImageDecoder
import android.graphics.drawable.Animatable2
import android.graphics.drawable.AnimatedImageDrawable
import android.graphics.drawable.Drawable
import android.media.MediaPlayer
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.widget.ImageView
import android.widget.VideoView
import androidx.annotation.RequiresApi
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.viewinterop.AndroidView
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import com.cinemaplus.rebuilt.R
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext

@Composable
internal fun TvLightSignature(onFinished: () -> Unit) {
    val finish by rememberUpdatedState(onFinished)
    val context = LocalContext.current
    val animationsEnabled = remember(context) {
        Settings.Global.getFloat(context.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) > 0f
    }
    LaunchedEffect(Unit) {
        // A TV that cannot prepare or finish decoding must still reach the app.
        if (animationsEnabled) delay(5_000)
        finish()
    }
    if (!animationsEnabled) return

    BackHandler { finish() }
    LifecycleEventEffect(Lifecycle.Event.ON_PAUSE) { finish() }
    Box(Modifier.fillMaxSize().background(Color(0xFF090E15)), contentAlignment = Alignment.Center) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            SignatureAnimation { finish() }
        } else AndroidView(
            modifier = Modifier.aspectRatio(16f / 9f),
            factory = { tvContext ->
                VideoView(tvContext).apply {
                    isFocusable = false
                    isFocusableInTouchMode = false
                    setOnCompletionListener { finish() }
                    setOnErrorListener { _, _, _ -> finish(); true }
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

/** Draw into the app window so removing the last zoom frame reveals the content in the same frame. */
@RequiresApi(Build.VERSION_CODES.P)
@Composable
private fun SignatureAnimation(onFinished: () -> Unit) {
    val context = LocalContext.current
    val finish by rememberUpdatedState(onFinished)
    var motion by remember(context) { mutableStateOf<AnimatedImageDrawable?>(null) }
    LaunchedEffect(context) {
        val image = withContext(Dispatchers.IO) {
            runCatching {
                ImageDecoder.decodeDrawable(ImageDecoder.createSource(context.resources, R.raw.tv_signature_motion))
                        as AnimatedImageDrawable
            }.getOrNull()
        }
        if (image == null) finish() else motion = image
    }
    val animation = motion ?: return
    AndroidView(
        modifier = Modifier.aspectRatio(16f / 9f),
        factory = { ImageView(it).apply { setImageDrawable(animation) } }
    )
    DisposableEffect(animation) {
        val callback = object : Animatable2.AnimationCallback() {
            override fun onAnimationEnd(drawable: Drawable?) = finish()
        }
        animation.repeatCount = 0
        animation.registerAnimationCallback(callback)
        // Sound is optional: a device without an audio output can still complete the visual intro.
        val chime = runCatching { MediaPlayer.create(context, R.raw.tv_signature_chime) }.getOrNull()
        animation.start()
        runCatching { chime?.start() }
        onDispose {
            animation.unregisterAnimationCallback(callback)
            animation.stop()
            chime?.release()
        }
    }
}
