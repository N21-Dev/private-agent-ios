import CoreHaptics
import XCTest
@testable import PrivateAgent

final class ClientFeaturesTests: XCTestCase {
    func testJumpControlStability() {
        func view(_ gap: CGFloat) -> ChatViewport {
            ChatViewport(frame: CGRect(x: 0, y: gap - 680, width: 355, height: 1000), visibleHeight: 320)
        }
        XCTAssertFalse(view(20).needsJumpButton(wasVisible: false))
        XCTAssertTrue(view(55).needsJumpButton(wasVisible: false))
        XCTAssertTrue(view(20).needsJumpButton(wasVisible: true))
        XCTAssertFalse(view(10).needsJumpButton(wasVisible: true))
        XCTAssertTrue(view(-350).shouldFollow(from: view(0), preview: false))
        XCTAssertFalse(view(-360).shouldFollow(from: view(-350), preview: false))
    }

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
        XCTAssertEqual("https://[::1]/news", Endpoint.webAddress("[::1]/news"))
        XCTAssertEqual("https://[::1]:8443?q=12:30", Endpoint.webAddress("https://[::1]:8443?q=12:30"))
        XCTAssertEqual("https://example.com/?to=https://example.org", Endpoint.webAddress("example.com/?to=https://example.org"))
        for url in ["file:///data", "http://example.com", "javascript:alert(1)", "https://u@example.com"] {
            XCTAssertNil(Endpoint.webAddress(url), url)
        }
    }

    func testServiceRequiresHTTPSRoot() throws {
        XCTAssertEqual(try Endpoint.normalize(" https://nas.local:8443/ \n"), "https://nas.local:8443")
        XCTAssertEqual(try Endpoint.normalize("https://[2001:db8::1]/"), "https://[2001:db8::1]")
        XCTAssertEqual(try Endpoint.normalize("https://[::1]:65535"), "https://[::1]:65535")
        for input in ["nas.local", "https://nas.local/v1", "https://nas.local//", "https://nas.local/?x=1",
                      "https://nas.local/#fragment", "https://nas.local/%2F"] {
            XCTAssertThrowsError(try Endpoint.normalize(input), input)
        }
    }

    func testRejectsInvalidHostsCredentialsAndPorts() {
        for input in ["", "https://", "http://example.org", "https://bad host", "https://user:pass@example.org",
                      "https://example.org:0", "https://example.org:65536", "https://example.org:",
                      "https://example.org:/", "https://example.org:?q=1", "https://[::1]:/path",
                      "https://example.org:abc", "https://[::1]:70000"] {
            XCTAssertThrowsError(try Endpoint.normalize(input), input)
            XCTAssertNil(Endpoint.webAddress(input), input)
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

    func testHapticsHaveDifferentEnvelopesAndRespectDuration() throws {
        let curves = Pulse.allCases.filter { $0 != .tick }
        XCTAssertEqual(Set(curves.map { $0.amplitudes(strength: 1) }).count, curves.count)
        for pulse in curves {
            for length: Float in [30, 60, 150] {
                let pattern = try pulse.pattern(strength: 0.65, duration: length, sharpness: 0.5)
                XCTAssertEqual(pattern.duration, Double(length) / 1000, accuracy: 0.001)
            }
        }
    }

    func testAlertsOnlyAdvanceOnFinishedReplies() {
        let first = AgentMessage(id: "a", role: "assistant", content: "one")
        let second = AgentMessage(id: "b", role: "assistant", content: "two", status: "running")
        var history = [first, AgentMessage(id: "u", role: "user", content: "hi"), second]
        let before = history.latestReply()
        XCTAssertEqual("a", before)
        XCTAssertFalse(history.hasNewReply(before: before))
        history[2].status = "completed"
        XCTAssertTrue(history.hasNewReply(before: before))
        XCTAssertFalse(history.hasNewReply(before: history.latestReply()))
        XCTAssertFalse(history.hasNewReply(before: "another-session"))
        history.append(AgentMessage(id: "report", role: "assistant", content: "review"))
        XCTAssertTrue(history.hasNewReply(before: "b"))
    }

    func testFirstReplyMustBeCompleteAndNonempty() {
        var reply = AgentMessage(id: "a", role: "assistant", content: "answer")
        XCTAssertTrue([reply].hasNewReply(before: ""))
        for status in ["queued", "running", "failed", "cancelled"] {
            reply.status = status
            XCTAssertFalse([reply].hasNewReply(before: ""))
        }
        reply.status = "completed"
        reply.content = " \n "
        XCTAssertFalse([reply].hasNewReply(before: ""))
    }

    func testFollowLatestRespectsHistoryReadingAndKeyboard() {
        let end = ChatViewport(frame: CGRect(x: 0, y: -400, width: 375, height: 1000), visibleHeight: 600)
        let reading = ChatViewport(frame: CGRect(x: 0, y: -80, width: 375, height: 1000), visibleHeight: 600)
        let longer = ChatViewport(frame: CGRect(x: 0, y: -400, width: 375, height: 1300), visibleHeight: 600)
        let keyboard = ChatViewport(frame: CGRect(x: 0, y: -400, width: 375, height: 1000), visibleHeight: 320)
        XCTAssertTrue(reading.shouldFollow(from: nil, preview: false))
        XCTAssertFalse(reading.shouldFollow(from: nil, preview: true))
        XCTAssertFalse(reading.shouldFollow(from: end, preview: false))
        XCTAssertFalse(longer.shouldFollow(from: reading, preview: false))
        XCTAssertTrue(longer.shouldFollow(from: end, preview: false))
        XCTAssertTrue(keyboard.shouldFollow(from: end, preview: false))
        XCTAssertFalse(end.shouldFollow(from: longer, preview: false))
    }

    func testSendingWithKeyboardOpenRecoversAnOffscreenTranscript() {
        let reading = ChatViewport(frame: CGRect(x: 0, y: -500, width: 375, height: 1200), visibleHeight: 320)
        let overshot = ChatViewport(frame: CGRect(x: 0, y: -1450, width: 375, height: 1400), visibleHeight: 320)
        let settled = ChatViewport(frame: CGRect(x: 0, y: -1080, width: 375, height: 1400), visibleHeight: 320)
        XCTAssertFalse(overshot.atBottom)
        XCTAssertTrue(overshot.shouldFollow(from: reading, preview: false))
        XCTAssertFalse(settled.shouldFollow(from: overshot, preview: false))
        XCTAssertFalse(ChatViewport(frame: .zero, visibleHeight: 320).shouldFollow(from: reading, preview: false))
    }

    func testStopsOversizeReads() throws {
        let dir = FileManager.default.temporaryDirectory
        let out1 = dir.appendingPathComponent("limit-\(UUID().uuidString).tmp")
        defer { try? FileManager.default.removeItem(at: out1) }
        FileManager.default.createFile(atPath: out1.path, contents: nil)
        let result = OutputStream(url: out1, append: false)!
        result.open()
        let input = InputStream(data: Data(repeating: 1, count: 100))
        input.open()
        try copyLimited(from: input, to: result, limit: 100)
        result.close()
        XCTAssertEqual(100, (try? Data(contentsOf: out1).count))

        let out2 = dir.appendingPathComponent("limit-\(UUID().uuidString).tmp")
        defer { try? FileManager.default.removeItem(at: out2) }
        FileManager.default.createFile(atPath: out2.path, contents: nil)
        let result2 = OutputStream(url: out2, append: false)!
        result2.open()
        let input2 = InputStream(data: Data(repeating: 1, count: 101))
        input2.open()
        XCTAssertThrowsError(try copyLimited(from: input2, to: result2, limit: 100))
        result2.close()
    }

    func testDocumentFormatsAndLimits() throws {
        func format(_ name: String) throws -> PreviewFormat {
            try PreviewFormat(url: URL(fileURLWithPath: name))
        }
        XCTAssertEqual(try format("Notes.MD"), .markdown)
        XCTAssertEqual(try format("notes.markdown").limit, 512 * 1024)
        XCTAssertEqual(try format("notes.txt"), .text)
        XCTAssertEqual(try format("report.PDF").limit, 48 * 1024 * 1024)
        XCTAssertEqual(try format("report.docx").limit, 20 * 1024 * 1024)
        XCTAssertEqual(try format("legacy.doc"), .word)
        XCTAssertThrowsError(try format("archive.zip"))
    }

    func testPreviewCleanupPreservesOriginal() async throws {
        let source = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).md")
        defer { try? FileManager.default.removeItem(at: source) }
        let body = String(repeating: "## 标题\n", count: 3000)
        try Data(body.utf8).write(to: source)
        let file = try await PreviewFile.prepare(source)
        XCTAssertTrue(file.markdown)
        XCTAssertEqual(file.text, body)
        XCTAssertNotEqual(file.url, source)
        XCTAssertEqual(file.url.lastPathComponent, source.lastPathComponent)
        file.remove()
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.url.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.path))
    }

    func testLiveStepsPreservePublicNotesAndMeasureShortCalls() throws {
        var raw: [String: Any] = [
            "id": "m", "role": "assistant", "status": "running",
            "steps": [
                ["type": "model", "elapsed_ms": 450, "elapsed_seconds": 0],
                ["type": "update", "summary": "我先核对。"],
                ["type": "tool", "name": "查阅记忆", "summary": "工具：memory_read", "status": "running"]
            ] as [[String: Any]]
        ]
        let steps = try AgentMessage.parse(raw).steps
        XCTAssertEqual(steps.map(\.title), ["模型响应", "进度说明", "查阅记忆"])
        XCTAssertEqual(steps.first?.durationLabel, "450 毫秒")
        XCTAssertEqual(steps.dropFirst().first?.summary, "我先核对。")
        XCTAssertTrue(steps.last?.running == true)
        raw["status"] = "failed"
        XCTAssertFalse(try AgentMessage.parse(raw).steps.contains(where: \.running))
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
