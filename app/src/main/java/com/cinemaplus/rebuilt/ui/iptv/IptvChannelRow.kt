package com.cinemaplus.rebuilt.ui.iptv

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Surface
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import coil.request.ImageRequest
import coil.request.SuccessResult
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import coil.ImageLoader
import coil.compose.AsyncImage
import com.cinemaplus.rebuilt.data.iptv.IptvChannel
import com.cinemaplus.rebuilt.data.iptv.IptvChannelDisplayName
import com.cinemaplus.rebuilt.ui.*

@Composable internal fun rememberIptvLogos(): ImageLoader {
    val context = androidx.compose.ui.platform.LocalContext.current
    val loader = remember(context) {
        ImageLoader.Builder(context).allowRgb565(true).crossfade(false)
            .diskCachePolicy(coil.request.CachePolicy.DISABLED)
            .memoryCache { coil.memory.MemoryCache.Builder(context).maxSizeBytes(8 * 1024 * 1024).build() }
            .okHttpClient { okhttp3.OkHttpClient.Builder().followSslRedirects(false).build() }.build()
    }
    DisposableEffect(loader) { onDispose { loader.shutdown() } }
    return loader
}

@Composable internal fun IptvChannelRow(channel: IptvChannel, number: Int, playing: Boolean, logos: ImageLoader,
    modifier: Modifier = Modifier, navigation: TvGuideNavigation? = null,
    favorite: Boolean = false, onLongPress: (() -> Unit)? = null, click: () -> Unit) {
    if (navigation != null) {
        IptvGlassChannelRow(navigation, channel, number, playing, logos, modifier, favorite, onLongPress, click)
        return
    }
    var focused by remember { mutableStateOf(false) }
    Surface(modifier.fillMaxWidth().onFocusChanged { focused = it.isFocused }.clip(RoundedCornerShape(14.dp))
        .clickable(onClick = click).semantics { contentDescription = channel.name },
        color = if (focused) Brand.Raised.copy(alpha = 1f)
            else Panel.copy(alpha = 1f),
        shape = RoundedCornerShape(14.dp), border = BorderStroke(if (focused) 2.dp else 1.dp, if (focused || playing) Accent else Brand.BorderStrong)) {
        Row(Modifier.padding(10.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(9.dp)) {
            Label(number.toString(), 12, Brand.TextTertiary, lines = 1)
            Box(Modifier.size(38.dp).clip(RoundedCornerShape(9.dp)).background(Glass), contentAlignment = Alignment.Center) {
                if (channel.logo != null) AsyncImage(model = channel.logo, contentDescription = null, imageLoader = logos, contentScale = ContentScale.Fit, modifier = Modifier.fillMaxSize().padding(3.dp))
                else Label("TV", 11, Brand.TextTertiary)
            }
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                Label(channel.name, 14, bold = true, lines = 2); Label(channel.group, 11, Brand.TextTertiary, lines = 1)
            }
            if (playing) Label("▶", 13, Accent)
        }
    }
}


/** The TV overlay uses quiet glass rows; phone/library rows retain their existing appearance. */
@Composable private fun IptvGlassChannelRow(navigation: TvGuideNavigation, channel: IptvChannel, number: Int, playing: Boolean,
    logos: ImageLoader, modifier: Modifier, favorite: Boolean,
    onLongPress: (() -> Unit)?, click: () -> Unit) {
    var focused by remember { mutableStateOf(false) }
    val displayName = remember(channel.name, channel.group) { IptvChannelDisplayName.of(channel) }
    val logoPixels = with(LocalDensity.current) { 50.dp.roundToPx() }
    val context = LocalContext.current
    val artwork = remember(channel.logo, channel.fallbackLogo, logoPixels) {
        mutableStateOf<android.graphics.drawable.Drawable?>(null)
    }
    if (channel.logo != null || channel.fallbackLogo != null) LaunchedEffect(artwork, navigation) {
        if (artwork.value != null) return@LaunchedEffect
        navigation.awaitLogoSlot()
        for (url in listOfNotNull(channel.logo, channel.fallbackLogo).distinct()) {
            val request = ImageRequest.Builder(context).data(url).size(logoPixels)
                .scale(coil.size.Scale.FIT).build()
            val result = logos.execute(request) as? SuccessResult ?: continue
            artwork.value = result.drawable
            break
        }
    }
    // Focus changes redraw the glass only. Keep the channel text, logo and layout intact.
    Spacer(modifier.fillMaxWidth().height(56.dp).onFocusChanged { focused = it.isFocused }
        .drawBehind {
            val highlighted = focused
            if (highlighted || playing) {
                val radius = CornerRadius(7.dp.toPx())
                if (highlighted) {
                    drawRoundRect(IptvTvGlass.GuideRowFocusedBrush, cornerRadius = radius)
                    drawRoundRect(IptvTvGlass.Focus, cornerRadius = radius, style = Stroke(1.5.dp.toPx()))
                } else drawRoundRect(IptvTvGlass.Focus.copy(alpha = .11f), cornerRadius = radius)
                if (playing) drawRoundRect(IptvTvGlass.Focus,
                    topLeft = androidx.compose.ui.geometry.Offset(size.width - 5.dp.toPx(), size.height * .21f),
                    size = androidx.compose.ui.geometry.Size(3.dp.toPx(), size.height * .58f), cornerRadius = radius)
            }
            navigation.drawName(this, channel, number, favorite)
            // Read artwork only while drawing. A decoded image never remeasures the row.
            val logo = artwork.value
            val x = size.width - 35.dp.toPx()
            val y = size.height / 2f
            if (logo == null) {
                val w = 34.dp.toPx()
                val origin = androidx.compose.ui.geometry.Offset(x - .42f * w, y - .38f * w)
                drawRoundRect(Brand.TextSecondary, origin, androidx.compose.ui.geometry.Size(.84f*w, .6f*w),
                    CornerRadius(.09f*w), style = Stroke(.07f*w))
                drawLine(Brand.TextSecondary, androidx.compose.ui.geometry.Offset(x - .2f*w, y + .38f*w),
                    androidx.compose.ui.geometry.Offset(x + .2f*w, y + .38f*w), .07f*w)
            } else {
                val w = logo.intrinsicWidth.coerceAtLeast(1)
                val h = logo.intrinsicHeight.coerceAtLeast(1)
                val scale = logoPixels.toFloat() / maxOf(w, h) / 2f
                logo.setBounds((x - w * scale).toInt(), (y - h * scale).toInt(),
                    (x + w * scale).toInt(), (y + h * scale).toInt())
                logo.draw(drawContext.canvas.nativeCanvas)
            }
        }
        .semantics {
            contentDescription = "$displayName، $number" + if (favorite) "، ضمن المفضلة" else ""
            if (playing) stateDescription = "قيد التشغيل"
        }
        .combinedClickable(interactionSource = null, indication = null, role = androidx.compose.ui.semantics.Role.Button,
            onLongClickLabel = if (favorite) "إزالة من المفضلة" else "إضافة إلى المفضلة",
            onLongClick = onLongPress, onClick = click))
}

/** Resolve only visible rows. Prefer the tuner/provider artwork and fall back on failure. */
@Composable internal fun TvStationLogo(channel: IptvChannel, logos: ImageLoader, fallback: Modifier,
    tint: Color, alignment: Alignment = Alignment.Center, scroll: LazyListState? = null) = key(channel.id, channel.logo, channel.fallbackLogo) {
    // Keep already visible logos. Delay new provider queries until fast D-pad scrolling settles.
    var model by remember { mutableStateOf(if (scroll == null) channel.logo ?: channel.fallbackLogo else null) }
    if (scroll != null) LaunchedEffect(scroll) {
        do { kotlinx.coroutines.delay(220) } while (scroll.isScrollInProgress)
        model = channel.logo ?: channel.fallbackLogo
    }
    val current = model
    var decoded by remember(current) { mutableStateOf(false) }
    if (current == null) IptvTelevisionIcon(fallback, tint)
    else AsyncImage(model = current, imageLoader = logos, contentDescription = null,
        contentScale = ContentScale.Fit, alignment = alignment, modifier = Modifier.fillMaxSize()
            .then(if (decoded) Modifier.testTag("iptv.tv.logo.ready").semantics { contentDescription = "شعار القناة" } else Modifier),
        onSuccess = { decoded = true },
        onError = { if (model == current) model = channel.fallbackLogo?.takeUnless { it == current } })
}
