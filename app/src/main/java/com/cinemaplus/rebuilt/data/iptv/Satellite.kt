package com.cinemaplus.rebuilt.data.iptv

import android.content.Context
import android.content.pm.ApplicationInfo
import android.media.tv.TvContract
import android.media.tv.TvInputInfo
import android.media.tv.TvInputManager
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

data class TunerStation(val input: String, val row: Long, val number: String, val format: String? = null)

internal object Satellite {
    const val ID = "local-dvb-s"
    const val PERMISSION = "android.permission.READ_TV_LISTINGS"

    fun inputs(context: Context): Set<String> = context.getSystemService(TvInputManager::class.java)
        ?.tvInputList.orEmpty().filter {
            it.type == TvInputInfo.TYPE_TUNER &&
                it.serviceInfo.applicationInfo.flags and ApplicationInfo.FLAG_SYSTEM != 0
        }.mapTo(hashSetOf()) { it.id }

    suspend fun channels(context: Context, logos: TvLogoIndex) = withContext(Dispatchers.IO) {
        val inputs = inputs(context)
        val result = linkedMapOf<String, IptvChannel>()
        val projection = arrayOf("_id", "input_id", "type", "display_number", "display_name", "service_type",
            "original_network_id", "transport_stream_id", "service_id", TvContract.Channels.COLUMN_VIDEO_FORMAT)
        checkNotNull(context.contentResolver.query(TvContract.Channels.CONTENT_URI, projection, null, null, null)).use { rows ->
            while (rows.moveToNext()) {
                val input = rows.getString(1) ?: continue
                if (input !in inputs || !isSatellite(rows.getString(2))) continue
                val row = rows.getLong(0)
                val number = rows.getString(3).orEmpty().trim()
                val name = rows.getString(4)?.trim().orEmpty().ifBlank { "قناة $number" }
                val radio = rows.getString(5) == TvContract.Channels.SERVICE_TYPE_AUDIO
                val id = identity(input, row, rows.getInt(6), rows.getInt(7), rows.getInt(8))
                val match = logos.find(name)
                val group = if (radio) "راديو" else TvChannelOrder.countryName(match?.country)
                    ?: TvChannelOrder.country(name) ?: TvChannelOrder.UNKNOWN
                result.putIfAbsent(id, IptvChannel(id, ID, name, group, url = "",
                    logo = TvContract.buildChannelLogoUri(row).toString(), tuner = TunerStation(input, row, number, rows.getString(9)),
                    fallbackLogo = match?.url))
            }
        }
        TvChannelOrder.sorted(result.values.toList())
    }

    // Service triplets survive rescans that reassign database rows. Never merge by display name.
    fun identity(input: String, row: Long, network: Int, transport: Int, service: Int): String =
        if (network > 0 && transport > 0 && service > 0) "$ID:$input:$network:$transport:$service"
        else "$ID:row:$row"

    fun isSatellite(type: String?) = type == TvContract.Channels.TYPE_DVB_S || type == TvContract.Channels.TYPE_DVB_S2

    suspend fun programmes(context: Context, station: TunerStation) = withContext(Dispatchers.IO) {
        val now = System.currentTimeMillis()
        val uri = TvContract.buildProgramsUriForChannel(station.row, now, now + 24 * 3600000L)
        val programmes = mutableListOf<IptvProgramme>()
        context.contentResolver.query(uri, arrayOf("title", "start_time_utc_millis", "end_time_utc_millis", TvContract.Programs.COLUMN_VIDEO_HEIGHT), null, null, null)?.use {
            while (it.moveToNext()) {
                val title = it.getString(0)?.takeIf(String::isNotBlank) ?: continue
                programmes += IptvProgramme(title, it.getLong(1), it.getLong(2), it.getInt(3))
            }
        }
        IptvEpgParser.nowNext(programmes, now)
    }
}
