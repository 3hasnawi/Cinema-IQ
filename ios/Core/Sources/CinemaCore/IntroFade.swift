import Foundation

/// A bounded refinement of a known opening, never an independent source of timings.
public enum IntroFade {
    static let step = 0.25
    static let count = 23

    // Each sample counts pixels above near-black in a 96 x 54 grayscale thumbnail.
    // Require a sustained blackout followed by two lit samples. Short gaps between
    // sparse title cards are common. Stop searching once a new full scene appears.
    static func offset(_ samples: [Int]) -> Double? {
        guard samples.count == count else { return nil }
        var dark = 0
        var sparse = samples[0] < 250
        for (index, pixels) in samples.enumerated() {
            if pixels <= 2 {
                dark += 1
                continue
            }
            if dark >= 4 {
                guard index + 1 < samples.count, pixels >= 10, samples[index + 1] >= 10 else { return nil }
                return Double(index - 1) * step
            }
            if dark > 0 && pixels >= 250 { return nil }
            if sparse && pixels >= 250 { return nil }
            if index >= 8 && !sparse { return nil }
            if index > 0 && samples[index-1] < 250 && pixels < 250 { sparse = true }
            dark = 0
        }
        return nil
    }
}

#if canImport(AVFoundation) && canImport(CoreGraphics)
import AVFoundation
import CoreGraphics

extension IntroFade {
    public static func refinedEnd(url: URL, end: Double) async -> Double? {
        guard end.isFinite, end > 0, ["mp4", "m4v", "mov"].contains(url.pathExtension.lowercased()) else { return nil }
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.maximumSize = CGSize(width: 160, height: 90)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.07, preferredTimescale: 600)
        defer { generator.cancelAllCGImageGeneration() }
        let times = (0..<count).map { CMTime(seconds: end + Double($0) * step, preferredTimescale: 600) }
        var samples = [Int](repeating: -1, count: count)
        for await result in generator.images(for: times) {
            guard !Task.isCancelled, case let .success(requested, image, actual) = result,
                  abs(actual.seconds - requested.seconds) < 0.1,
                  let index = times.firstIndex(of: requested), let pixels = litPixels(image) else { return nil }
            samples[index] = pixels
        }
        guard !samples.contains(-1), let adjustment = offset(samples) else { return nil }
        return end + adjustment
    }

    private static func litPixels(_ image: CGImage) -> Int? {
        let width = 96, height = 54
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let data = context.data else { return nil }
        return withExtendedLifetime(context) {
            UnsafeBufferPointer(start: data.assumingMemoryBound(to: UInt8.self), count: width * height)
                .reduce(0) { $0 + ($1 > 12 ? 1 : 0) }
        }
    }
}
#endif
