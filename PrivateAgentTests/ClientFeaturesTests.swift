import XCTest
@testable import PrivateAgent

final class ClientFeaturesTests: XCTestCase {
    func testLimitsModelOptions() {
        XCTAssertTrue(validModel("example", temperature: "", tokens: ""))
        XCTAssertTrue(validModel("example", temperature: "0.2", tokens: "8192"))
        XCTAssertFalse(validModel("", temperature: "1", tokens: "1"))
        XCTAssertFalse(validModel("example", temperature: "NaN", tokens: "1"))
        XCTAssertFalse(validModel("example", temperature: "2.1", tokens: "42"))
        XCTAssertFalse(validModel("example", temperature: "0", tokens: "0"))
    }

    func testAcceptsOnlyWebAddresses() {
        XCTAssertEqual("https://example.com/news", Endpoint.webAddress(" example.com/news "))
        for url in ["file:///data", "http://example.com", "javascript:alert(1)", "https://u@example.com"] {
            XCTAssertNil(Endpoint.webAddress(url), url)
        }
    }

    func testPulsesEndSilentlyAndRespectStrength() {
        for pulse in Pulse.allCases where pulse != .tick {
            let values = pulse.amplitudes(strength: 0.5)
            XCTAssertTrue(values.allSatisfy { $0 >= 0 && $0 <= 128 })
            XCTAssertEqual(0, values.last)
            XCTAssertGreaterThan(values.max() ?? 0, 0)
        }
    }

    func testAlertsOnlyAdvanceOnFinishedReplies() {
        let first = AgentMessage(id: "a", role: "assistant", content: "one")
        let second = AgentMessage(id: "b", role: "assistant", content: "two", status: "running")
        let history = [first, AgentMessage(id: "u", role: "user", content: "hi"), second]
        XCTAssertEqual("a", history.latestReply())
        XCTAssertEqual("b", (history + [AgentMessage(id: "b", role: "assistant", content: "two", status: "completed")]).latestReply())
    }

    func testStopsOversizeReads() throws {
        let dir = FileManager.default.temporaryDirectory
        let out1 = dir.appendingPathComponent("limit-\(UUID().uuidString).tmp")
        FileManager.default.createFile(atPath: out1.path, contents: nil)
        let result = OutputStream(url: out1, append: false)!
        result.open()
        let input = InputStream(data: Data(repeating: 1, count: 100))
        input.open()
        try copyLimited(from: input, to: result, limit: 100)
        result.close()
        XCTAssertEqual(100, (try? Data(contentsOf: out1).count))

        let out2 = dir.appendingPathComponent("limit-\(UUID().uuidString).tmp")
        FileManager.default.createFile(atPath: out2.path, contents: nil)
        let result2 = OutputStream(url: out2, append: false)!
        result2.open()
        let input2 = InputStream(data: Data(repeating: 1, count: 101))
        input2.open()
        XCTAssertThrowsError(try copyLimited(from: input2, to: result2, limit: 100))
        result2.close()
    }

    func testParsesMessageSnapshot() throws {
        let json: [String: Any] = [
            "id": "m2", "role": "assistant", "content": "**你好**",
            "created_at": "2026-12-16T10:00:02+08:00", "status": "completed",
            "elapsed_seconds": 2,
            "steps": [
                ["type": "thinking", "elapsed_seconds": 1, "summary": "识别出问候意图。"],
                ["type": "tool", "name": "日程查询", "elapsed_seconds": 1, "summary": "查看今日公开日程。"],
                ["type": "unknown"],
            ],
        ]
        let message = try AgentMessage.parse(json)
        XCTAssertEqual("私人助手", message.name)
        XCTAssertEqual(2, message.elapsedSeconds)
        XCTAssertEqual(2, message.steps.count)
        XCTAssertNil(message.steps[0].tool)
        XCTAssertEqual("日程查询", message.steps[1].tool)
    }
}
