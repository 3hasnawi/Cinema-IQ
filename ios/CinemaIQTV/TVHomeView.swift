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
    private var heroArtwork: String {
        guard let hero else { return "" }
        if heroInfoID == hero.id, !imdbPoster.isEmpty { return imdbPoster }
        return alternateArtwork
    }
    private var alternateArtwork: String {
        guard let hero else { return "" }
        return TVArtworkSelection.url(for: hero, tmdb: heroTMDBID == hero.id ? heroTMDB : nil)
    }
    private var recent: [Media] { library.recent.filter { (try? ContentSource.owner(of: $0.id)) == source } }

    var body: some View {
        GeometryReader { proxy in
            let showcase = proxy.size.height
            ZStack {
                ShowcaseBackground(url: heroArtwork, fallbackURL: heroArtwork != alternateArtwork ? alternateArtwork : hero.map { TVArtworkSelection.providerFallback(for: $0, excluding: heroArtwork) } ?? "", belowFold: belowFold)
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 56) {
                        TVFeaturedHero(media: hero, info: currentHeroInfo, count: featured.count, index: heroIndex,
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
                            .onScrollVisibilityChange(threshold: 0.5) { visible in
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
                            ForEach(shelves) { shelf in
                                TVShelf(title: shelf.title) {
                                    let wide = shelf.id == shelves.first?.id
                                    ForEach(shelf.items) { media in
                                        PosterLockup(media: media, perRow: wide ? 4 : 6, landscape: wide)
                                    }
                                }
                            }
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
        .defaultFocus($featuredFocus, true)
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
            initialFocusAssigned = true
        }
        .task(id: rotationKey) {
            guard canRotate else { return }
            let revision = manualRevision
            do {
                while !Task.isCancelled {
                    try await Task.sleep(for: .seconds(8))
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
            if loadedSource != sourceName { shelves = []; featured = []; heroIndex = 0; featuredFocus = false; initialFocusAssigned = false }
            await load()
        }
        .onDisappear { focusRecovery?.cancel(); focusRecovery = nil }
        .task(id: hero?.id) {
            guard let hero else { return }
            let info = await OMDb.shared?.info(for: hero)
            guard !Task.isCancelled, self.hero?.id == hero.id else { return }
            heroInfo = info; heroInfoID = hero.id
            imdbPoster = info?.largePoster ?? ""
            if imdbPoster.isEmpty {
                let url = await IMDbHeroPoster.lookup(hero)
                guard !Task.isCancelled, self.hero?.id == hero.id else { return }
                imdbPoster = url
            }
        }
        .task(id: hero?.id) {
            guard let hero else { return }
            let artwork = await TMDB.shared?.work(for: hero)
            guard !Task.isCancelled, self.hero?.id == hero.id else { return }
            heroTMDB = artwork; heroTMDBID = hero.id
        }
    }

    // Rotation stops in shelves, navigation, popups, playback and the background. Reduce Motion disables it.
    private var canRotate: Bool {
        featured.count > 1 && featuredFocus && !belowFold && !reduceMotion && phase == .active &&
        router.tab == .home && (router.paths[.home] ?? []).isEmpty && router.popup == nil && player.selection == nil
    }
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
            loadedSource = requestedSource
        } catch is CancellationError {
        } catch {
            if !Task.isCancelled, loadID == request, sourceName == requestedSource { self.error = error.localizedDescription }
        }
    }
}

/// Best-effort IMDb suggestions when OMDb has no poster. Never guess between remakes.
private enum IMDbHeroPoster {
    private struct Results: Decodable {
        struct Entry: Decodable {
            struct Artwork: Decodable { let imageUrl: String? }
            let id, l, qid: String?
            let y: Int?
            let i: Artwork?
        }
        let d: [Entry]
    }

    static func lookup(_ media: Media) async -> String {
        let title = (media.enTitle.isEmpty ? media.title : media.enTitle)
            .trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard let year = Int(media.year.prefix(4)), year >= 1888,
              let initial = title.first, initial.isLetter || initial.isNumber,
              title.count < 150, !title.contains("/"),
              let root = URL(string: "https://v3.sg.media-imdb.com/suggestion/") else { return "" }
        let url = root.appendingPathComponent(String(initial)).appendingPathComponent(title + ".json")
        let request = URLRequest(url: url, cachePolicy: .returnCacheDataElseLoad, timeoutInterval: 4)
        guard let (data, _) = try? await URLSession.shared.data(for: request),
              let results = try? JSONDecoder().decode(Results.self, from: data) else { return "" }
        let types = media.isSeries ? ["tvSeries", "tvMiniSeries"] : ["movie", "tvMovie"]
        let matches = results.d.filter {
            $0.id?.hasPrefix("tt") == true && $0.l?.lowercased() == title &&
            $0.y == year && types.contains($0.qid ?? "")
        }
        guard matches.count == 1, let address = matches.first?.i?.imageUrl,
              let image = URL(string: address), image.scheme == "https",
              image.host == "m.media-amazon.com" else { return "" }
        return address
    }
}
