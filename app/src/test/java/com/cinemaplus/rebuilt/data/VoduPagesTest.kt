package com.cinemaplus.rebuilt.data

import org.jsoup.Jsoup
import org.junit.Test
import org.junit.Assert.*

class VoduPagesTest {
    private fun parse(text: String) = Jsoup.parse(text, VoduApi.BASE)

    @Test fun listingAndSeasonKeepLibraryKeys() {
        val listing = parse("""<h1>Series</h1><a href="/item/123"><img src="/cover"><p>Story</p></a>
            <a href="https://example.org/item/45"><p>Other</p></a>""")
        val film = VoduPages.catalog(listing, true).single()
        assertEquals("vodu:123", film.id)
        val page = parse("""<div><div><h1>Story</h1><span>2026</span><span>7.1</span></div>
            <p class="leading-relaxed">Plot</p></div><script>const trailerId = "0123456789a";</script>
            <button data-season-tab="0">Season 2</button><div id="seasonPanel_0">
            <a href="/play/episode/42"><p>E3</p><p>Part Three</p></a></div>""")
        assertEquals("Plot", VoduPages.detail(page, film).description)
        val episode = VoduPages.seasons(page, "123").single().episodes.single()
        assertEquals("vodu:123:42", episode.id)
        assertEquals(2, episode.season)
        assertEquals(3, episode.episode)
        assertEquals("Part Three", episode.episodeTitle)
    }

    @Test fun movieAndEpisodePlayerFilterHostsAndKeepCaptions() {
        val doc = parse("""<video id="moviePlayer"><track srclang="ar" src="/ar.vtt"></video>
            <script>const qualitiesRaw = {"720":{"url":"/a.mp4"},"1080":{"url":"https://cdn.vodu.me/b.mp4"},
            "360":{"url":"https://fakevodu.me/clip"}};</script>""")
        assertEquals(listOf("1080p","720p"), VoduPages.streams(doc).map { it.resolution })
        assertEquals("العربية", VoduPages.subtitles(doc).single().title)
        val fallback = parse("""<video id="moviePlayer"></video><script>const qualitiesRaw = {};
            const fallbackUrl = "/file.mp4";</script>""")
        assertEquals("تلقائي", VoduPages.streams(fallback).single().resolution)
    }
}
