import XCTest
@testable import PrivateAgent

final class TimelineTests: XCTestCase {
    private let first = "**9:00 出发**  \n带伞。"
    private let second = "**10:30 休息**\n喝水。"

    func testRendersSampleFromTheSameTextAsCopy() throws {
        let sample = sampleConversations()["preview-1"]!.messages.last!
        let timeline = try XCTUnwrap(timelineOf(sample.content))
        XCTAssertEqual(3, timeline.entries.count)
        XCTAssertEqual("二沙岛", timeline.entries.first?.title)
        XCTAssertEqual("18:30", timeline.entries.last?.time)
        XCTAssertTrue(sample.content.hasPrefix(try XCTUnwrap(timeline.intro)))
    }

    func testHandlesPlainListsAndParagraphs() {
        let schedule = timelineOf("\(first)\n\n\(second)")
        XCTAssertEqual("09:00", schedule?.entries.first?.time)
        XCTAssertEqual(schedule, timelineOf("- **9:00 出发** 带伞。\n- **10:30 休息** 喝水。"))
    }

    func testPreservesOtherRichText() {
        let cases: [String] = [
            first,
            "\(first)\n\n\(second)\n\n结语",
            "\(first)\n\n\(second) [链接](https://example.com)",
            "\(first)\n\n**25:00 错误** 无效",
            "```\n\(first)\n\n\(second)\n```",
            "## 标题\n\n\(first)\n\n\(second)",
            "\(first)\n\n\(second) `code`",
        ]
        for text in cases {
            XCTAssertNil(timelineOf(text), text)
        }
    }
}
