package com.cinemaplus.rebuilt.data.iptv

/** Resume only a channel that still belongs to the selected, freshly loaded source. */
object IptvTvStartup {
    fun channel(values: List<IptvChannel>, sourceId: String, recent: List<String>): IptvChannel? {
        val available = values.asSequence().filter { it.sourceId == sourceId }.associateBy { it.id }
        return recent.firstNotNullOfOrNull { available[it] } ?: available.values.firstOrNull()
    }
}

/** Store an opaque category key, never credentials, media URLs or a PIN grant. */
internal object TvGuideResume {
    private const val FAVORITES = "favorites"
    private const val ALL = "all"

    fun key(channel: IptvChannel, section: IptvChannelSection): String = when (section) {
        IptvChannelSection.Favorites -> FAVORITES
        is IptvChannelSection.Group -> IptvCategoryPolicy.key(channel.sourceId, section.name)
        else -> ALL
    }

    fun section(channel: IptvChannel, saved: String?, favorites: Set<String>): IptvChannelSection = when {
        saved == FAVORITES && channel.id in favorites -> IptvChannelSection.Favorites
        saved != null && saved.startsWith(channel.sourceId + ":") && saved == IptvCategoryPolicy.key(channel) ->
            IptvChannelSection.Group(channel.group)
        else -> IptvChannelSection.All
    }
}
