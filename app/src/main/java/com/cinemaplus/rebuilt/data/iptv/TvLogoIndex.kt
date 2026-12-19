package com.cinemaplus.rebuilt.data.iptv

import android.content.Context
import java.util.Locale

/** Local matching only. No playlist, channel list or credentials are submitted to a directory. */
internal class TvLogoIndex(lines: Sequence<String>) {
    data class Match(val country: String, val url: String)
    private val ids = HashMap<String, Match>()
    private val names = HashMap<String, Match?>()
    private val quality = Regex("""(?:^|\s)(?:sd|hd|fhd|uhd|4k|1080p|720p)$""")
    private val punctuation = Regex("""[^\p{L}\p{N}]+""")

    private fun key(name: String) = IptvChannelSearch.normalize(name)
        .replace(quality, "").replace(punctuation, "").removeSuffix("tv")

    init {
        for (line in lines) {
            val fields = line.split('\t')
            if (fields.size < 3) continue
            val id = fields[0].lowercase(Locale.ROOT)
            val match = Match(id.substringAfterLast('.').uppercase(Locale.ROOT), "https://i.imgur.com/" + fields[1])
            ids[id] = match
            for (alias in fields.drop(2)) {
                val key = key(alias)
                if (key.length < 3) continue
                names[key] = if (key in names && names[key] != match) null else match
            }
        }
    }

    fun find(name: String, tvg: String = ""): Match? = ids[tvg.lowercase(Locale.ROOT)] ?: names[key(name)]

    companion object {
        fun load(context: Context) = context.assets.open("tv-logos.tsv").bufferedReader().useLines { TvLogoIndex(it) }
    }
}
