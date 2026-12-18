import XCTest
@testable import CinemaCore

final class CinemanaArtworkTests: XCTestCase {
    func testMatchedArtworkAndTrailerStayOutOfLibrary() throws {
        let row: [String: Any] = [
            "nb": "41", "ar_title": "اختبار", "imdbUrlRef": "https://www.imdb.com/title/tt1234567/",
            "trailer": "https://www.youtube.com/watch?v=abc-123_456",
            "actorsInfo": [["nb":"7", "name":"Actor", "staff_img":"https://cnth2.shabakaty.cc/photo.jpg"]]
        ]
        let film = try XCTUnwrap(CinemanaClient.items([row]).first)
        XCTAssertEqual(film.youtubeTrailerID, "abc-123_456")
        XCTAssertNil(film.trailerURL)
        XCTAssertEqual(film.artworkIMDbID, "tt1234567")
        XCTAssertEqual(film.catalogCast.first?.photo, "https://cnth2.shabakaty.cc/photo.jpg")
        let saved = try JSONDecoder().decode(Media.self, from: JSONEncoder().encode(film))
        XCTAssertNil(saved.artworkIMDbID)
        XCTAssertNil(saved.youtubeTrailerID)
        XCTAssertTrue(saved.catalogCast.isEmpty)
    }

    func testInvalidLinksDoNotReplaceArtwork() throws {
        let row = ["nb":"42", "imdbUrlRef":"https://imdb.com.example.org/title/tt1234567/",
                   "trailer":"https://youtu.be.example.org/abc-123_456"]
        let film = try XCTUnwrap(CinemanaClient.items([row]).first)
        XCTAssertNil(film.artworkIMDbID)
        XCTAssertNil(film.youtubeTrailerID)
        XCTAssertNil(film.trailerURL)
    }
}
