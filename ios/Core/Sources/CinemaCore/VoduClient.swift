import Foundation
import SwiftSoup

public struct VoduKey: Sendable {
    public let parent: String
    public let episode: String?
    public init(_ id: String) throws {
        guard id.range(of: "^vodu:[1-9][0-9]*(?::[1-9][0-9]*)?$", options: .regularExpression) != nil else { throw CinemaError.invalidID }
        let parts = id.split(separator: ":").map(String.init)
        parent = parts[1]; episode = parts.count == 3 ? parts[2] : nil
    }
}
public struct VoduClient: Sendable {
    public init() {}
    public static func pageURL(_ parameters: [String: String]) -> URL {
        var url = URLComponents(string: "https://movie.vodu.me/search")!
        url.queryItems = parameters.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        return url.url!
    }
    private func page(_ url: URL) async throws -> String {
        let data = try await SourceHTTP.read(url, root: "vodu.me")
        guard let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else { throw CinemaError.invalidResponse }
        return html
    }
    public func catalog(series: Bool, query: String, page: Int) async throws -> [Media] {
        guard page > 0 else { throw CinemaError.invalidID }
        let url = query.isEmpty
            ? URL(string: "https://movie.vodu.me/\(series ? "series" : "movies")?page=\(page)")!
            : Self.pageURL(["q": query, "media_type": series ? "series" : "movie", "page": String(page)])
        return try VoduParser.catalog(await self.page(url), series: series)
    }
    private func playerPage(_ key: VoduKey) async throws -> String {
        let path = key.episode.map { "episode/" + $0 } ?? key.parent
        return try await page(URL(string: "https://movie.vodu.me/play/" + path)!)
    }
    public func detail(_ media: Media) async throws -> (Media, [Season]) {
        let key = try VoduKey(media.id)
        return try VoduParser.detail(await page(URL(string: "https://movie.vodu.me/item/" + key.parent)!), media: media)
    }
    public func subtitles(_ id: String) async throws -> [SubtitleTrack] {
        let key = try VoduKey(id)
        return try VoduParser.subtitles(await playerPage(key), id: id)
    }
    public func streams(_ id: String) async throws -> [StreamChoice] {
        let key = try VoduKey(id)
        return try VoduParser.streams(await playerPage(key), id: id)
    }
}
public enum VoduParser {
    private static let base = "https://movie.vodu.me/"
    private static func document(_ html: String) throws -> Document { try SwiftSoup.parse(html, base) }
    private static func url(_ raw: String) -> String {
        guard !raw.isEmpty, let url = URL(string: raw, relativeTo: URL(string: base))?.absoluteURL,
              url.scheme == "https", url.host != nil else { return "" }
        return url.absoluteString
    }
    private static func image(_ element: Element) throws -> String {
        guard let image = try element.select("img[src]").first() else { return "" }
        return url(try image.attr("src"))
    }
    public static func catalog(_ html: String, series: Bool) throws -> [Media] {
        let doc = try document(html)
        if let heading = try doc.select("h1").first(), try doc.select(".myitem").isEmpty() {
            let title = try heading.text().lowercased()
            let links = try doc.select("a[href*=/item/]").array()
            guard !links.isEmpty || title.hasPrefix("results for") || title == "movies" || title == "series" else {
                throw CinemaError.redirected
            }
            return try links.compactMap { link -> Media? in
                guard let u = URL(string: url(try link.attr("href"))), u.host == "movie.vodu.me",
                      u.path.range(of: "^/item/[1-9][0-9]*$", options: .regularExpression) != nil,
                      let title = try link.select("p").first()?.text(), !title.isEmpty else { return nil }
                var item = Media(id: "vodu:" + u.lastPathComponent, title: title)
                item.isSeries = series
                item.poster = try image(link)
                item.backdrop = item.poster
                return item
            }.uniqueMedia()
        }
        // A blocked or redirected landing page must not be mistaken for a successful empty catalog.
        guard try !doc.select(".pagehead, .myitem, .pagination").isEmpty() else { throw CinemaError.redirected }
        return try doc.select(".mytitle a[href]").array().compactMap { link -> Media? in
            let raw = try link.attr("href")
            guard let linkURL = URL(string: raw, relativeTo: URL(string: base)),
                  let id = URLComponents(url: linkURL, resolvingAgainstBaseURL: true)?.queryItems?.first(where: { $0.name == "id" })?.value,
                  (try? VoduKey("vodu:" + id)) != nil else { return nil }
            let card = link.parents().array().first(where: { $0.hasClass("myitem") }) ?? link
            var media = Media(id: "vodu:" + id, title: try link.text())
            media.poster = try image(card); media.backdrop = media.poster; media.isSeries = series
            return media
        }.uniqueMedia()
    }
    private static func anchor(_ doc: Document, id: String) throws -> Element? {
        let key = try VoduKey(id)
        if let episode = key.episode {
            return try doc.select(".episodeitem a.play").array().first { try $0.attr("data-id") == episode }
        }
        return try doc.select(".postcontent a.play").array().first { link in
            !link.parents().array().contains { $0.hasClass("episodeitem") }
        }
    }
    private static func streamList(_ anchor: Element?) throws -> [StreamChoice] {
        guard let anchor else { return [] }
        var seen = Set<String>()
        return try [("data-url", "720p"), ("data-url1080", "1080p"), ("data-url4k", "2160p"), ("data-url360", "360p")].compactMap { attribute, quality in
            guard let stream = StreamChoice(url(try anchor.attr(attribute)), quality: quality), seen.insert(stream.id).inserted else { return nil }
            return stream
        }
    }
    /// VODU offers one Arabic WebVTT file on the play link.
    public static func subtitles(_ html: String, id: String) throws -> [SubtitleTrack] {
        let doc = try document(html)
        if let video = try doc.select("video#moviePlayer").first() {
            return try video.select("track[src]").array().compactMap { track in
                let language = try track.attr("srclang")
                guard let link = URL(string: url(try track.attr("src"))), let host = link.host,
                      SourceNetwork.belongs(host, to: "vodu.me") else { return nil }
                return SubtitleTrack(url: link, language: language, title: language == "ar" ? "العربية" : try track.attr("label"))
            }
        }
        guard let anchor = try anchor(doc, id: id) else { return [] }
        let raw = url(try anchor.attr("data-webvtt"))
        guard let link = URL(string: raw), !raw.isEmpty else { return [] }
        return [SubtitleTrack(url: link, language: "ar", title: "العربية")]
    }
    public static func streams(_ html: String, id: String) throws -> [StreamChoice] {
        _ = try VoduKey(id)
        let doc = try document(html)
        guard try !doc.select("video#moviePlayer").isEmpty() else { return try streamList(anchor(doc, id: id)) }
        struct Source: Decodable { let url: String }
        guard let start = html.range(of: "const qualitiesRaw = "),
              let end = html[start.upperBound...].firstIndex(of: ";") else { return [] }
        let data = Data(html[start.upperBound..<end].utf8)
        let streams = try? JSONDecoder().decode([String:Source].self, from: data)
        var seen = Set<String>()
        var results = (streams ?? [:]).sorted { (Int($0.key) ?? 0) > (Int($1.key) ?? 0) }.compactMap { entry -> StreamChoice? in
            guard let height = Int(entry.key), height > 0,
                  let stream = StreamChoice(url(entry.value.url), quality: "\(height)p"),
                  let host = stream.url.host, SourceNetwork.belongs(host, to: "vodu.me"),
                  seen.insert(stream.id).inserted else { return nil }
            return stream
        }
        if results.isEmpty, let marker = html.range(of: "const fallbackUrl = "),
           let end = html[marker.upperBound...].firstIndex(of: ";"),
           let raw = try? JSONDecoder().decode(String.self, from: Data(html[marker.upperBound..<end].utf8)),
           let item = StreamChoice(url(raw), quality: "تلقائي"), let host = item.url.host,
           SourceNetwork.belongs(host, to: "vodu.me") { results.append(item) }
        return results
    }
    public static func detail(_ html: String, media: Media) throws -> (Media, [Season]) {
        let doc = try document(html), key = try VoduKey(media.id)
        if let title = try doc.select("h1").first(), let info = title.parent(),
           try !doc.select("a[href*=/play/]").isEmpty() {
            var result = media
            result.title = try title.text()
            if let section = info.parent()?.parent() {
                let poster = try image(section)
                if !poster.isEmpty { result.poster = poster }
            }
            if let bg = try doc.select("img.object-top").first() { result.backdrop = url(try bg.attr("src")) }
            result.overview = try info.parent()?.select("p.leading-relaxed").first()?.text() ?? media.overview
            let labels = try info.select("span").array().map { try $0.text() }
            result.year = labels.first { $0.count == 4 && Int($0) != nil } ?? result.year
            result.duration = labels.first { $0.hasSuffix(" min") } ?? result.duration
            result.rating = labels.first { $0.contains(".") && Double($0) != nil } ?? result.rating
            if let marker = html.range(of: "const trailerId = \"") {
                let candidate = String(html[marker.upperBound...].prefix(11))
                if YouTubeTrailer.appURL(videoID: candidate) != nil { result.youtubeTrailerID = candidate }
            }
            var seasons: [Season] = []
            for button in try doc.select("[data-season-tab]").array() {
                let tab = try button.attr("data-season-tab")
                guard Int(tab) != nil, let panel = try doc.getElementById("seasonPanel_" + tab) else { continue }
                let number = Int(try button.text().filter(\.isNumber)) ?? seasons.count + 1
                var episodes = [Media]()
                for link in try panel.select("a[href*=/play/episode/]").array() {
                    guard let u = URL(string: url(try link.attr("href"))), u.host == "movie.vodu.me",
                          u.path.range(of: "^/play/episode/[1-9][0-9]*$", options: .regularExpression) != nil else { continue }
                    var episode = result
                    episode.seriesID = "vodu:" + key.parent
                    episode.id = episode.seriesID + ":" + u.lastPathComponent
                    episode.isSeries = true
                    episode.season = number
                    let lines = try link.select("p").array().map { try $0.text() }
                    episode.episode = Int((lines.first ?? "").filter(\.isNumber)) ?? episodes.count + 1
                    episode.episodeTitle = lines.dropFirst().first ?? ""
                    episodes.append(episode)
                }
                if !episodes.isEmpty { seasons.append(Season(id: number, episodes: episodes.uniqueMedia().sorted { $0.episode < $1.episode })) }
            }
            seasons.sort { $0.id < $1.id }
            if key.episode != nil {
                guard let episode = seasons.flatMap(\.episodes).first(where: { $0.id == media.id }) else { throw CinemaError.invalidResponse }
                return (episode, seasons)
            }
            result.isSeries = !seasons.isEmpty || labels.contains("Series")
            return (result, seasons)
        }
        guard let content = try doc.select(".postcontent").first(), let heading = try content.select("h1").first() else { throw CinemaError.invalidResponse }
        let seasons = try seasons(doc, parent: key.parent)
        if key.episode != nil {
            guard let episode = seasons.flatMap(\.episodes).first(where: { $0.id == media.id }) else { throw CinemaError.invalidResponse }
            return (episode, seasons)
        }
        var result = media; result.title = try heading.text(); result.isSeries = media.isSeries || !seasons.isEmpty
        let poster = try image(content)
        if !poster.isEmpty { result.poster = poster; result.backdrop = poster }
        var metadata: [String: String] = [:]
        for heading in try content.select("h3").array() {
            let text = try heading.text()
            if let span = try heading.select("span").first() {
                let label = try span.text()
                metadata[label.trimmingCharacters(in: CharacterSet(charactersIn: ": "))] = String(text.dropFirst(label.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if text.trimmingCharacters(in: CharacterSet(charactersIn: ": ")).lowercased() == "synopsis" {
                var next = try heading.nextElementSibling()
                while let element = next {
                    if element.tagName() == "h4" { result.overview = try element.text(); break }
                    next = try element.nextElementSibling()
                }
            }
        }
        result.year = metadata["Year"] ?? result.year; result.duration = metadata["Runtime"] ?? result.duration
        result.rating = metadata["IMdB Rating"] ?? result.rating; result.quality = metadata["Quality"] ?? result.quality
        return (result, seasons)
    }
    private static func seasons(_ doc: Document, parent: String) throws -> [Season] {
        var labels: [String: String] = [:]
        for label in try doc.select(".customtabs .nav-tabs a[href]").array() { labels[try label.attr("href").replacingOccurrences(of: "#", with: "")] = try label.text() }
        let poster = try doc.select(".postcontent").first().map { try image($0) } ?? ""
        var episodes: [Media] = []
        for link in try doc.select(".episodeitem a.play").array() {
            let id = "vodu:\(parent):\(try link.attr("data-id"))"
            guard (try? VoduKey(id)) != nil else { continue }
            let title = try link.attr("data-title")
            let match = try NSRegularExpression(pattern: "S([0-9]+)E([0-9]+)", options: .caseInsensitive).firstMatch(in: title, range: NSRange(title.startIndex..., in: title))
            func number(_ group: Int) -> Int? { guard let match, let range = Range(match.range(at: group), in: title) else { return nil }; return Int(title[range]) }
            let tab = link.parents().array().first { $0.id().hasPrefix("tab-") }?.id() ?? ""
            let label = labels[tab] ?? ""
            let seasonMatch = try NSRegularExpression(pattern: "Season\\s*([0-9]+)", options: .caseInsensitive).firstMatch(in: label, range: NSRange(label.startIndex..., in: label))
            let labelSeason = seasonMatch.flatMap { Range($0.range(at: 1), in: label) }.flatMap { Int(label[$0]) }
            var media = Media(id: id, title: title); media.poster = poster; media.backdrop = poster
            media.seriesID = "vodu:" + parent; media.isSeries = true
            media.season = labelSeason ?? number(1) ?? 1; media.episode = number(2) ?? 0; media.episodeTitle = title
            episodes.append(media)
        }
        return Dictionary(grouping: episodes.uniqueMedia(), by: \.season).map { number, items in Season(id: number, episodes: items.sorted { $0.episode < $1.episode }) }.sorted { $0.id < $1.id }
    }
}
