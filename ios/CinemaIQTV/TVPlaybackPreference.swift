import CinemaCore
import Foundation

/// New tvOS-only key. Existing source, library and subtitle keys remain unchanged.
enum TVPlaybackPreference {
    static let qualityKey = "tvos.playback.quality.v1"
}

extension TVPlaybackPreference {
    static func available(_ streams: [StreamChoice]) async -> [StreamChoice] {
        guard streams.count > 1 else { return streams }
        var rejected = Set<String>()
        let files = streams.filter { !VideoQuality.looksLikeHLS($0) && VideoQuality.resolution($0.quality) != nil }
        await withTaskGroup(of: String?.self) { group in
            for (index, stream) in files.enumerated() {
                if Task.isCancelled { break }
                if index >= 3, let id = await group.next() ?? nil { rejected.insert(id) }
                group.addTask { await unavailable(stream) ? stream.id : nil }
            }
            for await id in group { if let id { rejected.insert(id) } }
        }
        return streams.filter { !rejected.contains($0.id) }
    }

    /// Some providers advertise a fixed UHD file while its CDN returns an HTML error.
    /// Read the response headers. Do not buffer the entire movie if Range is ignored.
    static func unavailable(_ stream: StreamChoice) async -> Bool {
        guard !VideoQuality.looksLikeHLS(stream) else { return false }
        var request = URLRequest(url: stream.url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 2)
        request.setValue("bytes=0-1", forHTTPHeaderField: "Range")
        do {
            let (bytes, response) = try await URLSession.shared.bytes(for: request)
            defer { bytes.task.cancel() }
            guard let http = response as? HTTPURLResponse else { return false }
            return [404, 410].contains(http.statusCode) || (500...599).contains(http.statusCode)
                || ((200...299).contains(http.statusCode) && http.mimeType == "text/html")
        } catch { return false }
    }

    /// HLS adapts natively. Fixed files need a bounded throughput sample from this provider.
    static func automaticStream(_ streams: [StreamChoice]) async -> StreamChoice? {
        if let master = streams.first(where: VideoQuality.looksLikeHLS) { return master }
        if let source = streams.first(where: { VideoQuality.isAutomaticLabel($0.quality) }) { return source }
        let ranked = streams.compactMap { stream in
            VideoQuality.resolution(stream.quality).map { (stream, $0) }
        }.sorted { $0.1 > $1.1 }
        guard ranked.count > 1 else { return streams.first }
        var candidates = ranked
        for (stream, height) in ranked.prefix(2) {
            guard !Task.isCancelled else { return nil }
            var request = URLRequest(url: stream.url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 2)
            request.setValue("bytes=0-524287", forHTTPHeaderField: "Range")
            do {
                let start = ProcessInfo.processInfo.systemUptime
                let (bytes, response) = try await URLSession.shared.bytes(for: request)
                defer { bytes.task.cancel() }
                guard let http = response as? HTTPURLResponse else { break }
                if [404, 410].contains(http.statusCode) || (500...599).contains(http.statusCode) || http.mimeType == "text/html" {
                    candidates.removeAll { $0.0.id == stream.id }
                    continue
                }
                guard (200...299).contains(http.statusCode) else { break }
                var count = 0
                for try await _ in bytes {
                    count += 1
                    if count % 8192 == 0 {
                        try Task.checkCancellation()
                        if count >= 524288 || ProcessInfo.processInfo.systemUptime - start > 1.5 { break }
                    }
                }
                guard count > 0 else { break }
                let elapsed = max(0.001, ProcessInfo.processInfo.systemUptime - start)
                let mbps = Double(count) * 8 / elapsed / 1_000_000
                let ceiling = mbps >= 25 ? 2160 : mbps >= 7 ? 1080 : mbps >= 3.5 ? 720 : mbps >= 1.6 ? 480 : 360
                return candidates.first { $0.1 <= min(height, ceiling) }?.0 ?? candidates.last?.0
            } catch { break }
        }
        return candidates.first { $0.1 <= 720 }?.0 ?? candidates.last?.0
    }
}
