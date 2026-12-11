package com.cinemaplus.rebuilt.ui

import android.net.Uri
import android.provider.Settings
import android.widget.VideoView
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.withTransform
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.imageResource
import androidx.compose.ui.viewinterop.AndroidView
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import com.cinemaplus.rebuilt.R
import kotlinx.coroutines.delay
import kotlin.math.exp
import kotlin.math.pow

@Composable
internal fun TvLightSignature(onFinished: () -> Unit) {
    val finish by rememberUpdatedState(onFinished)
    val context = LocalContext.current
    val animationsEnabled = remember(context) {
        Settings.Global.getFloat(context.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) > 0f
    }
    var zooming by remember { mutableStateOf(false) }
    LaunchedEffect(zooming) {
        if (!animationsEnabled) finish()
        else if (!zooming) {
            // Release a decoder which never starts or never sends its completion event.
            delay(4_000)
            zooming = true
        }
    }
    if (!animationsEnabled) return
    BackHandler { finish() }
    LifecycleEventEffect(Lifecycle.Event.ON_PAUSE) { finish() }
    Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
        if (zooming) {
            SignatureZoom { finish() }
        } else AndroidView(
            modifier = Modifier.aspectRatio(16f / 9f).background(Color(0xFF090E15)),
            factory = { tvContext ->
                VideoView(tvContext).apply {
                    isFocusable = false
                    isFocusableInTouchMode = false
                    setOnCompletionListener { zooming = true }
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

/** The approved camera move, drawn over the prepared destination with no video surface at the cut. */
@Composable
private fun SignatureZoom(onFinished: () -> Unit) {
    val finish by rememberUpdatedState(onFinished)
    val wordmark = ImageBitmap.imageResource(R.drawable.tv_signature_wordmark)
    val credit = ImageBitmap.imageResource(R.drawable.tv_signature_credit)
    val play = remember { Path().apply { moveTo(631f, 306f); lineTo(667f, 329f); lineTo(631f, 352f); close() } }
    val background = remember {
        Brush.radialGradient(listOf(Color(0xFF1A1819), Color(0xFF090E15)), Offset(640f, 360f), 640f)
    }
    var elapsed by remember { mutableFloatStateOf(0f) }
    LaunchedEffect(Unit) {
        val start = withFrameMillis { it }
        while (true) {
            val millis = withFrameMillis { it - start }
            elapsed = millis.coerceAtMost(1130L).toFloat()
            if (millis >= 1130L) break
        }
        // Present the live destination before removing the intro subtree or handling Watch Next.
        withFrameMillis { }
        finish()
    }
    Canvas(Modifier.aspectRatio(16f / 9f).graphicsLayer {
        alpha = ((1130f - elapsed) / 210f).coerceIn(0f, 1f)
    }) {
        val progress = elapsed / 1220f
        val zoom = exp(4.89f * progress.pow(1.8f))
        val aim = (progress / .86f).coerceIn(0f, 1f).let { it * it * (3 - 2 * it) }
        withTransform({ scale(size.width / 1280f, size.height / 720f, Offset.Zero) }) {
            drawRect(background, size = Size(1280f, 720f))
            withTransform({
                translate(62f * (zoom - 1f) * aim, 31f * aim)
                scale(zoom, zoom, Offset(640f, 329f))
            }) {
                drawArc(Color(0xFFFFB645), 36f, 288f, false, Offset(578f, 267f), Size(124f, 124f), style = Stroke(19f))
                drawPath(play, Color(0xFFFFF6DE))
                drawImage(wordmark, Offset(448f, 388f))
            }
            drawImage(credit, Offset(375f, 600f), alpha = (1f - (elapsed - 40f) / 430f).coerceIn(0f, 1f))
        }
    }
}
