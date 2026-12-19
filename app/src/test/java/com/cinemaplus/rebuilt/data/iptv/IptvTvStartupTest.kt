package com.cinemaplus.rebuilt.data.iptv

import org.junit.Assert.*
import org.junit.Test

class IptvTvStartupTest {
    private fun channel(id: String, source: String = "one", url: String = "https://example.test/$id.m3u8") =
        IptvChannel(id, source, id, "News", url)

    @Test fun resumesLastWatchedRatherThanFirstProviderChannel() {
        val values = listOf(channel("A"), channel("B"), channel("C"))
        assertEquals(values[2], IptvTvStartup.channel(values, "one", listOf("C", "B")))
    }
    @Test fun skipsDeletedChannelsAndHistoryFromOtherSources() {
        val values = listOf(channel("A"), channel("foreign", "two"), channel("B"))
        assertEquals("B", IptvTvStartup.channel(values, "one", listOf("deleted", "foreign", "B", "A"))?.id)
        assertNull(IptvTvStartup.channel(values, "missing", listOf("foreign", "B")))
    }
    @Test fun usesFreshCatalogUrlForStableSavedId() {
        val refreshed = channel("A", url = "https://example.test/live/current.m3u8")
        assertSame(refreshed, IptvTvStartup.channel(listOf(refreshed), "one", listOf("A")))
    }
    @Test fun firstUseOrRemovedHistoryFallsBackToFirstChannelInSelectedSource() {
        val values = listOf(channel("foreign", "two"), channel("B"), channel("A"))
        assertEquals("B", IptvTvStartup.channel(values, "one", emptyList())?.id)
        assertEquals("B", IptvTvStartup.channel(values, "one", listOf("removed"))?.id)
        assertNull(IptvTvStartup.channel(emptyList(), "one", listOf("A")))
    }
    @Test fun favoriteResumeRequiresCurrentMembership() {
        val c = channel("A")
        val key = TvGuideResume.key(c, IptvChannelSection.Favorites)
        assertEquals(IptvChannelSection.Favorites, TvGuideResume.section(c, key, setOf("A")))
        assertEquals(IptvChannelSection.All, TvGuideResume.section(c, key, emptySet()))
    }

    @Test fun resumeGroupIsScopedToSourceAndCurrentCategory() {
        val c = channel("A")
        val group = IptvChannelSection.Group("News")
        val key = TvGuideResume.key(c, group)
        assertEquals(group, TvGuideResume.section(c, key, emptySet()))
        assertEquals(IptvChannelSection.All, TvGuideResume.section(c.copy(group = "Other"), key, emptySet()))
        assertEquals(IptvChannelSection.All, TvGuideResume.section(c.copy(sourceId = "two"), key, emptySet()))
        assertEquals(IptvChannelSection.All, TvGuideResume.section(c, null, emptySet()))
    }
}
