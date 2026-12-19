import CryptoKit
import Foundation
import Security

private final class AgentConnectionDelegate: NSObject, URLSessionTaskDelegate {
    private let endpoint: URL?
    // SHA-256 of the DER leaf in Android's nas_lan.crt. Rotate with the NAS certificate.
    private static let nasFingerprint = "51S3PYcSYnlqKvLtA3ffXP6MgNqsX4VYocgMFqNnT7w="

    init(endpoint: String) {
        self.endpoint = URL(string: endpoint)
    }

    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        let space = challenge.protectionSpace
        guard space.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let endpoint, endpoint.scheme?.lowercased() == "https",
              endpoint.host?.lowercased() == space.host.lowercased(), (endpoint.port ?? 443) == space.port,
              let trust = space.serverTrust,
              let chain = SecTrustCopyCertificateChain(trust) as? [SecCertificate],
              let leaf = chain.first,
              Data(SHA256.hash(data: SecCertificateCopyData(leaf) as Data)).base64EncodedString() == Self.nasFingerprint else {
            completionHandler(.performDefaultHandling, nil)
            return
        }
        // Keep URLSession's SSL policy, including the hostname check, for this connection only.
        guard SecTrustSetAnchorCertificates(trust, [leaf] as CFArray) == errSecSuccess,
              SecTrustEvaluateWithError(trust, nil) else {
            completionHandler(.cancelAuthenticationChallenge, nil)
            return
        }
        completionHandler(.useCredential, URLCredential(trust: trust))
    }

    // URLSessionDelegate：禁止跟随重定向（对照 instanceFollowRedirects = false）
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

struct RemoteWorkspace: Sendable {
    let sessions: [AgentSession]
    let models: [String]
    let selectedId: String
    let snapshot: AgentSnapshot
    var revision: String? = nil
}

final class AgentApi: Sendable {
    private let baseUrl: String
    private let token: String
    private let session: URLSession

    init(baseUrl: String, token: String, configuration config: URLSessionConfiguration = .ephemeral) {
        self.baseUrl = baseUrl
        self.token = token
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 30
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpShouldSetCookies = false
        session = URLSession(configuration: config, delegate: AgentConnectionDelegate(endpoint: baseUrl), delegateQueue: nil)
    }

    deinit { session.invalidateAndCancel() }

    private func segment(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? value
    }

    private func request(_ method: String, _ path: String, body: [String: Any]? = nil,
                         waiting: Bool = false) async throws -> [String: Any] {
        guard let url = URL(string: "\(baseUrl)\(path)") else { throw ApiError("HTTP 400: 地址无效") }
        var req = URLRequest(url: url)
        if waiting { req.timeoutInterval = 24 }
        req.httpMethod = method
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("ios", forHTTPHeaderField: "X-Private-Agent-Platform")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if let body {
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
            req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        }
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: req)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            if let urlError = error as? URLError, urlError.code == .cancelled {
                throw CancellationError()
            }
            throw ApiError(error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse else { throw ApiError("无效响应") }
        let text = String(data: data, encoding: .utf8) ?? ""
        if !(200...299).contains(http.statusCode) {
            var detail = ""
            if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let err = obj["error"] as? String { detail = err }
            throw ApiError("HTTP \(http.statusCode)\(detail.isBlank ? "" : ": \(detail)")", statusCode: http.statusCode)
        }
        if text.isBlank { return [:] }
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ApiError("响应格式无效")
        }
        return obj
    }

    func health() async throws {
        let result = try await request("GET", "/v1/health")
        if (result["status"] as? String) != "ok" { throw ApiError("服务未返回正常状态") }
    }

    func workspace(preferredId: String) async throws -> RemoteWorkspace {
        let available = try await sessions()
        let modelIds = try await models()
        let next = available.first { $0.id == preferredId } ?? available.first
        let history: AgentSnapshot
        if let next {
            history = try await snapshot(sessionId: next.id)
        } else {
            history = AgentSnapshot(messages: [])
        }
        return RemoteWorkspace(sessions: available, models: modelIds, selectedId: next?.id ?? "", snapshot: history)
    }

    // A missing endpoint means an older server. Authentication and decoding errors must propagate.
    func sync(preferredId: String, after: String? = nil, baseline: AgentSnapshot? = nil) async throws -> RemoteWorkspace? {
        var body: [String: Any] = ["session_id": preferredId]
        if let after { body["after"] = after }
        if baseline != nil && after != nil { body["delta"] = true }
        let result: [String: Any]
        do {
            result = try await request("POST", "/v1/sync", body: body, waiting: after != nil)
        } catch let error as ApiError where error.statusCode == 404 {
            return try await workspace(preferredId: preferredId)
        }
        guard let revision = result["revision"] as? String, !revision.isBlank else {
            throw ApiError("响应缺少同步版本")
        }
        if result["unchanged"] as? Bool == true {
            guard revision == after else { throw ApiError("同步版本不匹配") }
            return nil
        }
        let available = try parseSessions(result)
        let selected = available.first { $0.id == preferredId } ?? available.first
        guard let id = result["selected_id"] as? String, id == (selected?.id ?? "") else {
            throw ApiError("同步会话不匹配")
        }
        var snapshot = try parseSnapshot(result)
        if result["base_revision"] != nil {
            guard let baseline, let after, result["base_revision"] as? String == after,
                  id == preferredId, revision != after else { throw ApiError("增量同步版本不匹配") }
            snapshot = baseline.applying(snapshot)
        }
        return try RemoteWorkspace(sessions: available, models: parseModels(result), selectedId: id,
                                   snapshot: snapshot, revision: revision)
    }

    func sessions() async throws -> [AgentSession] {
        try parseSessions(await request("GET", "/v1/sessions"))
    }

    private func parseSessions(_ result: [String: Any]) throws -> [AgentSession] {
        guard let list = result["sessions"] as? [[String: Any]] else { throw ApiError("响应缺少 sessions") }
        return try list.map { item in
            guard let id = item["id"] as? String else { throw ApiError("响应缺少 id") }
            let title = (item["title"] as? String ?? "")
            return AgentSession(
                id: id,
                title: title.isBlank ? "新会话" : title,
                model: item["model"] as? String ?? "",
                updatedAt: item["updated_at"] as? String ?? ""
            )
        }
    }

    func models() async throws -> [String] {
        try parseModels(await request("GET", "/v1/models"))
    }

    private func parseModels(_ result: [String: Any]) throws -> [String] {
        guard let list = result["models"] as? [String] else { throw ApiError("响应缺少 models") }
        return list
    }

    func snapshot(sessionId: String) async throws -> AgentSnapshot {
        try parseSnapshot(await request("GET", "/v1/sessions/\(segment(sessionId))/snapshot"))
    }

    private func parseSnapshot(_ result: [String: Any]) throws -> AgentSnapshot {
        guard let rawMessages = result["messages"] as? [[String: Any]] else { throw ApiError("响应缺少 messages") }
        let messages = try rawMessages.map { try AgentMessage.parse($0) }
        guard Set(messages.map(\.id)).count == messages.count else { throw ApiError("消息编号重复") }
        return AgentSnapshot(messages: messages)
    }

    func createSession(model: String) async throws -> String {
        let result = try await request("POST", "/v1/sessions", body: ["model": model])
        guard let id = result["id"] as? String else { throw ApiError("响应缺少 id") }
        return id
    }

    func forkSession(id: String) async throws -> String {
        let result = try await request("POST", "/v1/sessions/\(segment(id))/fork", body: [:])
        guard let newId = result["id"] as? String else { throw ApiError("响应缺少 id") }
        return newId
    }

    func updateSession(id: String, title: String? = nil, model: String? = nil) async throws {
        var body: [String: Any] = [:]
        if let title { body["title"] = title }
        if let model { body["model"] = model }
        _ = try await request("PATCH", "/v1/sessions/\(segment(id))", body: body)
    }

    func send(sessionId: String, text: String, clientMessageId: String, preset: ModelPreset?, attachments: [AgentAttachment] = []) async throws {
        var body: [String: Any] = ["text": text, "client_message_id": clientMessageId]
        if !attachments.isEmpty {
            body["attachments"] = attachments.map { ["name": $0.name, "mime": $0.mime, "data": $0.data.base64EncodedString()] }
        }
        if let preset, preset.temperature != nil || preset.maxTokens != nil {
            var options: [String: Any] = [:]
            if let temp = preset.temperature { options["temperature"] = temp }
            if let tokens = preset.maxTokens { options["max_tokens"] = tokens }
            body["model_options"] = options
        }
        _ = try await request("POST", "/v1/sessions/\(segment(sessionId))/messages", body: body)
    }
}
