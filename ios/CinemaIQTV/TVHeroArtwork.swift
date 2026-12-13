import SwiftUI
import UIKit
import ImageIO

/// Keep all source artwork visible, including portrait posters supplied as backdrops.
/// A dimmed, blurred copy fills the unused sides without stretching or cutting the foreground image.
struct TVHeroArtwork: View {
    let url: String
    var fallbackURL = ""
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
        TVRemoteImage(url: url, fallback: fallbackURL, pixels: 1920) { image in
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
    @ViewBuilder var content: (Image) -> Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var loaded: UIImage?
    @State private var loadedURL = ""
    var body: some View {
        ZStack {
            Color.clear
            if let loaded, loadedURL == url || loadedURL == fallback {
                content(Image(uiImage: loaded)).id(loadedURL).transition(.opacity)
            }
        }
        .task(id: [url, fallback]) {
            for address in [url, fallback] where !address.isEmpty {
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
        }
    }
}
