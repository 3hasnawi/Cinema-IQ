import CinemaCore
import AVFoundation
import Foundation
struct TVBranding: Decodable, Sendable {
    let imdb_id: String?
    let background: String?
    let logo: String?
    let imdbRating: String?
    let description: String?
    let cast: [String]?
    struct Trailer:Decodable {let ytId:String?}
    let trailerStreams:[Trailer]?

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

enum IMDbHeroPoster {
    private struct Results: Decodable {
        struct Entry: Decodable {
            struct Artwork: Decodable { let imageUrl: String? }
            let id, l, qid: String?
            let y: Int?
            let i: Artwork?
        }
        let d: [Entry]
    }

    static func identifier(_ media: Media) async -> String? {
        await match(media)?.id
    }

    private static func suggestions(_ title: String) async -> Results? {
        guard let initial = title.first, initial.isLetter || initial.isNumber,
              title.count < 150, !title.contains("/"),
              let root = URL(string: "https://v3.sg.media-imdb.com/suggestion/") else { return nil }
        let url = root.appendingPathComponent(String(initial)).appendingPathComponent(title + ".json")
        let request = URLRequest(url: url, cachePolicy: .returnCacheDataElseLoad, timeoutInterval: 4)
        guard let (data, _) = try? await URLSession.shared.data(for: request) else { return nil }
        return try? JSONDecoder().decode(Results.self, from: data)
    }

    static func portrait(_ name: String) async -> String? {
        guard let results = await suggestions(name.lowercased()) else { return nil }
        let matches = results.d.filter {
            $0.id?.range(of: "^nm[0-9]{7,10}$", options: .regularExpression) != nil &&
            $0.l?.compare(name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
        }
        guard matches.count == 1, let address = matches.first?.i?.imageUrl,
              let url = URL(string: address), url.scheme == "https", url.host == "m.media-amazon.com" else { return nil }
        return address.replacingOccurrences(of: "._V1_.jpg", with: "._V1_UX360_.jpg")
    }

    private static func match(_ media: Media) async -> Results.Entry? {
        let title = (media.enTitle.isEmpty ? media.title : media.enTitle)
            .trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard let year = Int(media.year.prefix(4)), year >= 1888,
              let results = await suggestions(title) else { return nil }
        let types = (media.isSeries || media.episode > 0) ? ["tvSeries", "tvMiniSeries"] : ["movie", "tvMovie"]
        let matches = results.d.filter {
            $0.id?.hasPrefix("tt") == true && $0.l?.lowercased() == title &&
            $0.y == year && types.contains($0.qid ?? "")
        }
        guard matches.count == 1, let entry = matches.first,
              entry.id?.range(of: "^tt[0-9]{7,10}$", options: .regularExpression) != nil else { return nil }
        return entry
    }

    static func lookup(_ media: Media) async -> (id: String, poster: String)? {
        guard let entry = await match(media), let id = entry.id, let address = entry.i?.imageUrl,
              let image = URL(string: address), image.scheme == "https",
              image.host == "m.media-amazon.com" else { return nil }
        return (id, address)
    }
}
enum TVTrends {
    struct Chart: Decodable {
        let metas: [Entry]
        struct Entry: Decodable, Sendable {
            let imdb_id: String?
            let name: String
            let year: String?
        }
    }
    struct Candidate: Sendable {
        let item: Media?
        let entry: Chart.Entry?
        let series: Bool
    }
    struct Pick: Sendable {
        let item: Media
        let target: Media
        let seasons: [Season]
    }
    static func candidates(_ rows: [Shelf], series: Bool, source: ContentSource) async -> [Candidate] {
        let eligible = rows.filter { !$0.title.contains("قريب") && !$0.title.lowercased().contains("coming soon") }
        let popular = eligible.filter { row in
            ["رائج", "مشاهدة", "شعبية", "popular", "trending", "top 10"].contains { row.title.lowercased().contains($0) }
        }
        let pool = (popular + eligible).flatMap(\.items).filter {
            $0.isSeries == series && ($0.episode == 0 || (series && $0.episode == 1 && $0.season <= 1)) &&
            !$0.enTitle.lowercased().contains("coming soon") && !$0.title.contains("قريباً")
        }
        var list: [Candidate] = []
        var seen = Set<String>()
        // Private catalogues keep their own ranking and titles on device.
        if !source.rawValue.hasPrefix("ext:"), let url = URL(string: "https://v3-cinemeta.strem.io/catalog/\(series ? "series" : "movie")/top.json"),
                  let (data, _) = try? await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 6)),
                  let chart = try? JSONDecoder().decode(Chart.self, from: data) {
            var searches = 0
            for entry in chart.metas {
                guard let id = entry.imdb_id, id.range(of: "^tt[0-9]{7,10}$", options: .regularExpression) != nil,
                      seen.insert(id).inserted else { continue }
                let found = pool.first { $0.artworkIMDbID == id } ?? pool.first {
                    $0.artworkIMDbID == nil && !$0.enTitle.isEmpty && $0.enTitle.lowercased() == entry.name.lowercased()
                    && $0.year.count >= 4 && $0.year.prefix(4) == entry.year?.prefix(4)
                }
                if found == nil {
                    guard source == .cinemana, searches < 10, !entry.name.isEmpty else { continue }
                    searches += 1
                }
                list.append(Candidate(item: found, entry: entry, series: series))
            }
        }
        let popularIDs = Set(popular.flatMap(\.items).map(\.id))
        let featuredIDs = Set(eligible.filter { $0.title.contains("مميز") || $0.title.lowercased().contains("featured") }
            .flatMap(\.items).map(\.id))
        let ranked = list.isEmpty ? popularIDs.union(featuredIDs) : popularIDs
        let requireRank = !list.isEmpty || !ranked.isEmpty
        var ids = Set(list.compactMap { $0.item?.id })
        for item in pool where ids.insert(item.id).inserted {
            // Use provider popularity rows when the chart has insufficient local matches.
            if requireRank && !ranked.contains(item.id) { continue }
            list.append(Candidate(item: item, entry: nil, series: series))
        }
        return Array(list.prefix(20))
    }

    @MainActor static func resolve(_ candidate: Candidate?, preference: VideoQuality) async -> Pick? {
        guard let candidate else { return nil }
        let client = SourceClient()
        var found = candidate.item
        if found == nil, let entry = candidate.entry, let id = entry.imdb_id {
            let matches = try? await client.catalog(.cinemana, series: candidate.series, query: entry.name, page: 1)
            found = matches?.first { $0.artworkIMDbID == id && $0.isSeries == candidate.series &&
                !$0.enTitle.lowercased().contains("coming soon") && !$0.title.contains("قريباً") &&
                ($0.episode == 0 || (candidate.series && $0.episode == 1 && $0.season <= 1)) }
        }
        guard var item = found, !Task.isCancelled else { return nil }
        item.artworkIMDbID = item.artworkIMDbID ?? candidate.entry?.imdb_id
        var seasons: [Season] = []
        var target = item
        // Vodu grid cards carry only a title and poster. Read the item page once
        // for the wide artwork, trailer and (for a show) the actual episode ID.
        if (try? ContentSource.owner(of: item.id)) == .vodu {
            if let detail = try? await client.detail(item), !Task.isCancelled {
                item = detail.0
                seasons = detail.1
            }
            if item.isSeries {
                guard let first = seasons.first?.episodes.first else { return nil }
                target = first
            } else {
                target = item
            }
        } else if item.isSeries {
            item.episode = 0
            guard let detail = try? await client.detail(item), !Task.isCancelled,
                  let episode = detail.1.first?.episodes.first else { return nil }
            target = episode
            seasons = detail.1
            if item.overview.isEmpty { item.overview = detail.0.overview }
            item.trailerURL = item.trailerURL ?? detail.0.trailerURL
            item.youtubeTrailerID = item.youtubeTrailerID ?? detail.0.youtubeTrailerID
        }
        guard let streams = try? await client.streams(target), !Task.isCancelled,
              let stream = preference.select(from: streams) else { return nil }
        guard !Task.isCancelled, await playable(stream), !Task.isCancelled else { return nil }
        return Pick(item: item, target: target, seasons: seasons)
    }

    static func playable(_ stream: StreamChoice) async -> Bool {
        if VideoQuality.looksLikeHLS(stream) {
            let asset = AVURLAsset(url: stream.url)
            return (try? await asset.load(.isPlayable)) == true
        }
        guard let (header, length) = await sample(stream.url, offset: 0) else { return false }
        if ["mp4", "m4v", "mov"].contains(stream.url.pathExtension.lowercased()) {
            guard ["ftyp","moov","mdat","wide","free"].contains(String(decoding: header[4..<8], as: UTF8.self)) else { return false }
            // A valid MP4 header can precede an empty response at the next CDN block.
            if length > 10 * 1024 * 1024 + 32 {
                return await sample(stream.url, offset: 10 * 1024 * 1024) != nil
            }
        }
        return true
    }

    private static func sample(_ url: URL, offset: Int) async -> ([UInt8], Int)? {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 4)
        request.setValue("bytes=\(offset)-\(offset+31)", forHTTPHeaderField: "Range")
        do {
            let (bytes, response) = try await URLSession.shared.bytes(for: request)
            defer { bytes.task.cancel() }
            guard let http = response as? HTTPURLResponse, [200,206].contains(http.statusCode),
                  http.mimeType?.hasPrefix("text/") != true, http.mimeType != "application/json" else { return nil }
            let range = http.value(forHTTPHeaderField: "Content-Range") ?? ""
            if offset > 0 && !range.hasPrefix("bytes \(offset)-") { return nil }
            var data: [UInt8] = []
            for try await byte in bytes {
                data.append(byte)
                if data.count == 32 { return (data, Int(range.split(separator: "/").last ?? "") ?? 0) }
            }
        } catch { return nil }
        return nil
    }
}
