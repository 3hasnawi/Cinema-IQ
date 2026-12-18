package com.cinemaplus.rebuilt.data

import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import org.json.JSONObject
import org.json.JSONTokener
import org.jsoup.nodes.Document
import org.jsoup.nodes.Element

/** Current Vodu markup. Keep provider IDs stable for library and resume entries. */
internal object VoduPages {
    private fun Element.idFor(prefix: String): String? {
        val url = absUrl("href").toHttpUrlOrNull() ?: return null
        if (!url.isHttps || url.host != "movie.vodu.me") return null
        return url.encodedPath.removePrefix(prefix).takeIf { it.matches(Regex("[1-9][0-9]*")) }
    }

    private fun Element.image() = selectFirst("img[src]")?.absUrl("src").orEmpty().takeIf { it.startsWith("https://") }.orEmpty()

    fun catalog(doc: Document, series: Boolean): List<Film> {
        val links = doc.select("a[href*=/item/]")
        val heading = doc.selectFirst("h1")?.text()?.lowercase().orEmpty()
        check(links.isNotEmpty() || heading in listOf("movies", "series") || heading.startsWith("results for")) {
            "تعذّر قراءة قائمة فودو"
        }
        return links.mapNotNull { link ->
            val id = link.idFor("/item/") ?: return@mapNotNull null
            val title = link.selectFirst("p")?.text()?.takeIf(String::isNotBlank) ?: return@mapNotNull null
            val poster = link.image()
            Film("vodu:$id", title, poster, poster, series = series, enTitle = title)
        }.distinctBy { it.id }
    }

    private fun variable(doc: Document, name: String): Any? {
        val declaration = Regex("""\bconst\s+$name\s*=\s*""")
        for (script in doc.select("script")) {
            val js = script.data()
            val start = declaration.find(js)?.range?.last ?: continue
            return runCatching { JSONTokener(js.substring(start + 1)).nextValue() }.getOrNull()
        }
        return null
    }

    fun detail(doc: Document, film: Film): Film {
        val heading = doc.selectFirst("h1") ?: error("تفاصيل فودو غير متاحة")
        val info = heading.parent() ?: error("بيانات فودو ناقصة")
        val labels = info.select("span").map { it.text() }
        val rating = labels.firstOrNull { '.' in it && it.toFloatOrNull() != null }.orEmpty()
        val trailer = (variable(doc, "trailerId") as? String)?.takeIf { it.matches(Regex("[A-Za-z0-9_-]{11}")) }
        val series = doc.selectFirst("[data-season-tab]") != null
        val name = heading.text().ifBlank { film.title }
        return film.copy(title = name, enTitle = name, series = series || film.series,
            poster = info.parent()?.parent()?.image().orEmpty().ifBlank { film.poster },
            backdrop = doc.selectFirst("img.object-top")?.absUrl("src").orEmpty().ifBlank { film.backdrop },
            description = info.parent()?.selectFirst("p.leading-relaxed")?.text() ?: film.description,
            year = labels.firstOrNull { it.length == 4 && it.toIntOrNull() != null } ?: film.year,
            duration = labels.firstOrNull { it.endsWith(" min") } ?: film.duration,
            rating = rating.ifBlank { film.rating }, imdbRating = rating.ifBlank { film.imdbRating },
            trailer = trailer?.let { "https://www.youtube.com/watch?v=$it" } ?: film.trailer)
    }

    fun seasons(doc: Document, parent: String): List<Season> {
        val show = detail(doc, Film("vodu:$parent", "", series = true))
        return doc.select("[data-season-tab]").mapIndexedNotNull { index, button ->
            val tab = button.attr("data-season-tab").toIntOrNull() ?: return@mapIndexedNotNull null
            val panel = doc.getElementById("seasonPanel_$tab") ?: return@mapIndexedNotNull null
            val number = button.text().filter(Char::isDigit).toIntOrNull() ?: index + 1
            val episodes = panel.select("a[href*=/play/episode/]").mapIndexedNotNull episode@{ i, link ->
                val id = link.idFor("/play/episode/") ?: return@episode null
                val lines = link.select("p").map { it.text() }
                show.copy(id = "vodu:$parent:$id", seriesId = show.id, season = number,
                    episode = lines.firstOrNull()?.filter(Char::isDigit)?.toIntOrNull() ?: i + 1,
                    episodeTitle = lines.getOrNull(1).orEmpty(), backdrop = link.image().ifBlank { show.backdrop })
            }.distinctBy { it.id }.sortedBy { it.episode }
            if (episodes.isEmpty()) null else Season(number, episodes)
        }.sortedBy { it.number }
    }

    private fun media(raw: String): String? {
        if (raw.isBlank()) return null
        val url = VoduApi.BASE.toHttpUrlOrNull()?.resolve(raw) ?: return null
        return url.takeIf { it.isHttps && it.username.isEmpty() && it.password.isEmpty() &&
            (it.host == "vodu.me" || it.host.endsWith(".vodu.me")) }?.toString()
    }

    fun subtitles(doc: Document) = doc.select("video#moviePlayer track[src]").mapNotNull { track ->
        val url = media(track.attr("src")) ?: return@mapNotNull null
        val lang = track.attr("srclang")
        Subtitle(url, lang, if (lang == "ar") "العربية" else track.attr("label").ifBlank { lang })
    }.distinctBy { it.url }

    fun streams(doc: Document): List<Stream> {
        if (doc.selectFirst("video#moviePlayer") == null) return emptyList()
        val raw = variable(doc, "qualitiesRaw") as? JSONObject ?: JSONObject()
        return raw.keys().asSequence().mapNotNull { it.toIntOrNull()?.takeIf { n -> n > 0 } }
            .sortedDescending().mapNotNull { n ->
                media(raw.optJSONObject(n.toString())?.optString("url").orEmpty())?.let { Stream(it, "${n}p") }
            }.distinctBy { it.url }.toList().ifEmpty {
                listOfNotNull(media(variable(doc, "fallbackUrl") as? String ?: "")?.let { Stream(it, "تلقائي") })
            }
    }
}
