package com.cinemaplus.rebuilt.ui

import org.junit.Assert.*
import org.junit.Test

class TvSubtitlePlacementTest {
    @Test fun restingHeightMatchesEverySavedPreset() {
        listOf(.02f, .05f, .08f, .14f, .20f, .28f).forEach {
            assertEquals(it, tvSubtitleBottom(it, false, false), .0001f)
        }
    }
    @Test fun transportAndEpisodesKeepHeightChoicesDistinct() {
        for (episodes in listOf(false, true)) {
            val low = tvSubtitleBottom(.02f, true, episodes)
            val high = tvSubtitleBottom(.28f, true, episodes)
            assertTrue(low > if (episodes) .45f else .22f)
            assertTrue(high > low)
            assertTrue(high < 1f)
        }
    }
}
