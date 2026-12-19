package com.cinemaplus.rebuilt.data.iptv

import java.text.Collator
import java.util.Locale

/** Country is a presentation hint. Never rewrite an IPTV provider's category or lock key. */
internal object TvChannelOrder {
    const val UNKNOWN = "غير مصنّفة"
    private val arabic = Locale.forLanguageTag("ar")
    private val tags = Locale.getISOCountries().associateWith { Locale("", it).getDisplayCountry(arabic) }
    private val prefix = Regex("""^\s*[\[(]?([a-zA-Z]{2})\s*[\]):|]""")
    private val separators = Regex("""[^\p{L}\p{N}]+""")
    private val digits = Regex("""[0-9]+""")
    private val aliases = buildMap {
        fun add(code: String, names: String) {
            val label = tags.getValue(code)
            for (name in names.split('|')) put(clean(name), label)
        }
        for ((code, label) in tags) add(code, "$label|${Locale("", code).getDisplayCountry(Locale.ENGLISH)}")
        add("IQ", "عراق|العراقية|عراقي|العراقيه|بغداد|كربلاء|الشرقية|السومرية|الرابعة العراقية|دجلة|iraqi|iraqia|iraqiya|iraqiaa|aliraqiya|aliraqia|baghdad|karbala|sumaria|alsumaria|alsharqiya|alrasheed|dijlah|rudaw|kurdistan 24|kurdistan24")
        add("EG", "المصرية|مصرية|القاهرة|النيل|egyptian|nile|cairo|alhayah|al kahera")
        add("SA", "السعودية|saudi|ksa|السعوديه|الرياض|riyadh|saudia")
        add("AE", "الامارات|ابوظبي|أبو ظبي|دبي|الشارقة|abu dhabi|abudhabi|dubai|uae|sharjah")
        add("QA", "الجزيرة|al jazeera|aljazeera|alkass|الكأس")
        add("KW", "kuwaiti|الكويتية|ktv")
        add("LB", "لبنانية|لبنان|بيروت|beirut|lebanese|lbcI|al jadeed")
        add("JO", "الأردنية|jordanian|roya|رؤيا")
        add("SY", "سوريا|السورية|syrian|syria")
        add("PS", "فلسطين|فلسطينية|palestine|palestinian")
        add("MA", "المغربية|moroccan|al maghribia")
        add("DZ", "الجزائرية|algerian|algerie")
        add("TN", "التونسية|tunisian|tunisie")
        add("YE", "اليمنية|yemeni")
        add("OM", "سلطنة عمان|omani")
        add("TR", "التركية|turkish|trt|turkey")
        add("GB", "بريطانيا|bbc|uk")
        add("US", "امريكا|usa|cnn")
        add("IR", "ايران|iranian|irib")
    }

    private fun clean(value: String) = IptvChannelSearch.normalize(value).replace(separators, " ").trim()

    fun countryName(code: String?) = tags[code]

    fun country(text: String): String? {
        val code = prefix.find(text)?.groupValues?.get(1)?.uppercase(Locale.ROOT)
        if (code != null && code != "SD") tags[if (code == "UK") "GB" else code]?.let { return it }
        val words = clean(text).split(' ')
        for (i in words.indices) {
            if (i + 1 < words.size) aliases[words[i] + " " + words[i + 1]]?.let { return it }
            aliases[words[i]]?.let { return it }
        }
        return null
    }

    /** Country is a separate filter. The All page and the channel rocker share this order. */
    fun sorted(channels: List<IptvChannel>): List<IptvChannel> {
        val collator = Collator.getInstance(arabic).apply { strength = Collator.PRIMARY }
        return channels.map { channel ->
            val title = clean(IptvChannelDisplayName.of(channel)).removePrefix("ال")
            val natural = digits.replace(title) { it.value.padStart(10, '0') }
            channel to collator.getCollationKey(natural)
        }.sortedWith(compareBy({ it.second }, { it.first.id })).map { it.first }
    }

    fun categories(counts: Map<String, Int>): Map<String, Int> {
        val collator = Collator.getInstance(arabic)
        return counts.entries.sortedWith(compareBy<Map.Entry<String, Int>>({ it.key == UNKNOWN }, { it.key == "راديو" })
            .thenComparator { a, b -> collator.compare(a.key, b.key) }).associate { it.key to it.value }
    }
}
