import SwiftUI
import CinemaCore
import AVFoundation

struct PhoneTitleMark: View {
    let title: String
    let logo: String?
    var compact = false
    var body: some View {
        AsyncImage(url: logo.flatMap(URL.init(string:))) { phase in
            if let image = phase.image {
                image.resizable().scaledToFit()
                    .frame(maxWidth: compact ? 148 : 224, maxHeight: compact ? 48 : 84, alignment: .bottomLeading)
                    .accessibilityLabel(title)
            } else {
                Text(title).font(compact ? .title3.bold() : .largeTitle.bold())
                    .minimumScaleFactor(0.7).lineLimit(2)
            }
        }
        .shadow(color: .black.opacity(0.6), radius: 6, y: 2)
    }
}

/// Only the selected, visible page may prepare a trailer. The link lives in memory.
struct PhoneTrailer: View {
    let media: Media
    let active: Bool
    let lookupDetail: Bool
    @Binding var brand: TVBranding?
    @Binding var playing: Bool
    var onDetail: ((Media) -> Void)? = nil
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @EnvironmentObject private var player: PlayerPresenter
    @AppStorage("ios.trailer.auto") private var automatic = true
    @AppStorage("ios.trailer.muted") private var muted = true
    @State private var visible = false
    @State private var preview: TVPreviewSource?
    private var permitted: Bool {
        active && visible && phase == .active && player.selection == nil && !media.isExternal
    }
    private var key: String { "\(media.id)|\(permitted)|\(automatic)|\(reduced)|\(voiceOver)" }
    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.clear.allowsHitTesting(false)
            if let preview, permitted {
                TVMutedPreview(source: preview, muted: muted, onFinished: { _ in stop() })
                    .id(preview.id).allowsHitTesting(false).accessibilityHidden(true)
                    .transition(.opacity)
            }
        }
        .onAppear { visible = true }
        .onScrollVisibilityChange(threshold: 0.55) { visible = $0 }
        .onDisappear { visible = false; stop() }
        .task(id: key) {
            stop()
            guard permitted else { return }
            let deadline = ContinuousClock.now.advanced(by: .seconds(5))
            do {
                try await Task.sleep(for: .milliseconds(300))
                var item = media
                if lookupDetail && automatic && item.youtubeTrailerID == nil && item.trailerURL == nil,
                   let detail = try? await SourceClient().detail(item) {
                    item = detail.0
                    try Task.checkCancellation()
                    onDetail?(item)
                }
                try Task.checkCancellation()
                async let artwork = Self.artwork(item)
                if automatic && !reduced && !voiceOver {
                    var url = item.trailerURL ?? media.trailerURL
                    if url == nil {
                        var videoID = item.youtubeTrailerID ?? media.youtubeTrailerID
                        if videoID == nil {
                            let found = await artwork
                            guard !Task.isCancelled else { return }
                            brand = found
                            videoID = found?.trailerStreams?.first?.ytId
                        }
                        if let videoID { url = YouTubeTrailer.appURL(videoID: videoID) }
                    }
                    if let url {
                        async let prepared = TVTrailerResolver.prepare(url, until: deadline)
                        let found = await artwork
                        try Task.checkCancellation()
                        brand = found
                        let clip = try await prepared
                        guard !Task.isCancelled, permitted else { return }
                        preview = clip
                        playing = true
                        return
                    }
                }
                let found = await artwork
                if !Task.isCancelled { brand = found }
            } catch { return }
        }
    }
    private func stop() {
        preview?.prepared?.pause()
        preview = nil
        playing = false
    }
    static func artwork(_ item: Media) async -> TVBranding? {
        guard !item.isExternal else { return nil }
        var id = item.artworkIMDbID
        if id == nil { id = await IMDbHeroPoster.identifier(item) }
        guard let id, !Task.isCancelled else { return nil }
        return await TVBranding.fetch(id: id, series: item.isSeries || item.episode > 0)
    }
}

struct TrailerSound: View {
    @AppStorage("ios.trailer.muted") private var muted = true
    var body: some View {
        Button { muted.toggle() } label: {
            Image(systemName: muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                .frame(width: 44, height: 44).glass(in: Circle(), interactive: true)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("ios.trailer.sound")
        .accessibilityLabel(muted ? "تشغيل صوت الإعلان" : "كتم الإعلان")
    }
}
