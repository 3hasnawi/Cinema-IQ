package com.cinemaplus.rebuilt.ui.mobile

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.cinemaplus.rebuilt.CinemaViewModel
import com.cinemaplus.rebuilt.Page
import com.cinemaplus.rebuilt.ui.Brand
import com.cinemaplus.rebuilt.ui.RailGlyph

/** Equal-width phone tabs keep the live TV destination accessible on narrow screens. */
@Composable
internal fun MobileGlassNavigation(vm: CinemaViewModel, compact: Boolean, modifier: Modifier = Modifier) {
    val hidden by animateFloatAsState(if (compact) 1f else 0f, tween(220), label = "Bottom bar hide")
    val shape = RoundedCornerShape(32.dp)
    Box(modifier.fillMaxWidth().navigationBarsPadding().padding(start = 16.dp, end = 16.dp, bottom = 16.dp)
        .graphicsLayer { translationY = hidden * (size.height + 48.dp.toPx()); alpha = 1f - hidden * .6f },
        contentAlignment = Alignment.Center) {
        Row(Modifier.widthIn(max = 480.dp).fillMaxWidth().height(64.dp)
            .shadow(24.dp, shape, clip = false, ambientColor = Color.Black.copy(alpha = .5f), spotColor = Color.Black.copy(alpha = .5f))
            .clip(shape).background(Brand.Surface.copy(alpha = .94f)).border(1.dp, Brand.Divider, shape)
            .padding(horizontal = 8.dp).selectableGroup(), verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.SpaceAround) {
            val destinations = listOf(Page.Home to "الرئيسية", Page.Movies to "أفلام", Page.Series to "مسلسلات",
                Page.Search to "البحث", Page.Library to "قائمتي")
            val context = androidx.compose.ui.platform.LocalContext.current
            @Composable fun RowScope.destination(label: String, page: Page?) {
                val selected = vm.page == page
                Column(Modifier.weight(1f).height(50.dp).clip(RoundedCornerShape(19.dp))
                    .background(if (selected) Brand.Accent else Color.Transparent)
                    .selectable(selected = selected, role = Role.Tab, onClick = {
                        if (page != null) vm.navigate(page)
                        else com.cinemaplus.rebuilt.ui.iptv.IptvTvActivity.open(context)
                    }), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
                    val color = if (selected) Brand.OnAccent else Brand.TextPrimary
                    if (page != null) RailGlyph(page, color, 20.dp)
                    else androidx.compose.foundation.Canvas(Modifier.size(20.dp)) {
                        val stroke = androidx.compose.ui.graphics.drawscope.Stroke(1.6.dp.toPx())
                        drawRoundRect(color, androidx.compose.ui.geometry.Offset(1.dp.toPx(), 3.dp.toPx()),
                            androidx.compose.ui.geometry.Size(18.dp.toPx(), 12.dp.toPx()),
                            androidx.compose.ui.geometry.CornerRadius(2.dp.toPx()), style = stroke)
                        drawLine(color, androidx.compose.ui.geometry.Offset(6.dp.toPx(), 18.dp.toPx()),
                            androidx.compose.ui.geometry.Offset(14.dp.toPx(), 18.dp.toPx()), stroke.width)
                    }
                    PText(label, 10.sp, color, if (selected) FontWeight.Bold else FontWeight.Normal)
                }
            }
            destinations.forEach { (page, label) ->
                destination(label, page)
                if (page == Page.Series) destination("التلفزيون", null)
            }
        }
    }
}
