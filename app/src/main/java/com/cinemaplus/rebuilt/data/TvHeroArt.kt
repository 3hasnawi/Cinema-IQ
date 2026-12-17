package com.cinemaplus.rebuilt.data

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withPermit
import kotlinx.coroutines.withContext
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.Request
import org.json.JSONObject

internal data class TvHeroArt(val logo: String = "", val wide: String = "", val poster: String = "", val trailer: String = "", val seriesIMDb: String = "",
    val genres: Set<String> = emptySet())

/** Match by provider identity only. Never send a catalogue URL or account header to Cinemeta. */
internal object TvHeroCatalog {
    private val idPattern = Regex("tt[0-9]{7,10}")
    private val reference = Regex("https://(?:(?:www|m)\\.)?imdb\\.com/title/(tt[0-9]{7,10})/?(?:[?#].*)?")
    private val client by lazy { Http.client(3, 4, 5) }
    private val gate = Semaphore(2)
    private val cache = object : LinkedHashMap<String, TvHeroArt>(64, .75f, true) {
        override fun removeEldestEntry(eldest: MutableMap.MutableEntry<String, TvHeroArt>?) = size > 160
    }

    fun identifier(value: String): String = value.takeIf(idPattern::matches)
        ?: reference.matchEntire(value)?.groupValues?.get(1).orEmpty()

    fun genres(meta: JSONObject): Set<String> {
        val array = meta.optJSONArray("genres") ?: meta.optJSONArray("genre") ?: return emptySet()
        return (0 until array.length()).mapNotNull { (array.opt(it) as? String)?.trim()?.lowercase()?.takeIf(String::isNotEmpty) }.toSet()
    }

    fun still(seriesIMDb: String, season: Int, episode: Int): String {
        if (!idPattern.matches(seriesIMDb) || season < 0 || episode < 1) return ""
        return "https://episodes.metahub.space/$seriesIMDb/$season/$episode/w780.jpg"
    }

    fun parse(id: String, series: Boolean, obj: JSONObject): TvHeroArt? {
        val meta = obj.optJSONObject("meta") ?: return null
        if (!idPattern.matches(id) || meta.optString("imdb_id") != id ||
            meta.optString("type") != (if (series) "series" else "movie")) return null
        fun image(key: String) = meta.optString(key).toHttpUrlOrNull()?.takeIf {
            it.isHttps && it.username.isEmpty() && it.password.isEmpty() && it.port == 443 &&
                (it.host == "metahub.space" || it.host.endsWith(".metahub.space") || it.host == "image.tmdb.org")
        }?.toString().orEmpty()
        val trailers = meta.optJSONArray("trailers")
        val video = (0 until (trailers?.length() ?: 0)).firstNotNullOfOrNull { i ->
            val entry = trailers?.optJSONObject(i) ?: return@firstNotNullOfOrNull null
            entry.optString("source").takeIf {
                entry.optString("type").equals("Trailer", ignoreCase = true) && Regex("[a-zA-Z0-9_-]{11}").matches(it)
            }
        }
        return TvHeroArt(image("logo"), image("background"), image("poster"), video.orEmpty(), if (series) id else "", genres(meta))
    }

    fun remember(id: String, series: Boolean, entry: JSONObject) {
        val art = parse(id, series, JSONObject().put("meta", entry)) ?: return
        if (art.wide.isBlank() || art.logo.isBlank()) return
        val key = (if (series) "series/" else "movie/") + id
        synchronized(cache) { cache[key] = art }
    }

    fun cached(id: String, series: Boolean): TvHeroArt? = synchronized(cache) {
        cache[(if (series) "series/" else "movie/") + id]
    }

    suspend fun load(id: String, series: Boolean): TvHeroArt? {
        if (!idPattern.matches(id)) return null
        val key = (if (series) "series/" else "movie/") + id
        return gate.withPermit {
            synchronized(cache) { cache[key] } ?: withContext(Dispatchers.IO) {
                try {
                    val request = Request.Builder().url("https://v3-cinemeta.strem.io/meta/$key.json").build()
                    client.newCall(request).executeCancellable().use { response ->
                        if (!response.isSuccessful) return@use null
                        parse(id, series, JSONObject(response.body?.string().orEmpty()))
                            ?.also { synchronized(cache) { cache[key] = it } }
                    }
                } catch (e: CancellationException) { throw e } catch (_: Exception) { null }
            }
        }
    }
}
