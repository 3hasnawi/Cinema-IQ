import XCTest
@testable import CinemaCore

final class IntroDBIdentityTests: XCTestCase {
    private let episode = #"{"imdb_id":"tt0944947","media_type":"tv","is_movie":false,"season":1,"episode":2,"intro":{"start_ms":6000,"end_ms":105000},"outro":{"start_sec":3252,"end_sec":3320}}"#

    private func validate(_ json: String) -> SkipSegments? {
        IntroDBParser.validated(Data(json.utf8), imdbID: "tt0944947", season: 1, episode: 2, movie: false)
    }

    func testEpisodeIdentity() {
        XCTAssertEqual(validate(episode), SkipSegments(introStart: 6, introEnd: 105, creditsStart: 3252))
        for (original, replacement) in [
            ("tt0944947", "tt0903747"), ("season\":1", "season\":2"), ("episode\":2", "episode\":1"),
            ("season\":1", "season\":true"), ("false", "true"), ("false", "0"), ("tv", "movie"),
            (#""is_movie":false,"#, "")
        ] {
            XCTAssertNil(validate(episode.replacingOccurrences(of: original, with: replacement)), replacement)
        }
    }

    func testMissingIntroKeepsCredits() {
        let json = #"{"imdb_id":"tt0944947","media_type":"tv","is_movie":false,"season":1,"episode":1,"intro":null,"outro":{"start_ms":3631500,"end_ms":3699500}}"#
        let result = IntroDBParser.parse(Data(json.utf8), imdbID: "tt0944947", season: 1, episode: 1, movie: false)
        XCTAssertEqual(result, SkipSegments(creditsStart: 3631.5))
        XCTAssertFalse(result.offersNext(at: 3631, duration: 3700))
        XCTAssertTrue(result.offersNext(at: 3631.5, duration: 3700))
    }

    func testEmptyReplyIsDistinctFromInvalidIdentity() {
        XCTAssertNil(validate("invalid"))
        XCTAssertEqual(validate(#"{"imdb_id":"tt0944947","is_movie":false,"season":1,"episode":2,"intro":null,"outro":null}"#), SkipSegments())
    }

    func testMovieDoesNotRequireEpisodeNumbers() {
        let json = #"{"imdb_id":"tt0133093","media_type":"movie","is_movie":true,"outro":{"start_sec":7800,"end_sec":8100}}"#
        XCTAssertEqual(IntroDBParser.parse(Data(json.utf8), imdbID: "tt0133093", season: 0, episode: 0, movie: true),
                       SkipSegments(creditsStart: 7800))
    }
}
