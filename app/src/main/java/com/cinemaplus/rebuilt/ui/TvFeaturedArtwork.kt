package com.cinemaplus.rebuilt.ui

import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch

/** The selecting screen cancels this scope as soon as the remote chooses another title. */
internal suspend fun <T> loadTvFeaturedArtwork(
    navigating: Boolean,
    load: suspend () -> T?,
    show: (T?) -> Unit
) = coroutineScope {
    if (navigating) delay(90)
    // Keep the previous title/art together briefly. For a slow image, allow the new title to stand alone.
    val placeholder = launch { delay(450); show(null) }
    try {
        val image = load()
        ensureActive()
        show(image)
    } finally {
        placeholder.cancel()
    }
}
