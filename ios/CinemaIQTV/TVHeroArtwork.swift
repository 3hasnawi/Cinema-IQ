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
        TVRemoteImage(url: url, fallback: fallbackURL, pixels: 1920, remaining: remaining, keepLast: true) { image in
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
        UIColor.systemGreen.setFill(); context.fill(CGRect(x: 0, y: 810, width: 600, height: 90))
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
            for address in [url, fallback] + remaining where !address.isEmpty && attempted.insert(address).inserted {
                if let result = await TVImageStore.shared.fetch(address, pixels: pixels) {
                    guard !Task.isCancelled else { return }
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) {
                        loaded = result
                        loadedURL = address
                    }
                    return
                }
                if Task.isCancelled { return }
            }
            if !Task.isCancelled { loaded = nil; loadedURL = "" }
        }
    }
}

import CinemaCore
import AVFoundation

/// The identifier must match before a third-party asset can replace provider artwork.
struct TVBranding: Decodable, Sendable {
    let imdb_id: String?
    let background: String?
    let logo: String?
    let imdbRating: String?
    let cast: [String]?

    private struct Response: Decodable { let meta: TVBranding }

    static func fetch(id: String, series: Bool) async -> TVBranding? {
        guard id.range(of: "^tt[0-9]{7,10}$", options: .regularExpression) != nil,
              let url = URL(string: "https://v3-cinemeta.strem.io/meta/\(series ? "series" : "movie")/\(id).json") else { return nil }
        let request = URLRequest(url: url, cachePolicy: .returnCacheDataElseLoad, timeoutInterval: 5)
        guard let (data, _) = try? await URLSession.shared.data(for: request),
              let value = try? JSONDecoder().decode(Response.self, from: data).meta,
              value.imdb_id == id else { return nil }
        return value
    }
    var wide: String { background?.hasPrefix("https://") == true ? background ?? "" : "" }
    var mark: String { logo?.hasPrefix("https://") == true ? logo ?? "" : "" }
}

/// Fall back to a typeset title while downloading a transparent wordmark.
struct TVTitleMark: View {
    let title: String
    let logo: String
    @State private var image: UIImage?
    @State private var address = ""
    var body: some View {
        Group {
            if let image, address == logo {
                Image(uiImage: image).resizable().scaledToFit()
                    .frame(maxWidth: 630, maxHeight: 182, alignment: .bottomLeading)
                    .accessibilityLabel(title)
            } else {
                Text(title).font(.system(size: 82, weight: .heavy))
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
    let url: URL
    let muted: Bool
    let onFinished: (Bool) -> Void
    @State private var player: AVPlayer?

    var body: some View {
        ZStack {
            if let player { TVPreviewSurface(player: player) }
        }
        .onChange(of: muted) { _, value in player?.isMuted = value }
        .task(id: url) {
            let preview = AVPlayer(url: url)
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
    }

    func makeUIView(context: Context) -> Surface {
        let view = Surface()
        view.isUserInteractionEnabled = false
        view.video.videoGravity = .resizeAspectFill
        view.video.player = player
        return view
    }

    func updateUIView(_ view: Surface, context: Context) { view.video.player = player }

    static func dismantleUIView(_ view: Surface, coordinator: ()) {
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
