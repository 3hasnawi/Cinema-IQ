package com.cinemaplus.rebuilt.data.iptv

import org.junit.Assert.*
import org.junit.Test

class TvLogoIndexTest {
    private val index = TvLogoIndex(sequenceOf(
        "DijlahTV.iq\tone.png\tDijlah TV\tدجلة",
        "DijlahTarab.iq\ttwo.png\tDijlah Tarab\tدجلة طرب",
        "News.jo\tnews1.png\tNews",
        "News.eg\tnews2.png\tNews"
    ))

    @Test fun localMatchingIsExactAfterQualityNormalization() {
        assertEquals("IQ", index.find("Dijlah TV HD")?.country)
        assertEquals(index.find("Dijlah TV"), index.find("دِجلة HD"))
        assertNotEquals(index.find("Dijlah TV"), index.find("Dijlah Tarab"))
        assertNull(index.find("Dijlah 2"))
    }

    @Test fun ambiguousNamesRequireAnIdentifier() {
        assertNull(index.find("News HD"))
        assertEquals("JO", index.find("News HD", "news.jo")?.country)
        assertNull(index.find("Channel 99"))
    }
}
