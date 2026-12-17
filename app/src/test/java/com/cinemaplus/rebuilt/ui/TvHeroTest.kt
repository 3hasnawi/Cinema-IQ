package com.cinemaplus.rebuilt.ui

import com.cinemaplus.rebuilt.data.Film
import com.cinemaplus.rebuilt.data.FilmJson
import com.cinemaplus.rebuilt.data.Shelf
import com.cinemaplus.rebuilt.data.JsonMapper
import com.cinemaplus.rebuilt.data.TvHeroCatalog
import com.cinemaplus.rebuilt.data.TvTrend
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

class TvHeroTest {
    @Test fun trustedIdentitySurvivesSavedCards() {
        val source = JSONObject().put("nb","17").put("ar_title","قصة").put("imdbUrlRef","https://www.imdb.com/title/tt1375666/")
        val film = requireNotNull(JsonMapper.film(source))
        assertEquals("tt1375666", film.artworkIMDbId)
        assertEquals(film.artworkIMDbId, JsonMapper.film(FilmJson.encode(film))?.artworkIMDbId)
        for (url in listOf("https://imdb.com.fake/title/tt1375666/", "http://imdb.com/title/tt1375666", "tt123", "")) {
            assertEquals("", TvHeroCatalog.identifier(url))
        }
    }

    @Test fun mismatchesAndUntrustedArtworkNeverReplaceSourceImages() {
        val meta = JSONObject().put("type","movie").put("imdb_id","tt1375666")
            .put("logo","https://images.metahub.space/logo/medium/tt1375666/img")
            .put("background","http://images.metahub.space/art").put("poster","https://images.metahub.space.fake/art")
        val data = JSONObject().put("meta", meta)
        assertNull(TvHeroCatalog.parse("tt1000000", false, data))
        assertNull(TvHeroCatalog.parse("tt1375666", true, data))
        val art = requireNotNull(TvHeroCatalog.parse("tt1375666", false, data))
        assertEquals(meta.getString("logo"), art.logo)
        assertTrue(art.wide.isEmpty() && art.poster.isEmpty())
    }

    @Test fun providerSeriesRootsAreNotMistakenForIndividualEpisodes() {
        val show = Film("10", "مسلسل", poster = "poster", episode = 1, series = true)
        val pool = tvHeroCandidates(listOf(
            Shelf("soon", "يعرض قريباً", listOf(show.copy(id = "20"))),
            Shelf("series", "مسلسلات", listOf(show, show.copy(id = "11", seriesId = "10"),
                show.copy(id = "30", enTitle = "Example - Coming Soon")))))
        assertEquals(listOf(show), pool)
    }

    @Test fun onlyValidTrailerIdsBelongingToTheMatchedTitleAreUsed() {
        val response = JSONObject("""{"meta":{"type":"series","imdb_id":"tt1234567","trailers":[
            {"type":"Clip","source":"abcdefghi01"},{"type":"Trailer","source":"not-a-video-id"},
            {"type":"Trailer","source":"valid_id-01"}]}}""")
        assertEquals("valid_id-01", TvHeroCatalog.parse("tt1234567", true, response)?.trailer)
        assertNull(TvHeroCatalog.parse("tt7654321", true, response))
    }

    @Test fun rankingMatchesAnExactWorkAndRejectsConflicts() {
        val trend = TvTrend("tt1234567", "The Body", "2026", true)
        val show = Film("21", "الجسد", enTitle = "The Body", year = "2026", series = true)
        assertTrue(trend.matches(show))
        assertTrue(trend.matches(show.copy(artworkIMDbId = trend.id, year = "", enTitle = "")))
        assertFalse(trend.matches(show.copy(artworkIMDbId = "tt2222222")))
        assertFalse(trend.matches(show.copy(year = "2024")))
        assertFalse(trend.matches(show.copy(series = false)))
        assertFalse(trend.matches(show.copy(episode = 2)))
        assertFalse(trend.matches(show.copy(enTitle = "The Body - Coming Soon", artworkIMDbId = trend.id)))
    }

    @Test fun mixInterleavesAndFillsWithoutDuplicates() {
        val films = (1..10).map { Film("m$it", "فيلم $it", rating = it.toString()) }
        val shows = films.map { it.copy(id = "s" + it.id, series = true) }
        val mixed = mixTvHero(films + films + shows)
        assertEquals(List(8) { it % 2 == 1 }, mixed.map { it.series })
        assertEquals(8, mixed.distinctBy { it.id }.size)
        assertEquals(films.reversed().take(8), mixTvHero(films))
        assertEquals(listOf(shows[0]), mixTvHero(listOf(shows[0])))
        assertTrue(mixTvHero(emptyList()).isEmpty())
    }
}
