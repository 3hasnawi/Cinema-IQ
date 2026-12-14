package com.cinemaplus.rebuilt.ui

import androidx.media3.common.text.Cue

/** Reserve the bottom of the screen only while the transport is visible. */
internal fun tvSubtitleBottom(height: Float, controlsVisible: Boolean, episodesShown: Boolean): Float {
    val reserved = when {
        !controlsVisible -> 0f
        episodesShown -> .45f
        else -> .22f
    }
    return reserved + height.coerceIn(0f, .5f) * (1f - reserved)
}

// Media3 ignores bottomPaddingFraction for cues with their own line coordinate.
// Leave image subtitles and vertical writing in their original coordinate system.
internal fun tvSubtitleCue(cue: Cue): Cue {
    if (cue.text == null || cue.verticalType != Cue.TYPE_UNSET || cue.line == Cue.DIMEN_UNSET) return cue
    return cue.buildUpon()
        .setLine(Cue.DIMEN_UNSET, Cue.TYPE_UNSET)
        .setLineAnchor(Cue.TYPE_UNSET)
        .build()
}
