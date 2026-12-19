package com.cinemaplus.rebuilt.data.iptv

import org.junit.Assert.*
import org.junit.Test

class BroadcastQualityTest {
    @Test fun activeVideoOverridesStaleScan() {
        assertEquals("HD 720", BroadcastQuality.label(720, "VIDEO_FORMAT_1080I"))
        assertEquals("FHD 1080i", BroadcastQuality.label(1080, "VIDEO_FORMAT_1080I"))
        assertEquals("UHD 2160", BroadcastQuality.label(2160, null))
    }

    @Test fun usesScanOnlyWhenKnown() {
        assertEquals("SD 576i", BroadcastQuality.label(0, "VIDEO_FORMAT_576I"))
        assertNull(BroadcastQuality.label(0, "HD"))
        assertNull(BroadcastQuality.label(0, null))
    }

    @Test fun metadataIsNeverPresentedAsMeasuredVideo() {
        assertEquals("HD 720", BroadcastQuality.badge(720, null, 1080, "News 4K"))
        assertEquals("SD 576 · معلنة", BroadcastQuality.badge(0, null, 576, "News HD"))
        assertEquals("HD · معلنة", BroadcastQuality.badge(0, null, 0, "Dubai One HD"))
        assertEquals("الدقّة غير متاحة", BroadcastQuality.badge(0, null, 0, "Baghdad"))
    }
}
