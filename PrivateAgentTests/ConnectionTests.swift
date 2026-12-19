import Combine
import SwiftUI
import XCTest
@testable import PrivateAgent

private final class TestConnectionStore: ConnectionStorage {
    private(set) var attempts = 0

    func load() -> ConnectionConfig { ConnectionConfig(url: "", token: "") }
    func save(_ config: ConnectionConfig) throws {
        attempts += 1
        throw ApiError("Save failed")
    }
    func clear() throws { XCTFail("Unexpected clear") }
}

private final class WorkspaceFixture: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let url = request.url!
        let body: String
        var status = 200
        switch url.path {
        case "/v1/health": body = #"{"status":"ok"}"#
        case "/v1/sync":
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.value(forHTTPHeaderField: "X-Private-Agent-Platform"), "ios")
            switch url.host {
            case "sync.example":
                body = #"{"revision":"one:s1","selected_id":"s1","sessions":[{"id":"s1"}],"models":["example"],"messages":[{"id":"a","role":"assistant","content":"ok"}]}"#
            case "wait.example":
                XCTAssertGreaterThan(request.timeoutInterval, 15)
                body = #"{"revision":"one:s1","unchanged":true}"#
            case "other.example":
                body = #"{"revision":"one:s2","selected_id":"s2","sessions":[{"id":"s1"},{"id":"s2"}],"models":[],"messages":[]}"#
            case "delta.example":
                body = #"{"revision":"two:s1","base_revision":"one:s1","selected_id":"s1","sessions":[{"id":"s1"}],"models":[],"messages":[{"id":"a","role":"assistant","content":"done"},{"id":"c","role":"assistant","content":"report"}]}"#
            case "denied.example":
                status = 401
                body = "{}"
            default:
                status = 404
                body = "{}"
            }
        case "/v1/sessions": body = #"{"sessions":[{"id":"s1"},{"id":"s2"}]}"#
        case "/v1/models": body = #"{"models":["example"]}"#
        case "/v1/sessions/s1/messages":
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.value(forHTTPHeaderField: "X-Private-Agent-Platform"), "ios")
            body = #"{"message_id":"m1"}"#
        case "/v1/sessions/s1/snapshot" where url.host == "broken.example": body = "{}"
        case "/v1/sessions/s1/snapshot", "/v1/sessions/s2/snapshot": body = #"{"messages":[]}"#
        default:
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

private func fixtureClient(_ config: ConnectionConfig) -> AgentApi {
    let session = URLSessionConfiguration.ephemeral
    session.protocolClasses = [WorkspaceFixture.self]
    return AgentApi(baseUrl: config.url, token: config.token, configuration: session)
}

final class ConnectionTests: XCTestCase {
    func testSyncSnapshotAndQuietTimeout() async throws {
        let client = fixtureClient(ConnectionConfig(url: "https://sync.example", token: "fixture"))
        let first = try await client.sync(preferredId: "")
        XCTAssertEqual(first?.revision, "one:s1")
        XCTAssertEqual(first?.snapshot.messages.first?.content, "ok")
        XCTAssertEqual(first?.models, ["example"])
        let waiter = fixtureClient(ConnectionConfig(url: "https://wait.example", token: "fixture"))
        let quiet = try await waiter.sync(preferredId: "s1", after: first?.revision)
        XCTAssertNil(quiet)
    }

    func testSyncRejectsWrongSessionStaleRevisionAndUnauthorized() async {
        for host in ["other.example", "wait.example", "denied.example", "delta.example"] {
            let client = fixtureClient(ConnectionConfig(url: "https://\(host)", token: "fixture"))
            do {
                _ = try await client.sync(preferredId: "s1", after: "stale:s1")
                XCTFail("Invalid sync response accepted: \(host)")
            } catch {
                if host == "denied.example" { XCTAssertEqual((error as? ApiError)?.statusCode, 401) }
            }
        }
    }

    func testDeltaCanFinishAnEarlierReplyAndAppendAReport() async throws {
        let client = fixtureClient(ConnectionConfig(url: "https://delta.example", token: "fixture"))
        let history = AgentSnapshot(messages: [
            AgentMessage(id: "a", role: "assistant", content: "", status: "running"),
            AgentMessage(id: "b", role: "user", content: "follow-up")
        ])
        let update = try await client.sync(preferredId: "s1", after: "one:s1", baseline: history)
        XCTAssertEqual(update?.snapshot.messages.map(\.content), ["done", "follow-up", "report"])
        XCTAssertEqual(update?.revision, "two:s1")
        XCTAssertEqual(history.messages.first?.status, "running")
        do {
            _ = try await client.sync(preferredId: "s1", after: "stale:s1", baseline: history)
            XCTFail("Mismatched delta accepted")
        } catch {
            XCTAssertEqual((error as? ApiError)?.message, "增量同步版本不匹配")
        }
    }

    @MainActor
    func testProgressFitsSmallAndLargeTextWithoutAnimations() {
        let feedback = HapticsEngine()
        for type in [DynamicTypeSize.large, .accessibility5] {
            for scheme in [ColorScheme.light, .dark] {
                let step = RunStep(tool: "正在安排后台查询", seconds: nil, summary: "示例", kind: "tool", running: true)
                let message = AgentMessage(id: "a", role: "assistant", content: "示例", status: "running",
                                           elapsedSeconds: 999, steps: [step])
                let view = RunHeaderView(feedback: feedback, message: message)
                    .transaction { $0.disablesAnimations = true }
                    .environment(\.colorScheme, scheme)
                    .dynamicTypeSize(type)
                let host = UIHostingController(rootView: view)
                let fit = host.sizeThatFits(in: CGSize(width: 335, height: 667))
                XCTAssertLessThanOrEqual(fit.width, 336)
                XCTAssertGreaterThanOrEqual(fit.height, 44)
                XCTAssertLessThan(fit.height, 667)
            }
        }
    }

    func testSyncFallsBackToLegacyWorkspaceWhenEndpointAbsent() async throws {
        let client = fixtureClient(ConnectionConfig(url: "https://nas.example", token: "fixture"))
        let legacy = try await client.sync(preferredId: "s2")
        XCTAssertEqual(legacy?.selectedId, "s2")
        XCTAssertNil(legacy?.revision)
    }

    @MainActor
    func testComposerFitsSmallPhoneLandscapeAndAccessibilityText() {
        let vm = AgentStore(store: TestConnectionStore(), makeClient: fixtureClient)
        for size in [CGSize(width: 375, height: 667), CGSize(width: 667, height: 375)] {
            for type in [DynamicTypeSize.large, .accessibility5] {
                let landscape = size.width > size.height
                for draft in ["", "第一行\n第二行\n第三行\n第四行\n第五行"] {
                    vm.draft = draft
                    let view = Composer(vm: vm, focusToken: 0, models: {})
                        .dynamicTypeSize(type)
                        .environment(\.verticalSizeClass, landscape ? .compact : .regular)
                    let host = UIHostingController(rootView: view)
                    let fit = host.sizeThatFits(in: size)
                    XCTAssertLessThanOrEqual(fit.width, size.width + 1)
                    XCTAssertGreaterThanOrEqual(fit.height, 44)
                    XCTAssertLessThan(fit.height, size.height)
                }
            }
        }
    }

    func testMessageIdentifiesIOSClient() async throws {
        let client = fixtureClient(ConnectionConfig(url: "https://nas.example", token: "fixture"))
        try await client.send(sessionId: "s1", text: "hello", clientMessageId: "c1", preset: nil)
    }

    func testWorkspaceKeepsSelectedSessionOrFallsBackToFirst() async throws {
        let client = fixtureClient(ConnectionConfig(url: "https://nas.example", token: "fixture"))
        let existing = try await client.workspace(preferredId: "s2")
        let missing = try await client.workspace(preferredId: "other")
        XCTAssertEqual(existing.selectedId, "s2")
        XCTAssertEqual(missing.selectedId, "s1")
        XCTAssertEqual(existing.models, ["example"])
    }

    @MainActor
    func testFailedSwitchPreservesConversationAndUnsentInput() async {
        let store = TestConnectionStore()
        let vm = AgentStore(store: store, makeClient: fixtureClient)
        let originalID = vm.selectedId
        let history = vm.messages
        let fix = MessageLocation.fromFix(latitude: 1, longitude: 2, obtainedAtMs: 1, nowMs: 2)
        vm.draft = "draft"
        vm.quote = "quote"
        vm.location = fix
        for (host, attempts) in [("broken.example", 0), ("nas.example", 1)] {
            let finished = expectation(description: host)
            let observation = vm.$working.dropFirst().first { !$0 }.sink { _ in finished.fulfill() }
            vm.connect(url: "https://\(host)", token: "fixture")
            await fulfillment(of: [finished], timeout: 5)
            observation.cancel()
            XCTAssertEqual(store.attempts, attempts)
            XCTAssertFalse(vm.notice.isEmpty)
            XCTAssertTrue(vm.isPreview)
            XCTAssertEqual(vm.selectedId, originalID)
            XCTAssertEqual(vm.messages, history)
            XCTAssertEqual(vm.draft, "draft")
            XCTAssertEqual(vm.quote, "quote")
            XCTAssertEqual(vm.location, fix)
        }
    }

    @MainActor
    func testSendClearsComposerAndRebuildsInput() {
        let vm = AgentStore(store: TestConnectionStore(), makeClient: fixtureClient)
        vm.draft = "清空测试"
        let before = vm.composerRevision
        var updates = 0
        let observation = vm.objectWillChange.sink { updates += 1 }
        defer { observation.cancel() }
        vm.send()
        XCTAssertEqual(vm.draft, "")
        XCTAssertEqual(vm.quote, "")
        XCTAssertEqual(vm.composerRevision, before + 1)
        XCTAssertGreaterThan(updates, 0)
        XCTAssertEqual(vm.messages.last?.role, "user")
        XCTAssertEqual(vm.messages.last?.content, "清空测试")
    }

    @MainActor
    func testSelectedModelIsOneEntryEvenWhenMissingFromCatalog() async {
        let vm = AgentStore(store: TestConnectionStore(), makeClient: fixtureClient)
        vm.changeModel("local/model-01")
        XCTAssertTrue(vm.modelIds.contains("local/model-01"))
        vm.models.append("local/model-01")
        XCTAssertEqual(vm.modelIds.filter { $0 == "local/model-01" }.count, 1)
    }
}
