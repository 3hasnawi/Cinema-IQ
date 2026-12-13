import SwiftUI
import AVKit
import CinemaCore

/// Full-screen player: the system tvOS player (Siri Remote scrubbing, info and audio panels) with Cinema iQ's
/// menus in its transport bar: quality, subtitles (the source's files, size and background) and speed. The next
/// episode appears as a contextual button near the end.
struct TVPlayerView: View {
    let selection: PlaybackSelection
    @StateObject private var controller = PlaybackController(enginePreference: .tvMovies)
    @EnvironmentObject private var library: LibraryStore
    @Environment(\.dismiss) private var dismiss
    @State private var active: Media?
    /// The season list when playback started without one (from continue watching).
    @State private var fetchedQueue: [Media] = []
    @State private var streams: [StreamChoice] = []
    @State private var quality: String?
    @State private var qualityMode = VideoQuality.automatic
    @State private var automaticQuality = true
    @AppStorage(TVPlaybackPreference.qualityKey) private var preferredQuality = VideoQuality.automatic.rawValue
    @State private var externalTracks: [SubtitleTrack] = []
    @State private var loading = false
    @State private var exiting = false
    @State private var resolutionError: String?
    @State private var overlayInfo: OMDbInfo?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// IntroDB timings of what is playing: the opening (skip button) and the start of the end credits.
    @State private var skips = SkipSegments()
    /// The series of an episode opened without one (from continue watching).
    @State private var fetchedSeries: Media?
    @AppStorage(SubtitlePreference.sizeKey) private var subtitleSize = 20.0
    @AppStorage(SubtitlePreference.languageKey) private var subtitleLanguage = "ar"
    @AppStorage(SubtitlePreference.backgroundKey) private var subtitleBackground = 0.5

    private var current: Media { active ?? selection.media }
    private var queue: [Media] { selection.queue.isEmpty ? fetchedQueue : selection.queue }
    private var next: Media? { following(current) }
    private func following(_ media: Media) -> Media? {
        let list = queue
        guard let index = list.firstIndex(where: { $0.id == media.id }), list.indices.contains(index + 1) else { return nil }
        return list[index + 1]
    }
    private var offerNext: Bool {
        guard next != nil else { return false }
        if controller.ended { return true }
        // From the start of the end credits when IntroDB knows it, else in the last 20 seconds.
        if let credits = skips.creditsStart, controller.duration > 0, credits < controller.duration, controller.position >= credits { return true }
        guard let left = controller.remaining else { return false }
        return left <= 20
    }
    private var inIntro: Bool { skips.inIntro(controller.position) }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            // Teardown publishes decoder changes. Do not recreate a focusable loading
            // button inside a cover that is already dismissing.
            if !exiting {
            // On an error the system player is taken away, so the remote reaches the panel's buttons and Menu.
            if failure == nil {
            if controller.usesCompatibility {
                TVCompatibilityTransport(controller: controller, close: exitPlayer,
                    actionTitle: inIntro ? "تخطي المقدمة" : (offerNext ? next.map { "الحلقة \($0.episode)" } : nil),
                    contextualAction: {
                        if inIntro, let end = skips.introEnd { controller.seek(to: end) }
                        else if offerNext, let next { active = next }
                    }) { focus in compatibilityOptions(focus) }
            } else if controller.hasNativeItem {
            SystemPlayer(player: controller.player, title: current.episode > 0 ? "الموسم \(current.season) · الحلقة \(current.episode)" : current.title,
                         subtitle: current.episode > 0 ? current.title : "",
                         menuKey: menuKey, menus: { menus }, actionKey: inIntro ? "intro" : (offerNext ? (next?.id ?? "") : ""), actions: { actions },
                         episodesKey: queue.map(\.id).joined(separator: ",") + "|" + current.id, episodes: { episodesPanel },
                         playPause: {
#if DEBUG
                            controller.recordRemotePlayPauseForTesting()
#endif
                            controller.togglePlay()
                         }, trace: { event in
#if DEBUG
                            controller.recordNativePresentationForTesting(event)
#endif
                         })
                // AVKit positions its transport popovers in playback coordinates. Mirroring that
                // controller with the surrounding Arabic UI can put a menu beyond the screen edge.
                // Arabic labels retain their natural text direction; only the system chrome is LTR.
                .environment(\.layoutDirection, .leftToRight)
                .ignoresSafeArea()
            } else {
                // Do not mount an empty AVKit controller before resolving a compatibility stream: its
                // disappearing focus context can steal the new transport's initial focus.
                Button(action: exitPlayer) { Color.clear.contentShape(Rectangle()) }
                    .buttonStyle(TVArtworkButtonStyle()).accessibilityLabel("إلغاء التحميل")
                    .onExitCommand(perform: exitPlayer)
            }
            }
            if !controller.playing && !controller.buffering && !loading && !controller.ended &&
                controller.position > 0 && failure == nil {
                TVPauseInformation(media: current, series: selection.series ?? fetchedSeries, info: overlayInfo, remaining: controller.remaining, rate: controller.rate)
                    .transition(.opacity)
                    .allowsHitTesting(false)
            }
            VStack {
                Spacer()
                if let cue = controller.cue {
                    SubtitleText(text: cue, size: subtitleSize, background: subtitleBackground)
                        .padding(.horizontal, 120).padding(.bottom, 90)
                }
            }
            .allowsHitTesting(false)
            if (loading || controller.buffering) && resolutionError == nil && controller.error == nil { ProgressView().allowsHitTesting(false) }
            if let message = failure {
                VStack(spacing: 28) {
                    Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 60)).foregroundStyle(TVTheme.accent)
                    Text(current.episode > 0 ? "\(current.title) · الموسم \(current.season) · الحلقة \(current.episode)" : current.title)
                        .font(.headline)
                    Text(message).multilineTextAlignment(.center).foregroundStyle(TVTheme.muted).frame(maxWidth: 1000)
                    HStack(spacing: 30) {
                        if streams.count > 1 && resolutionError == nil {
                            Menu("جودة أخرى") { ForEach(streams) { stream in Button(stream.quality) { choose(stream) } } }
                        }
                        if let next {
                            Button("الحلقة \(next.episode)") { active = next }
                        }
                        Menu("محرك التشغيل") { engineChoices }
                        Button("إغلاق", action: exitPlayer)
                    }
                }
                .padding(60)
                .background(TVTheme.panel.opacity(0.95), in: RoundedRectangle(cornerRadius: 36, style: .continuous))
                .focusSection()
                .onExitCommand(perform: exitPlayer)
            }
            }
        }
#if DEBUG
        .overlay(alignment: .topLeading) {
            if UITestSupport.playerFixtureEnabled && !exiting {
                let nativeTime = controller.player.currentTime().seconds
                let actual = controller.hasNativeItem && nativeTime.isFinite ? Int(nativeTime) : -1
                // Requested position can remain pending while paused. Expose the actual
                // decoder clock separately; keep quality values last for existing probes.
                VStack(spacing: 0) {
                Text(verbatim: "\(controller.playing)|\(Int(controller.position))|\(Int(controller.duration))|\(actual)|\(controller.player.currentItem?.status.rawValue ?? -1)|\(controller.nativeSeekPendingForTesting)|\(controller.remotePlayPauseCountForTesting)|\(Int(controller.player.currentItem?.preferredPeakBitRate ?? -1))|\(Int(controller.player.currentItem?.preferredMaximumResolution.height ?? -1))")
                    .font(.system(size: 1)).opacity(0.01).frame(width: 1, height: 1)
                    .accessibilityIdentifier("tv.player.testClock").allowsHitTesting(false)
                Text(verbatim: controller.nativeTraceForTesting)
                    .font(.system(size: 1)).opacity(0.01).frame(width: 1, height: 1)
                    .accessibilityIdentifier("tv.player.nativeTrace").allowsHitTesting(false)
                }
            }
        }
#endif
        .task(id: current.id) { await start(current) }
        .task(id: "skips-\(current.id)") { await loadSkips(current) }
        .task(id: "queue-\(current.id)") { await loadQueue(current) }
        .task(id: "pause-info-\(current.id)-\(fetchedSeries?.id ?? "")") {
            overlayInfo = nil
            let work = selection.series ?? fetchedSeries ?? current
            let found = await OMDb.shared?.info(for: work)
            guard !Task.isCancelled else { return }
            overlayInfo = found
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: controller.playing)
        .onDisappear { exiting = true; controller.close() }
    }

    private func exitPlayer() {
        guard !exiting else { return }
        exiting = true
        controller.close()
        dismiss()
    }

    /// The error to show, worded for the Apple TV (the shared messages speak of the iPhone's player).
    private var failure: String? {
        (resolutionError ?? controller.error).map {
            $0.replacingOccurrences(of: "بمشغّل الآيفون", with: "على Apple TV").replacingOccurrences(of: "الآيفون", with: "Apple TV")
        }
    }

    // MARK: Menus in the transport bar

    /// Everything the menus show; they are rebuilt only when this changes, so an open menu is not replaced while
    /// the video plays (the controller publishes its position several times a second).
    private var menuKey: String {
        var parts: [String] = []
        parts.append(streams.map(\.id).joined(separator: ","))
        parts.append(quality ?? "")
        parts.append(qualityMode.rawValue)
        parts.append(String(automaticQuality))
        parts.append(controller.subtitleID ?? "")
        parts.append(externalTracks.map(\.id).joined(separator: ","))
        parts.append(controller.embeddedSubtitles.map(\.id).joined(separator: ","))
        parts.append(String(subtitleSize))
        parts.append(String(subtitleBackground))
        parts.append(controller.audioOptions.map(\.id).joined(separator: ","))
        parts.append(controller.audioID ?? "")
        parts.append(String(controller.rate))
        parts.append(controller.mode.rawValue)
        return parts.joined(separator: "|")
    }

    private var menus: [UIMenuElement] {
        var items: [UIMenuElement] = []
        if !streams.isEmpty {
            var choices: [UIMenuElement] = [UIAction(title: "تلقائي", state: automaticQuality ? .on : .off) { _ in
                chooseQuality(.automatic)
            }]
            if streams.contains(where: VideoQuality.looksLikeHLS) {
                choices += VideoQuality.allCases.filter { $0 != .automatic }.map { mode in
                    UIAction(title: mode.title, state: !automaticQuality && qualityMode == mode ? .on : .off) { _ in
                        chooseQuality(mode)
                    }
                }
            } else {
                choices += streams.filter { !VideoQuality.isAutomaticLabel($0.quality) }.map { stream in
                    UIAction(title: stream.quality, state: !automaticQuality && stream.id == quality ? .on : .off) { _ in choose(stream) }
                }
            }
            items.append(UIMenu(title: "الجودة", image: UIImage(systemName: "slider.horizontal.3"), children: choices))
        }
        var subtitleItems: [UIMenuElement] = [
            UIAction(title: "بدون ترجمة", state: controller.subtitleID == nil ? .on : .off) { _ in
                controller.selectSubtitle(nil, external: externalTracks)
            }
        ]
        subtitleItems += externalTracks.map { track in
            UIAction(title: track.title, state: controller.subtitleID == "ext:" + track.id ? .on : .off) { _ in
                controller.selectSubtitle("ext:" + track.id, external: externalTracks)
            }
        }
        subtitleItems += controller.embeddedSubtitles.map { option in
            UIAction(title: option.title + " (مدمجة)", state: controller.subtitleID == option.id ? .on : .off) { _ in
                controller.selectSubtitle(option.id, external: externalTracks)
            }
        }
        subtitleItems.append(UIMenu(title: "الحجم", children: SubtitlePreference.sizes.map { option in
            UIAction(title: option.0, state: abs(option.1 - subtitleSize) < 0.01 ? .on : .off) { _ in subtitleSize = option.1 }
        }))
        subtitleItems.append(UIMenu(title: "الخلفية", children: SubtitlePreference.backgrounds.map { option in
            UIAction(title: option.0, state: abs(option.1 - subtitleBackground) < 0.01 ? .on : .off) { _ in subtitleBackground = option.1 }
        }))
        items.append(UIMenu(title: "الترجمة", image: UIImage(systemName: "captions.bubble"), children: subtitleItems))
        // Audio tracks are in the system's own audio menu.
        items.append(UIMenu(title: "السرعة", image: UIImage(systemName: "gauge.with.dots.needle.67percent"),
                            children: [Float(0.75), 1, 1.25, 1.5, 2].map { value in
            UIAction(title: value == 1 ? "عادية" : String(format: "%gx", value), state: controller.rate == value ? .on : .off) { _ in
                controller.setRate(value)
            }
        }))
        items.append(UIMenu(title: "محرك التشغيل", image: UIImage(systemName: "play.rectangle"), children: IPTVPlaybackMode.allCases.map { mode in
            UIAction(title: mode.title, state: controller.mode == mode ? .on : .off) { _ in controller.chooseEngine(mode) }
        } + [UIAction(title: "VideoLAN VLCKit · LGPL 2.1+", attributes: .disabled) { _ in }]))
        return items
    }

    @ViewBuilder private var engineChoices: some View {
        ForEach(IPTVPlaybackMode.allCases, id: \.rawValue) { mode in
            Button(mode.title + (mode == controller.mode ? " ✓" : "")) { controller.chooseEngine(mode) }
        }
        Text("VideoLAN VLCKit · LGPL 2.1+")
    }
    private func compatibilityOptions(_ focus: FocusState<String?>.Binding) -> some View {
        Group {
            Menu {
                Button("تلقائي") { chooseQuality(.automatic) }
                if streams.contains(where: VideoQuality.looksLikeHLS) {
                    ForEach(VideoQuality.allCases.filter { $0 != .automatic }, id: \.rawValue) { mode in Button(mode.title) { chooseQuality(mode) } }
                } else { ForEach(streams) { stream in Button(stream.quality) { choose(stream) } } }
            } label: { movieMenuIcon("الجودة", symbol: "slider.horizontal.3") }
                .focused(focus, equals: "quality").accessibilityIdentifier("tv.movie.compatibility.quality")
            Menu {
                Button("بدون ترجمة") { controller.selectSubtitle(nil, external: externalTracks) }
                ForEach(externalTracks) { track in Button(track.title) { controller.selectSubtitle("ext:" + track.id, external: externalTracks) } }
                ForEach(controller.embeddedSubtitles) { track in Button(track.title) { controller.selectSubtitle(track.id, external: externalTracks) } }
                Menu("الحجم") { ForEach(SubtitlePreference.sizes, id: \.0) { option in Button(option.0) { subtitleSize = option.1 } } }
                Menu("الخلفية") { ForEach(SubtitlePreference.backgrounds, id: \.0) { option in Button(option.0) { subtitleBackground = option.1 } } }
            } label: { movieMenuIcon("الترجمة", symbol: "captions.bubble") }
                .focused(focus, equals: "subtitles").accessibilityIdentifier("tv.movie.compatibility.subtitles")
            Menu {
                ForEach(controller.audioOptions) { option in Button(option.title) { controller.selectAudio(option.id) } }
            } label: { movieMenuIcon("الصوت", symbol: "waveform") }
                .focused(focus, equals: "audio").accessibilityIdentifier("tv.movie.compatibility.audio")
            Menu {
                ForEach([Float(0.75), 1, 1.25, 1.5, 2], id: \.self) { value in
                    Button(value == 1 ? "عادية" : String(format: "%gx", value)) { controller.setRate(value) }
                }
            } label: { movieMenuIcon("السرعة", symbol: "gauge.with.dots.needle.67percent") }
                .focused(focus, equals: "speed").accessibilityIdentifier("tv.movie.compatibility.speed")
            Menu {
                engineChoices
            } label: { movieMenuIcon("محرك التشغيل", symbol: "play.rectangle") }
                .focused(focus, equals: "engine").accessibilityIdentifier("tv.movie.compatibility.engine")
            if queue.count > 1 {
                Menu {
                    ForEach(queue) { episode in
                        Button("الموسم \(episode.season) · الحلقة \(episode.episode) · \(episode.title)") { active = episode }
                    }
                } label: { movieMenuIcon("الحلقات", symbol: "rectangle.stack") }
                    .focused(focus, equals: "episodes").accessibilityIdentifier("tv.movie.compatibility.episodes")
            }
        }
        .menuStyle(.button)
    }

    private func movieMenuIcon(_ title: String, symbol: String) -> some View {
        Label(title, systemImage: symbol).labelStyle(.iconOnly).font(.system(size: 26))
            .frame(width: 64, height: 64).accessibilityLabel(title)
    }

    /// The "الحلقات" tab of the info panel (swipe down while playing): the season's episodes, the one playing marked.
    private var episodesPanel: [UIViewController] {
        let list = queue
        guard list.count > 1 else { return [] }
        let row = PlayerEpisodesRow(episodes: list, currentID: current.id, multiSeason: Set(list.map(\.season)).count > 1,
                                    progress: { library.fraction($0) }, select: { episode in
            if episode.id != current.id { active = episode }
        })
        let host = UIHostingController(rootView: row)
        host.title = "الحلقات"
        host.preferredContentSize = CGSize(width: 1920, height: 380)
        host.view.backgroundColor = .clear
        return [host]
    }

    private var actions: [UIAction] {
        if inIntro, let end = skips.introEnd {
            return [UIAction(title: "تخطي المقدمة", image: UIImage(systemName: "forward.fill")) { _ in controller.seek(to: end) }]
        }
        guard offerNext, let next else { return [] }
        return [UIAction(title: "الحلقة \(next.episode)", image: UIImage(systemName: "forward.end.fill")) { _ in active = next }]
    }

    // MARK: Playback

    private func chooseQuality(_ mode: VideoQuality) {
        guard let stream = mode.select(from: streams) else { return }
        qualityMode = mode
        automaticQuality = mode == .automatic
        select(stream)
    }

    private func choose(_ stream: StreamChoice) {
        automaticQuality = false
        qualityMode = VideoQuality.allCases.first { $0.height == VideoQuality.resolution(stream.quality) } ?? .automatic
        select(stream)
    }

    private func select(_ stream: StreamChoice) {
        let sameStream = quality == stream.id && controller.error == nil && controller.hasItem
        quality = stream.id
        if sameStream { applyQualityHint() }
        else { open(current, stream: stream, resume: controller.position) }
    }

    private func applyQualityHint() {
#if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--cinema-ui-testing-pending-quality") {
            controller.setQuality(maximumHeight: 1080, bandwidth: 64_000)
            return
        }
#endif
        controller.setQuality(maximumHeight: qualityMode.height)
    }

    private func open(_ media: Media, stream: StreamChoice, resume: Double) {
        guard !exiting else { return }
#if DEBUG
        guard let playbackURL = UITestSupport.playbackURL(or: stream.url) else {
            resolutionError = "تعذّر العثور على فيديو الاختبار المحلي."
            return
        }
#else
        let playbackURL = stream.url
#endif
        controller.open(media, url: playbackURL, resume: resume) { seconds, duration, completed in
            library.save(media, seconds: seconds, duration: duration, completed: completed, next: completed ? following(media) : nil)
        }
#if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--cinema-ui-testing-pending-pause") {
            controller.chooseEngine(.apple)
            controller.pause()
            controller.seek(to: 30)
        }
#endif
        applyQualityHint()
    }

    /// IntroDB timings for what plays (optional: a miss changes nothing).
    private func loadSkips(_ media: Media) async {
        skips = SkipSegments()
        let found = await SkipTimings.load(media, series: selection.series ?? fetchedSeries, omdb: OMDb.shared)
        guard !Task.isCancelled else { return }
        skips = found.segments
        if fetchedSeries == nil { fetchedSeries = found.series }
    }

    private func loadQueue(_ media: Media) async {
        guard selection.queue.isEmpty, media.episode > 0,
              !fetchedQueue.contains(where: { $0.id == media.id }) else { return }
        let found = try? await SourceClient().detail(media)
        guard !Task.isCancelled, current.id == media.id, let found else { return }
        fetchedQueue = found.1.flatMap(\.episodes)
    }

    private func start(_ media: Media) async {
        guard !exiting else { return }
        controller.close(); controller.resetSubtitles(preferred: subtitleLanguage == "off" ? nil : subtitleLanguage)
        streams = []; externalTracks = []; quality = nil; loading = true; resolutionError = nil
        async let tracks = SourceClient().subtitles(media)
        do {
            let result = try await SourceClient().streams(media)
            try Task.checkCancellation()
            guard !exiting, current.id == media.id else { return }
            qualityMode = VideoQuality(rawValue: preferredQuality) ?? .automatic
            automaticQuality = qualityMode == .automatic
            guard let first = qualityMode.select(from: result) else { throw CinemaError.noStreams }
            streams = result
            quality = first.id
            let prior = library.progress[media.id]
            open(media, stream: first, resume: prior?.completed == false ? prior?.seconds ?? 0 : 0)
        } catch {
            if !Task.isCancelled { resolutionError = error.localizedDescription }
        }
        if !Task.isCancelled { loading = false }
        let found = await tracks
        guard !Task.isCancelled else { return }
        externalTracks = found
        if controller.subtitleID == nil, let preferred = controller.preferredLanguage,
           let track = found.first(where: { $0.language == preferred }) {
            controller.selectSubtitle("ext:" + track.id, external: found)
        }
    }
}

/// AVPlayerViewController with the given transport bar menus and contextual actions. Menus, actions and the title
/// are handed to the controller only when they change.
struct SystemPlayer: UIViewControllerRepresentable {
    let player: AVPlayer
    let title: String
    let subtitle: String
    let menuKey: String
    let menus: () -> [UIMenuElement]
    let actionKey: String
    let actions: () -> [UIAction]
    let episodesKey: String
    let episodes: () -> [UIViewController]
    let playPause: () -> Void
    let trace: (String) -> Void

    @MainActor final class Coordinator {
        var menuKey: String?
        var actionKey: String?
        var titleKey: String?
        var episodesKey: String?
        var playPause: () -> Void = {}
        var trace: (String) -> Void = { _ in }
        lazy var remote = TVMoviePlayPauseAdapter { [weak self] in self?.playPause() }
    }
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.player = player
        controller.view.backgroundColor = .black
        controller.view.semanticContentAttribute = .playback
        // The pause overlay owns the title; avoid a duplicate AVKit title and asset creation year.
        controller.transportBarIncludesTitleView = false
        // One subtitle button: Cinema iQ's menu (source files, embedded tracks, size and background). Allowing no
        // language hides the system's own subtitle button.
        controller.allowedSubtitleOptionLanguages = ["zxx"]
        context.coordinator.playPause = playPause
        context.coordinator.trace = trace
        context.coordinator.remote.install(on: controller.view)
        let report = trace
        Task { @MainActor in report("avkit-bind") }
        return controller
    }
    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {
        let state = context.coordinator
        state.playPause = playPause
        state.trace = trace
        if controller.player !== player {
            controller.player = player
            let report = trace
            Task { @MainActor in report("avkit-rebind") }
        }
        if state.menuKey != menuKey {
            state.menuKey = menuKey
            controller.transportBarCustomMenuItems = menus()
        }
        if state.actionKey != actionKey {
            state.actionKey = actionKey
            controller.contextualActions = actions()
        }
        if state.episodesKey != episodesKey {
            state.episodesKey = episodesKey
            controller.customInfoViewControllers = episodes()
        }
        guard let item = player.currentItem else { return }
        let titleKey = "\(ObjectIdentifier(item))|\(title)|\(subtitle)"
        guard state.titleKey != titleKey else { return }
        state.titleKey = titleKey
        let titleItem = AVMutableMetadataItem()
        titleItem.identifier = .commonIdentifierTitle
        titleItem.value = title as NSString
        titleItem.extendedLanguageTag = "und"
        var metadata: [AVMetadataItem] = [titleItem]
        if !subtitle.isEmpty {
            let subtitleItem = AVMutableMetadataItem()
            subtitleItem.identifier = .iTunesMetadataTrackSubTitle
            subtitleItem.value = subtitle as NSString
            subtitleItem.extendedLanguageTag = "und"
            metadata.append(subtitleItem)
        }
        item.externalMetadata = metadata
    }

    static func dismantleUIViewController(_ controller: AVPlayerViewController, coordinator: Coordinator) {
        // Discard retained action/view-controller closures and detach AVKit's focus context on exit.
        controller.transportBarCustomMenuItems = []
        controller.contextualActions = []
        controller.customInfoViewControllers = []
        coordinator.remote.uninstall()
        let report = coordinator.trace
        Task { @MainActor in report("avkit-detach") }
        coordinator.playPause = {}
        coordinator.trace = { _ in }
        controller.player = nil
    }
}

/// Episodes in the player's info panel: a row of stills; the one playing says so; pressing another plays it.
struct PlayerEpisodesRow: View {
    let episodes: [Media]
    let currentID: String
    let multiSeason: Bool
    let progress: (Media) -> Double
    let select: (Media) -> Void
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 40) {
                    ForEach(episodes) { episode in
                        Button { select(episode) } label: {
                            Artwork(url: episode.backdrop.isEmpty ? episode.poster : episode.backdrop)
                                .frame(width: 380, height: 214)
                                .overlay(alignment: .bottom) {
                                    let fraction = progress(episode)
                                    if fraction > 0 {
                                        ProgressStrip(fraction: fraction).clipShape(Capsule()).padding(.horizontal, 16).padding(.bottom, 14)
                                    }
                                }
                                .overlay(alignment: .topLeading) {
                                    if episode.id == currentID {
                                        Text("يُعرض الآن").font(.caption2.weight(.bold)).foregroundStyle(.black)
                                            .padding(.horizontal, 12).padding(.vertical, 5)
                                            .background(Color.white, in: Capsule()).padding(12)
                                    }
                                }
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .hoverEffect(.highlight)
                            Text(multiSeason ? "م\(episode.season) · الحلقة \(episode.episode)" : "الحلقة \(episode.episode)")
                                .font(.caption).lineLimit(1).frame(width: 380, alignment: .leading)
                        }
                        .buttonStyle(.borderless)
                        .id(episode.id)
                    }
                }
                .padding(.horizontal, 90).padding(.vertical, 24)
            }
            .scrollClipDisabled()
            .scrollIndicators(.hidden)
            .onAppear { proxy.scrollTo(currentID, anchor: .center) }
        }
        .environment(\.layoutDirection, .rightToLeft)
    }
}
