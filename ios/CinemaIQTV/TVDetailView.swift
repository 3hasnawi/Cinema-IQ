import SwiftUI
import CinemaCore

/// A title's product page in the Apple TV app's style: its artwork fills the screen, the title, facts and buttons
/// sit at the bottom with the story and credits beside them; below them (blurred art) come the season picker with
/// the season's episodes, then the cast. Plain vertical scrolling: focus moves row by row and the page follows it.
struct TVDetailView: View {
    let initial: Media
    @AppStorage("tv.preview.automatic") private var autoPreview = true
    @AppStorage("tv.preview.muted") private var mutePreview = true
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var player: PlayerPresenter
    @EnvironmentObject private var router: TVRouter
    @State private var trailerWindow: TVTrailerRequest?
    @State private var pickingSeason = false
    @State private var media: Media?
    @State private var seasons: [Season] = []
    @State private var seasonID = 0
    @State private var error: String?
    @State private var loading = true
    @State private var omdb: OMDbInfo?
    /// TMDB: cast portraits, directors, IMDb ID, Arabic story and season dates.
    @State private var tmdb: TMDBWork?
    @State private var brand: TVBranding?
    @State private var similar: [Media] = []
    @State private var tmdbSeasons: [Int: TMDBSeason] = [:]
    /// OMDb's ratings and first-shown dates, by season.
    @State private var omdbSeasons: [Int: OMDbSeason] = [:]
    @State private var belowFold = false
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var resolvedPreview: TVPreviewSource?
    private var previewActive: Bool { resolvedPreview != nil }
    @State private var previewStopped = false
    @State private var trailerID: String?
    @State private var trailerUnavailable = false
    @State private var trailerMessage = ""
    @State private var trailerLoading = false
    @State private var trailerTask: Task<Void, Never>?
    @FocusState private var focus: DetailFocus?

    enum DetailFocus: Hashable { case play, trailer, list, seasons }

    private var current: Media { media ?? initial }
    private var episodes: [Media] { seasons.first { $0.id == seasonID }?.episodes ?? [] }
    private var queue: [Media] { seasons.flatMap(\.episodes) }
    private var target: Media? {
        if current.episode > 0 || (!current.isSeries && seasons.isEmpty) { return current }
        return PlayTarget.pick(seasons, library: library)
    }
    private var facts: [String] {
        var values = DisplayFormat.facts(current, imdb: omdb?.imdbRating ?? brand?.imdbRating)
        if current.isSeries && !seasons.isEmpty { values.append(seasons.count == 1 ? "موسم واحد" : "\(seasons.count) مواسم") }
        if let rated = omdb?.rated, !rated.isEmpty, rated != "N/A" { values.append(rated) }
        return values
    }
    private var story: String {
        if !current.overview.isEmpty { return current.overview }
        if let overview = tmdb?.overview, !overview.isEmpty { return overview }
        return omdb?.plot ?? ""
    }
    /// The cast: TMDB's, with portraits; OMDb's names when TMDB has none.
    private var people: [TMDBPerson] {
        if let cast = tmdb?.cast, !cast.isEmpty { return cast }
        if !current.catalogCast.isEmpty { return current.catalogCast }
        let names = omdb?.actors.isEmpty == false ? omdb?.actors : brand?.cast?.joined(separator: ",")
        return (names ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && $0 != "N/A" }.enumerated().map { TMDBPerson(id: -1 - $0.offset, name: $0.element, photo: "") }
    }
    private var makers: (String, String) {
        if let directors = tmdb?.directors, !directors.isEmpty { return ("إخراج", directors.prefix(2).joined(separator: "، ")) }
        if let creators = tmdb?.creators, !creators.isEmpty { return ("صناعة", creators.prefix(2).joined(separator: "، ")) }
        return ("إخراج", omdb?.director ?? "")
    }
    private var artwork: [String] {
        // Keep the hero's choices through navigation even when the detail endpoint
        // replaces the backdrop with a portrait thumbnail.
        let inherited = router.heroArtwork?.id == initial.id ? router.heroArtwork?.candidates ?? [] : []
        let wide = [tmdb?.backdrop ?? "", brand?.wide ?? ""]
        let providers = [initial, current].map { $0.backdrop == $0.poster ? "" : $0.backdrop }
        let posters = [omdb?.largePoster ?? "", initial.poster, current.poster, tmdb?.poster ?? "", current.backdrop]
        var seen = Set<String>()
        let ordered = inherited + wide + providers + posters
        return ordered.filter { !$0.isEmpty && seen.insert($0).inserted }
    }
    private var seriesContext: Media? { current.isSeries || current.episode > 0 ? current : nil }

    private var directTrailer: URL? { current.trailerURL ?? initial.trailerURL }
    private var canPreview: Bool { trailerWindow == nil && !belowFold && phase == .active && router.popup == nil && player.selection == nil }
    private var preview: TVPreviewSource? { canPreview ? resolvedPreview : nil }
    private var previewSource: URL? {
        guard autoPreview, !reduceMotion, canPreview, !previewStopped else { return nil }
        if let directTrailer { return directTrailer }
        guard let id = current.youtubeTrailerID ?? initial.youtubeTrailerID ?? brand?.trailerStreams?.first?.ytId else { return nil }
        return YouTubeTrailer.appURL(videoID: id)
    }

    var body: some View {
        GeometryReader { proxy in
            let candidates = artwork
            ZStack {
                ShowcaseBackground(url: candidates.first ?? "", fallbackURL: candidates.dropFirst().first ?? "", belowFold: belowFold,
                                   preview: preview, remaining: Array(candidates.dropFirst(2)), previewMuted: mutePreview,
                                   previewEnded: previewEnded)
                ScrollView(.vertical) {
                    LazyVStack(alignment: .leading, spacing: 50) {
                        header
                            .frame(height: max(400, proxy.size.height * 0.86), alignment: .bottomLeading)
                            .onScrollVisibilityChange(threshold: 0.6) { visible in
                                if belowFold == visible { belowFold = !visible }
                            }
                        if !seasons.isEmpty { episodesSection }
                        if !people.isEmpty { castSection }
                        if !similar.isEmpty {
                            TVShelf(title: "أعمال مشابهة") {
                                ForEach(similar) { PosterLockup(media: $0) }
                            }
                        }
                    }
                    .padding(.bottom, 80)
                }
                .scrollClipDisabled()
                .scrollIndicators(.hidden)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .defaultFocus($focus, .play)
        .task {
            // Let the navigation transition lay out the header before building recommendations.
            do { try await Task.sleep(for: .milliseconds(320)) } catch { return }
            let source = try? ContentSource.owner(of: initial.id)
            let rows = router.collections.filter { row in
                guard let first = row.items.first else { return false }
                return (try? ContentSource.owner(of: first.id)) == source
            }
            similar = TVSelection.similar(to: initial, in: rows)
            if rows.isEmpty, let source, let home = try? await SourceClient().home(source), !Task.isCancelled {
                similar = TVSelection.similar(to: initial, in: home)
            }
        }
        .task { await load() }
        .task(id: initial.id) {
            guard !initial.isExternal else { return }
            var id = initial.artworkIMDbID
            if id == nil { id = await IMDbHeroPoster.identifier(initial) }
            guard let id, !Task.isCancelled, brand == nil else { return }
            let value = await TVBranding.fetch(id: id, series: initial.isSeries || initial.episode > 0)
            if brand == nil, !Task.isCancelled { brand = value }
        }
        .task(id: previewSource) {
            finishPreview()
            guard let url = previewSource else { return }
            do {
                let reveal = ContinuousClock.now.advanced(by: .seconds(5))
                let source = try await TVTrailerResolver.prepare(url, until: reveal)
                try Task.checkCancellation()
                if previewSource == url { resolvedPreview = source }
            } catch { return }
        }
        .onChange(of: canPreview) { _, allowed in
            if !allowed { finishPreview() }
        }
        .onChange(of: current.id) { _, _ in
            trailerTask?.cancel(); trailerTask = nil; trailerID = nil; trailerLoading = false
        }
        .onDisappear { finishPreview(); trailerTask?.cancel(); trailerTask = nil; trailerLoading = false }
        .fullScreenCover(item: $trailerWindow, onDismiss: { focus = .trailer }) { TVTrailerWindow(request: $0) }
        .alert("التريلر غير متاح", isPresented: $trailerUnavailable) {
            Button("حسنًا", role: .cancel) { }
        } message: { Text(trailerMessage) }
        // Back on the season button once the season list closes.
        .onChange(of: router.popup == nil) { _, closed in
            guard closed, pickingSeason else { return }
            pickingSeason = false
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(80))
                focus = .seasons
            }
        }
    }

    // MARK: Above the fold

    private var overview: some View {
        Text(story).font(.system(size: 26, weight: .light)).shadow(color: .black.opacity(0.55), radius: 3, y: 1).foregroundStyle(.white.opacity(0.85))
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityIdentifier("tv.detail.overview")
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 24) {
            Spacer(minLength: 0)
            TVTitleMark(title: current.title, logo: brand?.mark ?? "")
                .accessibilityIdentifier("tv.detail.title")
            if let error { Text(error).font(.callout).foregroundStyle(.red) }
            FactsLine(facts: facts)
            if !story.isEmpty {
                ViewThatFits(in: .vertical) {
                    overview.focusable(false)
                    ScrollView(.vertical) { overview }
                        .frame(height: 195)
                        .focusable().focusEffectDisabled()
                        .accessibilityLabel("وصف العمل")
                }
                .frame(maxWidth: 1000, maxHeight: 195, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 20) {
                Button { if let target { player.play(target, queue: target.episode > 0 ? queue : [], series: seriesContext) } } label: {
                    Label(loading && current.isSeries && seasons.isEmpty ? "جارٍ التحميل…" : "مشاهدة", systemImage: "play.fill")
                }
                .buttonStyle(TVGlassAction(prominent: true))
                .accessibilityHint(PlayTarget.label(target, library: library))
                .focused($focus, equals: .play).accessibilityIdentifier("tv.detail.play")
                Button { library.toggle(current) } label: {
                    Image(systemName: library.isFavorite(current) ? "checkmark" : "plus")
                }
                .accessibilityLabel(library.isFavorite(current) ? "إزالة من قائمتي" : "إضافة إلى قائمتي")
                .buttonStyle(TVGlassAction(icon: true))
                .accessibilityIdentifier("tv.detail.list")
                .focused($focus, equals: .list)
                if previewActive {
                    Button { mutePreview.toggle() } label: {
                        Image(systemName: mutePreview ? "speaker.slash" : "speaker.wave.2")
                    }.buttonStyle(TVGlassAction(icon: true))
                    .accessibilityLabel(mutePreview ? "تشغيل صوت الإعلان" : "كتم الإعلان")
                }
                Button(action: requestTrailer) {
                    if previewActive { Image(systemName: "xmark") }
                    else if trailerLoading { ProgressView() }
                    else { Label("الإعلان", systemImage: "film") }
                }
                .buttonStyle(TVGlassAction(icon: previewActive || trailerLoading))
                .accessibilityLabel(previewActive ? "إغلاق الإعلان" : "الإعلان")
                .accessibilityIdentifier("tv.detail.trailer")
                .focused($focus, equals: .trailer)
            }.focusEffectDisabled().focusSection()
            HStack(alignment: .top, spacing: 32) {
                credit("بطولة", people.prefix(3).map(\.name).joined(separator: "، "))
                credit(makers.0, makers.1)
                credit("النوع", omdb?.genre ?? "")
            }
            if loading && seasons.isEmpty && current.isSeries { ProgressView() }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 48)
    }

    private func finishPreview() {
        resolvedPreview?.prepared?.pause()
        resolvedPreview = nil
    }

    private func previewEnded(_ completed: Bool) { finishPreview() }

    private func requestTrailer() {
        previewStopped = true
        if previewActive { finishPreview(); return }
        if let directTrailer { openTrailer(directTrailer); return }
        if let id = current.youtubeTrailerID ?? initial.youtubeTrailerID ?? brand?.trailerStreams?.first?.ytId ?? trailerID,
           let url = YouTubeTrailer.appURL(videoID: id) {
            openTrailer(url)
            return
        }
        guard let client = TVTrailers.client else {
            trailerMessage = "لا يتوفر تريلر لهذا العمل حالياً."
            trailerUnavailable = true
            return
        }
        guard !trailerLoading else { return }
        let work = current
        let name = work.enTitle.isEmpty ? work.title : work.enTitle
        trailerLoading = true
        trailerTask = Task { @MainActor in
            let found = await client.search(title: name, year: work.year)
            guard !Task.isCancelled, current.id == work.id else { return }
            trailerLoading = false
            trailerTask = nil
            guard let found, let url = YouTubeTrailer.appURL(videoID: found) else {
                trailerMessage = "لم نعثر على تريلر مطابق لهذا العمل."
                trailerUnavailable = true
                return
            }
            trailerID = found
            openTrailer(url)
        }
    }

    private func openTrailer(_ url: URL) {
        trailerWindow = TVTrailerRequest(title: current.title, url: url)
    }

    @ViewBuilder private func credit(_ title: String, _ value: String) -> some View {
        if !value.isEmpty && value != "N/A" {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.caption.weight(.bold)).foregroundStyle(.white.opacity(0.55))
                Text(value).font(.caption).foregroundStyle(.white.opacity(0.85)).lineLimit(2)
            }
        }
    }

    // MARK: Below the fold

    private var episodesSection: some View {
        VStack(alignment: .leading, spacing: 22) {
            // The season is chosen from a glass list; the episodes row below always belongs to it.
            HStack(spacing: 28) {
                Button(action: openSeasons) {
                    HStack(spacing: 14) {
                        Text(seasonTitle(seasons.first { $0.id == seasonID } ?? seasons[0]))
                            .font(.callout.weight(.semibold))
                        if seasons.count > 1 {
                            Image(systemName: "chevron.down").font(.caption.weight(.bold))
                        }
                    }
                    .padding(.horizontal, 8)
                }
                .buttonStyle(TVGlassAction()).focusEffectDisabled()
                .focused($focus, equals: .seasons)
                .accessibilityIdentifier("tv.detail.seasons")
                Text(episodes.count == 1 ? "حلقة واحدة" : "\(episodes.count) حلقات")
                    .font(.caption).foregroundStyle(.white.opacity(0.6))
                Spacer(minLength: 0)
            }
            .focusSection()
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 40) {
                    ForEach(episodes) { episode in
                        EpisodeLockup(episode: episode, seriesTitle: current.title, rating: omdbSeasons[seasonID]?.ratings[episode.episode],
                                      aired: aired(episode)) {
                            player.play(episode, queue: queue, series: seriesContext)
                        }
                    }
                }
                .padding(.vertical, 12)
            }
            .id(seasonID)
            .scrollClipDisabled()
            .scrollIndicators(.hidden)
            .focusSection()
        }
        .task(id: seasonID) {
            guard seasonID > 0, omdbSeasons[seasonID] == nil, let client = OMDb.shared else { return }
            let found = await client.seasonDetails(for: current, season: seasonID)
            if !found.ratings.isEmpty || !found.released.isEmpty { omdbSeasons[seasonID] = found }
        }
        // TMDB's dates for the chosen season, once the series is matched.
        .task(id: "\(seasonID)-\(tmdb?.id ?? 0)") {
            guard seasonID > 0, tmdbSeasons[seasonID] == nil, let work = tmdb, let client = TMDB.shared else { return }
            if let found = await client.season(seasonID, of: work) { tmdbSeasons[seasonID] = found }
        }
    }

    /// The seasons in the glass popup: each with its year and number of episodes; the chosen one has a checkmark.
    private func openSeasons() {
        guard seasons.count > 1 else { return }
        pickingSeason = true
        router.popup = TVPopup(title: current.title, options: seasons.map { season in
            let count = season.episodes.count
            return (id: String(season.id), title: seasonTitle(season) + "  —  " + (count == 1 ? "حلقة واحدة" : "\(count) حلقات"))
        }, selected: String(seasonID)) { chosen in
            if let id = Int(chosen) { seasonID = id }
        }
    }

    /// An episode's first-shown date: the source's, else TMDB's, else OMDb's.
    private func aired(_ episode: Media) -> String {
        if !episode.airDate.isEmpty { return episode.airDate }
        if let date = tmdbSeasons[seasonID]?.episodes[episode.episode]?.airDate, !date.isEmpty { return date }
        return omdbSeasons[seasonID]?.released[episode.episode] ?? ""
    }

    /// "الموسم 2 · 2019": the year of its earliest episode, from the source, TMDB or OMDb.
    private func seasonTitle(_ season: Season) -> String {
        let tmdbYear = tmdbSeasons[season.id].flatMap { AirDate.year($0.airDate) ?? $0.episodes.values.compactMap { AirDate.year($0.airDate) }.min() }
        let omdbYear = omdbSeasons[season.id]?.released.values.compactMap { AirDate.year($0) }.min()
        guard let year = AirDate.year(of: season) ?? tmdbYear ?? omdbYear else { return "الموسم \(season.id)" }
        return "الموسم \(season.id) · \(year)"
    }

    private var castSection: some View {
        TVShelf(title: "طاقم العمل") {
            ForEach(people) { person in
                Button {} label: {
                    Circle()
                        .fill(TVTheme.raised)
                        .overlay {
                            Text(initials(person.name)).font(.system(size: 44, weight: .semibold)).foregroundStyle(.white.opacity(0.85))
                        }
                        .overlay {
                            TVCastPortrait(person: person, lookup: !current.isExternal)
                        }
                        .clipShape(Circle())
                        .frame(width: 180, height: 180)
                        .hoverEffect(.highlight)
                    Text(person.name).font(.caption).lineLimit(1).frame(width: 220)
                }
                .buttonStyle(.borderless)
                .buttonBorderShape(.circle)
            }
        }
    }

    private func initials(_ name: String) -> String {
        name.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined()
    }

    private func load() async {
        loading = true; error = nil
        defer { loading = false }
        do {
            let (detail, found) = try await SourceClient().detail(initial)
            try Task.checkCancellation()
            media = detail
            seasons = found
            if !found.contains(where: { $0.id == seasonID }) {
                let opened: Int? = initial.episode > 0 && found.contains(where: { $0.id == initial.season }) ? initial.season : nil
                seasonID = opened ?? target?.season ?? found.first?.id ?? 0
            }
            // OMDb and TMDB at the same time.
            async let omdbInfo: OMDbInfo? = OMDb.shared?.info(for: detail)
            async let tmdbWork: TMDBWork? = TMDB.shared?.work(for: detail)
            let (foundOMDb, foundTMDB) = await (omdbInfo, tmdbWork)
            guard !Task.isCancelled, current.id == detail.id else { return }
            if omdb == nil { omdb = foundOMDb }
            if tmdb == nil { tmdb = foundTMDB }
            if let id = [detail.artworkIMDbID, foundTMDB?.imdbID, foundOMDb?.imdbID].compactMap({ $0 }).first(where: { !$0.isEmpty }),
               brand?.imdb_id != id {
                if let value = await TVBranding.fetch(id: id, series: detail.isSeries || detail.episode > 0), !Task.isCancelled { brand = value }
            }
        } catch is CancellationError {
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// Episode lockup: 16:9 still with progress, then "episode N", its name and length with the IMDb rating.
struct EpisodeLockup: View {
    let episode: Media
    let seriesTitle: String
    let rating: String?
    /// First shown, as the source or OMDb gives it.
    var aired = ""
    let action: () -> Void
    @EnvironmentObject private var library: LibraryStore
    private var name: String {
        let title = episode.episodeTitle.isEmpty ? episode.title : episode.episodeTitle
        return title == seriesTitle ? "" : title
    }
    var body: some View {
        Button(action: action) {
            Artwork(url: episode.backdrop.isEmpty ? episode.poster : episode.backdrop)
                .aspectRatio(16 / 9, contentMode: .fit)
                .overlay(alignment: .bottom) {
                    let fraction = library.fraction(episode)
                    if fraction > 0 && library.progress[episode.id]?.completed != true {
                        ProgressStrip(fraction: fraction).clipShape(Capsule()).padding(.horizontal, 18).padding(.bottom, 16)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if library.progress[episode.id]?.completed == true {
                        Image(systemName: "checkmark.circle.fill").font(.title3).foregroundStyle(.white).padding(14)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .hoverEffect(.highlight)
                .containerRelativeFrame(.horizontal, count: 4, spacing: 40, alignment: .leading)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 12) {
                    Text("الحلقة \(episode.episode)")
                    if let watch = library.progress[episode.id] {
                        if watch.completed {
                            Text("تمت المشاهدة")
                        } else if watch.seconds > 0, watch.duration > watch.seconds, watch.duration.isFinite {
                            Text("متبقي \(Int(ceil((watch.duration - watch.seconds) / 60))) د")
                        }
                    }
                }.font(.caption2.weight(.bold)).foregroundStyle(.secondary).lineLimit(1)
                if !name.isEmpty { Text(name).font(.caption).lineLimit(1) }
                HStack(spacing: 8) {
                    let duration = DisplayFormat.duration(episode.duration)
                    if !duration.isEmpty { Text(duration).foregroundStyle(.secondary) }
                    if let rating, !rating.isEmpty {
                        if !duration.isEmpty { Text("·").foregroundStyle(.secondary) }
                        Text("IMDb \(rating)").fontWeight(.bold)
                    }
                }.font(.caption2).lineLimit(1)
                let date = AirDate.display(aired)
                if !date.isEmpty {
                    Label(date, systemImage: "calendar").font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .containerRelativeFrame(.horizontal, count: 4, spacing: 40, alignment: .leading)
        }
        .buttonStyle(.borderless)
        .accessibilityIdentifier("tv.detail.episode.\(episode.id)")
    }
}

private struct TVCastPortrait: View {
    let person: TMDBPerson
    let lookup: Bool
    @State private var portrait = ""
    var body: some View {
        Color.clear.overlay {
            if !portrait.isEmpty {
                TVRemoteImage(url: portrait, pixels: 360) { $0.resizable().scaledToFill() }
            }
        }.task(id: person) {
            portrait = person.photo
            if lookup, person.photo.isEmpty, let image = await IMDbHeroPoster.portrait(person.name), !Task.isCancelled {
                portrait = image
            }
        }
    }
}
