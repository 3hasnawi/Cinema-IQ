import SwiftUI
import UIKit
import ImageIO

/// Keep all source artwork visible, including portrait posters supplied as backdrops.
/// A dimmed, blurred copy fills the unused sides without stretching or cutting the foreground image.
struct TVHeroArtwork: View {
    let url: String
    var fallbackURL = ""
    var remaining: [String] = []
    var body: some View {
        GeometryReader { geometry in
            ZStack {
                TVTheme.ink
#if DEBUG
                if ProcessInfo.processInfo.arguments.contains("--cinema-ui-testing-hero-artwork") {
                    fitted(Image(uiImage: Self.portraitFixture), size: geometry.size)
                } else {
                    remote(size: geometry.size)
                }
#else
                remote(size: geometry.size)
#endif
            }.frame(width: geometry.size.width, height: geometry.size.height).clipped()
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
    private func remote(size: CGSize) -> some View {
        TVRemoteImage(url: url, fallback: fallbackURL, pixels: 1920, remaining: remaining, keepLast: true, preferWide: true) { image in
            fitted(image, size: size)
        }
    }
    private func fitted(_ image: Image, size: CGSize) -> some View {
        ZStack {
            image.resizable().scaledToFill().frame(width: size.width, height: size.height)
                .clipped().blur(radius: 30).opacity(0.28)
            image.resizable().scaledToFit().frame(width: size.width, height: size.height)
        }
    }
#if DEBUG
    /// Colored edge markers make unintended aspect-fill cropping detectable in real simulator pixels.
    private static let portraitFixture = UIGraphicsImageRenderer(size: CGSize(width: 600, height: 900)).image { context in
        UIColor(white: 0.12, alpha: 1).setFill(); context.fill(CGRect(x: 0, y: 0, width: 600, height: 900))
        UIColor.systemPink.setFill(); context.fill(CGRect(x: 0, y: 0, width: 600, height: 90))
        UIColor.systemGreen.setFill(); context.fill(CGRect(x: 0, y: 720, width: 600, height: 180))
        UIColor.systemYellow.setFill(); context.cgContext.fillEllipse(in: CGRect(x: 180, y: 120, width: 240, height: 240))
    }
#endif
}

/// Decode thumbnails off the main actor and retain only a bounded set of display-sized images.
private actor TVImageStore {
    static let shared = TVImageStore()
    private let cache = NSCache<NSString, UIImage>()
    init() { cache.totalCostLimit = 64 * 1024 * 1024; cache.countLimit = 96 }

    func fetch(_ address: String, pixels: Int) async -> UIImage? {
        guard let url = URL(string: address), ["https", "http"].contains(url.scheme?.lowercased()) else { return nil }
        let key = "\(pixels):\(address)" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        guard !Task.isCancelled, let (data, response) = try? await URLSession.shared.data(from: url),
              !Task.isCancelled, let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: pixels
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let image = UIImage(cgImage: cg)
        cache.setObject(image, forKey: key, cost: cg.bytesPerRow * cg.height)
        return image
    }
}

struct TVRemoteImage<Content: View>: View {
    let url: String
    var fallback = ""
    var pixels = 760
    var remaining: [String] = []
    var keepLast = false
    var preferWide = false
    @ViewBuilder var content: (Image) -> Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var loaded: UIImage?
    @State private var loadedURL = ""
    var body: some View {
        ZStack {
            Color.clear
            if let loaded, (keepLast && !url.isEmpty) || ([url, fallback] + remaining).contains(loadedURL) {
                content(Image(uiImage: loaded)).id(loadedURL).transition(.opacity)
            }
        }
        .task(id: [String(pixels), url, fallback] + remaining) {
            var attempted = Set<String>()
            var showingPortrait = false
            for address in [url, fallback] + remaining where !address.isEmpty && attempted.insert(address).inserted {
                if let result = await TVImageStore.shared.fetch(address, pixels: pixels) {
                    guard !Task.isCancelled else { return }
                    let portrait = preferWide && result.size.width <= result.size.height
                    if portrait && showingPortrait { continue }
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) {
                        loaded = result
                        loadedURL = address
                    }
                    if !portrait { return }
                    showingPortrait = true
                }
                if Task.isCancelled { return }
            }
            if !Task.isCancelled && !showingPortrait { loaded = nil; loadedURL = "" }
        }
    }
}

import CinemaCore
import AVFoundation

/// Fall back to a typeset title while downloading a transparent wordmark.
struct TVTitleMark: View {
    let title: String
    let logo: String
    var compact = false
    @State private var image: UIImage?
    @State private var address = ""
    var body: some View {
        Group {
            if let image, address == logo {
                Image(uiImage: image).resizable().scaledToFit()
                    .frame(maxWidth: compact ? 490 : 630, maxHeight: compact ? 132 : 182, alignment: .bottomLeading)
                    .accessibilityLabel(title)
            } else {
                Text(title).font(.system(size: compact ? 60 : 82, weight: .heavy))
                    .lineLimit(2).minimumScaleFactor(0.62).multilineTextAlignment(.leading)
                    .frame(maxWidth: 940, alignment: .leading)
            }
        }
        .shadow(color: .black.opacity(0.65), radius: 18, y: 5)
        .task(id: logo) {
            guard !logo.isEmpty, let result = await TVImageStore.shared.fetch(logo, pixels: 1000),
                  !Task.isCancelled else { return }
            image = result
            address = logo
        }
    }
}

/// Leave the artwork visible until AVPlayer has actually decoded a frame.
struct TVMutedPreview: View {
    let source: TVPreviewSource
    let muted: Bool
    let onFinished: (Bool) -> Void
    @State private var player: AVPlayer?

    var body: some View {
        ZStack {
            if let player { TVPreviewSurface(player: player) }
        }
        .onChange(of: muted) { _, value in player?.isMuted = value }
        .task(id: source.id) {
            let preview = source.prepared ?? AVPlayer(playerItem: AVPlayerItem(asset: source.asset))
            var fallback = source.fallback
            preview.isMuted = muted
            preview.preventsDisplaySleepDuringVideoPlayback = false
            player = preview
            preview.play()
            defer {
                preview.pause()
                preview.replaceCurrentItem(with: nil)
            }
            var lastProgress = Date.now
            var position = 0.0
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
                guard !Task.isCancelled else { return }
                let time = preview.currentTime().seconds
                if time.isFinite, time > position {
                    position = time
                    lastProgress = .now
                }
                let reachedEnd = preview.currentItem.map { item in
                    item.duration.seconds.isFinite && item.duration.seconds > 0 &&
                        position >= item.duration.seconds - 0.05
                } ?? false
                if reachedEnd || preview.currentItem?.status == .failed || Date.now.timeIntervalSince(lastProgress) >= 8 {
                    if !reachedEnd, let url = fallback {
                        fallback = nil
                        position = 0
                        lastProgress = .now
                        preview.replaceCurrentItem(with: AVPlayerItem(url: url))
                        preview.play()
                        continue
                    }
                    player = nil
                    onFinished(reachedEnd)
                    return
                }
            }
        }
    }
}

private struct TVPreviewSurface: UIViewRepresentable {
    let player: AVPlayer

    final class Surface: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var video: AVPlayerLayer { layer as! AVPlayerLayer }
        var ready: NSKeyValueObservation?
        func attach(_ player: AVPlayer) {
            guard video.player !== player else { return }
            ready = nil
            alpha = 0
            video.player = player
            ready = video.observe(\.isReadyForDisplay, options: [.initial, .new]) { [weak self] _, _ in
                Task { @MainActor [weak self] in
                    guard let self, video.isReadyForDisplay, alpha == 0 else { return }
                    UIView.animate(withDuration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.32) { self.alpha = 1 }
                }
            }
        }
    }

    func makeUIView(context: Context) -> Surface {
        let view = Surface()
        view.isUserInteractionEnabled = false
        view.video.videoGravity = .resizeAspectFill
        view.attach(player)
        return view
    }

    func updateUIView(_ view: Surface, context: Context) { view.attach(player) }

    static func dismantleUIView(_ view: Surface, coordinator: ()) {
        view.ready = nil
        view.video.player = nil
    }
}

private extension TVImageStore {
    /// Sample the decoded thumbnail already in the cache, without another network request.
    func tint(for address: String, pixels: Int = 760) -> Color? {
        guard let image = cache.object(forKey: "\(pixels):\(address)" as NSString)?.cgImage else { return nil }
        var rgb = [UInt8](repeating: 0, count: 4)
        return rgb.withUnsafeMutableBytes { buffer -> Color? in
            guard let ctx = CGContext(data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8,
                                      bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            ctx.interpolationQuality = .high
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            let gain = 0.94 / Double(max(32, buffer[0], buffer[1], buffer[2]))
            return Color(red: Double(buffer[0]) * gain, green: Double(buffer[1]) * gain, blue: Double(buffer[2]) * gain)
        }
    }
}

struct TVPosterStyle: ButtonStyle {
    let address: String
    @Environment(\.isFocused) private var focused
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var tint = Color.white
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.white.opacity(focused ? 1 : 0.88))
            .shadow(color: focused ? tint.opacity(0.67) : .clear, radius: 24, y: 8)
            .rotation3DEffect(.degrees(focused && !reduced ? 2.8 : 0), axis: (x: 1, y: -0.5, z: 0))
            .scaleEffect(reduced ? 1 : (configuration.isPressed ? 0.98 : (focused ? 1.08 : 1)))
            .brightness(focused ? 0.065 : 0)
            .animation(reduced ? nil : .smooth(duration: 0.22), value: focused)
            .task(id: focused ? address : "") {
                guard focused else { return }
                for _ in 0..<4 {
                    if let color = await TVImageStore.shared.tint(for: address) { tint = color; return }
                    do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
                }
            }
    }
}

import AVKit
import YouTubeKit

/// Keep trailer requests separate from the full-length player.
struct TVTrailerRequest: Identifiable {
    let id = UUID()
    let title: String
    let url: URL
}

// Keep the original audio groups and segment URLs. Prefer Full HD AVC
// instead of the low-resolution rendition AVPlayer initially selects.
final class TVTrailerPlaylist: NSObject, AVAssetResourceLoaderDelegate {
    let data: Data
    init?(_ manifest: Data) {
        let lines = String(decoding: manifest, as: UTF8.self).components(separatedBy: .newlines)
        guard lines.first == "#EXTM3U" else { return nil }
        func playable(_ line: String, height: Int) -> Bool {
            line.hasPrefix("#EXT-X-STREAM-INF:") && line.contains("avc1.") &&
                line.contains("mp4a.") && line.range(of: "RESOLUTION=[0-9]+x\(height)(,|$)", options: .regularExpression) != nil
        }
        let height = lines.contains { playable($0, height: 1080) } ? 1080 : 720
        var selected = [String]()
        var include = false
        var found = false
        for line in lines where !line.isEmpty {
            if line.hasPrefix("#EXT-X-STREAM-INF:") {
                include = playable(line, height: height)
                if include { selected.append(line) }
            } else if line.hasPrefix("#") {
                if !line.hasPrefix("#EXT-X-I-FRAME-STREAM-INF:") { selected.append(line) }
            } else if include {
                guard line.hasPrefix("https://") else { return nil }
                selected.append(line)
                found = true
                include = false
            }
        }
        guard found else { return nil }
        data = Data((selected.joined(separator: "\n") + "\n").utf8)
    }

    func resourceLoader(_ resourceLoader: AVAssetResourceLoader,
                        shouldWaitForLoadingOfRequestedResource request: AVAssetResourceLoadingRequest) -> Bool {
        guard request.request.url?.scheme == "iqpreview" else { return false }
        request.contentInformationRequest?.contentType = "public.m3u-playlist"
        request.contentInformationRequest?.contentLength = Int64(data.count)
        if let part = request.dataRequest {
            let start = min(data.count, max(0, Int(part.currentOffset)))
            let end = part.requestsAllDataToEndOfResource ? data.count : start + min(data.count - start, part.requestedLength)
            part.respond(with: data.subdata(in: start..<end))
        }
        request.finishLoading()
        return true
    }
}

struct TVPreviewSource: Identifiable {
    let id = UUID()
    let asset: AVAsset
    let fallback: URL?
    var playlist: TVTrailerPlaylist?
    var prepared: AVPlayer?
}

@MainActor
enum TVTrailerResolver {
    // Reuse the last trailer when opening its details. No signed URL is written to disk.
    private static var recent: (url: URL, expires: ContinuousClock.Instant, source: TVPreviewSource)?

    static func preview(for url: URL) async throws -> TVPreviewSource {
        if let recent, recent.url == url, recent.expires > .now { return recent.source }
        try await Task.sleep(for: .milliseconds(120))
        let source = try await resolve(url)
        try Task.checkCancellation()
        recent = (url, .now.advanced(by: .seconds(90)), source)
        return source
    }

    static func prepare(_ url: URL, until reveal: ContinuousClock.Instant) async throws -> TVPreviewSource {
        var source = try await preview(for: url)
        try Task.checkCancellation()
        let item = AVPlayerItem(asset: source.asset)
        item.preferredForwardBufferDuration = 4
        let player = AVPlayer(playerItem: item)
        player.isMuted = true
        // Warm a paused item while the poster is visible. Never cache a live player.
        do {
            try await Task.sleep(until: reveal, clock: .continuous)
            try Task.checkCancellation()
        } catch {
            player.replaceCurrentItem(with: nil)
            throw error
        }
        source.prepared = player
        return source
    }

    private static func adaptive(_ video: YouTube) async throws -> TVPreviewSource? {
        guard let master = try await video.livestreams.first?.url, master.scheme == "https" else { return nil }
        try Task.checkCancellation()
        let request = URLRequest(url: master, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 4)
        let (manifest, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let playlist = TVTrailerPlaylist(manifest),
              let root = URL(string: "iqpreview://local/\(UUID().uuidString)/master.m3u8") else { return nil }
        let asset = AVURLAsset(url: root)
        asset.resourceLoader.setDelegate(playlist, queue: .main)
        return TVPreviewSource(asset: asset, fallback: master, playlist: playlist)
    }

    private static func resolve(_ url: URL) async throws -> TVPreviewSource {
        if url.scheme == "https" { return TVPreviewSource(asset: AVURLAsset(url: url), fallback: nil) }
        guard url.scheme == "youtube",
              let id = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "v" })?.value,
              id.range(of: "^[A-Za-z0-9_-]{11}$", options: .regularExpression) != nil
        else { throw URLError(.badURL) }
        let video = YouTube(videoID: id, methods: [.local])
        if let quick = try? await adaptive(video) { return quick }
        try Task.checkCancellation()
        let streams = try await video.streams
            .filter { $0.isNativelyPlayable && $0.url.scheme == "https" }
        try Task.checkCancellation()
        let combined = streams.filterVideoAndAudio().highestResolutionStream()
        // AVC video and AAC audio share a timeline but are served as separate MP4 tracks.
        if let audio = streams.stream(withITag: 140) {
            for tag in [137, 136] {
                guard let video = streams.stream(withITag: tag) else { continue }
                try Task.checkCancellation()
                do {
                    try await video.waitUntilAvailable()
                    try await audio.waitUntilAvailable()
                    let picture = AVURLAsset(url: video.url)
                    let sound = AVURLAsset(url: audio.url)
                    async let pictures = picture.loadTracks(withMediaType: .video)
                    async let sounds = sound.loadTracks(withMediaType: .audio)
                    guard let v = try await pictures.first, let a = try await sounds.first else { continue }
                    let duration = try await CMTimeMinimum(picture.load(.duration), sound.load(.duration))
                    guard duration.isNumeric, duration.seconds > 0 else { continue }
                    let composition = AVMutableComposition()
                    let range = CMTimeRange(start: .zero, duration: duration)
                    for track in [v, a] {
                        guard let output = composition.addMutableTrack(withMediaType: track.mediaType,
                            preferredTrackID: kCMPersistentTrackID_Invalid) else { throw URLError(.unsupportedURL) }
                        try output.insertTimeRange(range, of: track, at: .zero)
                    }
                    return TVPreviewSource(asset: composition, fallback: combined?.url)
                } catch { try Task.checkCancellation() }
            }
        }
        guard let combined else { throw URLError(.unsupportedURL) }
        try await combined.waitUntilAvailable()
        return TVPreviewSource(asset: AVURLAsset(url: combined.url), fallback: nil)
    }
}

struct TVTrailerWindow: View {
    let request: TVTrailerRequest
    @Environment(\.dismiss) private var dismiss
    @State private var player: AVPlayer?
    @State private var failed = false
    @State private var attempt = 0

    var body: some View {
        ZStack {
            TVTheme.ink.ignoresSafeArea()
            VStack(spacing: 30) {
                Text(request.title).font(.title2.bold()).lineLimit(1)
                if failed {
                    Text("تعذّر تشغيل الإعلان داخل التطبيق.").foregroundStyle(.secondary)
                    Button("إعادة المحاولة") { failed = false; attempt += 1 }
                        .buttonStyle(TVGlassAction()).accessibilityIdentifier("tv.trailer.retry")
                } else if let player {
                    VideoPlayer(player: player)
                        .frame(width: 1312, height: 738)
                        .clipShape(RoundedRectangle(cornerRadius: 28))
                        .accessibilityIdentifier("tv.trailer.video")
                } else {
                    ProgressView("جارٍ تجهيز الإعلان…")
                        .frame(width: 1312, height: 738)
                }
                Button { dismiss() } label: { Label("إغلاق", systemImage: "xmark") }
                    .buttonStyle(TVGlassAction()).accessibilityIdentifier("tv.trailer.close")
            }
            .padding(40)
        }
        .onExitCommand { dismiss() }
        .task(id: attempt) {
            let revision = attempt
            do {
                let source = try await TVTrailerResolver.preview(for: request.url)
                try Task.checkCancellation()
                guard revision == attempt, !failed else { return }
                let video = AVPlayer(playerItem: AVPlayerItem(asset: source.asset))
                var fallback = source.fallback
                player = video
                video.play()
                defer {
                    video.pause()
                    video.replaceCurrentItem(with: nil)
                    if player === video { player = nil }
                }
                while !Task.isCancelled {
                    try await Task.sleep(for: .milliseconds(300))
                    if video.currentItem?.status == .failed {
                        guard let url = fallback else { throw URLError(.cannotDecodeContentData) }
                        fallback = nil
                        video.replaceCurrentItem(with: AVPlayerItem(url: url))
                        video.play()
                    }
                }
            } catch {
                if !Task.isCancelled && revision == attempt { failed = true }
            }
        }
        .task(id: attempt) {
            do { try await Task.sleep(for: .seconds(35)) } catch { return }
            if player == nil { failed = true }
        }
    }
}
