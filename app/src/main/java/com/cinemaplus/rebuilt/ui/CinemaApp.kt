package com.cinemaplus.rebuilt.ui

import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.foundation.Canvas
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.animation.core.tween
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.ui.*
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.focus.*
import androidx.compose.ui.input.key.*
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.*
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.PlatformTextStyle
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.*
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.*
import androidx.compose.ui.zIndex
import androidx.lifecycle.viewmodel.compose.viewModel
import com.cinemaplus.rebuilt.*
import com.cinemaplus.rebuilt.R
import com.cinemaplus.rebuilt.data.*
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.Job
import androidx.tv.material3.MaterialTheme as TvTheme

val Ink = Brand.Background
val Panel = Brand.Surface
val PanelHi = Brand.Raised
/** Marquee gold: primary buttons, focus rings, selection, progress and ratings. */
val Accent = Brand.Accent
val AccentLight = Brand.Highlight
/** Text and icons drawn on top of [Accent]. */
val OnAccent = Brand.OnAccent
/** Deep plum that tints the bottom of hero artwork. */
val AccentDeep = Brand.Background
val InputBorder = Brand.BorderStrong
val Signal = Brand.Danger
val Muted = Brand.TextTertiary
val Cairo = FontFamily(Font(R.font.cairo_regular, FontWeight.Normal), Font(R.font.cairo_semibold, FontWeight.SemiBold), Font(R.font.cairo_bold, FontWeight.Bold))

/** App shell: shows the profile picker when several profiles exist, then runs one view model per profile. */
internal val TvTypeface = FontFamily(
    Font(R.font.kufi_regular, FontWeight.Normal),
    Font(R.font.kufi_semibold, FontWeight.SemiBold),
    Font(R.font.kufi_bold, FontWeight.Bold)
)
internal val LocalCinemaTypeface = staticCompositionLocalOf { Cairo }

@Composable fun CinemaApp() {
    val context = LocalContext.current
    val cloudUid = com.cinemaplus.rebuilt.cloud.CloudAccount.uid
    val store = remember(cloudUid) { ProfileStore(context) }
    com.cinemaplus.rebuilt.cloud.CloudProfilesEffect(cloudUid)
    val television = com.cinemaplus.rebuilt.ui.mobile.currentTelevisionInterface()
    DisposableEffect(television) {
        val activity = context as? android.app.Activity
        activity?.requestedOrientation = if (television) android.content.pm.ActivityInfo.SCREEN_ORIENTATION_LANDSCAPE
            else android.content.pm.ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED
        activity?.let {
            androidx.core.view.WindowCompat.getInsetsController(it.window, it.window.decorView).apply {
                if (television) hide(androidx.core.view.WindowInsetsCompat.Type.systemBars())
                else show(androidx.core.view.WindowInsetsCompat.Type.systemBars())
            }
        }
        onDispose { }
    }
    var activeId by rememberSaveable(cloudUid) { mutableStateOf(store.activeId) }
    var picking by rememberSaveable(cloudUid) { mutableStateOf(store.profiles().size > 1) }
    val cloudProfilesRevision = com.cinemaplus.rebuilt.cloud.CloudProfileSync.revision
    LaunchedEffect(cloudProfilesRevision, cloudUid) { activeId = store.activeId }
    // The shell owns startup so returning from playback does not replay the intro.
    var introDone by rememberSaveable { mutableStateOf(false) }
    if (!television && !introDone) {
        // Start the profile's data loading while the animation plays.
        if (!picking) viewModel<CinemaViewModel>(key = "profile-${cloudUid ?: "local"}-$activeId")
        AppIntro { introDone = true }
        return
    }
    val showingTvIntro = television && !introDone
    val opening = if (showingTvIntro) remember { TvOpening() } else null
    Box(Modifier.onPreviewKeyEvent { showingTvIntro && it.key != Key.Back }) {
        if (picking) {
            ProfilePicker(store) { chosen -> store.activeId = chosen.id; activeId = chosen.id; picking = false }
        } else {
            // A separate view model per profile keeps lists, history and settings from leaking between viewers.
            val vm: CinemaViewModel = viewModel(key = "profile-${cloudUid ?: "local"}-$activeId")
            com.cinemaplus.rebuilt.cloud.CloudLibraryEffect(cloudUid, vm)
            // Another profile may have signed the shared account in or out while this one was in the background.
            LaunchedEffect(vm, cloudProfilesRevision) { vm.refreshAccount(); vm.refreshProfile(); vm.syncWatchNext() }
            CompositionLocalProvider(LocalProfileSwitch provides { picking = true }, LocalTvOpening provides opening) {
                CinemaApp(vm, television, handleLaunchRequest = !showingTvIntro)
            }
        }
        if (opening != null) TvLightSignature(opening) { introDone = true }
    }
}

@Composable fun CinemaApp(vm: CinemaViewModel,
    television: Boolean = com.cinemaplus.rebuilt.ui.mobile.currentTelevisionInterface(),
    handleLaunchRequest: Boolean = true) {
    // A Watch Next card from the TV home screen opens straight into playback of that title.
    val launchContext = LocalContext.current
    val requested = if (handleLaunchRequest) LaunchRequest.pending else null
    LaunchedEffect(requested, vm) {
        if (requested != null) {
            val recent = vm.library.recent()
            val result = com.cinemaplus.rebuilt.data.WatchNextLaunchPolicy.resolve(
                requested.filmId, requested.profileId, vm.library.profileId, recent)
            when(result) {
                is com.cinemaplus.rebuilt.data.WatchNextLaunchPolicy.Result.Play -> vm.play(result.film)
                com.cinemaplus.rebuilt.data.WatchNextLaunchPolicy.Result.WrongProfile ->
                    android.widget.Toast.makeText(launchContext, "هذا العمل يخص ملفاً شخصياً آخر. اختر ملفه لبدء المشاهدة.", android.widget.Toast.LENGTH_LONG).show()
                com.cinemaplus.rebuilt.data.WatchNextLaunchPolicy.Result.Missing ->
                    android.widget.Toast.makeText(launchContext, "لم يعد هذا العمل في متابعة المشاهدة. افتحه من البحث أو المكتبة.", android.widget.Toast.LENGTH_LONG).show()
            }
            // Refresh stale home cards without changing the selected profile or starting another title.
            vm.syncWatchNext()
            if(LaunchRequest.pending == requested) LaunchRequest.pending = null
        }
    }
    if (television) TvCinemaApp(vm)
    else com.cinemaplus.rebuilt.ui.mobile.MobileCinemaApp(vm)
}

/** Second Back on Home within this time closes the app. */
internal const val ExitWindowMillis = 2_500L

@OptIn(androidx.compose.ui.ExperimentalComposeUiApi::class)
@Composable private fun TvCinemaApp(vm: CinemaViewModel) {
    val lifecycleOwner = androidx.lifecycle.compose.LocalLifecycleOwner.current
    DisposableEffect(lifecycleOwner, vm) {
        val observer = androidx.lifecycle.LifecycleEventObserver { _, event ->
            if (event == androidx.lifecycle.Lifecycle.Event.ON_START) { vm.refreshFollowedSeries(); vm.checkUpdates() }
            if (event == androidx.lifecycle.Lifecycle.Event.ON_STOP) vm.syncWatchNext()
        }
        lifecycleOwner.lifecycle.addObserver(observer)
        onDispose { lifecycleOwner.lifecycle.removeObserver(observer) }
    }
    val context = LocalContext.current
    val browseState = rememberSaveableStateHolder()
    val tabBar = remember { TabBarState() }
    val railFocus = remember { FocusRequester() }
    // Focus moves into the page once after launch, when the first page has loaded.
    var pendingFocus by remember { mutableStateOf(true) }
    // Back inside a section goes to the rail, Back on the rail goes Home, and on Home two presses close the app.
    var exitArmedAt by remember { mutableLongStateOf(0L) }
    BackHandler(enabled = vm.playing == null && vm.selected == null) {
        val now = android.os.SystemClock.uptimeMillis()
        when {
            vm.page != Page.Home && !tabBar.hasFocus && runCatching { railFocus.requestFocus() }.getOrDefault(false) -> Unit
            vm.page != Page.Home -> { vm.goHome(); pendingFocus = true }
            now - exitArmedAt < ExitWindowMillis -> (context as? android.app.Activity)?.finish()
            else -> {
                exitArmedAt = now
                android.widget.Toast.makeText(context, "اضغط رجوع مرة أخرى للخروج", android.widget.Toast.LENGTH_SHORT).show()
            }
        }
    }
    val fonts = Typography().let { t -> t.copy(
        headlineLarge = t.headlineLarge.copy(fontFamily = TvTypeface, fontWeight = FontWeight.Bold),
        headlineMedium = t.headlineMedium.copy(fontFamily = TvTypeface, fontWeight = FontWeight.Bold),
        titleLarge = t.titleLarge.copy(fontFamily = TvTypeface, fontWeight = FontWeight.Bold),
        bodyLarge = t.bodyLarge.copy(fontFamily = TvTypeface), bodyMedium = t.bodyMedium.copy(fontFamily = TvTypeface),
        labelLarge = t.labelLarge.copy(fontFamily = TvTypeface, fontWeight = FontWeight.SemiBold)) }
    CompositionLocalProvider(LocalCinemaTypeface provides TvTypeface, LocalFilmTitle provides { film -> vm.withArtwork(film).displayTitle(vm.titleLanguage) }, LocalLayoutDirection provides LayoutDirection.Rtl, LocalTrailerMuted provides vm.trailerMuted,
        LocalTrailerPreviewEnabled provides vm.trailerPreview) {
        MaterialTheme(colorScheme = darkColorScheme(primary = Accent, background = Ink, surface = Panel), typography = fonts) {
            TvTheme {
                Box(Modifier.fillMaxSize().background(Ink)) {
                    // Long press on a continue-watching card: remove it, or mark it watched.
                    vm.recentOptions?.let { film ->
                        TvRecentActionsDialog(mediaTitle(film),
                            onWatched = { vm.markWatched(film) },
                            onRemove = { vm.removeRecent(film) },
                            onDismiss = { vm.dismissRecentOptions() })
                    }

                    if (vm.playing != null) TvScaled { PlayerScreen(vm) }
                    else if (vm.selected != null) TvScaled { MovieDetailsScreen(vm) }
                    else browseState.SaveableStateProvider("browse") { TvScaled {
                        val contentFocus = remember(vm.page, vm.demo) { FocusRequester() }
                        // The page names where focus should land when it is entered from the rail (its first card).
                        val pageEntry = remember(vm.page, vm.demo) { TvPageEntry() }
                        val latestContentFocus by rememberUpdatedState(contentFocus)
                        val railReturn = remember(vm.page, vm.demo) { TvRailReturnScope() }
                        val railPress = remember { TvRailReturnPress() }
                        val returnScope = rememberCoroutineScope()
                        var returnJob by remember { mutableStateOf<Job?>(null) }
                        var pageHasFocus by remember { mutableStateOf(false) }
                        LaunchedEffect(vm.page, vm.demo) { returnJob?.cancel(); railPress.cancel() }
                        fun returnToPage() {
                            returnJob?.cancel()
                            val page = vm.page
                            val demo = vm.demo
                            returnJob = returnScope.launch {
                                repeat(30) {
                                    withFrameNanos { }
                                    if (vm.page != page || vm.demo != demo) return@launch
                                    val moved = railReturn.restore {
                                        runCatching { contentFocus.requestFocus() }.getOrDefault(false)
                                    }
                                    if (moved || pageHasFocus) return@launch
                                    // A removed/off-screen saved child falls back through the same prepared entry.
                                    if (pageEntry.enter?.invoke() == true) return@launch
                                    if (!vm.busy && pageEntry.target == null &&
                                        runCatching { contentFocus.requestFocus() }.getOrDefault(false)) return@launch
                                }
                            }
                        }
                        LaunchedEffect(pendingFocus, vm.busy, vm.page, pageEntry.target) {
                            if (!pendingFocus) return@LaunchedEffect
                            returnJob?.cancel()
                            withFrameNanos { }
                            if (!pendingFocus) return@LaunchedEffect
                            when (TvBrowseFocusPolicy.entry(pageEntry.target != null, vm.busy)) {
                                TvBrowseFocusPolicy.Entry.Explicit -> {
                                    if (pageEntry.enter?.invoke() == true) pendingFocus = false
                                }
                                TvBrowseFocusPolicy.Entry.EmptyPage -> {
                                    pendingFocus = false
                                    returnToPage()
                                }
                                TvBrowseFocusPolicy.Entry.Wait -> Unit
                            }
                        }
                        // When a select press removes the focused item (a settings card, a section tab), the system drops
                        // focus onto the rail. That is not the user's choice: send it back into the page.
                        var lastSelectKey by remember { mutableLongStateOf(0L) }
                        LaunchedEffect(tabBar.hasFocus) {
                            if (tabBar.hasFocus && !pendingFocus && System.currentTimeMillis() - lastSelectKey < 600) {
                                delay(60)
                                if (!pendingFocus && tabBar.hasFocus) returnToPage()
                            }
                        }
                        CompositionLocalProvider(LocalTabBarState provides tabBar, LocalPageEntry provides pageEntry,
                            LocalTvRailReturnScope provides railReturn, LocalTvFreshEntry provides pendingFocus,
                            LocalTvEntryRequest provides { fresh -> pendingFocus = fresh },
                            LocalTvHomeRailEntry provides { runCatching { railFocus.requestFocus() }; Unit }) {
                            Box(Modifier.fillMaxSize().onPreviewKeyEvent { event ->
                                val key = event.nativeKeyEvent.keyCode
                                val routed = railPress.route(key == android.view.KeyEvent.KEYCODE_DPAD_LEFT,
                                    event.type == androidx.compose.ui.input.key.KeyEventType.KeyDown,
                                    event.nativeKeyEvent.repeatCount, tabBar.hasFocus)
                                if (routed.consumed) {
                                    if (routed.restore) {
                                        pendingFocus = pageEntry.target == null && vm.busy
                                        if (!pendingFocus) returnToPage()
                                    }
                                    return@onPreviewKeyEvent true
                                }
                                if (event.type == androidx.compose.ui.input.key.KeyEventType.KeyDown && key in listOf(
                                        android.view.KeyEvent.KEYCODE_DPAD_UP, android.view.KeyEvent.KEYCODE_DPAD_DOWN,
                                        android.view.KeyEvent.KEYCODE_DPAD_RIGHT)) pendingFocus = false
                                if (event.type == androidx.compose.ui.input.key.KeyEventType.KeyDown && (key == android.view.KeyEvent.KEYCODE_DPAD_CENTER
                                        || key == android.view.KeyEvent.KEYCODE_ENTER || key == android.view.KeyEvent.KEYCODE_NUMPAD_ENTER))
                                    lastSelectKey = System.currentTimeMillis()
                                false
                            }) {
                                // The page leaves room for the collapsed rail on the right; the rail widens over it.
                                // Home runs under the rail (its artwork reaches the screen edge behind the icons).
                                key(vm.page, vm.demo) {
                                    Box(Modifier.fillMaxSize().padding(start = if (vm.page == Page.Home) 0.dp else TvMetrics.RailCollapsed)
                                        .onFocusChanged { pageHasFocus = it.hasFocus }
                                        .tvRailFocusReturn(contentFocus, fallback = { pageEntry.target.takeIf { pendingFocus } }, deferDefault = pendingFocus).focusGroup()) {
                                        if (vm.page == Page.Settings) SettingsScreen(vm)
                                        else BrowseScreen(vm)
                                    }
                                }
                                // Alpha is read in the layer block, so the dimming animates without recomposing the page.
                                // With the rail open the page dims behind a scrim that is darkest on the rail side.
                                val scrim = animateFloatAsState(if (tabBar.hasFocus) 1f else 0f, tween(220), label = "Rail scrim")
                                Box(Modifier.fillMaxSize().graphicsLayer { alpha = scrim.value }.background(Brush.horizontalGradient(
                                    0f to Color(0x660C0F14), .40f to Color(0x8C0C0F14), .74f to Color(0xE60C0F14), 1f to Color(0xF50C0F14))))
                                if (tabBar.hasFocus) RailHints(Modifier.align(Alignment.BottomEnd).padding(bottom = 48.mx, end = 58.mx))
                                SideRail(vm, railFocus, Modifier.align(Alignment.TopStart)) { pendingFocus = true }
                            }
                        }
                    } }
                }
            }
        }
    }
}

@Composable fun Label(text: String, size: Int = 14, color: Color = Color.White, bold: Boolean = false, modifier: Modifier = Modifier, lines: Int = Int.MAX_VALUE) {
    Text(text, modifier, color = color, fontSize = size.sp, lineHeight = (size * 1.4).sp, fontFamily = LocalCinemaTypeface.current,
        style = TextStyle(platformStyle = PlatformTextStyle(includeFontPadding = false)),
        fontWeight = if (bold) FontWeight.Bold else FontWeight.Normal, maxLines = lines, overflow = TextOverflow.Ellipsis)
}

@Composable fun Action(text: String, primary: Boolean = false, modifier: Modifier = Modifier, onClick: () -> Unit) {
    TvActionButton(text, primary, modifier, onClick = onClick)
}

/** Entry has a preparation step: lazy first cards may not be composed until their list is reset. */
internal class TvPageEntry {
    var target: FocusRequester? by mutableStateOf(null)
    var enter: (suspend () -> Boolean)? = null
    var owner: Any? = null
}
internal val LocalPageEntry = androidx.compose.runtime.staticCompositionLocalOf { TvPageEntry() }
internal val LocalTvFreshEntry = androidx.compose.runtime.staticCompositionLocalOf { false }
internal val LocalTvEntryRequest = androidx.compose.runtime.staticCompositionLocalOf<(Boolean) -> Unit> { {} }

@Composable internal fun RegisterPageEntry(target: FocusRequester?, prepare: suspend () -> Unit = {}) {
    val slot = LocalPageEntry.current
    val owner = remember { Any() }
    val latestTarget by rememberUpdatedState(target)
    val latestPrepare by rememberUpdatedState(prepare)
    SideEffect {
        slot.owner = owner
        slot.enter = if (target == null) null else ({ latestPrepare(); awaitTvFocus { latestTarget } })
        slot.target = target
    }
    DisposableEffect(slot, owner) { onDispose {
        if (slot.owner === owner) { slot.target = null; slot.enter = null; slot.owner = null }
    } }
}

// ───────────────────────── Side rail ─────────────────────────

/**
 * Section rail (02-menu-open.png). Collapsed it is a 112 px column of icons on the right edge, with no panel behind
 * them, and the current section in an accent square. When focus enters it widens to 460 px over the page (the page never reflows)
 * with the profile, labelled rows and the remote hints; the focused row is a white pill.
 */
@OptIn(androidx.compose.ui.ExperimentalComposeUiApi::class)
@Composable private fun SideRail(vm: CinemaViewModel, railFocus: FocusRequester, modifier: Modifier = Modifier, onNavigated: () -> Unit) {
    val bar = LocalTabBarState.current
    val expanded = bar.hasFocus
    val width by animateDpAsState(if (expanded) TvMetrics.RailExpanded else TvMetrics.RailCollapsed,
        tween(220, easing = CubicBezierEasing(.2f, 0f, 0f, 1f)), label = "Rail width")
    // Explore (moods) is kept although the mockup leaves it out: the brief forbids dropping existing features.
    val items = listOf(Page.Search, Page.Home, Page.Movies, Page.Series, Page.Explore, Page.Library)
    val switchProfile = LocalProfileSwitch.current
    // Collapsed, the rail is only its icons over the page (no panel, no edge line); open, the page's scrim is behind it.
    Box(modifier.fillMaxHeight().width(width)) {
        Column(Modifier.fillMaxSize()
            .onFocusChanged { bar.hasFocus = it.hasFocus }
            // Entering the rail from the page lands on the current section, not on whichever item the search meets first.
            .focusProperties { enter = { railFocus } }.focusGroup()
            .padding(top = 48.mx, bottom = 48.mx, start = if (expanded) 40.mx else 0.dp, end = if (expanded) 32.mx else 0.dp),
            horizontalAlignment = if (expanded) Alignment.Start else Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(if (expanded) 10.mx else 12.mx)) {
            RailProfile(vm.profile, expanded) { switchProfile() }
            items.forEach { page ->
                RailItem(page, vm.page == page, expanded, if (page == vm.page) Modifier.focusRequester(railFocus) else Modifier) {
                    vm.navigate(page); onNavigated()
                }
            }
            com.cinemaplus.rebuilt.ui.iptv.IptvRailEntry(expanded)
            Spacer(Modifier.weight(1f))
            if (expanded) Box(Modifier.fillMaxWidth().padding(vertical = 8.mx).height(1.dp).background(Brand.Divider))
            RailItem(Page.Settings, vm.page == Page.Settings, expanded,
                if (vm.page == Page.Settings) Modifier.focusRequester(railFocus) else Modifier, height = 64.mx) {
                vm.navigate(Page.Settings); onNavigated()
            }
        }
    }
}

@Composable private fun RailProfile(profile: Profile, expanded: Boolean, onClick: () -> Unit) {
    var focused by remember { mutableStateOf(false) }
    Row(Modifier.padding(bottom = if (expanded) 36.mx else 28.mx).clip(RoundedCornerShape(16.mx))
        .background(if (focused) Color.White else Color.Transparent)
        .onFocusChanged { focused = it.isFocused }.clickable(onClick = onClick)
        .semantics { contentDescription = "الملف الشخصي: ${profile.name}" }
        .padding(if (expanded) 6.mx else 0.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(18.mx)) {
        val size = if (expanded) 64.mx else 56.mx
        Box(Modifier.size(size).clip(CircleShape).background(Brand.BorderStrong)) { ProfileAvatar(profile, Modifier.fillMaxSize()) }
        if (expanded) Column {
            Label(profile.name, 14, if (focused) Brand.Background else Color.White, true, lines = 1)
            Label("تبديل الملف الشخصي", 10, if (focused) Brand.OnPrimary else Brand.TextTertiary, lines = 1)
        }
    }
}

@Composable private fun RailItem(page: Page, selected: Boolean, expanded: Boolean, modifier: Modifier,
    height: Dp = 72.mx, onClick: () -> Unit) {
    var focused by remember { mutableStateOf(false) }
    val scale by animateFloatAsState(if (focused && expanded) 1.03f else 1f, tween(140), label = "Rail focus")
    val fg = when {
        focused -> Brand.Background
        expanded -> if (selected) Color.White else Brand.TextTertiary
        else -> if (selected) Brand.OnAccent else Brand.TextTertiary
    }
    // One node tree for both states: the focused item must survive the rail widening when focus enters it,
    // otherwise its focus target is disposed, focus drops and the rail folds again (Back then seemed to do nothing).
    Box(modifier.then(if (expanded) Modifier.fillMaxWidth() else Modifier)) {
        // Expanded, the current section is marked by an accent bar on the outer edge and an accent icon.
        if (expanded && selected && !focused) Box(Modifier.align(Alignment.CenterStart).offset(x = (-12).mx).size(5.mx, 36.mx)
            .clip(CircleShape).background(Brand.Accent))
        Row(Modifier.then(if (expanded) Modifier.fillMaxWidth().height(height) else Modifier.size(64.mx))
            .graphicsLayer { scaleX = scale; scaleY = scale }
            .clip(RoundedCornerShape(16.mx))
            .background(when { focused -> Color.White; !expanded && selected -> Brand.Accent; else -> Color.Transparent })
            .onFocusChanged { focused = it.isFocused }.clickable(onClick = onClick)
            .semantics { contentDescription = page.label }.padding(horizontal = if (expanded) 20.mx else 0.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = if (expanded) Arrangement.spacedBy(20.mx) else Arrangement.Center) {
            RailGlyph(page, if (expanded && selected && !focused) Brand.Accent else fg, 30.mx)
            if (expanded) Label(page.label, if (height < 70.mx) 14 else 15, fg, focused || selected, lines = 1)
        }
    }
}

/** Remote hints shown while the rail is open, at the far side of the screen. */
@Composable private fun RailHints(modifier: Modifier) {
    @Composable fun hint(key: String, text: String) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.mx)) {
            Box(Modifier.border(1.dp, Brand.BorderStrong, RoundedCornerShape(8.mx)).padding(horizontal = 12.mx, vertical = 2.mx)) {
                Label(key, 12, Color.White, lines = 1)
            }
            Label(text, 12, Brand.TextTertiary, lines = 1)
        }
    }
    Row(modifier, horizontalArrangement = Arrangement.spacedBy(28.mx)) {
        hint("OK", "اختيار")
        hint("←", "إغلاق القائمة")
    }
}

/** Rail icons: the stock set where it fits, drawn glyphs for movies and series. */
@Composable internal fun RailGlyph(page: Page, tint: Color, iconSize: Dp = 22.dp) {
    val size = Modifier.size(iconSize)
    when (page) {
        Page.Search -> Icon(Icons.Rounded.Search, null, size, tint = tint)
        Page.Home -> Icon(Icons.Rounded.Home, null, size, tint = tint)
        Page.Library -> Icon(Icons.Rounded.Favorite, null, size, tint = tint)
        Page.Explore -> Icon(Icons.Rounded.Star, null, size, tint = tint)
        Page.Settings -> Icon(Icons.Rounded.Settings, null, size, tint = tint)
        // Film frame: a rounded frame with sprocket dots on both sides.
        Page.Movies -> Canvas(size) {
            val w = this.size.width
            drawRoundRect(tint, Offset(w * .10f, w * .16f), Size(w * .80f, w * .68f), CornerRadius(w * .10f), style = Stroke(w * .09f))
            for (i in 0..2) {
                val y = w * (.30f + i * .20f)
                drawCircle(tint, w * .035f, Offset(w * .22f, y)); drawCircle(tint, w * .035f, Offset(w * .78f, y))
            }
            drawLine(tint, Offset(w * .40f, w * .34f), Offset(w * .40f, w * .66f), w * .09f, StrokeCap.Round)
        }
        // Screen on a stand.
        Page.Series -> Canvas(size) {
            val w = this.size.width
            drawRoundRect(tint, Offset(w * .08f, w * .14f), Size(w * .84f, w * .56f), CornerRadius(w * .10f), style = Stroke(w * .09f))
            drawLine(tint, Offset(w * .32f, w * .86f), Offset(w * .68f, w * .86f), w * .09f, StrokeCap.Round)
            drawLine(tint, Offset(w * .50f, w * .72f), Offset(w * .50f, w * .86f), w * .09f, StrokeCap.Round)
        }
    }
}

// ───────────────────────── Browse pages ─────────────────────────

@Composable private fun BrowseScreen(vm: CinemaViewModel) {
    when (vm.page) {
        Page.Home -> HomeScreen(vm)
        Page.Search -> SearchScreen(vm)
        Page.Explore -> if(vm.sourceChoice == com.cinemaplus.rebuilt.data.SourceChoice.DAWWIRLI) GenreScreen(vm) else ExploreScreen(vm)
        else -> CatalogScreen(vm)
    }
}

/** Movies and Series grouped by genre: one poster shelf per category under a large page title. */
@Composable private fun GenreScreen(vm: CinemaViewModel) {
    TvShelfPage(vm, vm.shelves, header = {
        Column(Modifier.padding(horizontal = TvMetrics.EdgeInset), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            PageHeader(vm.page.label, pageSubtitle(vm.page))
            if (vm.demo) Label("عرض تجريبي • الأعمال للتوضيح فقط", 13, Muted)
        }
    }, footer = {
        Column(Modifier.fillMaxWidth().padding(horizontal = TvMetrics.EdgeInset), horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(16.dp)) {
            if (vm.busy) CircularProgressIndicator(color = Accent)
            vm.error?.let { Message(it, "أعد المحاولة", { vm.reload() }, { vm.changeDemo(true) }) }
            if (!vm.busy && vm.error == null && vm.shelves.all { it.films.isEmpty() }) Label("لم يُرجع المصدر محتوى للعرض", 17, Muted)
        }
    })
}

/** Movies/Series (flat fallback) and Library: big page title over a poster grid. */
@Composable private fun CatalogScreen(vm: CinemaViewModel) {
    // Genre shelves when the source returned categories (or in demo mode); otherwise the flat grid.
    if ((vm.page == Page.Movies || vm.page == Page.Series) && (vm.demo || vm.shelves.any { it.id.startsWith("genre-") } || vm.busy && vm.shelves.isEmpty())) {
        GenreScreen(vm); return
    }
    val libraryFilms = remember(vm.libraryRevision, vm.librarySection) { vm.libraryItems() }
    val films = if(vm.page == Page.Library) vm.filter.apply(libraryFilms) else vm.shelves.flatMap { it.films }.distinctBy { it.id }
    val firstFocus = remember { FocusRequester() }
    val headerFocus = remember { FocusRequester() }
    val footerFocus = remember { FocusRequester() }
    val requestEntry = LocalTvEntryRequest.current
    // The grid names the page entry itself: its first card, or the card a title was opened from.
    Column(Modifier.fillMaxSize().padding(top = TvMetrics.TabBarSpace)) {
        PosterGrid(films, vm, firstRequester = firstFocus,
            headerRequester = headerFocus.takeIf { vm.page == Page.Library },
            footerRequester = footerFocus.takeIf { vm.error != null || (!vm.demo && vm.page in listOf(Page.Movies, Page.Series) && films.isNotEmpty()) },
            header = {
                Column(Modifier.padding(top = 8.dp, bottom = 12.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    PageHeader(vm.page.label, if (vm.page == Page.Library) vm.librarySection.description else pageSubtitle(vm.page))
                    if (vm.demo) Label("عرض تجريبي • الأعمال للتوضيح فقط", 13, Muted)
                    if (vm.page == Page.Library) {
                        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                            com.cinemaplus.rebuilt.data.LibrarySection.entries.forEach { section ->
                                Box(if (vm.librarySection == section) Modifier.focusRequester(headerFocus) else Modifier) {
                                    Action(section.label, primary = vm.librarySection == section) {
                                        vm.chooseLibrarySection(section); requestEntry(true)
                                    }
                                }
                            }
                        }
                        FilterBar(vm)
                    }
                }
            },
            footer = {
                Column(Modifier.fillMaxWidth().padding(vertical = 8.dp), horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(16.dp)) {
                    if (vm.busy) CircularProgressIndicator(color = Accent)
                    vm.error?.let { Message(it, "أعد المحاولة", { vm.reload() }, { vm.changeDemo(true) }) }
                    if (!vm.busy && vm.error == null && films.isEmpty()) Label(when (vm.page) {
                        Page.Library -> if(vm.librarySection == com.cinemaplus.rebuilt.data.LibrarySection.Watched) "لا توجد أعمال مكتملة في سجل المشاهدة بعد." else "قائمتك فارغة. أضف عملًا من صفحة التفاصيل."
                        else -> "لم يُرجع المصدر محتوى للعرض"
                    }, 17, Muted)
                    if (!vm.demo && vm.page in listOf(Page.Movies, Page.Series) && films.isNotEmpty())
                        Action(if (vm.busy) "جارٍ التحميل…" else "عرض المزيد") { if (!vm.busy) vm.more() }
                }
            })
    }
}

@Composable private fun SearchScreen(vm: CinemaViewModel) = TvSearchScreen(vm)

/** Type and sort buttons; each press cycles to the next value. */
@Composable private fun FilterBar(vm: CinemaViewModel) {
    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        Action("النوع: ${vm.filter.kind.label}") { vm.cycleKind() }
        Action("الترتيب: ${vm.filter.sort.label}") { vm.cycleSort() }
    }
}

@Composable fun Message(message: String, button: String, retry: () -> Unit, demo: (() -> Unit)? = null) {
    val requestEntry = LocalTvEntryRequest.current
    Column(Modifier.padding(32.dp).widthIn(max = 630.dp), horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(14.dp)) {
        Icon(Icons.Rounded.Warning, null, Modifier.size(36.dp), tint = Accent)
        Label("تعذّر الوصول إلى المحتوى", 24, bold = true)
        Label(message, 15, Muted)
        Row(horizontalArrangement = Arrangement.spacedBy(14.dp)) {
            Action(button, true) { retry(); requestEntry(true) }
            if (demo != null) Action("تجربة التصميم") { demo(); requestEntry(true) }
        }
    }
}

// ───────────────────────── Settings ─────────────────────────

@Composable private fun SettingsScreen(vm: CinemaViewModel) = TvSettingsScreen(vm)

/** Home uses both horizontal arrows for featured titles; Up returns to the section rail. */
internal val LocalTvHomeRailEntry = androidx.compose.runtime.staticCompositionLocalOf<(() -> Unit)?> { null }
