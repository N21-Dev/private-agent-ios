import XCTest
@testable import PrivateAgent

final class MessageLocationTests: XCTestCase {
    func testRejectsStaleFutureAndInvalidFixes() {
        XCTAssertNil(MessageLocation.fromFix(latitude: 1.0, longitude: 1.0, obtainedAtMs: 1, nowMs: 120_002))
        XCTAssertNil(MessageLocation.fromFix(latitude: 1.0, longitude: 1.0, obtainedAtMs: 100, nowMs: 99))
        XCTAssertNil(MessageLocation.fromFix(latitude: .nan, longitude: 0.0, obtainedAtMs: 1, nowMs: 1))
        XCTAssertNil(MessageLocation.fromFix(latitude: 91.0, longitude: 0.0, obtainedAtMs: 1, nowMs: 1))
        XCTAssertNil(MessageLocation.fromFix(latitude: 0.0, longitude: -181.0, obtainedAtMs: 1, nowMs: 1))
    }

    func testSendsOnlyRoundedCoordinatesWithThisMessage() {
        let fix = MessageLocation.fromFix(latitude: 23.106789, longitude: -113.314159, obtainedAtMs: 10, nowMs: 50)!
        XCTAssertEqual("23.11, -113.31", fix.coordinates)
        let label = "[本次分享的大致位置（纬度, 经度）：23.11, -113.31]"
        XCTAssertEqual(label, outgoingText(" ", quote: "", location: fix))
        XCTAssertEqual("> A\n> B\n\n附近\n\n\(label)", outgoingText(" 附近 ", quote: "A\nB", location: fix))
        XCTAssertEqual("下一条", outgoingText("下一条", quote: "", location: nil))
        XCTAssertEqual("> 引用\n\n问题", outgoingText("问题", quote: "引用", location: nil))
    }

    func testExpiresFromFixTime() {
        let fix = MessageLocation.fromFix(latitude: 0.0, longitude: 0.0, obtainedAtMs: 50, nowMs: 120_050)!
        XCTAssertTrue(fix.isFresh(300_050))
        XCTAssertFalse(fix.isFresh(300_051))
        XCTAssertFalse(fix.isFresh(49))
    }
}
