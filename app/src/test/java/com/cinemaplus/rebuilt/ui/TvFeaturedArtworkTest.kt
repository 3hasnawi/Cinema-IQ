package com.cinemaplus.rebuilt.ui

import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.withContext
import org.junit.Assert.assertEquals
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class TvFeaturedArtworkTest {
    @Test fun rapidSelectionSkipsIntermediateLoadsAndWarmResultNeedsNoPlaceholder() = runTest {
        val loaded = mutableListOf<String>()
        val shown = mutableListOf<String?>()
        fun select(id: String) = launch {
            loadTvFeaturedArtwork(true, { loaded.add(id); id }) { shown.add(it) }
        }
        val first = select("A")
        advanceTimeBy(40)
        first.cancel()
        select("B").join()
        advanceTimeBy(1000)
        assertEquals(listOf("B"), loaded)
        assertEquals(listOf("B"), shown)
    }

    @Test fun slowColdLoadExposesTitleThenArtwork() = runTest {
        val shown = mutableListOf<String?>()
        val job = launch {
            loadTvFeaturedArtwork(false, { delay(600); "poster" }) { shown.add(it) }
        }
        advanceTimeBy(451)
        assertEquals(listOf<String?>(null), shown)
        job.join()
        assertEquals(listOf(null, "poster"), shown)
    }

    @Test fun lateDecoderResultFromCancelledSelectionNeverReplacesCurrentArtwork() = runTest {
        val shown = mutableListOf<String?>()
        val gate = CompletableDeferred<Unit>()
        val old = launch {
            loadTvFeaturedArtwork(false, {
                withContext(NonCancellable) { gate.await() }
                "old"
            }) { shown.add(it) }
        }
        runCurrent()
        old.cancel()
        loadTvFeaturedArtwork(false, { "current" }) { shown.add(it) }
        gate.complete(Unit)
        old.join()
        assertEquals(listOf("current"), shown)
    }
}
