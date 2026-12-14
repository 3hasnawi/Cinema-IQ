package com.cinemaplus.rebuilt.ui

import com.cinemaplus.rebuilt.data.TvHeroCatalog
import com.cinemaplus.rebuilt.data.Film
import com.cinemaplus.rebuilt.data.Season
import com.cinemaplus.rebuilt.data.TvTrend
import com.cinemaplus.rebuilt.data.similarMovieChart
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

class TvDetailsTest {
    @Test fun stillsAreScopedToShowSeasonAndEpisode() {
        val id = "tt33043892"
        val image = TvHeroCatalog.still(id, 1, 1)
        assertEquals("https://episodes.metahub.space/tt33043892/1/1/w780.jpg", image)
        assertNotEquals(image, TvHeroCatalog.still(id, 2, 1))
        assertNotEquals(image, TvHeroCatalog.still(id, 1, 2))
        assertNotEquals(image, TvHeroCatalog.still("tt1234567", 1, 1))
    }

    @Test fun invalidCoordinatesAndMovieIdsAreIgnored() {
        val id = "tt33043892"
        val obj = JSONObject("""{"meta":{"imdb_id":"tt33043892","type":"movie"}}""")
        assertEquals("", TvHeroCatalog.parse(id, false, obj)?.seriesIMDb)
        assertEquals("", TvHeroCatalog.still("../$id", 1, 1))
        assertEquals("", TvHeroCatalog.still(id, 1, 0))
        assertEquals("", TvHeroCatalog.still(id, -1, 1))
    }

    @Test fun explicitSeasonCannotResumeAnotherSeason() {
        val seasons = listOf(1, 2).map { n ->
            Season(n, listOf(1, 2).map { Film("$n-$it", "مسلسل", episode = it) })
        }
        fun resume(n: Int?) = detailsResume(seasons, n, { it == "2-1" }, { if (it == "1-2") 5000L else 0L })
        assertEquals("1-2", resume(null)?.id)
        assertEquals("2-2", resume(2)?.id)
        assertEquals(2, resume(2)?.season)
        assertNull(resume(3))
    }

    @Test fun repeatedProviderLabelsDoNotSuppressUniqueNames() {
        val items = listOf(Film("1", "مسلسل", episodeTitle = "الأولى"), Film("2", "مسلسل", episodeTitle = "الثانية"))
        assertEquals(setOf("مسلسل"), repeatedEpisodeTitles(items))
    }

    @Test fun relatedMoviesRankSharedGenresAndExcludeSelfSeriesAndDuplicates() {
        val film = Film("1", "Movie", artworkIMDbId = "tt1111111")
        val genres = TvHeroCatalog.genres(JSONObject("""{"genres":["Action", "Adventure"]}"""))
        val self = TvTrend("tt1111111", "Movie", "2026", false, genres)
        val one = self.copy(id = "tt2222222", genres = setOf("action"))
        val both = self.copy(id = "tt3333333")
        val list = listOf(self, one, one, both, one.copy(id = "tt4444444", series = true),
            one.copy(id = "tt5555555", genres = setOf("horror")))
        assertEquals(listOf(both, one), similarMovieChart(film, genres, list))
        assertTrue(similarMovieChart(film, emptySet(), list).isEmpty())
    }
}
