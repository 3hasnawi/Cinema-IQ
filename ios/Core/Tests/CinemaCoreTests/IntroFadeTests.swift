import XCTest
@testable import CinemaCore

final class IntroFadeTests: XCTestCase {
    func testTitleCardsWithBriefGapBeforeFinalBlackout() {
        let samples = [91,89,88,85,5,0,0,43,54,52,53,51,49,50,50,17,0,0,0,0,1798,5170,5181]
        XCTAssertEqual(IntroFade.offset(samples), 4.75)
    }

    func testOpeningFadesToBlackThenReturnsToPicture() {
        let samples = [2759,2203,2201,2269,2264,2157,615,19,0,0,0,0,0,0,3989] + Array(repeating: 4600, count: 8)
        XCTAssertEqual(IntroFade.offset(samples), 3.25)
    }

    func testRejectMissingFramesNoFadeOrPersistentBlack() {
        XCTAssertNil(IntroFade.offset([]))
        XCTAssertNil(IntroFade.offset(Array(repeating: 0, count: 23)))
        XCTAssertNil(IntroFade.offset(Array(repeating: 3000, count: 23)))
    }

    func testDoNotSkipAChapterCardAfterAShortDip() {
        XCTAssertNil(IntroFade.offset([162,150,0,0,0] + Array(repeating: 182, count: 18)))
    }

    func testDoNotCrossANewSceneToReachALaterBlackout() {
        XCTAssertNil(IntroFade.offset([90,0,0,4000,4500,0,0,0,0] + Array(repeating: 3500, count: 14)))
    }
}
