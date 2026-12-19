package com.cinemaplus.rebuilt.data.iptv

/** A live measurement takes precedence over the scanned format. Height alone does not imply progressive video. */
internal object BroadcastQuality {
    private val formatPattern = Regex("VIDEO_FORMAT_([0-9]{3,4})([IP])")

    private val advertised = Regex("""(?i)(?<![a-z0-9])(SD|HD|FHD|UHD|4K|8K|[0-9]{3,4}[ip])(?![a-z0-9])""")

    fun badge(height: Int, scannedFormat: String?, programmeHeight: Int, name: String): String {
        if (height > 0) return checkNotNull(label(height, scannedFormat))
        label(programmeHeight, scannedFormat)?.let { return "$it · معلنة" }
        val tag = advertised.find(name)?.value?.uppercase()
        return if (tag != null) "$tag · معلنة" else "الدقّة غير متاحة"
    }

    fun label(height: Int, scannedFormat: String?): String? {
        val format = scannedFormat?.let(formatPattern::matchEntire)
        val scanned = format?.groupValues?.get(1)?.toIntOrNull()
        val lines = height.takeIf { it > 0 } ?: scanned ?: return null
        val scan = if (format != null && scanned == lines) format.groupValues[2].lowercase() else ""
        val tier = when {
            lines >= 2160 -> "UHD"
            lines >= 1080 -> "FHD"
            lines >= 720 -> "HD"
            else -> "SD"
        }
        return "$tier $lines$scan"
    }
}
