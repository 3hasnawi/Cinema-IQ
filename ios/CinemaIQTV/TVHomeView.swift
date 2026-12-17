import SwiftUI
import CinemaCore

/// A full-screen featured backdrop cycles automatically or with the remote; down reveals the library shelves.
struct TVHomeView: View {
    @EnvironmentObject private var library: LibraryStore
    @AppStorage(SourcePreference.key) private var sourceName = SourcePreference.fallback.rawValue
    @State private var shelves: [Shelf] = []
    @State private var featured: [Media] = []
    @State private var loading = false
    @State private var error: String?
    @State private var heroIndex = 0
    @State private var loadedSource: String?
    @State private var loadID = UUID()
    @State private var belowFold = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var router: TVRouter
    @FocusState private var featuredFocus: Bool
    @State private var heroInfo: OMDbInfo?
    @State private var imdbPoster = ""
    @State private var imdbMatch = ""
    @State private var branding: TVBranding?
    @State private var brandID = ""
    @State private var previewID = ""
    @State private var category: Shelf?
    @State private var selection = TVSelection()

    @State private var heroTMDB: TMDBWork?
    @State private var heroInfoID = ""
    @State private var heroTMDBID = ""
    @State private var initialFocusAssigned = false
    @EnvironmentObject private var player: PlayerPresenter
    @Environment(\.scenePhase) private var phase
    @State private var manualRevision = 0
    @State private var focusRecovery: Task<Void, Never>?
    @Namespace private var showcaseScope
    @Environment(\.resetFocus) private var resetFocus
    @State private var scrollPosition = ScrollPosition(edge: .top)

    private var source: ContentSource { SourcePreference.source(sourceName) }
    private var hero: Media? { featured.indices.contains(heroIndex) ? featured[heroIndex] : featured.first }
    private var currentHeroInfo: OMDbInfo? { heroInfoID == hero?.id ? heroInfo : nil }
    private var work: TMDBWork? { heroTMDBID == hero?.id ? heroTMDB : nil }
    private var match: String {
        [currentHeroInfo?.imdbID, work?.imdbID, heroInfoID == hero?.id ? imdbMatch : nil]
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
    private var preview: URL? {
        guard canRotate, previewID == hero?.id else { return nil }
        return hero?.trailerURL
    }
    private var recent: [Media] { library.recent.filter { (try? ContentSource.owner(of: $0.id)) == source } }

    var body: some View {
        GeometryReader { proxy in
            let showcase = proxy.size.height * 0.80
            let candidates = artwork
            ZStack {
                ShowcaseBackground(url: candidates.first ?? "", fallbackURL: candidates.dropFirst().first ?? "",
                                   belowFold: belowFold, preview: preview, remaining: Array(candidates.dropFirst(2)),
                                   previewEnded: { _ in previewID = "" })
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 18) {
                        TVFeaturedHero(media: presentation, info: currentHeroInfo, branding: brand, count: featured.count, index: heroIndex,
                                       focused: $featuredFocus, loading: loading, error: shelves.isEmpty ? error : nil,
                                       retry: { Task { await load() } }, open: { router.open($0) },
                                       move: { step in
                                           manualRevision += 1
                                           changeFeatured(by: step)
                                           restoreShowcaseAfterMove()
                                       })
                            .defaultFocus($featuredFocus, true)
                            .focusScope(showcaseScope)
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
                    }
                    .padding(.bottom, 60)
                }
                .scrollClipDisabled()
                .scrollIndicators(.hidden)
                .scrollPosition($scrollPosition)
                .onExitCommand(perform: belowFold ? {
                    // Menu first restores the featured area; the next Menu belongs to the native sidebar.
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                        scrollPosition.scrollTo(edge: .top)
                        featuredFocus = true
                    }
                } : nil)
            }
        }
        .fullScreenCover(item: $category) { shelf in
            NavigationStack {
                TVCollectionGrid(shelf: shelf)
                    .navigationDestination(for: Media.self) { TVDetailView(initial: $0) }
                    .onExitCommand { category = nil }
            }.environment(\.layoutDirection, .rightToLeft)
        }
        .defaultFocus($featuredFocus, true, priority: .userInitiated)
        .onChange(of: featuredFocus) { _, focused in
            guard focused else { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.24)) {
                scrollPosition.scrollTo(edge: .top)
            }
        }
        .task(id: featured.first?.id) {
            guard !initialFocusAssigned, let first = featured.first else { return }
            do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
            guard !Task.isCancelled, router.tab == .home, featured.first?.id == first.id else { return }
            featuredFocus = true
            resetFocus(in: showcaseScope)
            initialFocusAssigned = true
        }
        .task(id: rotationKey) {
            guard canRotate, featured.count > 1 else { return }
            let revision = manualRevision
            do {
                while !Task.isCancelled {
                    try await Task.sleep(for: .seconds(hero?.trailerURL == nil ? 11 : 27))
                    try Task.checkCancellation()
                    // A remote input can arrive as sleep finishes, before SwiftUI cancels the old task.
                    guard canRotate, manualRevision == revision else { return }
                    changeFeatured(by: 1)
                }
            } catch is CancellationError {
            } catch { }
        }
        .task(id: sourceName) {
            guard loadedSource != sourceName || shelves.isEmpty else { return }
            if loadedSource != sourceName { shelves = []; router.collections = []; selection = TVSelection(); featured = []; heroIndex = 0; featuredFocus = false; initialFocusAssigned = false }
            await load()
        }
        .onDisappear { focusRecovery?.cancel(); focusRecovery = nil }
        .task(id: hero?.id) {
            guard let hero else { return }
            let info = await OMDb.shared?.info(for: hero)
            guard !Task.isCancelled, self.hero?.id == hero.id else { return }
            heroInfo = info; heroInfoID = hero.id
            imdbMatch = ""
            imdbPoster = info?.largePoster ?? ""
            if info?.imdbID.isEmpty != false {
                let result = await IMDbHeroPoster.lookup(hero)
                guard !Task.isCancelled, self.hero?.id == hero.id else { return }
                imdbPoster = result?.poster ?? ""
                imdbMatch = result?.id ?? ""
            }
        }
        .task(id: hero?.id) {
            guard let hero else { return }
            let artwork = await TMDB.shared?.work(for: hero)
            guard !Task.isCancelled, self.hero?.id == hero.id else { return }
            heroTMDB = artwork; heroTMDBID = hero.id
        }
        .task(id: match) {
            let id = match
            guard !id.isEmpty else { return }
            let value = await TVBranding.fetch(id: id, series: false)
            guard !Task.isCancelled, match == id else { return }
            branding = value
            brandID = id
        }
        .task(id: previewKey) {
            previewID = ""
            guard canRotate, let hero, hero.trailerURL != nil else { return }
            do { try await Task.sleep(for: .seconds(5)) } catch { return }
            if canRotate, self.hero?.id == hero.id { previewID = hero.id }
        }
        .onChange(of: library.favorites.map(\.id) + recent.map(\.id)) { _, _ in
            selection = TVSelection(shelves, history: library.favorites + recent)
        }

    }

    // Rotation stops in shelves, navigation, popups, playback and the background. Reduce Motion disables it.
    private var canRotate: Bool {
        category == nil && featuredFocus && !belowFold && !reduceMotion && phase == .active &&
        router.tab == .home && (router.paths[.home] ?? []).isEmpty && router.popup == nil && player.selection == nil
    }
    private var previewKey: String { "\(canRotate)|\(hero?.id ?? "")|\(manualRevision)" }
    private var rotationKey: String {
        "\(canRotate)|\(manualRevision)|\(sourceName)|" + featured.map(\.id).joined(separator: ",")
    }
    /// Native tab navigation also reacts to Right. Restore this scope after that input transaction,
    /// keeping a single backdrop selected rather than handing the directional press to the sidebar.
    private func restoreShowcaseAfterMove() {
        focusRecovery?.cancel()
        let revision = manualRevision
        let requestedSource = sourceName
        focusRecovery = Task { @MainActor in
            await Task.yield()
            guard !Task.isCancelled, manualRevision == revision, sourceName == requestedSource,
                  router.tab == .home, (router.paths[.home] ?? []).isEmpty,
                  router.popup == nil, player.selection == nil else { return }
            featuredFocus = true
            resetFocus(in: showcaseScope)
        }
    }

    private func changeFeatured(by step: Int) {
        guard !featured.isEmpty else { return }
        let index = (heroIndex + step + featured.count) % featured.count
        if reduceMotion { heroIndex = index }
        else { withAnimation(.easeInOut(duration: 0.35)) { heroIndex = index } }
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
            let highlights = FeaturedMovies.select(from: result)
            heroIndex = min(heroIndex, max(0, highlights.count - 1))
            featured = highlights
            shelves = result.filter { !$0.items.isEmpty }
            router.collections = shelves
            selection = TVSelection(shelves, history: library.favorites + recent)
            loadedSource = requestedSource
        } catch is CancellationError {
        } catch {
            if !Task.isCancelled, loadID == request, sourceName == requestedSource { self.error = error.localizedDescription }
        }
    }
}

/// Best-effort IMDb suggestions when OMDb has no poster. Never guess between remakes.
enum IMDbHeroPoster {
    private struct Results: Decodable {
        struct Entry: Decodable {
            struct Artwork: Decodable { let imageUrl: String? }
            let id, l, qid: String?
            let y: Int?
            let i: Artwork?
        }
        let d: [Entry]
    }

    static func identifier(_ media: Media) async -> String? {
        await match(media)?.id
    }

    private static func match(_ media: Media) async -> Results.Entry? {
        let title = (media.enTitle.isEmpty ? media.title : media.enTitle)
            .trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard let year = Int(media.year.prefix(4)), year >= 1888,
              let initial = title.first, initial.isLetter || initial.isNumber,
              title.count < 150, !title.contains("/"),
              let root = URL(string: "https://v3.sg.media-imdb.com/suggestion/") else { return nil }
        let url = root.appendingPathComponent(String(initial)).appendingPathComponent(title + ".json")
        let request = URLRequest(url: url, cachePolicy: .returnCacheDataElseLoad, timeoutInterval: 4)
        guard let (data, _) = try? await URLSession.shared.data(for: request),
              let results = try? JSONDecoder().decode(Results.self, from: data) else { return nil }
        let types = (media.isSeries || media.episode > 0) ? ["tvSeries", "tvMiniSeries"] : ["movie", "tvMovie"]
        let matches = results.d.filter {
            $0.id?.hasPrefix("tt") == true && $0.l?.lowercased() == title &&
            $0.y == year && types.contains($0.qid ?? "")
        }
        guard matches.count == 1, let entry = matches.first,
              entry.id?.range(of: "^tt[0-9]{7,10}$", options: .regularExpression) != nil else { return nil }
        return entry
    }

    static func lookup(_ media: Media) async -> (id: String, poster: String)? {
        guard let entry = await match(media), let id = entry.id, let address = entry.i?.imageUrl,
              let image = URL(string: address), image.scheme == "https",
              image.host == "m.media-amazon.com" else { return nil }
        return (id, address)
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
        let matching = shelves.filter { $0.items.contains { $0.id == item.id || $0.id == item.seriesID } }
        return Array(unique(matching.flatMap(\.items) + shelves.flatMap(\.items)).filter {
            $0.id != item.id && $0.id != item.seriesID && $0.isSeries == (item.isSeries || item.episode > 0) && $0.episode == 0
        }.prefix(12))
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
        }.background(Color.black.ignoresSafeArea())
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
