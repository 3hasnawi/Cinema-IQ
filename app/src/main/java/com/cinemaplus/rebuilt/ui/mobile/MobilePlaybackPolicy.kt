package com.cinemaplus.rebuilt.ui.mobile

import com.cinemaplus.rebuilt.data.Stream

/** Resolution preferences apply once per title; manual quality choices retain their position. */
object MobilePlaybackPolicy {
    /** Delegate adaptive streams to Media3. Pick a conservative fixed file on slower links. */
    fun autoIndex(streams: List<Stream>, bitsPerSecond: Long): Int {
        streams.indexOfFirst { it.resolution == "تلقائي" || it.url.substringBefore('?').endsWith(".m3u8", true) }
            .takeIf { it >= 0 }?.let { return it }
        val ceiling = when {
            bitsPerSecond >= 30_000_000 -> 2160
            bitsPerSecond >= 8_000_000 -> 1080
            bitsPerSecond >= 3_500_000 || bitsPerSecond <= 0 -> 720
            bitsPerSecond >= 1_500_000 -> 480
            else -> 360
        }
        val sizes = streams.mapIndexedNotNull { i, s -> s.resolution.removeSuffix("p").toIntOrNull()?.let { i to it } }
        return (sizes.filter { it.second <= ceiling }.maxByOrNull { it.second }
            ?: sizes.minByOrNull { it.second })?.first ?: 0
    }

    fun preferredIndex(streams: List<Stream>, quality: String): Int = streams.indexOfFirst {
        it.resolution.removeSuffix("p").equals(quality.removeSuffix("p"), ignoreCase = true)
    }.coerceAtLeast(0)
    fun resumePosition(sameMedia: Boolean, currentPosition: Long, savedPosition: Long): Long =
        (if (sameMedia) currentPosition else savedPosition).coerceAtLeast(0)
}
