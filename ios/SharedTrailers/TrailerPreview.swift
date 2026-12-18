import SwiftUI
import UIKit
import AVFoundation
import YouTubeKit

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
