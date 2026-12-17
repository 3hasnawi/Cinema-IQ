package com.cinemaplus.rebuilt.ui

import androidx.compose.animation.Crossfade
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.togetherWith
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.Icon
import com.cinemaplus.rebuilt.data.TvHeroArt
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.currentStateAsState
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.focus.*
import androidx.compose.ui.graphics.*
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.*
import coil.compose.AsyncImage
import coil.imageLoader
import androidx.core.graphics.drawable.toBitmap
import coil.request.SuccessResult
import coil.request.ImageRequest
import com.cinemaplus.rebuilt.CinemaViewModel
import com.cinemaplus.rebuilt.data.Film
import com.cinemaplus.rebuilt.data.Shelf
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInParent
import androidx.compose.ui.layout.positionInRoot
import androidx.compose.ui.geometry.Offset
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.interaction.MutableInteractionSource
import android.view.KeyEvent as AndroidKeyEvent
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.first
import androidx.compose.ui.unit.Dp
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/*
 * The first shelf peeks out under the carousel. Shelves have one explicit vertical
 * scroll owner, so D-pad focus cannot reveal a row early or fight a second bring-into-view animation.
 */

/** Backdrops are requested at one fixed size so the prefetched bitmap is the one the screen shows. */
private const val HeroImageWidth = 1280
private const val HeroImageHeight = 720
/** The hero changes after this long without a key press (the brief's "~8 s", paused while the viewer acts). */
private const val HeroRotationMillis = 8_000L

internal fun heroRequest(context: android.content.Context, url: String): ImageRequest =
    ImageRequest.Builder(context).data(url).size(HeroImageWidth, HeroImageHeight).scale(coil.size.Scale.FIT).crossfade(false).build()

private fun Film.heroArt(): String = backdrop.ifBlank { poster }

@Composable
fun HomeScreen(vm: CinemaViewModel) {
    val opening = LocalTvOpening.current
    val revision = vm.libraryRevision
    val recent = remember(revision, vm.demo) { vm.library.recent().filter { it.id.startsWith("demo-") == vm.demo } }
    LaunchedEffect(vm.shelves, vm.sourceChoice, vm.demo) {
        if (!vm.demo && (vm.shelves.isNotEmpty() || vm.busy)) vm.loadTvHighlights(tvHeroCandidates(vm.shelves))
    }
    val featured = if (vm.demo) remember(vm.shelves) { featuredFilms(vm.shelves) } else vm.tvHighlights
    val waiting = !vm.demo && featured.isEmpty() && vm.awaitingHighlights && (vm.busy || vm.shelves.isNotEmpty())
    if (opening != null && featured.isEmpty()) SideEffect { opening.waitingForArt = waiting || vm.busy }
    val shelves = remember(vm.shelves) { vm.shelves.filter { it.films.isNotEmpty() } }
    val rows = remember(recent, shelves) {
        (if (recent.isNotEmpty()) listOf(Shelf("recent", "متابعة المشاهدة", recent)) else emptyList()) + shelves
    }
    val rowIDs = rows.map { it.id }
    val rowFocus = remember(rowIDs) { rowIDs.associateWith { FocusRequester() } }
    val rowStates = rows.map { shelf -> key(shelf.id) { rememberLazyListState() } }
    val rowOffsets = remember { mutableMapOf<String, Int>() }
    val action = rememberSaveable { mutableIntStateOf(0) }
    var previewActive by remember { mutableStateOf(false) }
    val heroIndex = rememberSaveable { mutableIntStateOf(0) }
    val lastInput = remember { longArrayOf(android.os.SystemClock.uptimeMillis()) }
    val selectPress = remember { TvHomeSelectPress() }
    val heroFocus = remember { FocusRequester() }
    val errorFocus = remember { FocusRequester() }
    val requestEntry = LocalTvEntryRequest.current
    var heroFocused by remember { mutableStateOf(false) }
    var focusedRow by remember { mutableStateOf<String?>(null) }
    val scroll = rememberScrollState()
    var returnKey by rememberSaveable { mutableStateOf<String?>(null) }
    val returnFocus = remember { FocusRequester() }
    var restoring by remember { mutableStateOf(returnKey != null) }
    val scope = rememberCoroutineScope()
    var navigation by remember { mutableStateOf<Job?>(null) }
    val context = LocalContext.current
    val rtl = LocalLayoutDirection.current == LayoutDirection.Rtl
    val enterRail = LocalTvHomeRailEntry.current
    val freshEntry = LocalTvFreshEntry.current
    val heroReturn = returnKey == "hero"
    val returningRow = if (returnKey == null || heroReturn) null else
        rows.firstOrNull { row -> row.films.any { "${row.id}/${it.id}" == returnKey } }
    // Prepare the visible shelves and the next navigation target, not every off-screen card.
    var prepared by remember(rowIDs) { mutableIntStateOf(
        if (featured.isEmpty() && opening == null) 3 else if (returningRow == null) 1 else rows.indexOf(returningRow) + 3
    ) }
    LaunchedEffect(focusedRow, rowIDs, featured.isEmpty()) {
        val index = rowIDs.indexOf(focusedRow)
        if (index >= 0 || (featured.isEmpty() && opening == null)) prepared = maxOf(prepared, index + 4)
    }
    LaunchedEffect(featured.isNotEmpty()) {
        if (featured.isNotEmpty() && focusedRow == null && scroll.value == 0 && !restoring && !vm.demo) {
            awaitTvFocus { heroFocus }
        }
    }
    LaunchedEffect(featured) {
        heroIndex.intValue = heroIndex.intValue.coerceIn(0, (featured.size - 1).coerceAtLeast(0))
        vm.enrich(featured)
    }

    fun showRow(index: Int, first: Boolean) {
        val row = rows.getOrNull(index) ?: return
        navigation?.cancel()
        navigation = scope.launch {
            if (index + 3 > prepared) {
                prepared = index + 3
                withFrameNanos { }
            }
            // Reveal the destination before requesting focus: an off-screen lazy row cannot reliably accept it.
            if (first) rowStates[index].scrollToItem(0)
            rowOffsets[row.id]?.let { scroll.animateScrollTo(it, tween(280)) }
            if (first) awaitTvFocus { rowFocus[row.id] }
        }
    }
    fun showHero() {
        navigation?.cancel()
        navigation = scope.launch {
            scroll.animateScrollTo(0, tween(280))
            awaitTvFocus { heroFocus }
        }
    }

    RegisterPageEntry(if (featured.isNotEmpty() || waiting) heroFocus else rowIDs.firstOrNull()?.let { rowFocus[it] } ?: errorFocus.takeIf { vm.error != null }) {
        navigation?.cancel()
        returnKey = null
        action.intValue = 0
        heroIndex.intValue = 0
        scroll.scrollTo(0)
        if (featured.isEmpty() && !waiting) rowStates.firstOrNull()?.scrollToItem(0)
    }
    LaunchedEffect(Unit) {
        if (!freshEntry) when {
            heroReturn && featured.isNotEmpty() -> {
                scroll.scrollTo(0)
                awaitTvFocus { heroFocus }
            }
            returningRow != null -> {
                val row = rows.indexOf(returningRow)
                val card = returningRow.films.indexOfFirst { "${returningRow.id}/${it.id}" == returnKey }
                withFrameNanos { }
                if (row >= 0 && card >= 0 && rowStates[row].layoutInfo.visibleItemsInfo.none { it.index == card })
                    rowStates[row].scrollToItem(card)
                if (awaitTvFocus { returnFocus }) rowOffsets[returningRow.id]?.let { scroll.scrollTo(it) }
                else returnKey = null
            }
            else -> returnKey = null
        }
        restoring = false
    }
    LaunchedEffect(featured) {
        while (true) {
            delay(1_000)
            if (previewActive || !heroFocused || action.intValue != 0 || scroll.value != 0 || selectPress.armed || featured.size < 2 ||
                android.os.SystemClock.uptimeMillis() - lastInput[0] < HeroRotationMillis) continue
            val next = (heroIndex.intValue + 1) % featured.size
            featured.getOrNull((next + 1) % featured.size)?.let { upcoming ->
                val art = vm.withArtwork(upcoming).heroArt()
                if (art.isNotBlank()) context.imageLoader.enqueue(heroRequest(context, art))
            }
            heroIndex.intValue = next
            lastInput[0] = android.os.SystemClock.uptimeMillis()
        }
    }
    BoxWithConstraints(Modifier.fillMaxSize().background(Brand.Background).onPreviewKeyEvent { event ->
        lastInput[0] = android.os.SystemClock.uptimeMillis()
        val native = event.nativeKeyEvent
        val down = native.keyCode == AndroidKeyEvent.KEYCODE_DPAD_DOWN
        val up = native.keyCode == AndroidKeyEvent.KEYCODE_DPAD_UP
        if ((!down && !up) || (!heroFocused && focusedRow == null)) return@onPreviewKeyEvent false
        if (native.action == AndroidKeyEvent.ACTION_DOWN && native.repeatCount == 0) {
            val current = if (heroFocused) null else rowIDs.indexOf(focusedRow).takeIf { it >= 0 }
            when (val target = TvHomeNavigation.verticalTarget(current, down, rows.size, featured.isNotEmpty())) {
                TvHomeNavigation.Destination.Hero -> showHero()
                TvHomeNavigation.Destination.Rail -> enterRail?.invoke()
                is TvHomeNavigation.Destination.Shelf -> showRow(target.index, first = true)
                TvHomeNavigation.Destination.None -> Unit
            }
        }
        // Keep key-up/repeats from reaching the newly focused row and causing a second jump.
        true
    }) {
        val screen = maxHeight
        WithoutFocusScroll {
            Column(Modifier.fillMaxSize().onFocusChanged { if (!it.hasFocus) navigation?.cancel() }.tvRailFocusReturn().verticalScroll(scroll)) {
                if (featured.isNotEmpty()) HomeFeaturedSurface(vm, featured, heroIndex, if (rows.isEmpty()) screen else screen * .76f,
                    heroFocus, selectPress, rtl, action, onPreview = { previewActive = it },
                    onFocused = { focused ->
                        heroFocused = focused
                        if (focused) lastInput[0] = android.os.SystemClock.uptimeMillis()
                        if (!focused) selectPress.cancel()
                        else if (!restoring) {
                            returnKey = null
                            if (navigation?.isActive != true) {
                                navigation?.cancel()
                                navigation = scope.launch { scroll.animateScrollTo(0, tween(280)) }
                            }
                        }
                    }, onOpen = { film, play -> returnKey = "hero"; if (play) vm.play(film) else vm.open(film) })
                else if (waiting || vm.busy && rows.isEmpty()) {
                    Box(Modifier.fillMaxWidth().height(screen * .76f).focusRequester(heroFocus)
                        .onFocusChanged { heroFocused = it.isFocused }.focusable()) {
                        HeroSkeleton(Modifier.align(Alignment.CenterStart).padding(start = TvMetrics.HomeStart).width(820.mx))
                    }
                }
                // Only the leading shelf is visible during the aperture reveal.
                val visibleRows = rows.take(if (opening != null) 1 else prepared)
                visibleRows.forEachIndexed { index, shelf -> key(shelf.id) {
                    val isRecent = shelf.id == "recent"
                    val returnIndex = shelf.films.indexOfFirst { "${shelf.id}/${it.id}" == returnKey }
                    Box(Modifier.fillMaxWidth().padding(bottom = 22.mx)
                        .then(if (opening == null) Modifier else Modifier.graphicsLayer {
                            alpha = opening.shelfAlpha
                            translationY = (1f - alpha) * screen.toPx() * (32f / 720f)
                        })
                        .onGloballyPositioned { rowOffsets[shelf.id] = it.positionInParent().y.toInt() }
                        .onFocusChanged { if (!it.hasFocus && focusedRow == shelf.id) focusedRow = null }) {
                        TvShelfRow(shelf, vm, wide = isRecent,
                            width = if (isRecent) TvMetrics.ContinueWidth else TvMetrics.PosterWidth,
                            preview = false, titleOnly = !isRecent, inset = TvMetrics.HomeStart,
                            loadHomeArt = index == 0 || shelf.id == focusedRow,
                            firstRequester = rowFocus[shelf.id], suppliedRowState = rowStates[index],
                            cardModifier = { card -> if (card == returnIndex) Modifier.focusRequester(returnFocus) else Modifier },
                            onFilmFocused = {
                                if (focusedRow != shelf.id) {
                                    focusedRow = shelf.id
                                    if (!restoring && navigation?.isActive != true) showRow(index, first = false)
                                }
                            },
                            onCardLongClick = if (isRecent) ({ film -> vm.showRecentOptions(film) }) else null,
                            onCardClick = { film ->
                                returnKey = "${shelf.id}/${film.id}"
                                if (isRecent) vm.play(film) else vm.open(film)
                            })
                    }
                } }
                if (vm.busy && shelves.isEmpty()) ShelfSkeleton()
                vm.error?.let { error ->
                    Column(Modifier.padding(horizontal = TvMetrics.HomeStart, vertical = 24.mx), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                        Label(error, 14, Brand.TextTertiary, lines = 2)
                        Row(Modifier.focusRequester(errorFocus), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                            Action("إعادة المحاولة", true) { vm.reload(); requestEntry(true) }
                            Action("تجربة التصميم") { vm.changeDemo(true); requestEntry(true) }
                        }
                    }
                }
                if (!vm.busy && vm.error == null && featured.isEmpty() && rows.isEmpty())
                    Label("لا يوجد محتوى متاح حاليًا", 17, Brand.TextTertiary, modifier = Modifier.padding(TvMetrics.HomeStart))
                Spacer(Modifier.height(48.mx))
            }
        }
    }
}

/** Reads the rotating index here, so changing artwork does not recompose the shelf list. */
@Composable
private fun HomeFeaturedSurface(vm: CinemaViewModel, featured: List<Film>, index: MutableIntState,
    height: Dp, focus: FocusRequester, selectPress: TvHomeSelectPress, rtl: Boolean,
    action: MutableIntState, onPreview: (Boolean) -> Unit, onFocused: (Boolean) -> Unit, onOpen: (Film, Boolean) -> Unit) {
    val requestedIndex = index.intValue.coerceIn(featured.indices)
    val requested = vm.withArtwork(featured[requestedIndex])
    val brand = rememberTvArt(vm, requested)
    val frame = rememberFeaturedArtwork(requested, brand, requestedIndex)
    val opening = LocalTvOpening.current
    if (opening != null) SideEffect { opening.waitingForArt = frame.image == null }
    val shown = featured.firstOrNull { it.id == frame.filmId }?.let(vm::withArtwork) ?: requested
    val description by key(shown.id) { produceState(shown.description, shown.description) {
        if (value.isBlank()) {
            delay(320)
            value = vm.describe(shown)
        }
    } }
    val hero = if (shown.description == description) shown else shown.copy(description = description)
    val revision = vm.libraryRevision
    val saved = remember(hero.id, revision) { vm.library.favorites().any { it.id == hero.id } }
    val resume = if (vm.demo) null else vm.heroEpisode(hero)
    var focused by remember { mutableStateOf(false) }
    val last = if (featured.size > 1) 3 else 2
    fun advance(right: Boolean) {
        index.intValue = TvHomeNavigation.carouselIndex(index.intValue, featured.size, right, rtl)
    }
    fun select() {
        val film = vm.withArtwork(featured[index.intValue.coerceIn(featured.indices)])
        when (action.intValue) {
            0 -> {
                val episode = if (vm.demo) null else vm.heroEpisode(film)
                onOpen(episode ?: film, !film.series || episode != null)
            }
            1 -> vm.toggle(film)
            2 -> onOpen(if (film.id == hero.id) hero else film, false)
            else -> advance(!rtl)
        }
    }
    val control = Modifier.focusRequester(focus).onFocusChanged {
        focused = it.isFocused
        onFocused(it.isFocused)
    }.onPreviewKeyEvent { event ->
        val key = event.nativeKeyEvent
        when (key.keyCode) {
            AndroidKeyEvent.KEYCODE_DPAD_LEFT, AndroidKeyEvent.KEYCODE_DPAD_RIGHT -> {
                if (key.action == AndroidKeyEvent.ACTION_DOWN && !selectPress.armed) {
                    val right = key.keyCode == AndroidKeyEvent.KEYCODE_DPAD_RIGHT
                    val next = action.intValue + if (right == rtl) -1 else 1
                    if (next in 0..last) action.intValue = next
                    else if (featured.size > 1) advance(right)
                }
                true
            }
            AndroidKeyEvent.KEYCODE_DPAD_CENTER, AndroidKeyEvent.KEYCODE_ENTER, AndroidKeyEvent.KEYCODE_NUMPAD_ENTER -> {
                if (selectPress.update(key.action == AndroidKeyEvent.ACTION_DOWN, key.repeatCount)) select()
                true
            }
            else -> false
        }
    }
    Box(Modifier.fillMaxWidth().height(height).clipToBounds()) {
        val lifecycle by LocalLifecycleOwner.current.lifecycle.currentStateAsState()
        val active = LocalTvOpening.current == null && focused && requested.id == frame.filmId && frame.image != null &&
            LocalTrailerPreviewEnabled.current && LocalWindowInfo.current.isWindowFocused &&
            lifecycle == Lifecycle.State.RESUMED && !requested.id.startsWith("demo-")
        var playing by remember(requested.id, active) { mutableStateOf(false) }
        if (active) key(requested.id, LocalTrailerMuted.current) {
            HeroPreview(requested, frame.brand, onPreview, onPlaying = { playing = it })
        }
        val opacity by animateFloatAsState(if (playing) 0f else 1f, tween(680, easing = androidx.compose.animation.core.FastOutSlowInEasing), label = "Poster to trailer")
        HomeHeroArtwork(frame, Modifier.fillMaxSize(), opacity, featured.size)
        HomeHero(hero, frame.brand, featured.size, frame.index, height, saved, resume, action.intValue.coerceIn(0,last),
            focused, control, ::select)
        Wordmark(Modifier.align(Alignment.TopStart).padding(top = 35.mx, start = TvMetrics.HomeStart))
    }
}

@Composable
internal fun rememberTvArt(vm: CinemaViewModel, film: Film): TvHeroArt = key(film.id, film.seriesId, film.artworkIMDbId) {
    val cached = remember {
        if (film.seriesId.isEmpty()) com.cinemaplus.rebuilt.data.TvHeroCatalog.cached(film.artworkIMDbId, film.series) else null
    }
    val result by produceState(cached ?: TvHeroArt()) {
        if (cached != null) return@produceState
        delay(160)
        value = vm.tvArtwork(film) ?: TvHeroArt()
    }
    result
}

/** Keep a single preview alive only while this title owns the foreground. */
@Composable
private fun HeroPreview(film: Film, art: TvHeroArt, onActive: (Boolean) -> Unit, onPlaying: (Boolean) -> Unit) {
    val latest by rememberUpdatedState(art)
    var video by remember { mutableStateOf<String?>(null) }
    val muted = LocalTrailerMuted.current
    var started by remember { mutableStateOf(false) }
    var failed by remember { mutableStateOf(false) }
    DisposableEffect(Unit) {
        onActive(true)
        onDispose { onActive(false) }
    }
    LaunchedEffect(Unit) {
        val revealAt = android.os.SystemClock.uptimeMillis() + 5_000
        // Only muted previews can start buffering behind the poster.
        delay(if (muted) 1_500 else 5_000)
        val source = TrailerResolver.parseId(film.trailer)
        if (source == null && latest.trailer.isBlank()) {
            kotlinx.coroutines.withTimeoutOrNull(4_000) {
                snapshotFlow { latest.trailer }.first { it.isNotBlank() }
            }
        }
        val candidates = listOfNotNull(source, TrailerResolver.parseId(latest.trailer)).distinct()
        for (id in candidates) {
            failed = false
            video = id
            kotlinx.coroutines.withTimeoutOrNull(17_000) {
                snapshotFlow { started || failed }.first { it }
            }
            if (started) {
                delay((revealAt - android.os.SystemClock.uptimeMillis()).coerceAtLeast(0))
                onPlaying(true)
                TrailerResolver.markWorking(film.id, id)
                delay(25_000)
                break
            }
            video = null
        }
        onPlaying(false)
        video = null
        onActive(false)
    }
    video?.let { id ->
        key(id) {
            TrailerPreview(id, Modifier.fillMaxWidth().wrapContentHeight(unbounded = true)
                .aspectRatio(16f / 9f), muted = muted, onPlaying = {
                if (video == id) started = true
            }, onFailed = { if (video == id) failed = true })
        }
    }
}

/** "Cinema iQ" at the top of the page, on the side away from the rail. */
@Composable
private fun Wordmark(modifier: Modifier) {
    // The padding belongs to the page's (right-to-left) layout; only the letters inside run left to right.
    Box(modifier) { CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
        Row {
            Text("Cinema ", color = Color.White, fontFamily = TvTypeface, fontWeight = FontWeight.Bold, fontSize = 26.ms)
            Text("iQ", color = Brand.Accent, fontFamily = TvTypeface, fontWeight = FontWeight.Bold, fontSize = 26.ms)
        }
    }
    }
}

private data class FeaturedArtwork(val filmId: String, val url: String, val index: Int, val brand: TvHeroArt, val image: ImageBitmap? = null)

@Composable
private fun rememberFeaturedArtwork(film: Film, brand: TvHeroArt, index: Int): FeaturedArtwork {
    val context = LocalContext.current
    val url = brand.wide.ifBlank { film.heroArt() }
    var shown by remember { mutableStateOf(FeaturedArtwork(film.id, url, index, brand)) }
    LaunchedEffect(context, film.id, url, brand, index) {
        if (shown.filmId == film.id && shown.url == url && shown.image != null) {
            shown = shown.copy(brand = brand, index = index)
            return@LaunchedEffect
        }
        val target = FeaturedArtwork(film.id, url, index, brand)
        if (url.isEmpty()) {
            shown = target
            return@LaunchedEffect
        }
        loadTvFeaturedArtwork(navigating = shown.filmId != film.id, load = {
            val result = context.imageLoader.execute(heroRequest(context, url)) as? SuccessResult
                ?: if (url != film.heroArt()) context.imageLoader.execute(heroRequest(context, film.heroArt())) as? SuccessResult else null
            result?.drawable?.toBitmap()?.asImageBitmap()
        }) { image -> shown = target.copy(image = image) }
    }
    return shown
}

/** The featured artwork with the brief's scrims: dark on the text side, fading into the page at the bottom. */
@Composable
private fun HomeHeroArtwork(frame: FeaturedArtwork?, modifier: Modifier, opacity: Float, count: Int) {
    val context = LocalContext.current
    val rtl = LocalLayoutDirection.current == LayoutDirection.Rtl
    Box(modifier) {
        AnimatedContent(targetState = frame, modifier = Modifier.fillMaxSize().graphicsLayer { alpha = opacity }.background(Brand.Background), contentKey = { it?.filmId },
            transitionSpec = {
                val previous = initialState?.index ?: 0
                val next = targetState?.index ?: 0
                val forward = if (count > 2 && kotlin.math.abs(next - previous) == count - 1) next == 0 else next > previous
                val direction = if (forward xor rtl) 1 else -1
                slideInHorizontally(tween(520, easing = androidx.compose.animation.core.FastOutSlowInEasing)) { direction * it } togetherWith
                    slideOutHorizontally(tween(520, easing = androidx.compose.animation.core.FastOutSlowInEasing)) { -direction * it }
            }, label = "Featured artwork") { ready ->
            val image = ready?.image
            if (ready == null || image == null) {
                Box(Modifier.fillMaxSize().background(Brand.Raised))
            } else {
                val framed = image.width <= image.height * 1.05f
                Box(Modifier.fillMaxSize().testTag("tv.hero.artwork"), contentAlignment = Alignment.Center) {
                    Image(image, null, Modifier.fillMaxSize().graphicsLayer { alpha = if (framed) .30f else 1f },
                        contentScale = ContentScale.Crop)
                    if (framed) {
                        val portrait = Modifier.align(Alignment.CenterEnd).padding(end = 155.mx)
                            .fillMaxHeight(.92f).aspectRatio(image.width.toFloat() / image.height)
                            .clip(RoundedCornerShape(18.mx))
                        Image(image, null, portrait, contentScale = ContentScale.Fit)
                        val sharp = remember(context, ready.url) {
                            heroRequest(context, ready.url).newBuilder().size(1080, 1620).build()
                        }
                        AsyncImage(sharp, null, portrait, contentScale = ContentScale.Fit)
                    }
                }
            }
        }
        Box(Modifier.fillMaxSize().drawWithCache {
            val bg = Brand.Background
            // From the text edge: solid, 92% at 28%, 35% at 58%, clear from 80%.
            val stops = arrayOf(0f to bg.copy(alpha = .90f), .34f to bg.copy(alpha = .68f), .62f to bg.copy(alpha = .23f), .84f to Color.Transparent, 1f to Color.Transparent)
            val side = Brush.horizontalGradient(*(if (rtl) stops.map { (1f - it.first) to it.second }.reversed().toTypedArray() else stops))
            val bottom = Brush.verticalGradient(0f to Color.Transparent, .55f to Color.Transparent, .80f to bg.copy(alpha = .28f), 1f to bg.copy(alpha = .76f))
            onDrawBehind { drawRect(side); drawRect(bottom) }
        })
    }
}

/** Keep the remote focus outside the moving artwork. */
@Composable
private fun HomeHero(film: Film, brand: TvHeroArt, count: Int, index: Int, height: Dp,
    saved: Boolean, resume: Film?, selection: Int, focused: Boolean, modifier: Modifier, select: () -> Unit) {
    val title = mediaTitle(film)
    val opening = LocalTvOpening.current
    val primary = when {
        resume != null -> "شاهد م${resume.season} ح${resume.episode}"
        film.series -> "الحلقات"
        else -> "مشاهدة"
    }
    val labels = listOf(primary, if (saved) "إزالة من قائمتي" else "إضافة إلى قائمتي", "التفاصيل", "التالي")
    Box(modifier.fillMaxWidth().height(height).clickable(
        interactionSource = remember { MutableInteractionSource() }, indication = null,
        onClickLabel = "${labels[selection]} $title", onClick = select)) {
        Column(Modifier.align(Alignment.BottomStart).padding(start = TvMetrics.HomeStart, bottom = 52.mx)
            .fillMaxWidth(.47f), verticalArrangement = Arrangement.spacedBy(12.mx)) {
            var loaded by remember(brand.logo) { mutableStateOf(false) }
            Box(Modifier.fillMaxWidth().height(height * .205f), contentAlignment = Alignment.BottomStart) {
                if (!loaded) Text(title, color = Color.White, fontFamily = TvTypeface, fontWeight = FontWeight.Bold,
                    fontSize = 64.ms, lineHeight = 78.ms, maxLines = 2, overflow = TextOverflow.Ellipsis)
                if (brand.logo.isNotBlank()) key(brand.logo) {
                    AsyncImage(brand.logo, title, Modifier.fillMaxHeight().fillMaxWidth(.86f),
                        alignment = Alignment.BottomStart, contentScale = ContentScale.Fit,
                        onSuccess = { loaded = true }, onError = { loaded = false })
                }
            }
            Row(horizontalArrangement = Arrangement.spacedBy(14.mx), verticalAlignment = Alignment.CenterVertically) {
                val rating = if (film.imdbRating.isNotBlank()) "IMDb ${film.imdbRating}"
                    else film.rating.takeIf { (it.toFloatOrNull() ?: 0f) > 0f }?.let { "★ $it" }.orEmpty()
                TvTitleFacts(listOf(if (film.series) "مسلسل" else "فيلم", film.year, formatContentDuration(film.duration)), rating)
            }
            if (film.description.isNotBlank()) TvSynopsis(film.description)
            Row(Modifier.padding(top = 10.mx), horizontalArrangement = Arrangement.spacedBy(20.mx), verticalAlignment = Alignment.CenterVertically) {
                val icons = listOf(Icons.Rounded.PlayArrow, if (saved) Icons.Rounded.Check else Icons.Rounded.Add,
                    Icons.Rounded.Info, if (LocalLayoutDirection.current == LayoutDirection.Rtl) Icons.Rounded.KeyboardArrowLeft else Icons.Rounded.KeyboardArrowRight)
                icons.take(if (count > 1) 4 else 3).forEachIndexed { i, icon ->
                    val selected = focused && selection == i
                    val fg = if (selected) Color.Black else Color.White
                    Row(Modifier.height(TvControlHeight).widthIn(min = if (i == 0) 244.mx else TvControlHeight)
                        .tvControlSurface(selected)
                        .padding(horizontal = if (i == 0) 32.mx else 0.dp), horizontalArrangement = Arrangement.Center,
                        verticalAlignment = Alignment.CenterVertically) {
                        val landing = if (i == 0 && opening != null) Modifier
                            .onGloballyPositioned { layout ->
                                opening.watchCenter = layout.positionInRoot() +
                                    Offset(layout.size.width / 2f, layout.size.height / 2f)
                            }.graphicsLayer { alpha = opening.iconAlpha } else Modifier
                        Icon(icon, labels[i], Modifier.size(40.mx).then(landing), tint = fg)
                        if (i == 0) Text(primary, Modifier.padding(start = 10.mx), color = fg, fontFamily = TvTypeface,
                            fontWeight = FontWeight.SemiBold, fontSize = 29.ms, maxLines = 1)
                    }
                }
            }
        }
        if (count > 1) Row(Modifier.align(Alignment.BottomCenter).padding(bottom = 16.mx),
            horizontalArrangement = Arrangement.spacedBy(10.mx)) {
            repeat(count) { dot ->
                val on = dot == index
                val width by animateDpAsState(if (on) 30.mx else 9.mx, tween(180), label = "Hero dot")
                Box(Modifier.size(width, 9.mx).clip(CircleShape).background(Color.White.copy(alpha = if (on) 1f else .48f)))
            }
        }
    }
}

/**
 * Use available provider ratings for the movie and series mix.
 */
private fun featuredFilms(shelves: List<Shelf>): List<Film> {
    return mixTvHero(tvHeroCandidates(shelves))
}


/**
 * Wide artwork fills the screen. Artwork that is not wide (a poster) is shown whole at the full height of the
 * screen, centred, with a dimmed enlarged copy filling the sides, so nothing is cropped away or stretched.
 */
@Composable
private fun HeroArt(request: ImageRequest) {
    var ratio by remember(request) { mutableFloatStateOf(0f) }
    val framed = ratio in 0.1f..1.05f
    Box(Modifier.fillMaxSize().then(if (ratio > 0) Modifier.testTag("tv.hero.artwork") else Modifier)
        .then(if (framed) Modifier.background(Ink) else Modifier)) {
        // The dimmed side fill only needs the small, already cached decode.
        if (framed) AsyncImage(request, null, Modifier.fillMaxSize().graphicsLayer { alpha = .30f }, contentScale = ContentScale.Crop)
        // A poster is shown at the full screen height, so it is decoded at a larger size than a wide backdrop.
        val sharp = remember(request, framed) {
            if (framed) request.newBuilder().size(1080, 1620).scale(coil.size.Scale.FIT).build() else request
        }
        AsyncImage(sharp, null,
            if (framed) Modifier.align(Alignment.Center).fillMaxHeight().aspectRatio(ratio)
            else Modifier.fillMaxSize(),
            contentScale = if (framed) ContentScale.Fit else ContentScale.Crop,
            onSuccess = { state ->
                val art = state.result.drawable
                ratio = art.intrinsicWidth.toFloat() / art.intrinsicHeight.coerceAtLeast(1)
            })
    }
}

@Composable
fun HeroBackdrop(film: Film?, modifier: Modifier = Modifier, sideScrim: Boolean = true, fadeFrom: Float = .45f) {
    val context = LocalContext.current
    val rtl = LocalLayoutDirection.current == LayoutDirection.Rtl
    Box(modifier) {
        Crossfade(targetState = film?.heroArt().orEmpty(), modifier = Modifier.fillMaxSize(), animationSpec = tween(600), label = "Hero artwork") { url ->
            if (url.isNotBlank()) HeroArt(remember(context, url) { heroRequest(context, url) })
        }
        // One cached draw pass for both scrims: a shade on the text side and a fade into the page below.
        Box(Modifier.fillMaxSize().drawWithCache {
            val edge = Color.Black.copy(alpha = .78f)
            val side = Brush.horizontalGradient(
                if (rtl) listOf(Color.Transparent, Color.Black.copy(alpha = .15f), edge)
                else listOf(edge, Color.Black.copy(alpha = .15f), Color.Transparent))
            val shade = if (sideScrim) 1f else 0f
            val tint = AccentDeep.copy(alpha = .55f).compositeOver(Ink.copy(alpha = .85f))
            val bottom = Brush.verticalGradient(0f to Color.Transparent, fadeFrom to Color.Transparent,
                (fadeFrom + .35f).coerceAtMost(.95f) to tint, 1f to Ink)
            onDrawBehind { if (shade > 0f) drawRect(side); drawRect(bottom) }
        })
    }
}


/** Grey placeholder blocks shown instead of a loading message. */
@Composable
private fun skeletonColor(): Color {
    val pulse by rememberInfiniteTransition(label = "Skeleton").animateFloat(.07f, .17f,
        infiniteRepeatable(tween(900, easing = LinearEasing), RepeatMode.Reverse), label = "Skeleton alpha")
    return Color.White.copy(alpha = pulse)
}

@Composable
private fun HeroSkeleton(modifier: Modifier) {
    val block = skeletonColor()
    Column(modifier, verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Box(Modifier.width(220.dp).height(34.dp).clip(RoundedCornerShape(8.dp)).background(block))
        Box(Modifier.fillMaxWidth(.8f).height(12.dp).clip(RoundedCornerShape(6.dp)).background(block))
        Box(Modifier.fillMaxWidth(.7f).height(12.dp).clip(RoundedCornerShape(6.dp)).background(block))
        Box(Modifier.width(130.dp).height(40.dp).clip(CircleShape).background(block))
    }
}

@Composable
private fun ShelfSkeleton() {
    val block = skeletonColor()
    Row(Modifier.padding(horizontal = TvMetrics.EdgeInset, vertical = 16.dp), horizontalArrangement = Arrangement.spacedBy(TvMetrics.CardGap)) {
        repeat(4) { Box(Modifier.width(TvMetrics.ContinueWidth).aspectRatio(TvMetrics.LandscapeRatio)
            .clip(RoundedCornerShape(TvMetrics.CardRadius)).background(block)) }
    }
}

