package com.cinemaplus.rebuilt.ui.iptv

import android.media.tv.TvContentRating
import android.media.tv.TvContract
import android.media.tv.TvInputManager
import android.media.tv.TvView
import android.media.tv.TvTrackInfo
import android.view.ViewGroup
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.viewinterop.AndroidView
import com.cinemaplus.rebuilt.data.iptv.TunerStation
import kotlinx.coroutines.delay

@Composable
internal fun SatelliteSurface(station: TunerStation, attempt: Int, modifier: Modifier,
    onHeight: (Int) -> Unit, status: (Boolean, String?) -> Unit) = key(station.input, attempt) {
    val notify by rememberUpdatedState(status)
    val heightChanged by rememberUpdatedState(onHeight)
    var active by remember { mutableStateOf(true) }
    var waiting by remember { mutableStateOf(true) }
    fun report(loading: Boolean = false, error: String? = null) {
        if (!active) return
        waiting = loading
        notify(loading, error)
    }
    LaunchedEffect(station.row, waiting) {
        if (waiting) {
            delay(12000)
            report(error = "تعذّر استقبال القناة. تحقق من إشارة الدش.")
        }
    }
    AndroidView(modifier = modifier, factory = { context ->
        TvView(context).apply {
            isFocusable = false
            descendantFocusability = ViewGroup.FOCUS_BLOCK_DESCENDANTS
            keepScreenOn = true
            setCallback(object : TvView.TvInputCallback() {
                override fun onVideoSizeChanged(inputId: String, width: Int, height: Int) {
                    if (active && height > 0) heightChanged(height)
                }
                override fun onTracksChanged(inputId: String, tracks: List<TvTrackInfo>) {
                    if (!active) return
                    val video = tracks.filter { it.type == TvTrackInfo.TYPE_VIDEO }
                    val selected = getSelectedTrack(TvTrackInfo.TYPE_VIDEO)
                    val track = video.firstOrNull { it.id == selected } ?: video.singleOrNull()
                    track?.videoHeight?.takeIf { it > 0 }?.let(heightChanged)
                }
                override fun onTrackSelected(inputId: String, type: Int, trackId: String?) {
                    if (!active || type != TvTrackInfo.TYPE_VIDEO || trackId == null) return
                    getTracks(type)?.firstOrNull { it.id == trackId }?.videoHeight?.takeIf { it > 0 }?.let(heightChanged)
                }
                override fun onVideoAvailable(inputId: String) {
                    if (!active) return
                    getTracks(TvTrackInfo.TYPE_VIDEO)?.let { onTracksChanged(inputId, it) }
                    report()
                }
                override fun onVideoUnavailable(inputId: String, reason: Int) {
                    when (reason) {
                        TvInputManager.VIDEO_UNAVAILABLE_REASON_AUDIO_ONLY -> report()
                        TvInputManager.VIDEO_UNAVAILABLE_REASON_WEAK_SIGNAL -> report(error = "إشارة الدش ضعيفة")
                        else -> report(loading = true)
                    }
                }
                override fun onContentBlocked(inputId: String, rating: TvContentRating) =
                    report(error = "القناة محظورة بإعدادات الرقابة الأبوية للتلفزيون.")
                override fun onConnectionFailed(inputId: String) = report(error = "تعذّر الاتصال بمستقبل الدش")
                override fun onDisconnected(inputId: String) = report(error = "انقطع الاتصال بمستقبل الدش")
            })
        }
    }, update = { view ->
        // Keep the hardware session and its Surface across channel changes on the same input.
        if (view.tag != station.row) {
            view.tag = station.row
            heightChanged(0)
            report(loading = true)
            try { view.tune(station.input, TvContract.buildChannelUri(station.row)) }
            catch (_: RuntimeException) { report(error = "تعذّر فتح القناة من مستقبل الدش") }
        }
    }, onRelease = {
        active = false
        it.setCallback(null)
        it.reset()
    })
}
