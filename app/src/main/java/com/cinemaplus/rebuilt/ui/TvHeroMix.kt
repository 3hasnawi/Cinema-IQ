package com.cinemaplus.rebuilt.ui

import com.cinemaplus.rebuilt.data.Film
import com.cinemaplus.rebuilt.data.Shelf

internal fun tvHeroCandidates(shelves: List<Shelf>): List<Film> {
    // Cinemana series roots often carry episode number 1 without a parent ID.
    val upcoming = Regex("قريب|coming soon|upcoming", RegexOption.IGNORE_CASE)
    return shelves.filterNot { upcoming.containsMatchIn(it.title) }.flatMap { it.films }
        .filter { (it.episode == 0 || it.series && it.seriesId.isBlank()) &&
            (it.poster.isNotBlank() || it.backdrop.isNotBlank()) &&
            !upcoming.containsMatchIn(it.enTitle) && !it.title.contains("يعرض قريب") }
}

/** Balance the provider's films and series, filling gaps when only one type is available. */
internal fun mixTvHero(pool: List<Film>): List<Film> {
    val sorted = pool.distinctBy { it.id }.sortedWith(compareByDescending<Film> { it.rating.toFloatOrNull() ?: 0f }
        .thenByDescending { it.year.toIntOrNull() ?: 0 })
    val (shows, movies) = sorted.partition { it.series }
    return buildList {
        for (i in 0 until 8) {
            movies.getOrNull(i)?.let { add(it) }
            shows.getOrNull(i)?.let { add(it) }
        }
    }.take(8)
}
