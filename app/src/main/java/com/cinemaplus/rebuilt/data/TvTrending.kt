package com.cinemaplus.rebuilt.data

import kotlinx.coroutines.*
import okhttp3.Request
import org.json.JSONObject
import org.json.JSONArray
import java.io.File

internal data class TvTrend(val id: String, val name: String, val year: String, val series: Boolean, val genres: Set<String> = emptySet()) {
    fun matches(film: Film): Boolean {
        if (film.series != series || (film.episode > 0 && (!series || film.episode != 1 || film.season > 1)) ||
            film.title.contains("قريباً") || film.enTitle.contains("Coming Soon", true)) return false
        if (film.artworkIMDbId.isNotBlank()) return film.artworkIMDbId == id
        return year.length == 4 && film.year.take(4) == year &&
            listOf(film.enTitle, film.originalTitle, film.title).any { it.trim().equals(name, true) }
    }
}

internal data class TvPick(val film: Film, val target: Film, val unavailable: Set<String>)

internal fun similarMovieChart(film: Film, genres: Set<String>, chart: List<TvTrend>): List<TvTrend> =
    chart.filter { !it.series && !it.matches(film) && it.genres.any(genres::contains) }
        .distinctBy { it.id }.sortedByDescending { it.genres.intersect(genres).size }

/** Rankings come from Cinemeta; only a matched local title with a readable rendition can enter the hero. */
internal class TvTrending(private val api: CinemanaApi, private val directory: File) {
    private val client = Http.client(3, 4, 6)
    private suspend fun <T> attempt(block: suspend () -> T): T? = try {
        block()
    } catch (e: CancellationException) { throw e } catch (_: Exception) { null }

    suspend fun chart(series: Boolean) = withContext(Dispatchers.IO) {
        val type = if (series) "series" else "movie"
        val cache = File(directory, "tv-trends-$type.json")
        val age = System.currentTimeMillis() - cache.lastModified()
        val saved = if (age in 0L..86_400_000L) attempt { JSONArray(cache.readText()) } else null
        val needsGenres = !series && saved?.optJSONObject(0)?.has("genres") != true
        suspend fun fetch(): JSONArray? = attempt {
            val request = Request.Builder().url("https://v3-cinemeta.strem.io/catalog/$type/top.json").build()
            client.newCall(request).executeCancellable().use { response ->
                if (!response.isSuccessful) return@use null
                JSONObject(response.body?.string().orEmpty()).getJSONArray("metas")
            }
        }
        val fresh = if (saved != null && !needsGenres && age < 1_800_000) null else
            fetch() ?: if (saved == null) { delay(800); fetch() } else null
        val entries = fresh?.takeIf { it.length() > 0 } ?: saved ?: return@withContext emptyList()
        val compact = JSONArray()
        val results = (0 until minOf(entries.length(), 50)).mapNotNull { i ->
            val obj = entries.optJSONObject(i) ?: return@mapNotNull null
            val id = TvHeroCatalog.identifier(obj.optString("imdb_id"))
            val name = JsonMapper.text(obj, "name")
            if (id.isBlank() || name.isBlank() || obj.optString("type") != type) return@mapNotNull null
            TvHeroCatalog.remember(id, series, obj)
            // Cache public chart metadata only. Always resolve and validate the local stream again.
            compact.put(JSONObject(obj, arrayOf("type", "imdb_id", "name", "year", "background", "logo", "poster", "trailers", "genres", "genre")))
            TvTrend(id, name, obj.optString("year").take(4), series, TvHeroCatalog.genres(obj))
        }.distinctBy { it.id }
        if (entries === fresh && results.isNotEmpty()) attempt {
            val tmp = File(directory, "tv-trends-$type.tmp")
            tmp.writeText(compact.toString())
            tmp.renameTo(cache)
        }
        results
    }

    suspend fun pick(entry: TvTrend, local: Film?, source: SourceChoice, quality: String,
                     resume: (List<Season>) -> Film?): TvPick? = withTimeoutOrNull(12_000) {
        attempt {
            val match = local ?: when (source) {
                SourceChoice.DAWWIRLI -> api.dawwirliCatalog(entry.series, entry.name, 1)
                SourceChoice.VODU -> api.voduCatalog(entry.series, entry.name, 1)
                    .filter { it.title.trim().equals(entry.name, true) }.take(2)
                    .mapNotNull { card -> attempt { api.detail(card) } }
                else -> api.catalog(entry.series, entry.name, 1)
            }.firstOrNull(entry::matches) ?: return@attempt null
            val film = match.copy(artworkIMDbId = entry.id, episode = 0)
            val target = if (film.series) resume(api.seasons(film.id))?.copy(seriesId = film.id)
                ?: return@attempt null else film
            val streams = api.streams(target.id)
            val preferred = streams.firstOrNull { it.resolution.removeSuffix("p") == quality.removeSuffix("p") }
            val ordered = (listOfNotNull(preferred, streams.firstOrNull()) +
                streams.sortedByDescending { it.resolution.removeSuffix("p").toIntOrNull() ?: 0 }).distinctBy { it.url }
            val failed = mutableSetOf<String>()
            for (stream in ordered.take(4)) {
                if (attempt { readable(stream.url) } == true) return@attempt TvPick(film, target, failed)
                failed += stream.resolution
            }
            null
        }
    }

    private suspend fun readable(url: String) = withContext(Dispatchers.IO) {
        suspend fun sample(offset: Long): Pair<ByteArray, Long>? {
            val request = Request.Builder().url(url).header("Range", "bytes=$offset-${offset + 31}").build()
            return client.newCall(request).executeCancellable().use { response ->
                if (!response.isSuccessful || (offset > 0 && response.code != 206)) return@use null
                val body = response.body ?: return@use null
                val source = body.source()
                if (!source.request(12)) return@use null
                val size = response.header("Content-Range")?.substringAfterLast('/')?.toLongOrNull() ?: body.contentLength()
                source.readByteArray(12) to size
            }
        }
        val (bytes, size) = sample(0) ?: return@withContext false
        val header = String(bytes, Charsets.ISO_8859_1)
        when (url.substringBefore('?').substringAfterLast('.').lowercase()) {
            "m3u8" -> header.startsWith("#EXTM3U")
            "mp4", "m4v", "mov" -> header.substring(4, 8) in setOf("ftyp","moov","mdat","wide","free") &&
                (size <= 10_485_792 || sample(10_485_760) != null)
            else -> !header.trimStart().startsWith("<")
        }
    }
}
