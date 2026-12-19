package com.cinemaplus.rebuilt.ui.iptv

import android.content.Context
import android.content.Intent
import android.content.pm.ActivityInfo
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import com.cinemaplus.rebuilt.ui.*

/** Device-local live TV is isolated from movie progress, cloud accounts and the mobile navigation. */
class IptvTvActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContent {
            val television = com.cinemaplus.rebuilt.ui.mobile.currentTelevisionInterface()
            DisposableEffect(television) {
                requestedOrientation = if (television) ActivityInfo.SCREEN_ORIENTATION_LANDSCAPE else ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED
                WindowCompat.getInsetsController(window, window.decorView).apply {
                    if (television) hide(WindowInsetsCompat.Type.systemBars()) else show(WindowInsetsCompat.Type.systemBars())
                    systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
                }
                onDispose { }
            }
            val family = if (television) TvTypeface else Cairo
            val type = Typography().let { t -> t.copy(bodyLarge = t.bodyLarge.copy(fontFamily = family),
                bodyMedium = t.bodyMedium.copy(fontFamily = family), labelLarge = t.labelLarge.copy(fontFamily = family),
                bodySmall = t.bodySmall.copy(fontFamily = family), titleMedium = t.titleMedium.copy(fontFamily = family)) }
            CompositionLocalProvider(LocalCinemaTypeface provides family, LocalLayoutDirection provides LayoutDirection.Rtl) {
                MaterialTheme(colorScheme = darkColorScheme(primary = Accent, background = Ink, surface = Panel), typography = type) {
                    androidx.tv.material3.MaterialTheme {
                        if (television) TvScaled { TelevisionSources(onExit = { finish() }) }
                        else IptvMobileScreen(onExit = { finish() })
                    }
                }
            }
        }
    }
    companion object { fun open(context: Context) { context.startActivity(Intent(context, IptvTvActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_REORDER_TO_FRONT or Intent.FLAG_ACTIVITY_SINGLE_TOP)) } }
}

/** A single persistent focus node, matching the existing expanded/collapsed sidebar rows. */
@Composable fun IptvRailEntry(expanded: Boolean) {
    val context = LocalContext.current
    var focused by remember { mutableStateOf(false) }
    Row(Modifier.then(if (expanded) Modifier.fillMaxWidth().height(72.mx) else Modifier.size(64.mx))
        .clip(RoundedCornerShape(16.mx)).background(if (focused) Color.White else Color.Transparent)
        .onFocusChanged { focused = it.isFocused }.clickable { IptvTvActivity.open(context) }
        .semantics { contentDescription = "التلفزيون" }.padding(horizontal = if (expanded) 20.mx else 0.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = if (expanded) Arrangement.spacedBy(20.mx) else Arrangement.Center) {
        IptvSectionIcon(Modifier.size(30.mx), if (focused) Ink else Brand.TextTertiary)
        if (expanded) Label("التلفزيون", 15, if (focused) Ink else Brand.TextTertiary, focused, lines = 1)
    }
}
