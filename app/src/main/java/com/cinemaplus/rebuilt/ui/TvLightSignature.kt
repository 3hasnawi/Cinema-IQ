package com.cinemaplus.rebuilt.ui

import android.graphics.Bitmap
import android.graphics.Movie
import android.media.MediaPlayer
import android.provider.Settings
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.Canvas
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
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import com.cinemaplus.rebuilt.R
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlin.math.exp
import kotlin.math.pow

@Composable
internal fun TvLightSignature(onFinished: () -> Unit) {
    val finish by rememberUpdatedState(onFinished)
    val context = LocalContext.current
    val animationsEnabled = remember(context) {
        Settings.Global.getFloat(context.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) > 0f
    }
    LaunchedEffect(animationsEnabled) { if (!animationsEnabled) finish() }
    if (!animationsEnabled) return
    BackHandler { finish() }
    LifecycleEventEffect(Lifecycle.Event.ON_PAUSE) { finish() }

    var opening by remember { mutableStateOf<Movie?>(null) }
    LaunchedEffect(context) {
        val decoded = withContext(Dispatchers.IO) {
            context.resources.openRawResource(R.raw.tv_signature_opening).use { Movie.decodeStream(it) }
        }
        if (decoded == null) finish() else opening = decoded
    }
    Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
        val movie = opening
        if (movie == null) Canvas(Modifier.fillMaxSize()) { drawRect(Color(0xFF090E15)) }
        else SignatureMotion(movie) { finish() }
    }
}

/** Draw the complete signature in the app window, including on Android 7 and 8 TVs. */
@Suppress("DEPRECATION")
@Composable
private fun SignatureMotion(opening: Movie, onFinished: () -> Unit) {
    val context = LocalContext.current
    val finish by rememberUpdatedState(onFinished)
    // Movie renders into a small software bitmap. The window itself stays hardware accelerated.
    val bitmap = remember(opening) { Bitmap.createBitmap(opening.width(), opening.height(), Bitmap.Config.ARGB_8888) }
    val software = remember(bitmap) { android.graphics.Canvas(bitmap) }
    val image = remember(bitmap) { bitmap.asImageBitmap() }
    val wordmark = ImageBitmap.imageResource(R.drawable.tv_signature_wordmark)
    val credit = ImageBitmap.imageResource(R.drawable.tv_signature_credit)
    val play = remember { Path().apply { moveTo(631f, 306f); lineTo(667f, 329f); lineTo(631f, 352f); close() } }
    val background = remember {
        Brush.radialGradient(listOf(Color(0xFF1A1819), Color(0xFF090E15)), Offset(640f, 360f), 640f)
    }
    var elapsed by remember { mutableFloatStateOf(0f) }
    DisposableEffect(Unit) {
        val chime = runCatching { MediaPlayer.create(context, R.raw.tv_signature_chime) }.getOrNull()
        runCatching { chime?.start() }
        onDispose { chime?.release() }
    }
    LaunchedEffect(Unit) {
        var previous = withFrameMillis { it }
        while (elapsed < 2930f) {
            val frame = withFrameMillis { it }
            val delta = (frame - previous).coerceAtLeast(0L)
            // Keep the zoom visible if a slow cold launch misses several frame callbacks.
            elapsed = if (elapsed < 1800f) (elapsed + delta).coerceAtMost(1800f)
                      else (elapsed + delta.coerceAtMost(96L)).coerceAtMost(2930f)
            previous = frame
        }
        // Present the live destination before removing the intro subtree or handling Watch Next.
        withFrameMillis { }
        finish()
    }
    Canvas(Modifier.aspectRatio(16f / 9f).graphicsLayer {
        alpha = ((2930f - elapsed) / 240f).coerceIn(0f, 1f)
    }) {
        if (elapsed < 1800f) {
            opening.setTime(elapsed.toInt())
            opening.draw(software, 0f, 0f)
            drawImage(image, dstSize = androidx.compose.ui.unit.IntSize(size.width.toInt(), size.height.toInt()))
            return@Canvas
        }
        val zoomTime = elapsed - 1800f
        val progress = zoomTime / 1220f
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
            drawImage(credit, Offset(375f, 600f), alpha = (1f - (zoomTime - 40f) / 430f).coerceIn(0f, 1f))
        }
    }
}
