import SwiftUI
import CinemaCore

/// A full-screen featured backdrop cycles automatically or with the remote; down reveals the library shelves.
struct TVHomeView: View {
    var launching = false
    var openSidebar: (() -> Void)? = nil
    @State private var rankedSeasons: [String: [Season]] = [:]
    @AppStorage("tv.preview.automatic") private var autoPreview = true
    @AppStorage("tv.preview.muted") private var mutePreview = true
    @EnvironmentObject private var library: LibraryStore
    @AppStorage(SourcePreference.key) private var sourceName = SourcePreference.fallback.rawValue
    @State private var shelves: [Shelf] = []
    @State private var featured: [Media] = []
    @State private var loading = true
    @State private var error: String?
    @State private var heroIndex = 0
    @State private var loadedSource: String?
    @State private var loadID = UUID()
    @State private var belowFold = false
    @FocusState private var shelfFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var router: TVRouter
    @FocusState private var featuredFocus: Bool
    @State private var heroInfo: OMDbInfo?
    @State private var imdbPoster = ""
    @State private var imdbMatch = ""
    @State private var branding: TVBranding?
    @State private var brandID = ""
    @State private var resolvedPreview: TVPreviewSource?
    @State private var previewID = ""
    @State private var trailerWindow: TVTrailerRequest?
    @State private var stoppedID = ""
    @State private var category: Shelf?
    @State private var selection = TVSelection()

    @State private var heroTMDB: TMDBWork?
    @State private var heroInfoID = ""
    @State private var heroTMDBID = ""
    @State private var initialFocusAssigned = false
    @EnvironmentObject private var player: PlayerPresenter
    @Environment(\.scenePhase) private var phase
    @State private var manualRevision = 0
    let showcaseScope: Namespace.ID
    @Environment(\.resetFocus) private var resetFocus
    @State private var scrollPosition = ScrollPosition(edge: .top)

    private var showSidebar: (() -> Void)? {
        guard let openSidebar else { return nil }
        return {
            if loadedSource == sourceName && !featured.isEmpty {
                router.initialHome = (sourceName, featured, heroIndex, rankedSeasons)
            }
            openSidebar()
        }
    }

    private var source: ContentSource { SourcePreference.source(sourceName) }
    private var hero: Media? { featured.indices.contains(heroIndex) ? featured[heroIndex] : featured.first }
    private var currentHeroInfo: OMDbInfo? { heroInfoID == hero?.id ? heroInfo : nil }
    private var work: TMDBWork? { heroTMDBID == hero?.id ? heroTMDB : nil }
    private var match: String {
        [hero?.artworkIMDbID, currentHeroInfo?.imdbID, work?.imdbID, heroInfoID == hero?.id ? imdbMatch : nil]
            .compactMap { $0 }.first { !$0.isEmpty } ?? ""
    }
    private var brand: TVBranding? { !match.isEmpty && brandID == match ? branding : nil }
    private var artwork: [String] {
        guard let hero else { return [] }
        var seen = Set<String>()
        return [work?.backdrop ?? "", brand?.wide ?? "", hero.backdrop == hero.poster ? "" : hero.backdrop,
                heroInfoID == hero.id ? imdbPoster : "", hero.poster, work?.poster ?? "", hero.backdrop]
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }
    private var presentation: Media? {
        guard var item = hero else { return nil }
        if item.overview.isEmpty { item.overview = work?.overview ?? "" }
        return item
    }
    private var previewSource: URL? {
        guard let hero else { return nil }
        if let direct = hero.trailerURL { return direct }
        guard let id = hero.youtubeTrailerID ?? brand?.trailerStreams?.first?.ytId else { return nil }
        return YouTubeTrailer.appURL(videoID: id)
    }
    private var preview: TVPreviewSource? {
        guard canPreview, previewID == hero?.id else { return nil }
        return resolvedPreview
    }
    private var recent: [Media] { library.recent.filter { (try? ContentSource.owner(of: $0.id)) == source } }

    var body: some View {
        GeometryReader { proxy in
            let showcase = proxy.size.height * 0.80
            let candidates = artwork
            ZStack {
                ShowcaseBackground(url: candidates.first ?? "", fallbackURL: candidates.dropFirst().first ?? "",
                                   belowFold: belowFold, preview: preview, remaining: Array(candidates.dropFirst(2)), previewMuted: mutePreview,
                                   previewEnded: { _ in previewID = "" })
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 18) {
                        TVFeaturedHero(openSidebar: showSidebar, seasons: rankedSeasons[hero?.id ?? ""] ?? [], media: presentation, info: currentHeroInfo, branding: brand, trailerWindow: $trailerWindow,
                                       previewing: preview != nil, togglePreview: {
                                           if preview != nil { stoppedID = hero?.id ?? ""; previewID = "" }
                                           else { stoppedID = ""; previewID = hero?.id ?? "" }
                                       }, count: featured.count, index: heroIndex,
                                       focused: $featuredFocus, loading: loading, error: shelves.isEmpty ? error : nil,
                                       retry: { Task { await load() } }, open: { item in
                                           stopHeroPreview()
                                           router.heroArtwork = (item.id, candidates)
                                           router.open(item)
                                       },
                                       move: { step in
                                           manualRevision += 1
                                           changeFeatured(by: step)
                                       })
                            .prefersDefaultFocus(openSidebar != nil, in: showcaseScope)
                            .defaultFocus($featuredFocus, true, priority: openSidebar != nil ? .userInitiated : .automatic)
                            .frame(height: showcase, alignment: .bottomLeading)
                            .onScrollVisibilityChange(threshold: 0.72) { visible in
                                if reduceMotion { belowFold = !visible }
                                else { withAnimation(.easeOut(duration: 0.25)) { belowFold = !visible } }
                            }
                        // At least a screen tall, so the page can always scroll to the fold.
                        VStack(alignment: .leading, spacing: 56) {
                            if !recent.isEmpty {
                                TVShelf(title: "تابع المشاهدة") {
                                    ForEach(recent) { media in ContinueLockup(media: media) }
                                }
                            }
                            TVDiscoveryRows(selection: selection, category: $category)
                            TVLiveNow()
                        }
                        .frame(maxWidth: .infinity, minHeight: proxy.size.height - 56, alignment: .topLeading)
                        .focused($shelfFocused)
                    }
                    .padding(.bottom, 60)
                }
                .scrollClipDisabled()
                .scrollIndicators(.hidden)
                .scrollPosition($scrollPosition)
                .onExitCommand(perform: (shelfFocused || belowFold || !featuredFocus) && (router.paths[.home] ?? []).isEmpty ? {
                    // Menu first restores the featured area; the next Menu belongs to the native sidebar.
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                        scrollPosition.scrollTo(edge: .top)
                        featuredFocus = true
                    }
                } : (router.paths[.home] ?? []).isEmpty ? showSidebar : nil)
            }
        }
        .fullScreenCover(item: $category) { shelf in
            NavigationStack {
                TVCollectionGrid(shelf: shelf)
                    .navigationDestination(for: Media.self) { TVDetailView(initial: $0) }
                    .onExitCommand { category = nil }
            }.environment(\.layoutDirection, .rightToLeft)
        }
        .onChange(of: featuredFocus) { _, focused in
            guard focused else { return }
            if hero != nil && !launching { initialFocusAssigned = true }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.24)) {
                scrollPosition.scrollTo(edge: .top)
            }
        }
        .task(id: launching ? nil : featured.first?.id) {
            guard openSidebar != nil, !launching, !initialFocusAssigned, let first = featured.first else { return }
            do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
            guard !Task.isCancelled, router.tab == .home, featured.first?.id == first.id else { return }
            featuredFocus = true
            resetFocus(in: showcaseScope)
        }
        // A programmatic return from live TV must leave the native sidebar.
        .task(id: router.restoreHomeFocus && router.tab == .home && hero != nil) {
            guard router.restoreHomeFocus, router.tab == .home, hero != nil else { return }
            do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
            guard !Task.isCancelled, (router.paths[.home] ?? []).isEmpty,
                  player.selection == nil, router.popup == nil else { return }
            scrollPosition.scrollTo(edge: .top)
            featuredFocus = true
            router.restoreHomeFocus = false
        }
        .task(id: rotationKey) {
            guard canRotate, featured.count > 1 else { return }
            let revision = manualRevision
            do {
                // Start the viewing interval after resolution, not while the poster is waiting.
                let delay = !previewID.isEmpty ? 22 : (autoPreview && previewSource != nil && stoppedID != hero?.id ? 30 : 11)
                try await Task.sleep(for: .seconds(delay))
                try Task.checkCancellation()
                guard canRotate, manualRevision == revision else { return }
                changeFeatured(by: 1)
            } catch is CancellationError {
            } catch { }
        }
        .task(id: sourceName) {
            if openSidebar == nil, let home = router.initialHome {
                router.initialHome = nil
                if home.source == sourceName, !router.collections.isEmpty {
                    shelves = router.collections
                    selection = TVSelection(shelves, history: library.favorites + recent)
                    featured = home.featured
                    heroIndex = home.index
                    rankedSeasons = home.seasons
                    loadedSource = sourceName
                    initialFocusAssigned = true
                    loading = false
                    return
                }
            }
            guard loadedSource != sourceName || shelves.isEmpty else { return }
            if loadedSource != sourceName { shelves = []; router.collections = []; selection = TVSelection(); featured = []; heroIndex = 0; featuredFocus = false; initialFocusAssigned = false }
            await load()
        }
        .task(id: hero?.id) {
            guard let hero else { return }
            if manualRevision > 0 { do { try await Task.sleep(for: .milliseconds(300)) } catch { return } }
            let info = await OMDb.shared?.info(for: hero)
            guard !Task.isCancelled, self.hero?.id == hero.id else { return }
            heroInfo = info; heroInfoID = hero.id
            imdbMatch = ""
            imdbPoster = info?.largePoster ?? ""
            if !hero.isExternal, hero.artworkIMDbID == nil, info?.imdbID.isEmpty != false {
                let result = await IMDbHeroPoster.lookup(hero)
                guard !Task.isCancelled, self.hero?.id == hero.id else { return }
                imdbPoster = result?.poster ?? ""
                imdbMatch = result?.id ?? ""
            }
        }
        .task(id: hero?.id) {
            guard let hero else { return }
            if manualRevision > 0 { do { try await Task.sleep(for: .milliseconds(300)) } catch { return } }
            let artwork = await TMDB.shared?.work(for: hero)
            guard !Task.isCancelled, self.hero?.id == hero.id else { return }
            heroTMDB = artwork; heroTMDBID = hero.id
        }
        .task(id: match) {
            let id = match
            guard !id.isEmpty else { return }
            let value = await TVBranding.fetch(id: id, series: hero?.isSeries == true)
            guard !Task.isCancelled, match == id else { return }
            branding = value
            brandID = id
        }
        .task(id: previewKey) {
            stopHeroPreview()
            guard canPreview, let hero else { return }
            if stoppedID != hero.id { stoppedID = "" }
            guard autoPreview, !reduceMotion, let source = previewSource, stoppedID != hero.id else { return }
            do {
                let reveal = ContinuousClock.now.advanced(by: .seconds(5))
                // Skip intermediate selections in a burst without delaying the reveal.
                if manualRevision > 0 { try await Task.sleep(for: .milliseconds(280)) }
                let asset = try await TVTrailerResolver.prepare(source, until: reveal)
                try Task.checkCancellation()
                guard canPreview, self.hero?.id == hero.id, stoppedID != hero.id else { return }
                resolvedPreview = asset
                previewID = hero.id
            } catch {
                if !Task.isCancelled && self.hero?.id == hero.id { stoppedID = hero.id }
            }
        }
        .onChange(of: library.favorites.map(\.id) + recent.map(\.id)) { _, _ in
            selection = TVSelection(shelves, history: library.favorites + recent)
        }

    }

    // Rotation stops in shelves, navigation, popups, playback and the background. Reduce Motion disables it.
    private var canRotate: Bool { canPreview && featuredFocus && !reduceMotion }
    private var canPreview: Bool {
        trailerWindow == nil && category == nil && (featuredFocus || !previewID.isEmpty) && !belowFold && phase == .active &&
        router.tab == .home && (router.paths[.home] ?? []).isEmpty && router.popup == nil && player.selection == nil
    }
    private var previewKey: String { "\(previewSource?.absoluteString ?? "")|\(reduceMotion)|\(autoPreview)|\(canPreview)|\(hero?.id ?? "")|\(manualRevision)" }
    private var rotationKey: String {
        "\(hero?.id ?? "")|\(previewID)|\(previewSource != nil)|\(stoppedID)|\(autoPreview)|\(canRotate)|\(manualRevision)|\(sourceName)|" + featured.map(\.id).joined(separator: ",")
    }
    private func stopHeroPreview() {
        resolvedPreview?.prepared?.pause()
        resolvedPreview = nil
        previewID = ""
    }
    private func changeFeatured(by step: Int) {
        guard !featured.isEmpty else { return }
        // SwiftUI retains the outgoing surface during the crossfade.
        stopHeroPreview()
        let index = (heroIndex + step + featured.count) % featured.count
        if reduceMotion { heroIndex = index }
        else { withAnimation(.easeInOut(duration: 0.35)) { heroIndex = index } }
    }

    private func rankHighlights(_ rows: [Shelf], request: UUID) async {
        let revision = manualRevision
        async let movies = TVTrends.candidates(rows, series: false, source: .cinemana)
        async let series = TVTrends.candidates(rows, series: true, source: .cinemana)
        let lists = await [movies, series]
        var picks: [Media] = []
        for i in 0..<6 {
            for list in lists where list.indices.contains(i) {
                guard !Task.isCancelled, loadID == request, manualRevision == revision,
                      source == .cinemana, player.selection == nil else { return }
                guard let pick = await TVTrends.resolve(list[i], preference: .automatic),
                      !picks.contains(where: { $0.id == pick.item.id }) else { continue }
                var item = pick.item
                if !item.isSeries, item.trailerURL == nil, item.youtubeTrailerID == nil,
                   let detail = try? await SourceClient().detail(item) {
                    item.trailerURL = detail.0.trailerURL
                    item.youtubeTrailerID = detail.0.youtubeTrailerID
                    item.artworkIMDbID = item.artworkIMDbID ?? detail.0.artworkIMDbID
                }
                picks.append(item)
                guard !Task.isCancelled, loadID == request, manualRevision == revision,
                      source == .cinemana, player.selection == nil, (router.paths[.home] ?? []).isEmpty else { return }
                if item.isSeries { rankedSeasons[item.id] = pick.seasons }
                if picks.count >= 2 && (heroIndex == 0 || featured.first?.id == picks.first?.id) {
                    featured = picks
                }
                if picks.count == 6 { return }
            }
        }
    }

    private func load() async {
        let request = UUID()
        let requestedSource = sourceName
        loadID = request; loading = true; error = nil
        defer { if loadID == request { loading = false } }
        do {
            let result = try await SourceClient().home(SourcePreference.source(requestedSource), prioritizeFeaturedMovies: true)
            try Task.checkCancellation()
            guard loadID == request, sourceName == requestedSource else { return }
            let movies = FeaturedMovies.select(from: result)
            let highlights = movies.isEmpty ? Array(result.flatMap(\.items).filter { $0.episode == 0 }.prefix(6)) : movies
            heroIndex = min(heroIndex, max(0, highlights.count - 1))
            rankedSeasons = [:]
            featured = highlights
            shelves = result.filter { !$0.items.isEmpty }
            router.collections = shelves
            selection = TVSelection(shelves, history: library.favorites + recent)
            loadedSource = requestedSource
            loading = false
            guard source == .cinemana else { return }
            await rankHighlights(result, request: request)
        } catch is CancellationError {
        } catch {
            if !Task.isCancelled, loadID == request, sourceName == requestedSource { self.error = error.localizedDescription }
        }
    }
}

/// Preserve provider order when it has real popularity or recently added data.
struct TVSelection {
    var ranked: [Media] = []
    var heading = "مختارات اليوم"
    var rows: [Shelf] = []
    var collections: [Shelf] = []

    init(_ shelves: [Shelf] = [], history: [Media] = []) {
        guard !shelves.isEmpty else { return }
        let all = Self.unique(shelves.flatMap(\.items))
        let movies = all.filter { !$0.isSeries && $0.episode == 0 }
        let shows = all.filter { $0.isSeries && $0.episode == 0 }
        let popular = shelves.first { row in
            ["الأكثر مشاهدة", "الاكثر مشاهدة", "most watched", "top 10"].contains { row.title.lowercased().contains($0) }
        }
        if let popular {
            ranked = Array(Self.unique(popular.items).prefix(10))
            heading = popular.title
        } else if !movies.isEmpty {
            let offset = (Calendar.current.ordinality(of: .day, in: .year, for: Date()) ?? 1) % movies.count
            ranked = Array((movies.dropFirst(offset) + movies.prefix(offset)).prefix(10))
        }
        let added = shelves.first { row in
            ["أضيف", "المضافة", "أحدث الأفلام", "recently added", "new releases"].contains { row.title.lowercased().contains($0) }
        }
        let recentMovies = added?.items ?? movies.sorted { $0.year > $1.year }
        let seen = Set(history.map(\.id))
        let preferred = shelves.filter { $0.items.contains { seen.contains($0.id) } }.flatMap(\.items)
        let picks = Self.unique(preferred + movies.sorted { (Double($0.rating) ?? 0) > (Double($1.rating) ?? 0) })
            .filter { !$0.isSeries && $0.episode == 0 && !seen.contains($0.id) }
        func append(_ id: String, _ title: String, _ values: [Media]) {
            let items = Array(values.prefix(20))
            guard !items.isEmpty, !rows.contains(where: { $0.items.map(\.id) == items.map(\.id) }) else { return }
            rows.append(Shelf(id: id, title: title, items: items))
        }
        append("new", added?.title ?? "أحدث الأفلام", recentMovies)
        append("picks", "أفلام مقترحة لك", picks)
        append("shows", "أحدث المسلسلات", shows.sorted { $0.year > $1.year })
        collections = shelves.filter { !$0.title.isEmpty }
    }

    static func unique(_ values: [Media]) -> [Media] {
        var seen = Set<String>()
        return values.filter { seen.insert($0.id).inserted }
    }
    static func similar(to item: Media, in shelves: [Shelf]) -> [Media] {
        var result = [Media]()
        var seen: Set<String> = [item.id, item.seriesID]
        for matchingFirst in [true, false] {
            for shelf in shelves {
                if matchingFirst && !shelf.items.contains(where: { $0.id == item.id || $0.id == item.seriesID }) { continue }
                for candidate in shelf.items where seen.insert(candidate.id).inserted {
                    guard candidate.isSeries == (item.isSeries || item.episode > 0), candidate.episode == 0 else { continue }
                    result.append(candidate)
                    if result.count == 12 { return result }
                }
            }
        }
        return result
    }
}

private struct TVDiscoveryRows: View {
    let selection: TVSelection
    @Binding var category: Shelf?
    var body: some View {
        if !selection.ranked.isEmpty {
            TVShelf(title: selection.heading) {
                ForEach(Array(selection.ranked.enumerated()), id: \.element.id) { index, item in
                    PosterLockup(media: item, perRow: 5, rank: index + 1)
                }
            }
        }
        ForEach(selection.rows) { shelf in
            TVShelf(title: shelf.title) {
                ForEach(shelf.items) { PosterLockup(media: $0) }
            }
        }
        if !selection.collections.isEmpty {
            TVShelf(title: "تصفّح التصنيفات") {
                ForEach(selection.collections) { shelf in
                    Button { category = shelf } label: {
                        let cover = shelf.items.first
                        Artwork(url: cover?.backdrop ?? "", fallback: cover?.poster ?? "")
                            .aspectRatio(2.15, contentMode: .fit)
                            .overlay(LinearGradient(colors: [.black.opacity(0.1), .black.opacity(0.93)], startPoint: .top, endPoint: .bottom))
                            .overlay(alignment: .bottomLeading) {
                                Text(shelf.title).font(.headline.bold()).lineLimit(2).padding(24)
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 20))
                            .modifier(RowWidth(perRow: 4))
                    }.buttonStyle(.borderless)
                }
            }
        }
    }
}

private struct TVCollectionGrid: View {
    let shelf: Shelf
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 42) {
                Text(shelf.title).font(.largeTitle.bold())
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 32), count: 6), spacing: 48) {
                    ForEach(TVSelection.unique(shelf.items)) { PosterLockup(media: $0, perRow: nil) }
                }
            }.padding(.vertical, 42)
        }.background(TVTheme.ink.ignoresSafeArea())
    }
}

/// Create a fresh store on entry so edits to PIN rules and hidden groups are reflected.
private struct TVLiveNow: View {
    @EnvironmentObject private var router: TVRouter
    @Environment(\.scenePhase) private var phase
    @State private var visible = false
    var body: some View {
        TVShelf(title: "التلفزيون المباشر") {
            Button { router.tab = .iptv } label: {
                HStack(spacing: 20) {
                    Image(systemName: "dot.radiowaves.left.and.right").font(.title3).foregroundStyle(.red).frame(width: 65)
                    Text("فتح التلفزيون").font(.headline)
                }.frame(width: 395, height: 148).tvGlass(in: RoundedRectangle(cornerRadius: 22))
            }.buttonStyle(.borderless)
            if visible && router.tab == .home && phase == .active { TVChannelCards() }
        }.onScrollVisibilityChange(threshold: 0.1) { visible = $0 }
    }
}

private struct TVChannelCards: View {
    @StateObject private var store = TVIPTVConfiguration.makeStore()
    @StateObject private var access = TVIPTVCategoryAccess()
    @State private var playing: IPTVChannel?
    @EnvironmentObject private var router: TVRouter
    var body: some View {
        HStack(spacing: 32) {
            if let guide = access.guide, guide.sourceID == store.selectedID, guide.rules == access.rules(guide.sourceID) {
                ForEach(Array(guide.unrestricted.prefix(12))) { channel in
                    Button { playing = channel } label: {
                        VStack(spacing: 10) {
                            TVRemoteImage(url: channel.logo?.absoluteString ?? "", pixels: 240) { image in
                                image.resizable().scaledToFit()
                            }.frame(height: 66)
                            Text(channel.name).font(.caption.bold()).lineLimit(1)
                        }.frame(width: 285, height: 148).background(TVTheme.panel, in: RoundedRectangle(cornerRadius: 20))
                    }.buttonStyle(.borderless)
                }
            }
        }
        .task(id: store.loadKey) {
            access.load()
            guard access.loaded, !access.unavailable, let source = store.selectedID else { return }
            await store.reload()
            let channels = store.catalog.channels, rules = access.rules(source)
            let guide = await Task.detached(priority: .utility) {
                IPTVTelevisionGuide(channels: channels, sourceID: source, rules: rules)
            }.value
            guard !Task.isCancelled, source == store.selectedID else { return }
            access.guide = guide
        }
        .fullScreenCover(item: $playing) { channel in
            TVIPTVPlayerView(initial: channel, group: nil, onSources: { playing = nil; router.tab = .iptv },
                             onClose: { playing = nil })
                .environmentObject(store).environmentObject(access)
        }
    }
}
