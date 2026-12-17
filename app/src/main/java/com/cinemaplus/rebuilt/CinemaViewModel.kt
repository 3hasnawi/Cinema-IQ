package com.cinemaplus.rebuilt

import android.app.Application
import androidx.compose.runtime.*
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import com.cinemaplus.rebuilt.data.*
import kotlinx.coroutines.*
import kotlinx.coroutines.sync.withPermit
import com.cinemaplus.rebuilt.update.*

enum class Page(val label: String) { Home("الرئيسية"), Explore("استكشاف"), Movies("أفلام"), Series("مسلسلات"), Search("بحث"), Library("قائمتي"), Settings("الإعدادات") }
class CinemaViewModel(app: Application) : AndroidViewModel(app) {
    private val updates = UpdateRepository()
    var availableUpdate by mutableStateOf<UpdateManifest?>(null)
    var updateBusy by mutableStateOf(false)
    var updateProgress by mutableIntStateOf(0)
    var updateStatus by mutableStateOf<String?>(null)
    private var lastUpdateCheck = 0L
    private var downloadedUpdate: java.io.File? = null
    fun checkUpdates(manual: Boolean = false) {
        if (updateBusy) return
        val now = android.os.SystemClock.elapsedRealtime()
        if (!manual && lastUpdateCheck != 0L && now - lastUpdateCheck < 6 * 60 * 60 * 1000L) return
        lastUpdateCheck = now; updateBusy = true
        viewModelScope.launch {
            try {
                val latest = updates.latest()?.takeIf { it.versionCode > BuildConfig.VERSION_CODE }
                if (latest != null && latest.minSdk > android.os.Build.VERSION.SDK_INT) {
                    updateStatus = "التحديث الجديد غير متوافق مع إصدار أندرويد على جهازك."; return@launch
                }
                val previous = availableUpdate?.versionCode
                availableUpdate = latest
                updateStatus = if (latest == null) "لا يوجد تحديث أحدث منشور." else "يتوفر الإصدار ${latest.versionName}"
                if (latest != null && previous != latest.versionCode && !manual) {
                    android.widget.Toast.makeText(getApplication(), "يتوفر تحديث Cinema iQ؛ افتح الإعدادات للتحديث.", android.widget.Toast.LENGTH_LONG).show()
                }
            } catch (e: CancellationException) { throw e }
            catch (_: Exception) { if (manual) updateStatus = "تعذّر فحص التحديث. تحقق من الإنترنت وأعد المحاولة." }
            finally { updateBusy = false }
        }
    }
    fun downloadUpdate() {
        val update = availableUpdate ?: return
        if (updateBusy) return
        updateBusy = true; updateProgress = 0
        viewModelScope.launch {
            try {
                val file = downloadedUpdate?.takeIf { it.name == "Cinema-iQ-${update.versionCode}.apk" && it.exists() }
                    ?: updates.download(update, java.io.File(getApplication<Application>().cacheDir, "updates")) {
                        withContext(Dispatchers.Main) { updateProgress = it }
                    }
                UpdateInstaller.verify(getApplication(), file, update)
                downloadedUpdate = file; updateStatus = "التحديث جاهز. اسمح بالتثبيت إذا طُلب، ثم اضغط تثبيت التحديث."
                UpdateInstaller.install(getApplication(), file)
            } catch (e: CancellationException) { throw e }
            catch (e: Exception) { downloadedUpdate?.delete(); downloadedUpdate = null; updateStatus = NetworkErrors.message(e, "تعذّر تثبيت التحديث.") }
            finally { updateBusy = false }
        }
    }
    var profile by mutableStateOf(ProfileStore(app).active())
        private set
    fun refreshProfile() { profile = ProfileStore(getApplication()).active() }
    val library = Library(app, profile.id)
    private val account = SourceAccount(app)
    private val api = CinemanaApi { account.token() }
    private val subtitleResolver = CinemanaSubtitles()
    var signedIn by mutableStateOf(account.token() != null)
    var accountBusy by mutableStateOf(false)
    /** The account is shared by every profile, so a view model re-reads it when it becomes active again. */
    fun refreshAccount() { signedIn = account.token() != null; accountError = null }
    var accountError by mutableStateOf<String?>(null)
    fun login(username: String, password: String) {
        if(accountBusy) return
        accountBusy = true; accountError = null
        viewModelScope.launch {
            try { account.login(username, password); signedIn = true }
            catch(e: CancellationException) { throw e }
            catch(e: Exception) { accountError = NetworkErrors.message(e, "تعذّر تسجيل الدخول.") }
            finally { accountBusy = false }
        }
    }
    fun logout() {
        if(accountBusy) return
        accountBusy = true; accountError = null
        viewModelScope.launch {
            try { account.logout(); signedIn = false }
            catch(e: CancellationException) { throw e }
            catch(e: Exception) { accountError = NetworkErrors.message(e, "تعذّر تسجيل الخروج.") }
            finally { accountBusy = false }
        }
    }
    var page by mutableStateOf(Page.Home)
    var demo by mutableStateOf(false)
        private set
    var sourceChoice by mutableStateOf(library.sourceChoice)
        private set
    fun chooseSource(value: SourceChoice) {
        if (sourceChoice == value) return
        loadJob?.cancel()
        sourceChoice = value; library.sourceChoice = value; exploreMood = null
        pageNumber = 1; shelves = emptyList(); descriptions.clear()
        closeDetail(); stop(); reload()
    }
    /** Selected mood on the Explore page; null shows the mood grid. */
    var exploreMood by mutableStateOf<Mood?>(null)
        private set
    fun chooseMood(mood: Mood?) { exploreMood = mood }
    var shelves by mutableStateOf<List<Shelf>>(emptyList())
    var busy by mutableStateOf(false)
    var error by mutableStateOf<String?>(null)
    var detailsCredits by mutableStateOf<WorkCredits?>(null)
        private set
    var selected by mutableStateOf<Film?>(null)
    var seasons by mutableStateOf<List<Season>>(emptyList())
    var seasonIndex by mutableIntStateOf(0)
    var detailBusy by mutableStateOf(false)
    var detailError by mutableStateOf<String?>(null)
    var playing by mutableStateOf<Film?>(null)
    var streams by mutableStateOf<List<Stream>>(emptyList())
    var playbackError by mutableStateOf<String?>(null)
    var playbackBusy by mutableStateOf(false)
    var query by mutableStateOf("")
    var pageNumber by mutableIntStateOf(1)
    var libraryRevision by mutableIntStateOf(0)
    var subtitleSize by mutableFloatStateOf(library.subtitleSize)
    var subtitleLanguage by mutableStateOf(library.subtitleLanguage)
    var subtitleBackground by mutableFloatStateOf(library.subtitleBackground)
    var autoNext by mutableStateOf(library.autoNext)
    fun chooseAutoNext(value: Boolean) { autoNext = value; library.autoNext = value }
    fun chooseSubtitleSize(value: Float) { subtitleSize = value; library.subtitleSize = value }
    fun chooseSubtitleLanguage(value: String) { subtitleLanguage = value; library.subtitleLanguage = value }
    fun chooseSubtitleBackground(value: Float) { subtitleBackground = value; library.subtitleBackground = value }
    var subtitleHeight by mutableFloatStateOf(library.subtitleHeight)
    fun chooseSubtitleHeight(value: Float) { subtitleHeight = value; library.subtitleHeight = value }
    var titleLanguage by mutableStateOf(library.titleLanguage)
    fun chooseTitleLanguage(value: TitleLanguage) { titleLanguage = value; library.titleLanguage = value }
    var quality by mutableStateOf(library.quality)
    var trailerMuted by mutableStateOf(library.trailerMutedFor(com.cinemaplus.rebuilt.ui.mobile.usesTelevisionInterface(app)))
    fun chooseTrailerMuted(value: Boolean) { trailerMuted = value; library.trailerMuted = value }
    var sceneFilter by mutableStateOf(library.sceneFilter)
    fun chooseSceneFilter(value: Boolean) { sceneFilter = value; library.sceneFilter = value }
    var trailerPreview by mutableStateOf(library.trailerPreview)
    fun chooseTrailerPreview(value: Boolean) { trailerPreview = value; library.trailerPreview = value }
    private val omdb = OmdbRatings(BuildConfig.OMDB_API_KEY, java.io.File(app.cacheDir, "omdb-ratings.json"))
    private val descriptions = HashMap<String, String>()
    private val introDb = IntroDb(java.io.File(app.cacheDir, "introdb-timings.json"))
    private val tmdb = TmdbMetadata(BuildConfig.TMDB_API_KEY, java.io.File(app.cacheDir, "tmdb-artwork.json"))
    /** True when a TMDB key is configured, so the attribution must be shown. */
    val artworkFromTmdb: Boolean get() = tmdb.enabled
    private val artwork = mutableStateMapOf<String, ArtworkMatch>()
    /** The film with TMDB artwork laid over the source's, when TMDB has a reliable match. Observable. */
    internal val artworkCount get() = artwork.size
    fun withArtwork(film: Film): Film {
        val match = artwork[film.id] ?: return film
        return film.copy(backdrop = match.backdrop.ifBlank { film.backdrop }, poster = match.poster.ifBlank { film.poster },
            description = film.description.ifBlank { match.overview }, rating = film.rating.ifBlank { match.rating },
            originalTitle = film.originalTitle.ifBlank { match.originalTitle }, genreIds = film.genreIds + match.genreIds, originalLanguage = film.originalLanguage.ifBlank { match.originalLanguage })
    }
    /** Looks the titles up in the background; failures leave the source data untouched. */
    fun enrich(films: List<Film>) {
        if (!tmdb.enabled) return
        viewModelScope.launch {
            // A few lookups at a time: sharp artwork arrives sooner without flooding the connection.
            val gate = kotlinx.coroutines.sync.Semaphore(4)
            films.filter { !(it.episode > 0 || it.id.startsWith("demo-") || it.id in artwork) }.map { film ->
                launch {
                    gate.withPermit {
                        if (film.id in artwork) return@withPermit
                        val match = try { tmdb.lookup(film) } catch (e: CancellationException) { throw e } catch (e: Exception) { null }
                        if (match != null) artwork[film.id] = match
                    }
                }
            }.forEach { it.join() }
        }
    }
    /** Description for an expanded card. List endpoints often omit it, so it is fetched once and cached. */
    suspend fun describe(film: Film): String {
        if (film.description.isNotBlank()) return film.description
        if (film.id.startsWith("demo-")) return ""
        descriptions[film.id]?.let { return it }
        val text = try { api.detail(film).description }
        catch (e: CancellationException) { throw e }
        catch (e: Exception) { "" }
        descriptions[film.id] = text
        return text
    }
    internal suspend fun tvArtwork(film: Film): TvHeroArt? {
        if (film.id.startsWith("demo-")) return null
        val parent = if (film.episode > 0 && film.seriesId.isNotBlank()) {
            Film(film.seriesId, film.title, series = true)
        } else film
        val id = parent.artworkIMDbId.ifBlank {
            try {
                api.detail(parent).let { it.artworkIMDbId.ifBlank { tmdb.imdbId(it) } }
            } catch (e: CancellationException) { throw e } catch (_: Exception) { "" }
        }
        return TvHeroCatalog.load(id, parent.series)
    }

    private val tvTrending = TvTrending(api, app.cacheDir)
    private val heroFailures = app.getSharedPreferences("tv-hero-unavailable", android.content.Context.MODE_PRIVATE)

    private fun recentlyUnavailable(id: String): Boolean {
        val last = heroFailures.getLong(id, 0L)
        return System.currentTimeMillis() - last in 0L..1_800_000L
    }
    private var trendSource by mutableStateOf<SourceChoice?>(null)
    private var trendTime = 0L
    private var trendJob: Job? = null
    private var picks by mutableStateOf<List<TvPick>>(emptyList())
    internal var loadingTrends by mutableStateOf(false)
        private set
    internal val awaitingHighlights get() = loadingTrends || trendSource != sourceChoice
    internal val tvHighlights: List<Film> get() =
        if (trendSource == sourceChoice) picks.map { it.film } else emptyList()

    internal fun hideUnavailableHighlight(id: String) {
        val failed = picks.firstOrNull { it.target.id == id } ?: return
        val edit = heroFailures.edit()
        heroFailures.all.keys.filterNot(::recentlyUnavailable).forEach { edit.remove(it) }
        edit.putLong(failed.film.id, System.currentTimeMillis()).apply()
        picks = picks.filterNot { it.target.id == id }
    }

    internal fun heroEpisode(film: Film) = picks.firstOrNull { it.film.id == film.id && film.series }?.target

    internal fun loadTvHighlights(pool: List<Film>) {
        val source = sourceChoice
        val elapsed = android.os.SystemClock.elapsedRealtime() - trendTime
        if (source == trendSource && (trendJob?.isActive == true || (picks.isNotEmpty() && elapsed < 1_800_000))) return
        trendJob?.cancel()
        trendSource = source
        picks = emptyList()
        loadingTrends = true
        trendJob = viewModelScope.launch {
            try {
                val candidates = listOf(false, true).map { series ->
                    async {
                        var searches = 0
                        tvTrending.chart(series).mapNotNull { entry ->
                            val local = pool.firstOrNull { source.accepts(it.id) && entry.matches(it) }
                            if (local != null && recentlyUnavailable(local.id)) return@mapNotNull null
                            if (local == null && ++searches > 10) null else entry to local
                        }.iterator()
                    }
                }.awaitAll()
                withTimeoutOrNull(45_000) {
                    while (picks.size < 8 && candidates.any { it.hasNext() }) {
                        val batch = candidates.filter { it.hasNext() }.map { cursor ->
                            async {
                                val (entry, local) = cursor.next()
                                tvTrending.pick(entry, local, source, quality) { seasons ->
                                    ContinueWatching.resume(seasons, library::isCompleted, library::progress)
                                }
                            }
                        }.awaitAll().filterNotNull()
                        ensureActive()
                        for (pick in batch) {
                            if (recentlyUnavailable(pick.film.id)) continue
                            if (picks.size == 8 || picks.any { it.film.id == pick.film.id ||
                                    it.film.artworkIMDbId == pick.film.artworkIMDbId }) continue
                            val other = candidates[if (pick.film.series) 0 else 1]
                            if (picks.count { it.film.series == pick.film.series } < 4 || !other.hasNext()) {
                                picks = picks + pick
                            }
                        }
                    }
                }
                trendTime = android.os.SystemClock.elapsedRealtime()
            } finally {
                if (isActive) loadingTrends = false
            }
        }
    }

    private val qualities = mutableMapOf<String, String>()
    /** Highest resolution the source actually offers for a movie; empty when unknown. Series have no single stream list. */
    suspend fun bestQuality(film: Film): String {
        if (film.series || film.id.startsWith("demo-")) return ""
        if (film.contentQuality.isNotBlank()) return film.contentQuality
        qualities[film.id]?.let { return it }
        val quality = try { availableQuality(api.streams(film.id)) }
        catch (e: CancellationException) { throw e }
        catch (e: Exception) { return "" }
        qualities[film.id] = quality
        return quality
    }
    private var loadJob: Job? = null
    private var detailJob: Job? = null
    private var playJob: Job? = null
    private var followedSeriesJob: Job? = null
    private var lastSeriesCheck = 0L
    /** A single background check covers startup, foreground return and catalog refresh. */
    fun refreshFollowedSeries(force: Boolean = false) {
        if (demo || followedSeriesJob?.isActive == true) return
        val now = android.os.SystemClock.elapsedRealtime()
        if (!force && lastSeriesCheck != 0L && now - lastSeriesCheck < 60_000L) return
        lastSeriesCheck = now
        followedSeriesJob = viewModelScope.launch {
            for (checkpoint in library.followedSeries()) {
                if (demo) break
                if (!sourceChoice.accepts(checkpoint.seriesId)) continue
                if (library.recent().any { it.seriesId == checkpoint.seriesId }) continue
                try {
                    val available = api.seasons(checkpoint.seriesId, fresh = true).map { season ->
                        season.copy(episodes = season.episodes.map {
                            it.copy(seriesId = checkpoint.seriesId, season = season.number)
                        })
                    }
                    val next = ContinueWatching.next(available, checkpoint.id) ?: continue
                    if (library.offerNewEpisode(checkpoint, next, playing)) libraryRevision++
                } catch (e: CancellationException) { throw e }
                catch (_: Exception) { /* Keep the checkpoint and retry on the next refresh. */ }
            }
        }
    }
    /** A page that was shown before; revisiting it is instant while the network refreshes it quietly. */
    private class CachedPage(val at: Long, val shelves: List<Shelf>)
    private val pageCache = HashMap<String, CachedPage>()
    private val pageFreshMillis = 2 * 60_000L
    private fun cacheKey(): String? =
        if (!demo && pageNumber == 1 && (page == Page.Home || page == Page.Explore)) "${page.name}|${sourceChoice.name}" else null
    private fun snapshotFile(key: String) =
        java.io.File(getApplication<Application>().cacheDir, "shelves-${key.replace('|', '-')}.json")
    /** Forces a network refresh, for the manual refresh button. */
    fun refresh() { pageCache.clear(); reload() }
    /** Mirrors continue watching to the Android TV home screen (no effect on phones). */
    fun syncWatchNext() { viewModelScope.launch(Dispatchers.IO) { WatchNext.sync(getApplication(), library) } }
    init { library.demo = false; reload() }
    private val pageHistory = mutableListOf<Page>()
    internal data class RelatedReturn(val movies: List<Film>, val focused: String)
    private data class DetailEntry(val film: Film, val row: RelatedReturn?)
    private val detailHistory = mutableListOf<DetailEntry>()
    internal var relatedReturn: RelatedReturn? = null
        private set

    internal fun openRelated(movie: Film, row: List<Film>) {
        openDetail(movie, RelatedReturn(row, movie.id))
    }

    internal suspend fun similarMovies(film: Film, genres: Set<String>, update: (List<Film>) -> Unit) {
        if (film.series || genres.isEmpty() || film.id.startsWith("demo-")) return
        val source = sourceChoice
        val chart = similarMovieChart(film, genres, tvTrending.chart(false))
        val pool = shelves.flatMap { it.films }.filter { source.accepts(it.id) && it.seriesId.isBlank() }
        val matches = chart.mapNotNull { entry -> tvHighlights.firstOrNull(entry::matches) }.toMutableList()
        if (matches.isNotEmpty()) update(matches.toList())
        val pending = chart.filter { entry -> matches.none(entry::matches) }
        withTimeoutOrNull(16_000) {
            for (batch in pending.take(8).chunked(2)) {
                val found = batch.map { entry ->
                    async { tvTrending.pick(entry, pool.firstOrNull(entry::matches), source, quality) { null }?.film }
                }.awaitAll().filterNotNull()
                ensureActive()
                if (sourceChoice != source || selected?.id != film.id) break
                matches += found
                if (found.isNotEmpty()) update(matches.toList())
                if (matches.size >= 8) break
            }
        }
    }
    fun navigate(to: Page) {
        if (to == page) return
        pageHistory.add(page)
        page = to; pageNumber = 1; closeDetail(); reload()
    }
    fun backPage() {
        navigateBack(pageHistory.removeLastOrNull() ?: Page.Home)
    }
    private fun navigateBack(to: Page) { page = to; pageNumber = 1; reload() }
    /** Back from a section: straight to Home, forgetting the pages visited on the way. */
    fun goHome() { pageHistory.clear(); if (page != Page.Home) { page = Page.Home; pageNumber = 1; closeDetail(); reload() } }
    fun search(text: String) { query = text.trim(); pageNumber = 1; reload() }

    var searchHistory by mutableStateOf(library.searchHistory)
    /** Type filter and sort order for search results and the saved list. */
    var librarySection by mutableStateOf(LibrarySection.Saved)
        private set
    fun chooseLibrarySection(section: LibrarySection) { librarySection = section }
    fun libraryItems(): List<Film> = if(librarySection == LibrarySection.Saved) library.favorites() else library.watched()
    var filter by mutableStateOf(FilmFilter())
    fun cycleKind() { filter = filter.nextKind() }
    fun cycleSort() { filter = filter.nextSort() }
    private fun rememberSearch(text: String) {
        val updated = SearchHistory.add(searchHistory, text)
        if (updated != searchHistory) { searchHistory = updated; library.searchHistory = updated }
    }
    fun forgetSearch(text: String) { searchHistory = SearchHistory.remove(searchHistory, text); library.searchHistory = searchHistory }
    fun clearSearchHistory() { searchHistory = emptyList(); library.searchHistory = emptyList() }
    fun changeDemo(value: Boolean) { demo = value; library.demo = value; closeDetail(); stop(); reload() }
    fun reload(append: Boolean = false) {
        if (!append) refreshFollowedSeries(force = true)
        loadJob?.cancel()
        if (page == Page.Settings) { busy = false; error = null; return }
        loadJob = viewModelScope.launch {
            error = null
            val key = if (append) null else cacheKey()
            // Stale-while-revalidate: show what we have at once, then refresh it unless it is still fresh.
            val cached = key?.let { pageCache[it] ?: withContext(Dispatchers.IO) {
                ShelfSnapshot.read(snapshotFile(it))?.takeIf { l -> l.isNotEmpty() }
            }?.let { saved -> CachedPage(0L, saved).also { entry -> pageCache[it] = entry } } }
            if (cached != null) {
                shelves = cached.shelves; busy = false
                if (android.os.SystemClock.elapsedRealtime() - cached.at < pageFreshMillis && cached.at != 0L) return@launch
            } else {
                busy = true
                if (!append) shelves = emptyList()
            }
            try {
                val data = when {
                    page == Page.Library -> listOf(Shelf("saved", "المحفوظة على هذا الجهاز", library.favorites()))
                    demo -> when (page) {
                        Page.Home -> Demo.shelves
                        Page.Movies -> listOf(Shelf("movies", "أفلام", Demo.films.filterNot { it.series }))
                        Page.Series -> listOf(Shelf("series", "مسلسلات", Demo.films.filter { it.series }))
                        Page.Explore -> listOf(Shelf("genre-m-demo", "أكشن", Demo.films.filterNot { it.series }),
                            Shelf("genre-s-demo", "دراما", Demo.films.filter { it.series }))
                        else -> listOf(Shelf("search", "نتائج البحث", Demo.films.filter { it.title.contains(query) }))
                    }
                    page == Page.Explore -> exploreCatalog()
                    page == Page.Home -> combinedSources(listOf(false, true), 1) { api.home() }
                    page == Page.Search -> {
                        if (query.isBlank()) emptyList() else searchCatalog(query, pageNumber)
                    }
                    // Movies and Series are grouped by genre; fall back to the flat catalog if categories are unavailable.
                    (page == Page.Movies || page == Page.Series) && pageNumber == 1 ->
                        combinedSources(listOf(page == Page.Series), pageNumber) {
                            try { api.genreShelves(page == Page.Series).takeIf { it.isNotEmpty() }
                                ?: listOf(Shelf("catalog", page.label, api.catalog(page == Page.Series, "", pageNumber))) }
                            catch (e: CancellationException) { throw e }
                            catch (e: Exception) { listOf(Shelf("catalog", page.label, api.catalog(page == Page.Series, "", pageNumber))) }
                        }
                    else -> combinedSources(listOf(page == Page.Series), pageNumber) {
                        listOf(Shelf("catalog", page.label, api.catalog(page == Page.Series, "", pageNumber)))
                    }
                }
                shelves = if(append) (shelves.map { old ->
                    old.copy(films = (old.films + data.firstOrNull { it.id == old.id }?.films.orEmpty()).distinctBy { it.id })
                } + data.filter { next -> shelves.none { it.id == next.id } }) else data
                if (page == Page.Search && !append && data.any { it.films.isNotEmpty() }) rememberSearch(query)
                if (key != null && error == null && data.any { it.films.isNotEmpty() }) {
                    pageCache[key] = CachedPage(android.os.SystemClock.elapsedRealtime(), data)
                    launch(Dispatchers.IO) { runCatching { snapshotFile(key).writeText(ShelfSnapshot.encode(data)) } }
                }
            } catch (e: CancellationException) { throw e }
            catch (e: Exception) { error = NetworkErrors.message(e, "تعذّر تحميل المحتوى. تحقق من الشبكة المحلية.") }
            finally { if(currentCoroutineContext().isActive) busy = false }
        }
    }
    /** Category shelves for mood browsing. Only the Cinemana source exposes categories. */
    private suspend fun exploreCatalog(): List<Shelf> {
        if(sourceChoice == SourceChoice.DAWWIRLI) return api.dawwirliSections(false) + api.dawwirliSections(true)
        if (sourceChoice == SourceChoice.VODU)
            throw IllegalStateException("الاستكشاف يعتمد على تصنيفات سينمانا. اختر سينمانا من الإعدادات > المصادر.")
        return coroutineScope {
            val movies = async { api.genreShelves(false, 20) }
            val series = async { api.genreShelves(true, 20) }
            movies.await() + series.await()
        }
    }
    /** Source failures remain visible while another source can still supply content. */
    private suspend fun combinedSources(kinds: List<Boolean>, number: Int, search: String = "",
        original: suspend () -> List<Shelf>): List<Shelf> = supervisorScope {
        val requests = sourceChoice.requests(original, kinds.map { series ->
            suspend { listOf(Shelf("vodu-${if (series) "series" else "movies"}",
                if (series) "VODU · مسلسلات" else "VODU · أفلام", api.voduCatalog(series, search, number))) }
        }, if(page == Page.Home) listOf(suspend { api.dawwirliHome() }) else kinds.map { series -> suspend {
            listOf(Shelf("daw-${if(series) "series" else "movies"}", if(series) "دورلي · مسلسلات" else "دورلي · أفلام", api.dawwirliCatalog(series,search,number)))
        } })
        val results = progressiveSources(requests) { ready ->
            val available = ready.filter { it.films.isNotEmpty() }
            shelves = shelves.map { old ->
                old.copy(films = (old.films + available.firstOrNull { it.id == old.id }?.films.orEmpty()).distinctBy { it.id })
            } + available.filter { next -> shelves.none { it.id == next.id } }
        }
        if (results.all { it.isFailure }) throw results.first().exceptionOrNull()!!
        if (results.any { it.isFailure }) error = "تعذّر تحميل أحد المصادر. تظهر النتائج المتاحة؛ يمكنك إعادة المحاولة."
        results.flatMap { it.getOrDefault(emptyList()) }.filter { it.films.isNotEmpty() }
    }
    private suspend fun searchCatalog(text: String, number: Int): List<Shelf> = supervisorScope {
        combinedSources(listOf(false, true), number, text) {
        // Keep successful movie results even if the series endpoint fails, and vice versa.
        val results = listOf(false, true).map { series -> async {
            try { Result.success(api.catalog(series, text, number)) }
            catch (e: CancellationException) { throw e }
            catch (e: Exception) { Result.failure<List<Film>>(e) }
        } }.awaitAll()
        if (results.all { it.isFailure }) throw results.first().exceptionOrNull()!!
        if (results.any { it.isFailure }) error = "تعذّر تحميل بعض النتائج. يمكنك إعادة المحاولة."
        listOf(Shelf("search-movies", "الأفلام", results[0].getOrDefault(emptyList()).distinctBy { it.id }),
            Shelf("search-series", "المسلسلات", results[1].getOrDefault(emptyList()).distinctBy { it.id }))
        }
    }
    fun more() { if(!busy) { pageNumber++; reload(true) } }
    fun open(film: Film) = openDetail(film, null)

    private fun openDetail(film: Film, row: RelatedReturn?) {
        relatedReturn = null
        enrich(listOf(film))
        selected?.takeIf { it.id != film.id }?.let { detailHistory.add(DetailEntry(it, row)) }
        detailJob?.cancel(); detailsCredits = null; selected = film; seasons = emptyList(); seasonIndex = 0; detailError = null
        detailJob = viewModelScope.launch {
            detailBusy = true
            try {
                if (film.id.startsWith("demo-")) { if(film.series) seasons = Demo.seasons(film) }
                else {
                    val detail = api.detail(film)
                    selected = if (detail.artworkIMDbId.isBlank() && detail.id == film.id && detail.series == film.series)
                        detail.copy(artworkIMDbId = film.artworkIMDbId) else detail
                    if (selected?.series == false && selected?.contentQuality.isNullOrBlank()) {
                        try {
                            val quality = availableQuality(api.streams(film.id))
                            selected = selected?.copy(contentQuality = quality)
                        } catch (e: CancellationException) { throw e }
                        catch (_: Exception) { /* Missing stream metadata must not block details. */ }
                    }
                    if (selected?.series == true) seasons = api.seasons(film.id)
                    selected?.takeIf { omdb.enabled }?.let { title ->
                        try {
                            val score = omdb.rating(tmdb.imdbId(title))
                            if(score.isNotBlank() && selected?.id == title.id) selected = selected?.copy(imdbRating = score)
                        } catch(e: CancellationException) { throw e }
                        catch(_: Exception) { /* Ratings must not block source details or playback. */ }
                    }
                }
            } catch (e: CancellationException) { throw e }
            catch (e: Exception) { detailError = NetworkErrors.message(e, "تعذّر تحميل التفاصيل") }
            finally { detailBusy = false }
        }
    }
    suspend fun loadDetailsCredits() {
        val film = selected ?: return
        val credits = try { tmdb.credits(film) }
        catch(e: CancellationException) { throw e }
        catch(_: Exception) { null }
        if(selected?.id == film.id) detailsCredits = credits
    }

    /** Load the selected season on demand; stale requests cannot overwrite another details page. */
    suspend fun enrichSelectedSeason() {
        val show = selected?.takeIf { it.series } ?: return
        val source = seasons.getOrNull(seasonIndex) ?: return
        val metadata = try { tmdb.season(show, source.number) }
        catch(e: CancellationException) { throw e }
        catch(_: Exception) { null } ?: return
        if(selected?.id != show.id) return
        seasons = seasons.map { if(it.number == source.number) TmdbMetadata.mergeSeason(it, metadata) else it }
    }

    private val episodeCardCache = mutableMapOf<String, Film>()

    /** Fetch individual episode metadata without changing selection or playback state. */
    suspend fun episodeCardDetails(episode: Film): Film {
        episodeCardCache[episode.id]?.let { return it }
        if(episode.id.startsWith("demo-")) return episode
        val sourceDetails = try { api.detail(episode) }
        catch(e: CancellationException) { throw e }
        catch(_: Exception) { episode }
        var details = sourceDetails.copy(seriesId = episode.seriesId, season = episode.season, episode = episode.episode)
        val show = selected?.takeIf { it.id == episode.seriesId && it.series }
        if(omdb.enabled && show != null && details.imdbRating.isBlank()) {
            try {
                val score = omdb.rating(tmdb.imdbId(show), episode.season, episode.episode)
                if(score.isNotBlank()) details = details.copy(imdbRating = score)
            } catch(e: CancellationException) { throw e }
            catch(_: Exception) { /* Keep the source and TMDB metadata if OMDb is unavailable. */ }
        }
        return details.also {
            if(episodeCardCache.size >= 200) episodeCardCache.remove(episodeCardCache.keys.first())
            episodeCardCache[episode.id] = it
        }
    }

    fun closeDetail() { detailJob?.cancel(); selected = null; detailsCredits = null; detailHistory.clear(); relatedReturn = null }
    fun backDetail() {
        val previous = detailHistory.removeLastOrNull()
        selected = null
        if (previous == null) closeDetail() else {
            open(previous.film)
            relatedReturn = previous.row
        }
    }
    fun play(film: Film) {
        val showId = film.seriesId.ifBlank {
            if (seasons.any { season -> season.episodes.any { it.id == film.id } }) selected?.id.orEmpty()
            else if (DawwirliMapper.owns(film.id) && DawwirliMapper.key(film.id).type == "episode")
                "daw:series:${DawwirliMapper.key(film.id).parent}"
            else if (film.id.startsWith("vodu:") && film.id.count { it == ':' } == 2)
                "vodu:${VoduApi.parentId(film.id)}" else ""
        }
        val contextual = film.copy(seriesId = showId)
        library.beginWatching(contextual)
        playJob?.cancel(); playing = contextual; streams = emptyList(); playbackError = null
        if (showId.isNotBlank()) viewModelScope.launch {
            try {
                val loaded = api.seasons(showId).map { season -> season.copy(episodes = season.episodes.map {
                    it.copy(seriesId = showId, season = season.number)
                }) }
                if (playing?.seriesId == showId) seasons = loaded
            } catch (e: CancellationException) { throw e }
            catch (_: Exception) { /* Playback remains available if episode listing fails. */ }
        } else if (seasons.none { season -> season.episodes.any { it.id == film.id } }) seasons = emptyList()
        if (film.id.startsWith("demo-")) { playbackError = "هذا عمل توضيحي للواجهة. لتشغيل المحتوى الحقيقي، عطّل العرض التجريبي واتصل بالشبكة المحلية."; return }
        playJob = viewModelScope.launch {
            playbackBusy = true
            try {
                val sourceDetails = api.detail(contextual)
                val details = sourceDetails.copy(seriesId = showId, season = contextual.season, episode = contextual.episode,
                    markers = sourceDetails.markers.withFallback(contextual.markers))
                playing = if (VoduApi.owns(details.id) || DawwirliMapper.owns(details.id)) details else
                    details.copy(subtitles = subtitleResolver.resolve(details.subtitles))
                val renditions = api.streams(film.id)
                val failed = picks.firstOrNull { it.target.id == film.id }?.unavailable.orEmpty()
                streams = renditions.distinctBy { it.url }.sortedBy { it.resolution in failed }
                if (streams.isEmpty()) playbackError = "لم يُرجع المصدر رابط تشغيل صالحًا لهذا العمل."
                // Optional timings load after streams, with cancellation tied to this playback request.
                if(streams.isNotEmpty() && (details.markers.introEndMs == 0L || details.markers.creditsStartMs == 0L)) launch intro@{
                    try {
                        val episode = details.episode > 0 && details.season > 0 && showId.isNotBlank()
                        if(!episode && details.series) return@intro
                        val work = if(episode) selected?.takeIf { it.id == showId && it.series }
                            ?: api.detail(Film(showId, "", series = true)).copy(series = true) else details
                        val imdb = tmdb.imdbId(work)
                        val markers = introDb.lookup(imdb, details.season, details.episode, movie = !episode)
                        if(playing?.id == details.id) playing = playing?.let { it.copy(markers = it.markers.withFallback(markers)) }
                    } catch(e: CancellationException) { throw e }
                    catch(_: Exception) { /* Optional timing failure never stops playback. */ }
                }

            } catch (e: CancellationException) { throw e }
            catch (e: Exception) { playbackError = NetworkErrors.message(e, "تعذّر بدء التشغيل") }
            finally { playbackBusy = false }
        }
    }
    fun stop() { playJob?.cancel(); playing = null; streams = emptyList(); playbackBusy = false; syncWatchNext() }
    /** The episode a series' Play button starts, based on this profile's progress. */
    fun resumeEpisode(film: Film): Film? =
        ContinueWatching.resume(seasons, library::isCompleted, library::progress)?.copy(seriesId = film.id)
    /** Title whose continue-watching options dialog is open (long press on a card). */
    var recentOptions by mutableStateOf<Film?>(null)
        private set
    fun showRecentOptions(film: Film) { recentOptions = film }
    fun dismissRecentOptions() { recentOptions = null }
    fun removeRecent(film: Film) { library.removeFromContinueWatching(film); libraryRevision++; recentOptions = null; syncWatchNext() }
    /** Marks the title watched; for an episode the next one takes its place in the list. */
    fun markWatched(film: Film) { completePlayback(film); recentOptions = null }
    fun nextEpisode(): Film? = ContinueWatching.next(seasons, playing?.id.orEmpty())
    fun recordProgress(film: Film, position: Long, duration: Long) {
        library.saveProgress(film, position, duration)
        libraryRevision++
    }
    fun completePlayback(film: Film) {
        viewModelScope.launch {
            val current = playing?.takeIf { it.id == film.id } ?: film
            val episodeSeasons = if (current.seriesId.isNotBlank()) {
                try { api.seasons(current.seriesId).map { season -> season.copy(episodes = season.episodes.map {
                    it.copy(seriesId = current.seriesId, season = season.number)
                }) } }
                catch (e: CancellationException) { throw e }
                catch (_: Exception) { emptyList<Season>() }
            } else seasons.takeIf { list -> list.any { it.episodes.any { e -> e.id == current.id } } }.orEmpty()
            val next = ContinueWatching.next(episodeSeasons, current.id)
            val checkpoint = episodeSeasons.flatMap { it.episodes }.firstOrNull { it.id == current.id } ?: current
            library.complete(checkpoint, next, episodeSeasons.flatMap { it.episodes }.map { it.id }.toSet())
            libraryRevision++
        }.invokeOnCompletion { syncWatchNext() }
    }
    fun toggle(f: Film) { library.toggle(f); libraryRevision++; if(page == Page.Library) reload() }
    fun chooseQuality(q: String) { quality = q; library.quality = q }
}
