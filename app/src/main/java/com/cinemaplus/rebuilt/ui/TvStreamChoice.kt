package com.cinemaplus.rebuilt.ui

import com.cinemaplus.rebuilt.data.Stream

/** A failure belongs to a URL, not a quality label. One pass per explicit selection. */
internal class TvStreamChoice(private val streams: List<Stream>) {
    private val failed = mutableSetOf<String>()
    private val order = streams.indices.sortedBy { i ->
        val height = streams[i].resolution.trim().removeSuffix("p").toIntOrNull()
        when {
            height == null -> 0 // Adaptive manifest.
            height > 1080 -> 4000 + height
            else -> 2000 - height
        }
    }

    fun start(preference: String): Int {
        reset()
        return streams.indexOfFirst { it.resolution.removeSuffix("p") == preference.removeSuffix("p") }
            .takeIf { it >= 0 } ?: order.firstOrNull() ?: 0
    }

    fun reset() = failed.clear()

    fun next(index: Int): Int? {
        val current = streams.getOrNull(index) ?: return null
        failed.add(current.url)
        return order.firstOrNull { streams[it].url !in failed }
    }
}
