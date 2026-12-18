import XCTest
@testable import CinemaCore

final class VoduPageTests: XCTestCase {
    func testModernCatalogAndSeason() throws {
        let catalog = """
        <h1>Series</h1><a href="/item/321"><img src="/poster.jpg"><p>Test</p></a>
        <a href="https://invalid.example/item/222"><p>Other</p></a>
        """
        let items = try VoduParser.catalog(catalog, series: true)
        XCTAssertEqual(items.map(\.id), ["vodu:321"])
        let html = """
        <div><div><div><h1>Test</h1><span>2026</span><span>8.0</span></div>
        <p class="leading-relaxed">Overview</p></div></div>
        <button data-season-tab="123">Season 02</button><div id="seasonPanel_123">
        <a href="/play/episode/654"><p>Episode 3</p><p>Third</p></a></div>
        <script>const trailerId = "abcdefghijk";</script>
        """
        let (show, seasons) = try VoduParser.detail(html, media: XCTUnwrap(items.first))
        XCTAssertEqual(show.overview, "Overview")
        XCTAssertEqual(show.youtubeTrailerID, "abcdefghijk")
        XCTAssertEqual(seasons.first?.id, 2)
        XCTAssertEqual(seasons.first?.episodes.first?.id, "vodu:321:654")
        XCTAssertEqual(seasons.first?.episodes.first?.episode, 3)
    }

    func testPlayerAndSubtitlesAreScopedToProvider() throws {
        let html = """
        <video id="moviePlayer"><track src="/ar.vtt" srclang="ar"></video>
        <script>const qualitiesRaw = {"720":{"url":"/media.mp4"},"1080":{"url":"https://invalid.example/movie.mp4"}};</script>
        """
        XCTAssertEqual(try VoduParser.streams(html, id: "vodu:321").map(\.quality), ["720p"])
        XCTAssertEqual(try VoduParser.subtitles(html, id: "vodu:321").first?.language, "ar")
        XCTAssertThrowsError(try VoduParser.streams(html, id: "vodu:../1"))
    }
}
