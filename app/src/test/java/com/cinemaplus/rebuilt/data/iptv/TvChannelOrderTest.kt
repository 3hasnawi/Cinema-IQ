package com.cinemaplus.rebuilt.data.iptv

import org.junit.Assert.*
import org.junit.Test

class TvChannelOrderTest {
    @Test fun satelliteOnly() {
        assertTrue(Satellite.isSatellite("TYPE_DVB_S"))
        assertTrue(Satellite.isSatellite("TYPE_DVB_S2"))
        assertFalse(Satellite.isSatellite("TYPE_DVB_T"))
        assertFalse(Satellite.isSatellite(null))
    }

    @Test fun recognizesArabicLatinAndTaggedNames() {
        assertEquals("العراق", TvChannelOrder.country("العِـراقيّة HD"))
        assertEquals("العراق", TvChannelOrder.country("MBC IRAQ"))
        assertEquals("العراق", TvChannelOrder.country("[IQ] News"))
        assertEquals("مصر", TvChannelOrder.country("EG | Movie"))
        assertNull(TvChannelOrder.country("SD: Cinema TV"))
        assertNull(TvChannelOrder.country("New Channel HD"))
    }

    @Test fun sortedWithoutChangingLocksOrIdentities() {
        val names = listOf("Unknown", "Iraq TV 10", "Iraq TV 2", "Iraq News", "Iraq Alpha")
        val channels = names.map { IptvChannel(it, "provider", it, "News", "stream") }
        val ordered = TvChannelOrder.sorted(channels)
        assertEquals(listOf("Iraq Alpha", "Iraq News", "Iraq TV 2", "Iraq TV 10", "Unknown"), ordered.map { it.name })
        assertEquals(channels.toSet(), ordered.toSet())
    }

    @Test fun keepsFavoriteWhenRowChangesButDistinguishesSeparateServices() {
        fun station(row: Long, transport: Int) = Satellite.identity("tuner", row, 12, transport, 50)
        assertEquals(station(1, 40), station(500, 40))
        assertNotEquals(station(1, 40), station(1, 41))
        assertNotEquals(station(1, 0), station(2, 0))
    }

    @Test fun allIsAlphabeticalAcrossCountriesAndNaturalNumbers() {
        fun station(name: String, group: String) = IptvChannel(name, "air", name, group, "", tuner = TunerStation("dish", 1, "1"))
        val channels = listOf(station("Zoo", "الأردن"), station("Alpha 10", "البحرين"),
            station("Alpha 2", "مصر"), station("Delta", "العراق"))
        assertEquals(listOf("Alpha 2", "Alpha 10", "Delta", "Zoo"), TvChannelOrder.sorted(channels).map { it.name })
        val arabic = listOf(station("دجلة", "العراق"), station("أخبار ١٠", "مصر"), station("اخبار ٢", "الأردن"))
        assertEquals(listOf("اخبار ٢", "أخبار ١٠", "دجلة"), TvChannelOrder.sorted(arabic).map { it.name })
    }
}
