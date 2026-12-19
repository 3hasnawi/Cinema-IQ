package com.cinemaplus.rebuilt.ui.iptv

import android.graphics.Paint
import android.os.SystemClock
import android.text.TextPaint
import android.text.TextUtils
import android.view.KeyEvent
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.runtime.*
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.drawscope.ContentDrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.cinemaplus.rebuilt.data.iptv.IptvChannel
import com.cinemaplus.rebuilt.data.iptv.IptvChannelDisplayName
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import androidx.compose.ui.graphics.drawscope.DrawScope
import kotlin.math.roundToInt

/** Taps use native focus. On a hold, preview names without composing or fetching every passing logo. */
internal class TvGuideNavigation(private val list: LazyListState, private val scope: CoroutineScope, context: android.content.Context) {
    val mounted = mutableMapOf<Int, FocusRequester>()
    private var position by mutableFloatStateOf(-1f)
    private var motion: Job? = null
    private var direction = 0
    private var tapTarget = -1
    private var lastTap = -1L
    private var lastRepeat = 0L
    private var anchor = 0
    private var pitch = 0
    private var height = 0
    // Dispatch logo requests only after scrolling stops. Do not serialize network I/O.
    private val logoQueue = Mutex()
    suspend fun awaitLogoSlot() {
        kotlinx.coroutines.delay(180)
        logoQueue.withLock {
            do { kotlinx.coroutines.delay(24) } while (position >= 0f || list.isScrollInProgress)
        }
    }

    private val names = android.util.LruCache<String, String>(48)
    private var cachedWidth = 0f
    private val title = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
        textAlign = Paint.Align.RIGHT
        color = android.graphics.Color.WHITE
        typeface = androidx.core.content.res.ResourcesCompat.getFont(context, com.cinemaplus.rebuilt.R.font.kufi_bold)
    }
    private val number = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
        typeface = androidx.core.content.res.ResourcesCompat.getFont(context, com.cinemaplus.rebuilt.R.font.kufi_regular)
    }
    private val heart = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
        color = IptvTvGlass.Focus.toArgb()
    }

    // A centre key may arrive before a burst has settled. Resolve its actual row
    // while the original clickable still owns the key (including a long press).
    fun selectedIndex(fallback: Int): Int {
        if (position < 0f) return fallback
        val selected = if (tapTarget >= 0) tapTarget else position.roundToInt()
        stop(true)
        return selected
    }

    fun stop(commit: Boolean) {
        motion?.cancel()
        motion = null
        val index = if (tapTarget >= 0) tapTarget else position.roundToInt()
        tapTarget = -1
        position = -1f
        if (!commit || index !in 0 until list.layoutInfo.totalItemsCount) return
        motion = scope.launch {
            list.scrollToItem(index, -anchor)
            // LazyColumn attaches focus requesters after the destination has been measured.
            if (mounted[index] == null) withFrameNanos { }
            mounted[index]?.requestFocus()
        }
    }

    fun move(event: KeyEvent, index: Int): Boolean {
        val step = when (event.keyCode) {
            KeyEvent.KEYCODE_DPAD_UP -> -1
            KeyEvent.KEYCODE_DPAD_DOWN -> 1
            KeyEvent.KEYCODE_DPAD_CENTER, KeyEvent.KEYCODE_ENTER, KeyEvent.KEYCODE_NUMPAD_ENTER,
            KeyEvent.KEYCODE_BUTTON_A -> {
                if (position >= 0 && event.action == KeyEvent.ACTION_DOWN) {
                    motion?.cancel()
                    position = if (tapTarget >= 0) tapTarget.toFloat() else position.roundToInt().toFloat()
                    motion = scope.launch { kotlinx.coroutines.delay(1500); stop(true) }
                }
                return false
            }
            else -> {
                if (position >= 0) stop(true)
                return false
            }
        }
        if (event.action == KeyEvent.ACTION_UP) {
            if (direction == step && position >= 0 && tapTarget < 0) stop(true)
            return false
        }
        if (event.action != KeyEvent.ACTION_DOWN) return false
        val info = list.layoutInfo
        val last = info.totalItemsCount - 1
        if (last < 0) return false
        val tap = event.repeatCount == 0
        if (tap) {
            val rapid = lastTap >= 0 && event.eventTime - lastTap in 0L..210L
            lastTap = event.eventTime
            if (position < 0 && !rapid) return false
        }
        lastRepeat = SystemClock.uptimeMillis()
        if (position >= 0) {
            direction = step
            tapTarget = if (tap) ((if (tapTarget >= 0) tapTarget else position.roundToInt()) + step).coerceIn(0, last) else -1
            return true
        }
        val row = info.visibleItemsInfo.firstOrNull { it.index == index } ?: return false
        if (index + step !in 0 until info.totalItemsCount) return true
        height = row.size
        pitch = height + info.mainAxisItemSpacing
        anchor = row.offset.coerceIn(0, (info.viewportEndOffset - height).coerceAtLeast(0))
        direction = step
        tapTarget = if (tap) index + step else -1
        position = index.toFloat()
        motion = scope.launch {
            var frame = withFrameNanos { it }
            while (SystemClock.uptimeMillis() - lastRepeat < 280L) {
                val now = withFrameNanos { it }
                // Allow the TV compositor a second refresh to finish blending the live tuner surface.
                if (now - frame < 30_000_000L) continue
                val distance = (now - frame).coerceAtMost(60_000_000L) / 78_000_000f
                frame = now
                if (tapTarget >= 0) {
                    val remaining = tapTarget - position
                    val limit = maxOf(distance * 2, kotlin.math.abs(remaining) * .6f)
                    position += remaining.coerceIn(-limit, limit)
                    if (position == tapTarget.toFloat() && SystemClock.uptimeMillis() - lastRepeat >= 125L) break
                } else {
                    position = (position + direction * distance).coerceIn(0f, last.toFloat())
                }
            }
            stop(true)
        }
        return true
    }

    private fun previewTop(count: Int, viewport: Float): Float {
        val info = list.layoutInfo
        val content = count * pitch - info.mainAxisItemSpacing + info.beforeContentPadding + info.afterContentPadding
        return (position * pitch - anchor).coerceIn(0f, (content - viewport).coerceAtLeast(0f))
    }

    // The floating marker follows the preview during a hold, not the parked focus row.
    fun playingCenter(index: Int): Float? {
        val layout = list.layoutInfo
        val viewport = layout.viewportSize.height.toFloat()
        val center = if (position >= 0f) {
            index * pitch - previewTop(layout.totalItemsCount, viewport) + layout.beforeContentPadding + height / 2f
        } else {
            val row = layout.visibleItemsInfo.firstOrNull { it.index == index } ?: return null
            row.offset + layout.beforeContentPadding + row.size / 2f
        }
        return center.takeIf { it >= 0 && it < viewport }
    }

    fun draw(scope: ContentDrawScope, rows: List<IptvChannel>, numbers: Map<String, Int>,
             favorites: Set<String>) = with(scope) {
        val pos = position
        if (pos < 0 || rows.isEmpty()) return@with drawContent()
        val inset = 3.dp.toPx()
        val radius = CornerRadius(7.dp.toPx())
        val top = previewTop(rows.size, size.height)
        clipRect {
            // Interpolate the outline independently of row rounding. It stays pinned
            // while the list moves and follows the cursor only at the two boundaries.
            val origin = Offset(inset, pos * pitch - top + inset)
            val bounds = Size(size.width - inset * 2, height.toFloat())
            drawRoundRect(IptvTvGlass.GuideRowFocusedBrush, origin, bounds, radius)
            drawRoundRect(IptvTvGlass.Focus, origin, bounds, radius, style = Stroke(1.5.dp.toPx()))
            for (i in (top / pitch).toInt()..minOf(rows.lastIndex, ((top + size.height) / pitch).toInt())) {
                val item = rows[i]
                drawName(this, item, numbers[item.id] ?: 0, item.id in favorites,
                    i * pitch - top + inset + height / 2f, inset)
            }
        }
    }

    fun drawName(scope: DrawScope, item: IptvChannel, channelNumber: Int, favorite: Boolean,
                 center: Float = scope.size.height / 2f, inset: Float = 0f) = with(scope) {
        title.textSize = 16.sp.toPx()
        number.textSize = 11.sp.toPx()
        val start = inset + 10.dp.toPx()
        val end = size.width - inset - 70.dp.toPx()
        val value = channelNumber.toString()
        val labelWidth = end - start
        if (kotlin.math.abs(labelWidth - cachedWidth) > 1f) {
            names.evictAll()
            cachedWidth = labelWidth
        }
        val key = if (favorite) "fav:" + item.id else item.id
        val text = names.get(key) ?: run {
            val gap = if (favorite) 39.dp.toPx() else 10.dp.toPx()
            val width = (labelWidth - number.measureText(value) - gap).coerceAtLeast(1f)
            TextUtils.ellipsize(IptvChannelDisplayName.of(item), title, width,
                TextUtils.TruncateAt.END).toString().also { names.put(key, it) }
        }
        drawContext.canvas.nativeCanvas.drawText(text, end, center - (title.ascent() + title.descent()) / 2, title)
        number.color = android.graphics.Color.LTGRAY
        if (favorite) {
            heart.textSize = 19.sp.toPx()
            drawContext.canvas.nativeCanvas.drawText("♥", start + number.measureText(value) + 10.dp.toPx(),
                center - (heart.ascent() + heart.descent()) / 2, heart)
        }
        drawContext.canvas.nativeCanvas.drawText(value, start, center - (number.ascent() + number.descent()) / 2, number)
    }
}
