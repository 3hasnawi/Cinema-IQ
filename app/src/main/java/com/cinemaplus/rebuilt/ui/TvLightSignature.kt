package com.cinemaplus.rebuilt.ui

import android.graphics.*
import android.media.MediaPlayer
import android.provider.Settings
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInRoot
import androidx.compose.ui.platform.LocalContext
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import com.cinemaplus.rebuilt.R
import kotlin.math.*

internal val LocalTvOpening = compositionLocalOf<TvOpening?> { null }

internal fun Float.phase(start: Float, end: Float): Float {
    val p = ((this - start) / (end - start)).coerceIn(0f, 1f)
    return p * p * (3f - 2f * p)
}

internal class TvOpening {
    var seconds by mutableFloatStateOf(0f)
    // A slow catalog must not make the triangle jump mid-flight.
    var watchCenter: Offset? = null
        set(value) {
            if (seconds < 2.19f || field != null) field = value
        }
    var origin = Offset.Zero
    var waitingForArt = false
    val iconAlpha get() = if (watchCenter == null && seconds >= 2.19f) 1f else seconds.phase(2.83f, 3.01f)
    val shelfAlpha get() = seconds.phase(2.68f, 3.14f)
}

@Composable
internal fun TvLightSignature(opening: TvOpening, onFinished: () -> Unit) {
    val finish by rememberUpdatedState(onFinished)
    val context = LocalContext.current
    val enabled = remember(context) {
        Settings.Global.getFloat(context.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) > 0f
    }
    if (!enabled) {
        LaunchedEffect(Unit) { finish() }
        return
    }
    BackHandler { finish() }
    LifecycleEventEffect(Lifecycle.Event.ON_PAUSE) { finish() }
    val art = remember(context) {
        SignatureArt(BitmapFactory.decodeResource(context.resources, R.drawable.tv_signature_wordmark),
            BitmapFactory.decodeResource(context.resources, R.drawable.tv_signature_credit))
    }
    val chime = remember { MediaPlayer() }
    DisposableEffect(chime) {
        runCatching {
            context.resources.openRawResourceFd(R.raw.tv_signature_chime).use {
                chime.setDataSource(it.fileDescriptor, it.startOffset, it.length)
            }
            chime.setOnPreparedListener { if (opening.seconds < .25f) it.start() }
            chime.prepareAsync()
        }
        onDispose { chime.setOnPreparedListener(null); chime.release() }
    }
    LaunchedEffect(opening) {
        var start = withFrameNanos { it }
        var checked = false
        while (opening.seconds < 3.14f) {
            val now = withFrameNanos { it }
            // If artwork arrives late, hold the still lockup, never an expanding ring.
            if (!checked && now - start >= 1_850_000_000L) {
                checked = true
                if (opening.waitingForArt) {
                    val pause = runCatching { chime.isPlaying }.getOrDefault(false)
                    if (pause) chime.pause()
                    var frame = now
                    while (opening.waitingForArt && frame - now < 1_200_000_000L) {
                        frame = withFrameNanos { it }
                    }
                    start += frame - now
                    if (pause) chime.start()
                    continue
                }
            }
            opening.seconds = (now - start) / 1_000_000_000f
        }
        withFrameNanos { }
        finish()
    }
    // Read time during drawing only. The live home stays composed under the aperture.
    Canvas(Modifier.fillMaxSize().pointerInput(Unit) {
        // The live page under the opening animation must not receive an accidental tap.
        awaitPointerEventScope {
            while (true) awaitPointerEvent().changes.forEach { it.consume() }
        }
    }.onGloballyPositioned { opening.origin = it.positionInRoot() }) {
        val scale = min(size.width / 1280f, size.height / 720f)
        val shift = center - Offset(640f, 360f) * scale
        val target = opening.watchCenter?.let { (it - opening.origin - shift) / scale }
        val canvas = drawContext.canvas.nativeCanvas
        canvas.save()
        canvas.translate(shift.x, shift.y)
        canvas.scale(scale, scale)
        art.draw(canvas, opening.seconds, target, hypot(size.width, size.height) / scale)
        canvas.restore()
    }
}

private class SignatureArt(val title: Bitmap, val credit: Bitmap) {
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
    private val mask = Path()
    private val triangle = Path().apply {
        moveTo(-13f, -18f); lineTo(-11f, -19f); lineTo(17f, 0f)
        lineTo(-11f, 19f); lineTo(-13f, 18f); close()
    }
    private val source = Rect(68, 16, 316, 68)
    private val rect = RectF()
    private val byline = RectF(473.33f, 558.67f, 806.67f, 678.67f)
    private val shade = RadialGradient(640f, 360f, 600f, 0xff0c0f16.toInt(), 0xff020203.toInt(), Shader.TileMode.CLAMP)
    private val amber = RadialGradient(0f, 0f, 1f, 0xffff9428.toInt(), 0x00ff9428, Shader.TileMode.CLAMP)
    private val spark = RadialGradient(0f, 0f, 1f, 0xfffff8dc.toInt(), 0x00ffb040, Shader.TileMode.CLAMP)
    private val gold = 0xffffb645.toInt()
    private fun Canvas.glow(x: Float, y: Float, w: Float, h: Float, alpha: Float, shader: Shader = amber) {
        if (alpha <= 0f) return
        save()
        translate(x, y); scale(w, h)
        paint.shader = shader
        paint.alpha = (255 * alpha).toInt()
        drawCircle(0f, 0f, 1f, paint)
        paint.shader = null
        restore()
    }

    fun draw(canvas: Canvas, t: Float, target: Offset?, diagonal: Float) = with(canvas) {
        val move = t.phase(.81f, 1.52f)
        val x = 640f - 154.67f * move
        val y = 360f
        val reveal = t.phase(2.14f, 3f)
        val radius = 56f - 10.67f * t.phase(.16f, .88f) + max(925f, diagonal * .63f) * reveal
        val fade = 1f - t.phase(2f, 2.24f)
        val arcEnd = 288f * t.phase(.02f, .84f)
        val gap = 36f * (1f - t.phase(2.09f, 2.30f))
        val ring = 1f - t.phase(2.26f, 2.9f)
        val opacity = t.phase(2.13f, 2.40f)
        if (reveal < 1f) {
            paint.shader = shade
            paint.alpha = 255
            if (opacity == 0f) drawPaint(paint) else {
                mask.rewind()
                mask.fillType = Path.FillType.EVEN_ODD
                mask.addRect(x-diagonal, y-diagonal, x+diagonal, y+diagonal, Path.Direction.CW)
                mask.addCircle(x, y, radius, Path.Direction.CW)
                drawPath(mask, paint)
                if (opacity < 1f) {
                    paint.alpha = (255 * (1f-opacity)).toInt()
                    drawCircle(x, y, radius, paint)
                }
            }
            paint.shader = null
        }
        if (fade > 0f) {
            val flare = t.phase(.57f,.74f) * (1f - t.phase(.74f,1.21f))
            glow(x,y,114f,114f, (.18f + .23f*flare)*fade*t.phase(.03f,.59f))
            if (move > 0f) {
                save()
                clipRect(x+74f, 300f, 1280f, 420f)
                val left = x + (454f*move - 340f)/1.5f
                rect.set(left,332f,left+289.33f,392.67f)
                paint.alpha = (255 * fade * t.phase(.87f,1.31f)).toInt()
                drawBitmap(title,source,rect,paint)
                restore()
            }
            paint.alpha = (255 * fade * t.phase(.81f,1.28f)).toInt()
            drawBitmap(credit,null,byline,paint)
        }
        if (ring > 0f) {
            paint.style = Paint.Style.STROKE
            paint.color = gold
            val width = 1.47f + 12.8f*t.phase(.25f,.82f) - 12f*t.phase(2.14f,2.55f)
            val halo = t.phase(2f,2.12f)*ring
            if (halo > 0f) {
                for (i in 1..2) {
                    paint.strokeWidth = width + i*(17f+36f*reveal)
                    paint.alpha = ((29-8*i)*halo).toInt()
                    drawCircle(x,y,radius,paint)
                }
            }
            paint.alpha = (255*ring).toInt()
            paint.strokeWidth = width
            drawArc(x-radius,y-radius,x+radius,y+radius,gap,arcEnd+72f-2*gap,false,paint)
            paint.style = Paint.Style.FILL
            val pulse = t.phase(0f,.14f)*(1f-t.phase(.57f,.97f))
            if (pulse > 0f) {
                val a = (arcEnd+36f)*PI.toFloat()/180f
                val hx = x + radius*cos(a)
                val hy = y + radius*sin(a)
                glow(hx,hy,40f,40f,pulse*.56f)
                glow(hx,hy,102f,1.6f,pulse*.88f,spark)
                glow(hx,hy,8f,8f,pulse,spark)
            }
        }
        val z = t.phase(.5f,.81f)
        val flight = t.phase(2.19f,2.95f)
        val visible = if (target != null) 1f-t.phase(2.83f,3.01f) else fade
        if (visible > 0f && z > 0f) {
            val px = x+4.67f - 7.33f*(1f-z)
            val tx = px + ((target?.x ?: px)-px)*flight
            val ty = y + ((target?.y ?: y)-y)*flight + 115f*sin(PI.toFloat()*flight)
            glow(tx,ty,21f,21f,visible*.36f*t.phase(2.1f,2.42f))
            save()
            translate(tx,ty)
            val k = (.62f+.38f*z)*(1f-.6f*flight)
            scale(k,k)
            paint.color = 0xfffff8e5.toInt()
            paint.alpha = (255*z*visible).toInt()
            drawPath(triangle, paint)
            restore()
        }
    }
}
