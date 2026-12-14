package com.cinemaplus.rebuilt.ui

import androidx.activity.compose.BackHandler
import androidx.compose.animation.Crossfade
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.*
import androidx.compose.foundation.gestures.BringIntoViewSpec
import androidx.compose.foundation.gestures.LocalBringIntoViewSpec
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.focus.*
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.zIndex
import coil.compose.AsyncImage
import coil.request.ImageRequest
import com.cinemaplus.rebuilt.CinemaViewModel
import com.cinemaplus.rebuilt.data.ContinueWatching
import com.cinemaplus.rebuilt.data.Film
import com.cinemaplus.rebuilt.data.TvHeroCatalog
import com.cinemaplus.rebuilt.data.TvHeroArt
import androidx.compose.ui.platform.LocalDensity
import com.cinemaplus.rebuilt.data.relatedFilms
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.first

internal fun detailsResume(
    seasons: List<com.cinemaplus.rebuilt.data.Season>, chosenSeason: Int?,
    completed: (String) -> Boolean, progress: (String) -> Long
): Film? = ContinueWatching.resume(seasons.filter { chosenSeason == null || it.number == chosenSeason }, completed, progress)

internal fun repeatedEpisodeTitles(episodes: List<Film>): Set<String> =
    episodes.flatMap { listOf(it.title, it.episodeTitle).distinct() }.filter(String::isNotBlank)
        .groupingBy { it }.eachCount().filterValues { it > 1 }.keys

/** Rows keep the focused card in the middle of the screen. */
private object CenteredDetailsRow : BringIntoViewSpec {
    override fun calculateScrollDistance(offset: Float, size: Float, containerSize: Float): Float =
        offset - (containerSize - size) / 2f
}

/** The title and actions move together to reveal the selected shelf. */
@OptIn(ExperimentalLayoutApi::class, ExperimentalFoundationApi::class)
@Composable
fun MovieDetailsScreen(vm: CinemaViewModel, ageRating: String? = null, displayQuality: String? = null) {
    val sourceFilm = vm.selected ?: return
    val film = vm.withArtwork(sourceFilm)
    val art = rememberTvArt(vm, film)
    val entrance = remember(film.id) { Animatable(if (vm.relatedReturn == null) 0f else 1f) }
    val fromHero = remember(film.id) { vm.tvHighlights.any { it.id == film.id } && vm.relatedReturn == null }
    LaunchedEffect(entrance) {
        withFrameNanos { }
        entrance.animateTo(1f, tween(300, easing = androidx.compose.animation.core.LinearOutSlowInEasing))
    }
    val playFocus = remember(film.id) { FocusRequester() }
    val tabFocus = remember(film.id) { FocusRequester() }
    val rowFocus = remember(film.id) { FocusRequester() }
    val trailerFocus = remember(film.id) { FocusRequester() }
    val credits = vm.detailsCredits
    LaunchedEffect(film.id) { vm.loadDetailsCredits() }
    val season = vm.seasons.getOrNull(vm.seasonIndex)
    val episodes = season?.episodes.orEmpty()
    // A series shows the selected season's year; it falls back to the series year when TMDB gave no season date.
    // The selected season's own year: its air date, else its first episode's air date or year; the series year last.
    val seasonYear = remember(season, film.series) { if (!film.series || season == null) null else {
        fun year(text: String?) = text?.trim()?.take(4)?.takeIf { y -> y.length == 4 && y.all { it.isDigit() } }
        year(season.airDate) ?: season.episodes.mapNotNull { year(it.airDate) }.minOrNull()
            ?: season.episodes.mapNotNull { year(it.year) }.minOrNull()
    } }
    LaunchedEffect(film.id, season?.number) { if (season != null) vm.enrichSelectedSeason() }
    val localRelated = remember(film.id, film.genreIds, film.originalLanguage, film.rating, film.year, vm.shelves, vm.artworkCount) {
        relatedFilms(film, vm.shelves.map { it.copy(films = it.films.map(vm::withArtwork)) })
    }
    val restored = remember(film.id) { vm.relatedReturn }
    var suggestions by remember(film.id) { mutableStateOf(emptyList<Film>()) }
    val related = restored?.movies ?: remember(localRelated, suggestions, film.artworkIMDbId) { (localRelated + suggestions)
        .filter { it.id != film.id && (film.artworkIMDbId.isBlank() || it.artworkIMDbId != film.artworkIMDbId) }
        .distinctBy { it.id }.distinctBy { it.artworkIMDbId.ifBlank { it.id } }.take(24) }
    LaunchedEffect(film.id, art.genres) {
        if (restored == null && !film.series && related.size < 6) {
            vm.similarMovies(film, art.genres) { suggestions = it }
        }
    }
    LaunchedEffect(film.id, vm.shelves) {
        vm.enrich(vm.shelves.flatMap { it.films }.filter { it.series == film.series && it.episode == 0 && it.id != film.id }
            .distinctBy { it.id }.take(36))
    }
    var showTrailer by remember(film.id) { mutableStateOf(false) }
    val revision = vm.libraryRevision
    val saved = remember(revision, film.id) { vm.library.favorites().any { it.id == film.id } }
    // The episode Play starts: the one in progress, else the first not yet watched.
    var chosenSeason by remember(film.id) { mutableStateOf<Int?>(null) }
    val resume = remember(film.id, vm.seasons, chosenSeason, revision) {
        if (!film.series) null else detailsResume(vm.seasons, chosenSeason, vm.library::isCompleted, vm.library::progress)
            ?.copy(seriesId = film.id)
    }
    LaunchedEffect(film.id, resume?.season) {
        if (chosenSeason == null && resume != null) {
            val index = vm.seasons.indexOfFirst { it.number == resume.season }
            if (index >= 0 && index != vm.seasonIndex) vm.seasonIndex = index
        }
    }
    val target = if (film.series) resume else film
    val started = target != null && vm.library.progress(target.id) > 0
    val playLabel = when {
        target == null -> "شاهد الآن"
        target.episode > 0 && started -> "تابع المشاهدة · م${target.season} ح${target.episode}"
        target.episode > 0 -> "شاهد الموسم ${target.season}، الحلقة ${target.episode}"
        started -> "تابع المشاهدة"
        else -> "شاهد الآن"
    }
    val playProgress = remember(revision, target?.id) { target?.let { vm.library.fraction(it.id) } ?: 0f }

    // Tabs: one per season, then similar titles. The selected tab follows focus.
    val tabs = buildList {
        if (film.series) vm.seasons.forEachIndexed { index, value -> add(DetailsTab("season-$index", "الموسم ${value.number}", index)) }
        if (related.isNotEmpty()) add(DetailsTab("related", "أعمال مشابهة", -1))
    }
    var tabKey by remember(film.id) { mutableStateOf(if (restored != null) "related" else null) }
    val activeTab = tabs.firstOrNull { it.key == tabKey } ?: tabs.firstOrNull { it.season == vm.seasonIndex } ?: tabs.firstOrNull()

    BackHandler(enabled = !showTrailer) { vm.backDetail() }
    // Which band of the page is up: 0 the information and actions, 1 the episodes (or similar titles), 2 the cast.
    // It follows focus, so Down and Up move the bands smoothly while the artwork stays put.
    var stage by remember(film.id) { mutableIntStateOf(0) }
    val castFocus = remember(film.id) { FocusRequester() }
    val cast = credits?.cast.orEmpty()
    var episodesHeight by remember { mutableIntStateOf(0) }
    var castHeight by remember { mutableIntStateOf(0) }
    // Reserve shelf space while the source loads. A late row must not push the actions upwards.
    var awaitingShelf by remember(film.id) { mutableStateOf(true) }
    LaunchedEffect(film.id, vm.detailBusy) {
        if (!vm.detailBusy) { delay(1800); awaitingShelf = false }
    }
    val reserve = with(LocalDensity.current) { 238.mx.toPx() }
    val peek by animateFloatAsState(if (tabs.isNotEmpty() || awaitingShelf) reserve else 0f,
        tween(220), label = "Details shelf space")
    // Only focus changes animate. New episode data must not slide the entire page twice.
    val shelfOffset by animateFloatAsState(if (stage == 0) 1f else 0f, tween(240), label = "Shelf")
    val castOffset by animateFloatAsState(if (stage < 2) 1f else 0f, tween(240), label = "Cast")
    val infoAlpha by animateFloatAsState(if (stage == 2) 0f else 1f, tween(260), label = "Details info")
    CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
        Box(Modifier.fillMaxSize().background(Brand.Background)) {
            DetailsArtwork(film, art, entrance, fromHero, stage == 0 && vm.trailerPreview && !showTrailer, Modifier.fillMaxSize())
            // Taller than the screen when all bands are laid out; anchored at the bottom and lifted band by band.
            Column(Modifier.align(Alignment.BottomStart).fillMaxWidth()
                .wrapContentHeight(align = Alignment.Bottom, unbounded = true)
                .graphicsLayer {
                    translationY = (episodesHeight - peek) * shelfOffset + castHeight * castOffset +
                        (1f - entrance.value) * 32.mx.toPx()
                    alpha = .35f + .65f * entrance.value
                }) {
                // Information and actions in the bottom corner on the start side.
                Column(Modifier.padding(start = 96.mx, bottom = 54.mx).width(930.mx).graphicsLayer { alpha = infoAlpha },
                    verticalArrangement = Arrangement.spacedBy(18.mx)) {
                    var logoReady by remember(film.id, art.logo) { mutableStateOf(false) }
                    Box(Modifier.width(730.mx).height(176.mx).padding(bottom = 12.mx), contentAlignment = Alignment.BottomStart) {
                        if (!logoReady) Text(mediaTitle(film), color = Color.White, fontFamily = TvTypeface,
                            fontWeight = FontWeight.Bold, fontSize = 60.ms, lineHeight = 78.ms,
                            maxLines = 2, overflow = TextOverflow.Ellipsis)
                        if (art.logo.isNotBlank()) key(art.logo) {
                            AsyncImage(art.logo, mediaTitle(film), Modifier.fillMaxSize(),
                                alignment = Alignment.BottomStart, contentScale = ContentScale.Fit,
                                onSuccess = { logoReady = true }, onError = { logoReady = false })
                        }
                    }
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(14.mx), verticalArrangement = Arrangement.spacedBy(6.mx),
                        itemVerticalAlignment = Alignment.CenterVertically) {
                        val seasons = if (film.series && vm.seasons.isNotEmpty())
                            (if (vm.seasons.size == 1) "موسم واحد" else if (vm.seasons.size == 2) "موسمان" else "${vm.seasons.size} مواسم") else ""
                        val rating = if (film.imdbRating.isNotBlank()) "IMDb ${film.imdbRating}"
                            else film.rating.takeIf { (it.toFloatOrNull() ?: 0f) > 0f }?.let { "★ $it" }.orEmpty()
                        TvTitleFacts(listOf(if (film.series) "مسلسل" else "فيلم", seasonYear ?: film.year,
                            seasons, if (film.series) "" else formatContentDuration(film.duration)), rating)
                        MetaChip(ageRating.orEmpty())
                        listOf(film.contentQuality, displayQuality.orEmpty(), film.edition).filter(String::isNotBlank).distinct()
                            .forEach { MetaChip(it, glass = true) }
                    }
                    TvSynopsis(film.description.ifBlank {
                        if (vm.detailBusy) "جارٍ تحميل التفاصيل…" else "لا يتوفر وصف لهذا العمل."
                    })
                    val people = when {
                        !credits?.directors.isNullOrEmpty() -> "إخراج: " + credits!!.directors.joinToString("، ")
                        !credits?.creators.isNullOrEmpty() -> "صنّاع العمل: " + credits!!.creators.joinToString("، ")
                        else -> ""
                    }
                    if (people.isNotBlank()) Label(people, 12, Brand.TextTertiary, lines = 1)
                    vm.detailError?.let { Label(it, 12, Brand.Danger, lines = 2) }
                    Row(Modifier.padding(top = 10.mx).onFocusChanged { if (it.hasFocus) stage = 0 }
                        .focusProperties { down = if (tabs.isNotEmpty()) tabFocus else if (cast.isNotEmpty()) castFocus else FocusRequester.Default },
                        horizontalArrangement = Arrangement.spacedBy(20.mx), verticalAlignment = Alignment.CenterVertically) {
                        ResumeButton(playLabel, playProgress, enabled = target != null, modifier = Modifier.focusRequester(playFocus)) {
                            when {
                                vm.detailError != null && target == null -> vm.open(film)
                                target != null -> vm.play(target)
                            }
                        }
                        CircleButton(if (saved) Icons.Rounded.Check else Icons.Rounded.Add,
                            if (saved) "إزالة من قائمتي" else "أضف إلى قائمتي") { vm.toggle(film) }
                        CircleButton(TrailerIcon, "البرومو", Modifier.focusRequester(trailerFocus)) { showTrailer = true }
                    }
                }

                // Band 1: season tabs (and similar titles) over a row of episode cards; it rises on Down.
                Column(Modifier.fillMaxWidth().onSizeChanged { episodesHeight = it.height }
                    .onFocusChanged { if (it.hasFocus) stage = 1 }.padding(bottom = 40.mx),
                    verticalArrangement = Arrangement.spacedBy(18.mx)) {
                    if (tabs.isNotEmpty()) {
                        // A scrolling row: series with many seasons used to overflow and overlap here.
                        val tabState = rememberLazyListState()
                        val activeIndex = tabs.indexOf(activeTab).coerceAtLeast(0)
                        LaunchedEffect(film.id, tabs.size, if (tabKey == null) activeIndex else null) { tabState.scrollToItem(activeIndex) }
                        CompositionLocalProvider(LocalBringIntoViewSpec provides CenteredDetailsRow) {
                            LazyRow(state = tabState, contentPadding = PaddingValues(start = 96.mx, end = 58.mx),
                                horizontalArrangement = Arrangement.spacedBy(12.mx), verticalAlignment = Alignment.CenterVertically,
                                modifier = Modifier.fillMaxWidth().focusGroup()) {
                                itemsIndexed(tabs, key = { _, tab -> tab.key }) { index, tab ->
                                    Row(verticalAlignment = Alignment.CenterVertically) {
                                        if (tab.season < 0 && index > 0) Box(Modifier.padding(end = 20.mx).size(1.dp, 28.mx).background(Color.White.copy(alpha = .15f)))
                                        DetailsTabPill(tab.label, tab == activeTab,
                                            Modifier.then(if (tab == activeTab) Modifier.focusRequester(tabFocus) else Modifier)
                                                .focusProperties { up = playFocus; down = rowFocus }) {
                                            tabKey = tab.key
                                            if (tab.season >= 0) {
                                                chosenSeason = vm.seasons[tab.season].number
                                                vm.seasonIndex = tab.season
                                            }
                                        }
                                    }
                                }
                            }
                        }
                        val rowState = rememberLazyListState()
                        var lastCard by remember(film.id, activeTab?.key) { mutableStateOf(if (activeTab?.season == -1) restored?.focused else null) }
                        val showRelated = activeTab?.season == -1
                        val items = if (showRelated) related else remember(film.id, season) {
                            episodes.map { it.copy(seriesId = film.id, season = season?.number ?: it.season) }
                        }
                        val seriesTitles = remember(film, episodes) {
                            setOf(film.title, film.enTitle, film.originalTitle) + repeatedEpisodeTitles(episodes)
                        }
                        val startIndex = if (!showRelated) items.indexOfFirst { it.id == resume?.id }.coerceAtLeast(0) else 0
                        val returnIndex = items.indexOfFirst { it.id == lastCard }.takeIf { it >= 0 } ?: startIndex
                        LaunchedEffect(film.id, activeTab?.key, items.isNotEmpty()) {
                            if (items.isNotEmpty()) {
                                rowState.scrollToItem(returnIndex)
                                if (showRelated && restored != null) awaitTvFocus { rowFocus }
                            }
                        }
                        CompositionLocalProvider(LocalBringIntoViewSpec provides CenteredDetailsRow) {
                            LazyRow(state = rowState, contentPadding = PaddingValues(start = 96.mx, end = 58.mx, top = 20.mx, bottom = 14.mx),
                                horizontalArrangement = Arrangement.spacedBy(36.mx), modifier = Modifier.fillMaxWidth().focusGroup()) {
                                itemsIndexed(items, key = { _, item -> item.id }) { index, item ->
                                    val cardModifier = Modifier.then(if (index == returnIndex) Modifier.focusRequester(rowFocus) else Modifier)
                                        .onFocusChanged { if (it.isFocused) lastCard = item.id }
                                        .focusProperties { up = tabFocus; if (cast.isNotEmpty()) down = castFocus }
                                    if (showRelated) {
                                        FilmCard(item, vm.library.fraction(item.id), wide = true, width = 448.mx, modifier = cardModifier,
                                            homeArtwork = rememberTvArt(vm, item).wide, titleOnly = true) { vm.openRelated(item, items) }
                                    } else {
                                        EpisodeCard(item, vm, revision, art, seriesTitles, cardModifier) { vm.play(item) }
                                    }
                                }
                            }
                        }
                        if (!showRelated && episodes.isEmpty() && !vm.detailBusy)
                            Label("لا توجد حلقات متاحة لهذا الموسم.", 13, Brand.TextTertiary, modifier = Modifier.padding(start = 96.mx))
                    }
                }

                // Band 2: the cast as round portraits; it rises on a second Down.
                Column(Modifier.fillMaxWidth().onSizeChanged { castHeight = it.height }
                    .onFocusChanged { if (it.hasFocus) stage = 2 }.padding(bottom = if (cast.isNotEmpty()) 56.mx else 0.dp),
                    verticalArrangement = Arrangement.spacedBy(18.mx)) {
                    if (cast.isNotEmpty()) {
                        Label("طاقم العمل", 14, Color.White, true, lines = 1, modifier = Modifier.padding(start = 96.mx))
                        LazyRow(contentPadding = PaddingValues(start = 96.mx, end = 58.mx, top = 10.mx, bottom = 10.mx),
                            horizontalArrangement = Arrangement.spacedBy(36.mx), modifier = Modifier.fillMaxWidth().focusGroup()) {
                            itemsIndexed(cast, key = { _, actor -> actor.id }) { index, actor ->
                                CastPortrait(actor, Modifier.then(if (index == 0) Modifier.focusRequester(castFocus) else Modifier)
                                    .focusProperties { up = if (tabs.isNotEmpty()) rowFocus else playFocus })
                            }
                        }
                    }
                }
            }
        }
        if (showTrailer) TrailerOverlay(film) {
            showTrailer = false
        }
    }
    // Initial focus: the resume button (the trailer button while no episode is playable); after the trailer, back to its button.
    var trailerSeen by remember(film.id) { mutableStateOf(false) }
    LaunchedEffect(film.id, showTrailer, target != null) {
        if (showTrailer) { trailerSeen = true; return@LaunchedEffect }
        if (stage != 0 || (restored != null && !trailerSeen)) return@LaunchedEffect
        awaitTvFocus { if (trailerSeen || target == null) trailerFocus else playFocus }
    }
}

/** Round cast portrait with the name under it; white ring and scale on focus. */
@Composable
private fun CastPortrait(actor: com.cinemaplus.rebuilt.data.CastMember, modifier: Modifier) {
    var focused by remember { mutableStateOf(false) }
    val scale by animateFloatAsState(if (focused) 1.08f else 1f, tween(140), label = "Cast focus")
    Column(Modifier.width(150.mx), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(12.mx)) {
        Box(modifier.size(132.mx).graphicsLayer { scaleX = scale; scaleY = scale }
            .drawWithContent {
                drawContent()
                if (focused) drawCircle(Color.White, radius = size.minDimension / 2 + 5.mx.toPx(), style = Stroke(5.mx.toPx()))
            }
            .clip(CircleShape).background(Brand.Raised)
            .onFocusChanged { focused = it.isFocused }
            .focusable(), contentAlignment = Alignment.Center) {
            if (actor.image.isNotBlank()) AsyncImage(actor.image, actor.name, Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
            else Label(actor.name.trim().take(1), 22, Brand.TextTertiary, true, lines = 1)
        }
        Label(actor.name, 11, if (focused) Color.White else Brand.TextTertiary, focused, lines = 2,
            modifier = Modifier.graphicsLayer { alpha = 1f })
    }
}

private data class DetailsTab(val key: String, val label: String, val season: Int)

/** Arrow keycap with its meaning, as in the mockups. */
@Composable
internal fun KeyHint(key: String, text: String, modifier: Modifier = Modifier) {
    Row(modifier, verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.mx)) {
        Box(Modifier.border(1.dp, Brand.BorderStrong, RoundedCornerShape(8.mx)).padding(horizontal = 12.mx, vertical = 2.mx)) {
            Label(key, 12, Color.White, lines = 1)
        }
        Label(text, 12, Brand.TextTertiary, lines = 1)
    }
}

/** Keep the artwork visible until the preview starts. Leaving the actions releases the player. */
@Composable
private fun DetailsArtwork(film: Film, art: TvHeroArt,
    entrance: Animatable<Float, androidx.compose.animation.core.AnimationVector1D>,
    fromHero: Boolean, trailerAllowed: Boolean, modifier: Modifier) {
    val rtl = LocalLayoutDirection.current == LayoutDirection.Rtl
    var ids by remember(film.id) { mutableStateOf<List<String>>(emptyList()) }
    var index by remember(film.id) { mutableIntStateOf(0) }
    var playing by remember(film.id) { mutableStateOf(false) }
    val artAlpha by animateFloatAsState(if (playing && trailerAllowed) 0f else 1f, tween(700), label = "Details trailer fade")
    val currentArt by rememberUpdatedState(art)
    LaunchedEffect(film.id, trailerAllowed) {
        playing = false
        ids = emptyList()
        index = 0
        if (trailerAllowed) {
            delay(5_000)
            val direct = listOfNotNull(TrailerResolver.parseId(film.trailer),
                TrailerResolver.parseId(currentArt.trailer)).distinct()
            ids = direct.ifEmpty { TrailerResolver.candidates(film) }
        }
    }
    LaunchedEffect(film.id, ids, index) {
        if (ids.isNotEmpty()) {
            snapshotFlow { playing }.first { it }
            delay(25_000)
            playing = false
            delay(700)
            ids = emptyList()
        }
    }
    Box(modifier) {
        val id = ids.getOrNull(index)
        if (trailerAllowed && id != null) key(id) {
            TrailerPreview(id, Modifier.fillMaxSize(), onPlaying = { playing = true; TrailerResolver.markWorking(film.id, id) },
                onFailed = { playing = false; if (index + 1 < ids.size) index++ else ids = emptyList() })
        }
        val fallback = film.backdrop.ifBlank { film.poster }
        var failed by remember(film.id, art.wide) { mutableStateOf(false) }
        val wide = art.wide.isNotBlank() && !failed
        val image = if (wide) art.wide else fallback
        if (image.isNotBlank()) key(image) {
            val context = LocalContext.current
            val request = remember(context, image) {
                heroRequest(context, image)
            }
            AsyncImage(request, null, Modifier.fillMaxSize().graphicsLayer {
                alpha = artAlpha
                // The home crop is centered in the top 76% of the viewport.
                if (fromHero && wide) translationY = -.12f * size.height * (1f - entrance.value)
            },
                alignment = if (wide) Alignment.Center else Alignment.TopEnd,
                contentScale = if (wide) ContentScale.Crop else ContentScale.Fit,
                onError = { failed = true })
        }
        Box(Modifier.fillMaxSize().drawWithCache {
            val bg = Color(0xFF11151C)
            // Full-screen art: dark behind the text on the start side and towards the bottom, where the bands rise.
            val stops = arrayOf(0f to bg.copy(alpha = .89f), .39f to bg.copy(alpha = .68f), .52f to bg.copy(alpha = .46f), .72f to bg.copy(alpha = .03f), 1f to Color.Transparent)
            val side = Brush.horizontalGradient(*(if (rtl) stops.map { (1f - it.first) to it.second }.reversed().toTypedArray() else stops))
            val bottom = Brush.verticalGradient(0f to Color.Transparent, .33f to Color.Transparent, .62f to bg.copy(alpha = .44f), .85f to bg, 1f to bg)
            onDrawBehind { drawRect(side); drawRect(bottom) }
        })
        if (playing && LocalTrailerMuted.current) Row(Modifier.align(Alignment.TopEnd).padding(top = 48.mx, end = 58.mx),
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.mx)) {
            Label("الصوت مكتوم", 11, Brand.TextTertiary, lines = 1)
        }
    }
}

/** Playback pill with the resume label and a 6 px progress strip along its bottom. */
@Composable
private fun ResumeButton(text: String, progress: Float, enabled: Boolean, modifier: Modifier, onClick: () -> Unit) {
    var focused by remember { mutableStateOf(false) }
    val ink = if (focused) Brand.OnPrimary else Color.White
    Box(modifier.zIndex(if (focused) 1f else 0f).graphicsLayer { alpha = if (enabled) 1f else .5f }
        .height(TvControlHeight).widthIn(min = 270.mx).tvControlSurface(focused).clip(CircleShape)
        .onFocusChanged { focused = it.isFocused }
        .clickable(remember { MutableInteractionSource() }, null, enabled = enabled, onClick = onClick)) {
        Row(Modifier.align(Alignment.Center).padding(horizontal = 36.mx), verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.mx)) {
            Icon(Icons.Rounded.PlayArrow, null, Modifier.size(40.mx), tint = ink)
            Label(text, 15, ink, true, lines = 1)
        }
        if (progress > 0f) Box(Modifier.align(Alignment.BottomCenter).fillMaxWidth().height(6.mx).drawBehind {
            drawRect(Brand.TextSecondary)
            val fill = size.width * progress.coerceIn(0f, 1f)
            drawRect(Brand.Accent, Offset(if (layoutDirection == LayoutDirection.Rtl) size.width - fill else 0f, 0f), Size(fill, size.height))
        })
    }
}

/** Season / "similar" tab: 14% white when selected, white with dark text when focused. Selection follows focus. */
@Composable
private fun DetailsTabPill(text: String, selected: Boolean, modifier: Modifier, onFocus: () -> Unit) {
    var focused by remember { mutableStateOf(false) }
    val shape = RoundedCornerShape(24.mx)
    Box(modifier.height(48.mx).clip(shape)
        .background(when { focused -> Color.White; selected -> Color.White.copy(alpha = .14f); else -> Color.Transparent })
        .onFocusChanged { focused = it.isFocused; if (it.isFocused) onFocus() }
        .clickable(remember { MutableInteractionSource() }, null) { onFocus() }
        .padding(horizontal = 24.mx), contentAlignment = Alignment.Center) {
        Label(text, 13, when { focused -> Brand.Background; selected -> Color.White; else -> Brand.TextTertiary }, focused || selected, lines = 1)
    }
}

/** 448×252 episode card: duration chip in the corner, progress strip, "episode N" and its name below. */
@Composable
private fun EpisodeCard(item: Film, vm: CinemaViewModel, revision: Int, art: TvHeroArt, seriesTitles: Set<String>, modifier: Modifier, onClick: () -> Unit) {
    var details by remember(item) { mutableStateOf(item) }
    LaunchedEffect(item) {
        delay(320)
        details = vm.episodeCardDetails(item)
    }
    val focusAnim = remember(item.id) { Animatable(0f) }
    var focused by remember(item.id) { mutableStateOf(false) }
    LaunchedEffect(focused) { focusAnim.animateTo(if (focused) 1f else 0f, tween(140, easing = FastOutSlowInEasing)) }
    val progress = remember(revision, item.id) { vm.library.fraction(item.id) }
    val complete = remember(revision, item.id) { vm.library.isCompleted(item.id) }
    val still = TvHeroCatalog.still(art.seriesIMDb, item.season, item.episode)
    val fallback = vm.withArtwork(details).backdrop.ifBlank { item.backdrop }.ifBlank { details.poster }
    val images = remember(still, fallback, art.wide) { listOf(still, art.wide, fallback).filter(String::isNotBlank).distinct() }
    var imageIndex by remember(images) { mutableIntStateOf(0) }
    val image = images.getOrNull(imageIndex)
    val name = com.cinemaplus.rebuilt.data.EpisodeLabels.title(
        item.episodeTitle.ifBlank { details.episodeTitle.ifBlank { details.title } }, seriesTitles)
    val duration = formatContentDuration(item.duration.ifBlank { details.duration })
    val radius = TvMetrics.CardRadius
    Column(Modifier.width(448.mx), verticalArrangement = Arrangement.spacedBy(22.mx)) {
        Box(modifier.fillMaxWidth().height(252.mx)
            .graphicsLayer { val s = 1f + .04f * focusAnim.value; scaleX = s; scaleY = s }
            .drawWithContent {
                drawContent()
                val p = focusAnim.value
                if (p > .01f) {
                    val stroke = 5.mx.toPx(); val outset = 3.mx.toPx() + stroke / 2
                    drawRoundRect(Color.White.copy(alpha = p), Offset(-outset, -outset), Size(size.width + outset * 2, size.height + outset * 2),
                        CornerRadius(radius.toPx() + outset), style = Stroke(stroke))
                }
            }
            .onFocusChanged { focused = it.isFocused }
            .clickable(remember { MutableInteractionSource() }, null, onClick = onClick)) {
            Box(Modifier.fillMaxSize().clip(RoundedCornerShape(radius)).background(Brand.Raised)) {
                if (image != null) key(image) {
                    AsyncImage(image, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop,
                        onError = { imageIndex++ })
                }
                Box(Modifier.align(Alignment.BottomCenter).fillMaxWidth().height(92.mx)
                    .background(Brush.verticalGradient(listOf(Color.Transparent, Color.Black.copy(alpha = .55f)))))
                if (complete) Icon(Icons.Rounded.CheckCircle, "تمت المشاهدة", Modifier.align(Alignment.TopStart).padding(12.mx).size(28.mx), tint = Color.White)
                if (duration.isNotBlank()) Box(Modifier.align(Alignment.BottomEnd).padding(12.mx)
                    .background(Color.Black.copy(alpha = .6f), RoundedCornerShape(6.mx)).padding(horizontal = 8.mx)) {
                    Label(duration, 11, Color.White, lines = 1)
                }
                if (progress > 0f && !complete) Box(Modifier.align(Alignment.BottomCenter).fillMaxWidth().height(6.mx).drawBehind {
                    drawRect(Color.White.copy(alpha = .2f))
                    val fill = size.width * progress.coerceIn(0f, 1f)
                    drawRect(lerp(Brand.TextSecondary, Brand.Accent, focusAnim.value),
                        Offset(if (layoutDirection == LayoutDirection.Rtl) size.width - fill else 0f, 0f), Size(fill, size.height))
                })
            }
        }
        Column(Modifier.graphicsLayer { alpha = .7f + .3f * focusAnim.value }) {
            Label("الحلقة ${item.episode}", 15, Color.White, true, lines = 1)
            if (name.isNotBlank()) Label(name, 11, Brand.TextTertiary, lines = 1)
        }
    }
}

/**
 * Full-screen trailer for the details page. Opened by an explicit action, so it plays with sound
 * regardless of the muted-previews setting. Walks the candidate list when a video refuses to embed.
 * Back closes it; other remote keys are swallowed so the page underneath is not navigated.
 */
@Composable
private fun TrailerOverlay(film: Film, onClose: () -> Unit) {
    var ids by remember(film.id) { mutableStateOf<List<String>?>(null) }
    var index by remember(film.id) { mutableIntStateOf(0) }
    var playing by remember(film.id) { mutableStateOf(false) }
    val focus = remember { FocusRequester() }
    LaunchedEffect(film.id) { ids = TrailerResolver.candidates(film) }
    LaunchedEffect(Unit) { delay(32); runCatching { focus.requestFocus() } }
    BackHandler { onClose() }
    val current = ids?.getOrNull(index)
    Box(Modifier.fillMaxSize().background(Color.Black).focusRequester(focus)
        .onPreviewKeyEvent { event -> event.nativeKeyEvent.keyCode != android.view.KeyEvent.KEYCODE_BACK }
        .focusable()) {
        if(current != null) key(current) {
            TrailerPreview(current, Modifier.fillMaxSize(), muted = false,
                onPlaying = { playing = true; TrailerResolver.markWorking(film.id, current) },
                onFailed = { if(index + 1 < (ids?.size ?: 0)) index++ else ids = emptyList() })
        }
        if(!playing) Column(Modifier.align(Alignment.Center), horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(12.dp)) {
            if(ids?.isEmpty() == true) {
                Label("تعذّر تشغيل التريلر لهذا العمل.", 18, Color.White, true)
                Label("اضغط زر الرجوع للعودة.", 14, Muted)
            } else {
                CircularProgressIndicator(color = Color.White)
                Label("جارٍ تحميل التريلر…", 14, Muted)
            }
        }
    }
}

