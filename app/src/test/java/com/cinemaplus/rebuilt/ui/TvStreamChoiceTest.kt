package com.cinemaplus.rebuilt.ui

import com.cinemaplus.rebuilt.data.Stream
import org.junit.Assert.*
import org.junit.Test

class TvStreamChoiceTest {
    private val choices = TvStreamChoice(listOf(Stream("low","360p"), Stream("medium","720p"),
        Stream("hd","1080p"), Stream("hd","1080p"), Stream("uhd","2160p")))

    @Test fun unavailablePreferencePicksHdThenTriesEachDistinctUrlOnlyOnce() {
        assertEquals(2, choices.start("480"))
        assertEquals(1, choices.next(2))
        assertEquals(0, choices.next(1))
        assertEquals(4, choices.next(0))
        assertNull(choices.next(4))
    }

    @Test fun manualSelectionAndRetryStartNewPasses() {
        assertEquals(1, choices.start("720"))
        assertEquals(2, choices.next(1))
        choices.reset()
        assertEquals(1, choices.next(2))
    }

    @Test fun adaptiveStreamIsFirstInAutomaticMode() {
        val adaptive = TvStreamChoice(listOf(Stream("hd","1080p"), Stream("auto","تلقائي")))
        assertEquals(1, adaptive.start("تلقائي"))
        assertEquals(0, adaptive.next(1))
        assertNull(adaptive.next(0))
    }
}
