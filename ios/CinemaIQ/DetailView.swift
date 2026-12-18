import SwiftUI
import CinemaCore

/// Title page: large artwork that stretches when pulled, the facts in glass chips, the main play action,
/// the story and, for a series, its episodes by season.
struct DetailView: View {
    let initial: Media
    @Environment(\.contentLayout) private var layout
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var player: PlayerPresenter
    @State private var brand: TVBranding?
    @State private var previewing = false
    @State private var media: Media?
    @State private var seasons: [Season] = []
    @State private var seasonID = 0
    @State private var error: String?
    @State private var loading = true
    @State private var loadID = UUID()
    @State private var expanded = false
    @State private var omdb: OMDbInfo?
    /// IMDb ratings of the episodes by season (season → episode → rating), from OMDb.
    @State private var episodeRatings: [Int: [Int: String]] = [:]
    /// TMDB: cast portraits, directors, IMDb ID, Arabic story and season dates.
    @State private var tmdb: TMDBWork?
    @State private var tmdbSeasons: [Int: TMDBSeason] = [:]
    /// OMDb's first-shown dates by season, the last fallback for episode dates.
    @State private var omdbSeasons: [Int: OMDbSeason] = [:]

    private var current: Media { media ?? initial }
    private var episodes: [Media] { seasons.first { $0.id == seasonID }?.episodes ?? [] }
    private var queue: [Media] { seasons.flatMap(\.episodes) }

    /// What Play starts: an opened episode or movie itself; for a series the episode in progress, else the one
    /// after the last finished, else the first.
    private var target: Media? {
        if current.episode > 0 || (!current.isSeries && seasons.isEmpty) { return current }
        let all = queue
        if let saved = library.recent.first(where: { $0.seriesID == current.id }),
           let episode = all.first(where: { $0.id == saved.id }) { return episode }
        let watched = all.compactMap { episode in library.progress[episode.id].map { (episode, $0) } }
            .sorted { $0.1.updatedAt > $1.1.updatedAt }
        if let latest = watched.first {
            if !latest.1.completed { return latest.0 }
            if let remaining = library.remainingEpisode(after: latest.0, in: all) { return remaining }
        }
        return all.first
    }
    private var playLabel: String {
        guard let target else { return "تشغيل" }
        let started = library.progress[target.id].map { !$0.completed && $0.seconds > 0 } ?? false
        if target.episode > 0 { return started ? "استئناف الحلقة \(target.episode)" : "تشغيل الحلقة \(target.episode)" }
        return started ? "استئناف" : "تشغيل"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                VStack(alignment: .leading, spacing: 18) {
                    actions.frame(maxWidth: layout.spacious ? 520 : .infinity, alignment: .leading)
                    if let omdb { OMDbSummary(info: omdb, showActors: tmdb?.cast.isEmpty ?? true) }
                    if !storyText.isEmpty { overview }
                    if let tmdb, !tmdb.cast.isEmpty { castRow(tmdb) }
                    if loading && seasons.isEmpty { ProgressView().frame(maxWidth: .infinity) }
                    if let error { ErrorState(message: error) { Task { await load() } } }
                    if !seasons.isEmpty { episodeSection }
                }
                .padding(.horizontal, layout.detailInset)
                .frame(maxWidth: layout.readableWidth, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .padding(.bottom, 30)
        }
        .background(Theme.canvas)
        .accessibilityIdentifier("ios.detail")
        .ignoresSafeArea(edges: .top)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: initial.id) { await load() }
    }

    private var header: some View {
        GeometryReader { geometry in
            // Pulling the page down stretches the artwork instead of showing an empty gap.
            let stretch = max(0, geometry.frame(in: .scrollView).minY)
            ZStack {
                HeroArtwork(urls: layout.usesPortraitHero
                    ? [initial.poster, current.poster, headerImage].filter { !$0.isEmpty }
                    : [headerImage, TVArtworkSelection.providerFallback(for: current, excluding: headerImage)],
                    fillsFrame: layout.usesPortraitHero)
                PhoneTrailer(media: current, active: !loading || media != nil, lookupDetail: false, brand: $brand, playing: $previewing)
                LinearGradient(stops: [
                    .init(color: .clear, location: 0.35),
                    .init(color: Theme.ink.opacity(0.75), location: 0.75),
                    .init(color: Theme.ink, location: 1)
                ], startPoint: .top, endPoint: .bottom)
            }
            .frame(width: geometry.size.width, height: geometry.size.height + stretch)
            .offset(y: -stretch)
        }
        .frame(height: layout.detailHeroHeight)
        .overlay(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .bottom) {
                    PhoneTitleMark(title: current.title, logo: brand?.mark)
                        .accessibilityIdentifier("ios.detail.title")
                    Spacer()
                    if previewing { TrailerSound() }
                }
                ScrollView(.horizontal) {
                    HStack(spacing: 6) {
                        ForEach(chips, id: \.self) { chip in
                            Text(chip)
                                .font(.caption.bold())
                                .padding(.horizontal, 10).padding(.vertical, 5)
                                .glass(in: Capsule())
                        }
                    }
                }
                .scrollIndicators(.hidden)
            }
            .padding(.horizontal, layout.detailInset)
            .frame(maxWidth: layout.readableWidth, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
    }

    /// Use the same matched-landscape priority as Apple TV, with provider artwork while loading or on failure.
    private var headerImage: String {
        if let wide = brand?.wide, !wide.isEmpty { return wide }
        return TVArtworkSelection.url(for: current, tmdb: tmdb, fallbackPoster: omdb?.largePoster ?? "")
    }
    /// The source's Arabic story first; OMDb's (English) plot when the source has none.
    private var storyText: String {
        if !current.overview.isEmpty { return current.overview }
        if let overview = tmdb?.overview, !overview.isEmpty { return overview }
        return omdb?.plot ?? ""
    }
    private var seriesContext: Media? { current.isSeries || current.episode > 0 ? current : nil }

    private var chips: [String] {
        var values = [current.isSeries ? "مسلسل" : "فيلم"]
        if current.episode > 0 { values.append("الموسم \(current.season) • الحلقة \(current.episode)") }
        values += DisplayFormat.facts(current, imdb: omdb?.imdbRating ?? brand?.imdbRating)
        if let omdb {
            if current.duration.isEmpty, !omdb.runtime.isEmpty { values.append(omdb.runtime.replacingOccurrences(of: " min", with: " د")) }
            if !omdb.rated.isEmpty { values.append(omdb.rated) }
        }
        var seen = Set<String>()
        return values.filter { seen.insert($0).inserted }
    }

    private var actions: some View {
        HStack(spacing: 12) {
            Button {
                if let target { play(target) }
            } label: {
                Label(playLabel, systemImage: "play.fill")
                    .font(.headline).foregroundStyle(.black)
                    .frame(maxWidth: .infinity)
            }
            .primaryAction()
            .disabled(target == nil || !current.isSupported)
            .accessibilityIdentifier("ios.detail.play")
            Button { library.toggle(current) } label: {
                Image(systemName: library.isFavorite(current) ? "checkmark" : "plus")
                    .font(.headline).frame(width: 50, height: 50)
                    .glass(in: Circle(), interactive: true).contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(library.isFavorite(current) ? "إزالة من قائمتي" : "إضافة إلى قائمتي")
            .accessibilityIdentifier("ios.detail.favorite")
        }
        .controlSize(.large)
    }

    private var overview: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(storyText)
                .font(.subheadline.weight(.light))
                .foregroundStyle(Theme.muted)
                .lineLimit(expanded ? nil : 4)
                .accessibilityIdentifier("ios.detail.overview")
            Button(expanded ? "أقل" : "المزيد") { withAnimation(.smooth) { expanded.toggle() } }
                .font(.footnote.weight(.semibold))
                .tint(Theme.accent)
                .accessibilityIdentifier("ios.detail.story.toggle")
        }
    }

    private var episodeSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("الحلقات").font(.title3.bold())
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(seasons) { season in
                        Button { seasonID = season.id } label: {
                            Text(seasonTitle(season)).font(.subheadline.weight(.semibold))
                                .foregroundStyle(season.id == seasonID ? Theme.accent : .white)
                                .padding(.horizontal, 14).frame(minHeight: 44)
                                .glass(in: Capsule(), tint: season.id == seasonID ? Theme.accent.opacity(0.16) : nil,
                                       interactive: true)
                                .overlay(Capsule().stroke(season.id == seasonID ? Theme.accent.opacity(0.8) : .clear, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(season.id == seasonID ? .isSelected : [])
                        .accessibilityIdentifier("ios.detail.season.\(season.id)")
                    }
                }
            }
            .scrollIndicators(.hidden)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(episodes) { episode in
                        EpisodeCard(episode: episode, seriesTitle: current.title,
                                    rating: episodeRating(episode), aired: aired(episode),
                                    fraction: library.fraction(episode),
                                    completed: library.progress[episode.id]?.completed == true) { play(episode) }
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            .scrollIndicators(.hidden)
            // A different season starts at its first card rather than retaining the old season's offset.
            .id(seasonID)
            .accessibilityIdentifier("ios.detail.episodes")
            // One OMDb request per season, only once the season is shown.
            .task(id: seasonID) {
#if DEBUG
                guard !HeroArtwork.fixtureEnabled else { return }
#endif
                let selected = seasonID, work = current
                guard selected > 0, episodeRatings[selected] == nil, let client = OMDb.shared else { return }
                let found = await client.seasonDetails(for: work, season: selected)
                guard !Task.isCancelled, seasonID == selected, current.id == work.id else { return }
                if !found.ratings.isEmpty { episodeRatings[selected] = found.ratings }
                if !found.released.isEmpty { omdbSeasons[selected] = found }
            }
            // TMDB's dates for the chosen season, once the series is matched.
            .task(id: "\(seasonID)-\(tmdb?.id ?? 0)") {
                let selected = seasonID, identity = current.id
                guard selected > 0, tmdbSeasons[selected] == nil, let work = tmdb, let client = TMDB.shared else { return }
                let found = await client.season(selected, of: work)
                guard !Task.isCancelled, seasonID == selected, current.id == identity, tmdb?.id == work.id else { return }
                if let found { tmdbSeasons[selected] = found }
            }
        }
    }

    private func play(_ media: Media) {
        player.play(media, queue: media.episode > 0 ? queue : [], series: seriesContext)
    }

    /// "الموسم 2 · 2019": the year of its earliest episode, from the source, TMDB or OMDb.
    private func seasonTitle(_ season: Season) -> String {
        let tmdbYear = tmdbSeasons[season.id].flatMap { AirDate.year($0.airDate) ?? $0.episodes.values.compactMap { AirDate.year($0.airDate) }.min() }
        let omdbYear = omdbSeasons[season.id]?.released.values.compactMap { AirDate.year($0) }.min()
        guard let year = AirDate.year(of: season) ?? tmdbYear ?? omdbYear else { return "الموسم \(season.id)" }
        return "الموسم \(season.id) · \(year)"
    }

    /// An episode's score: TMDB's first, and OMDb's only when TMDB has no vote for it yet.
    private func episodeRating(_ episode: Media) -> String? {
        if let value = tmdbSeasons[seasonID]?.episodes[episode.episode]?.rating, !value.isEmpty { return value }
        return episodeRatings[seasonID]?[episode.episode]
    }

    /// An episode's first-shown date: the source's, else TMDB's, else OMDb's.
    private func aired(_ episode: Media) -> String {
        if !episode.airDate.isEmpty { return episode.airDate }
        if let date = tmdbSeasons[seasonID]?.episodes[episode.episode]?.airDate, !date.isEmpty { return date }
        return omdbSeasons[seasonID]?.released[episode.episode] ?? ""
    }

    /// TMDB's cast in round portraits, and the directors or creators.
    private func castRow(_ work: TMDBWork) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("طاقم العمل").font(.title3.bold())
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 14) {
                    ForEach(work.cast) { person in
                        VStack(spacing: 6) {
                            Circle().fill(Theme.panel)
                                .overlay {
                                    Text(person.name.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined())
                                        .font(.headline).foregroundStyle(Theme.muted)
                                }
                                .overlay {
                                    CachedRemoteImage(url: person.photo.isEmpty ? nil : URL(string: person.photo),
                                                      contentMode: .fill) { Color.clear }
                                }
                                .clipShape(Circle())
                                .frame(width: 72, height: 72)
                            Text(person.name).font(.caption2).lineLimit(2).multilineTextAlignment(.center).frame(width: 80)
                        }
                    }
                }
            }
            .scrollIndicators(.hidden)
            let makers = work.directors.isEmpty ? work.creators : work.directors
            if !makers.isEmpty {
                Text((work.directors.isEmpty ? "صناعة: " : "إخراج: ") + makers.prefix(2).joined(separator: "، "))
                    .font(.footnote).foregroundStyle(Theme.muted)
            }
        }
    }

    private func load() async {
        let request = UUID(), requested = initial
        loadID = request; loading = true; error = nil
        if media?.id != requested.id {
            media = nil; seasons = []; seasonID = 0; omdb = nil; tmdb = nil
            episodeRatings = [:]; tmdbSeasons = [:]; omdbSeasons = [:]; expanded = false
        }
        defer { if loadID == request { loading = false } }
        do {
            let (detail, found) = try await SourceClient().detail(requested)
            try Task.checkCancellation()
            guard loadID == request else { return }
            media = detail
            seasons = found
            if !found.contains(where: { $0.id == seasonID }) {
                let opened: Int? = initial.episode > 0 && found.contains(where: { $0.id == initial.season }) ? initial.season : nil
                let continued = target.flatMap { target in found.contains(where: { $0.id == target.season }) ? target.season : nil }
                seasonID = opened ?? continued ?? found.first?.id ?? 0
            }
            // Publish each provider's result independently; a slow ratings lookup must not delay landscape artwork.
            async let ratings: Void = loadOMDb(for: detail, request: request)
            async let artwork: Void = loadTMDB(for: detail, request: request)
            _ = await (ratings, artwork)
        } catch is CancellationError {
        } catch {
            if !Task.isCancelled, loadID == request { self.error = error.localizedDescription }
        }
    }

    private func loadOMDb(for detail: Media, request: UUID) async {
#if DEBUG
        guard !HeroArtwork.fixtureEnabled else { return }
#endif
        let found = await OMDb.shared?.info(for: detail)
        guard !Task.isCancelled, loadID == request, current.id == detail.id else { return }
        if let found { omdb = found }
    }

    private func loadTMDB(for detail: Media, request: UUID) async {
#if DEBUG
        guard !HeroArtwork.fixtureEnabled else { return }
#endif
        let found = await TMDB.shared?.work(for: detail)
        guard !Task.isCancelled, loadID == request, current.id == detail.id else { return }
        if let found { tmdb = found }
    }
}

private struct EpisodeCard: View {
    @Environment(\.contentLayout) private var layout
    let episode: Media
    let seriesTitle: String
    let rating: String?
    var aired = ""
    let fraction: Double
    let completed: Bool
    let action: () -> Void
    private var width: CGFloat { layout.spacious ? 300 : min(270, max(210, layout.size.width - 2 * layout.detailInset - 32)) }
    private var name: String {
        let title = episode.episodeTitle.isEmpty ? episode.title : episode.episodeTitle
        return title == seriesTitle ? "" : title
    }
    private var status: String {
        let length = DisplayFormat.duration(episode.duration)
        let state = completed ? "شوهدت" : (fraction > 0 ? "قيد المشاهدة" : "")
        let imdb = rating.map { "IMDb \($0)" } ?? ""
        return [length, imdb, state].filter { !$0.isEmpty }.joined(separator: " · ")
    }
    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                ArtworkTile(url: episode.poster.isEmpty ? episode.backdrop : episode.poster, aspect: 16.0 / 9.0, corner: 12)
                    .frame(width: width)
                    .overlay {
                        Image(systemName: "play.fill")
                            .font(.subheadline)
                            .padding(10)
                            .glass(in: Circle())
                    }
                    .overlay(alignment: .bottom) {
                        if completed || fraction > 0 { ProgressBar(fraction: completed ? 1 : fraction).padding(8) }
                    }
                VStack(alignment: .leading, spacing: 3) {
                    Text("الحلقة \(episode.episode)").font(.subheadline.bold())
                    if !name.isEmpty { Text(name).font(.footnote).lineLimit(1) }
                    if !status.isEmpty { Text(status).font(.caption).foregroundStyle(Theme.muted) }
                    let date = AirDate.display(aired)
                    if !date.isEmpty { Label(date, systemImage: "calendar").font(.caption2).foregroundStyle(Theme.muted) }
                    if !episode.overview.isEmpty {
                        Text(episode.overview).font(.caption).foregroundStyle(Theme.muted).lineLimit(2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(width: width, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("ios.detail.episode.\(episode.id)")
    }
}

/// Ratings and credits from OMDb.
private struct OMDbSummary: View {
    let info: OMDbInfo
    /// Off when TMDB's cast (with portraits) is shown below.
    var showActors = true
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                if !info.imdbRating.isEmpty { score("IMDb", info.imdbRating + "/10", color: Color(red: 0.96, green: 0.77, blue: 0.09)) }
                if !info.rottenTomatoes.isEmpty { score("Rotten Tomatoes", info.rottenTomatoes, color: Color(red: 0.98, green: 0.32, blue: 0.2)) }
                if !info.metacritic.isEmpty { score("Metacritic", info.metacritic, color: Color(red: 0.4, green: 0.8, blue: 0.2)) }
            }
            VStack(alignment: .leading, spacing: 6) {
                credit("النوع", info.genre)
                credit("الإخراج", info.director)
                if showActors { credit("البطولة", info.actors) }
            }
        }
    }
    private func score(_ source: String, _ value: String, color: Color) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.subheadline.bold()).foregroundStyle(color)
            Text(source).font(.caption2).foregroundStyle(Theme.muted)
        }
        .environment(\.layoutDirection, .leftToRight)
        .padding(.horizontal, 12).padding(.vertical, 6)
        .glass(in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
    @ViewBuilder private func credit(_ label: String, _ value: String) -> some View {
        if !value.isEmpty {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(label).font(.footnote.weight(.semibold)).foregroundStyle(Theme.muted).frame(width: 64, alignment: .leading)
                Text(value).font(.footnote).lineLimit(2)
            }
        }
    }
}
