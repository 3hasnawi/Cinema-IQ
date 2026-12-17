package com.cinemaplus.rebuilt.ui

import androidx.compose.ui.geometry.Offset
import org.junit.Assert.*
import org.junit.Test

class TvOpeningTest {
    @Test fun revealFinishesWithLiveControlsVisible() {
        val opening = TvOpening()
        opening.watchCenter = Offset(1128f, 486f)
        opening.seconds = 2.68f
        assertEquals(0f, opening.shelfAlpha, 0f)
        assertEquals(0f, opening.iconAlpha, 0f)
        opening.seconds = 2.92f
        assertEquals(.5f, opening.iconAlpha, .001f)
        opening.seconds = 3.14f
        assertEquals(1f, opening.iconAlpha, 0f)
        assertEquals(1f, opening.shelfAlpha, 0f)
    }

    @Test fun lateHeroShowsItsOwnIconWithoutRestartingFlight() {
        val opening = TvOpening()
        opening.seconds = 2.5f
        opening.watchCenter = Offset(1100f, 480f)
        assertNull(opening.watchCenter)
        assertEquals(1f, opening.iconAlpha, 0f)
    }
}
