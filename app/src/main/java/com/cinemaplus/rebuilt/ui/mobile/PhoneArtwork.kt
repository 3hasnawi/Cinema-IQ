package com.cinemaplus.rebuilt.ui.mobile

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import coil.compose.AsyncImage
import com.cinemaplus.rebuilt.CinemaViewModel
import com.cinemaplus.rebuilt.data.Film
import com.cinemaplus.rebuilt.ui.*
import kotlinx.coroutines.delay

@Composable
internal fun PhoneTitleArt(vm: CinemaViewModel, film: Film, modifier: Modifier, logo: String = rememberTvArt(vm, film).logo) {
    val title = mediaTitle(film)
    var ready by remember(film.id, logo) { mutableStateOf(false) }
    Box(modifier, contentAlignment = Alignment.Center) {
        if (!ready) PText(title, 22.sp, weight = FontWeight.Bold, lines = 2, align = TextAlign.Center)
        if (logo.isNotBlank()) key(logo) {
            AsyncImage(logo, title, Modifier.fillMaxSize(), contentScale = ContentScale.Fit,
                onSuccess = { ready = true }, onError = { ready = false })
        }
    }
}

@Composable
internal fun BoxScope.PhonePreview(vm: CinemaViewModel, film: Film, allowed: Boolean, poster: String, trailer: String? = null, hero: Boolean = false) {
    val state by LocalLifecycleOwner.current.lifecycle.currentStateFlow.collectAsState()
    val active = allowed && state == Lifecycle.State.RESUMED && vm.playing == null
    var ready by remember(film.id, active) { mutableStateOf(false) }
    var muted by remember(film.id, vm.trailerMuted) { mutableStateOf(vm.trailerMuted) }
    if (active) key(film.id) {
        val latest by rememberUpdatedState(trailer ?: rememberTvArt(vm, film).trailer)
        val source by rememberUpdatedState(film)
        var videos by remember { mutableStateOf(emptyList<String>()) }
        var index by remember { mutableIntStateOf(0) }
        LaunchedEffect(Unit) {
            delay(5000)
            val known = listOfNotNull(TrailerResolver.parseId(source.trailer), TrailerResolver.parseId(latest)).distinct()
            videos = known.ifEmpty { runCatching { TrailerResolver.candidates(source) }.getOrDefault(emptyList()) }
        }
        videos.getOrNull(index)?.let { id ->
            key(id) {
                TrailerPreview(id, Modifier.fillMaxSize(), muted = muted,
                    onPlaying = { ready = true; TrailerResolver.markWorking(film.id, id) },
                    onFailed = { ready = false; index++ })
            }
        }
    }
    val alpha by animateFloatAsState(if (ready) 0f else 1f, tween(380), label = "Poster dissolve")
    AsyncImage(poster, mediaTitle(film), Modifier.fillMaxSize().graphicsLayer { this.alpha = alpha }, contentScale = ContentScale.Crop)
    if (ready) Box(Modifier.align(if (hero) Alignment.CenterEnd else Alignment.BottomEnd)
        .padding(16.dp).size(44.dp).clip(CircleShape).background(Color.Black.copy(alpha = .56f))
        .clickable(onClickLabel = if (muted) "تشغيل الصوت" else "كتم الصوت") { muted = !muted },
        contentAlignment = Alignment.Center) { SpeakerGlyph(muted, Color.White) }
}
