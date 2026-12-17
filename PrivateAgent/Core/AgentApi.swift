import Foundation

// 对照 Android AgentApi.kt：URLSession、禁止重定向、10s 连接 / 20s 读取超时、Bearer 头
final class AgentApi: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let baseUrl: String
    private let token: String
    private lazy var session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 20
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpShouldSetCookies = false
        return URLSession(configuration: config, delegate: self, delegateQueue: nil)
    }()

    init(baseUrl: String, token: String) {
        self.baseUrl = baseUrl
        self.token = token
    }

    // URLSessionDelegate：禁止跟随重定向（对照 instanceFollowRedirects = false）
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }

    private func segment(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? value
    }

    private func request(_ method: String, _ path: String, body: [String: Any]? = nil) async throws -> [String: Any] {
        guard let url = URL(string: "\(baseUrl)\(path)") else { throw ApiError("HTTP 400: 地址无效") }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue("application/json", forHTTPHeaderField: "Accept")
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
            throw ApiError("HTTP \(http.statusCode)\(detail.isBlank ? "" : ": \(detail)")")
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

    func sessions() async throws -> [AgentSession] {
        let result = try await request("GET", "/v1/sessions")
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
        let result = try await request("GET", "/v1/models")
        guard let list = result["models"] as? [String] else { throw ApiError("响应缺少 models") }
        return list
    }

    func snapshot(sessionId: String) async throws -> AgentSnapshot {
        let result = try await request("GET", "/v1/sessions/\(segment(sessionId))/snapshot")
        guard let rawMessages = result["messages"] as? [[String: Any]] else { throw ApiError("响应缺少 messages") }
        let messages = try rawMessages.map { try AgentMessage.parse($0) }
        var subagents: [Subagent] = []
        if let raw = result["subagents"] as? [[String: Any]] {
            for item in raw {
                guard let id = item["id"] as? String, let groupId = item["group_id"] as? String else { continue }
                let title = item["title"] as? String ?? ""
                subagents.append(Subagent(
                    id: id,
                    groupId: groupId,
                    title: title.isBlank ? "子助手" : title,
                    status: item["status"] as? String ?? "",
                    elapsedSeconds: (item["elapsed_seconds"] as? NSNumber)?.intValue ?? 0,
                    report: item["report"] as? String ?? ""
                ))
            }
        }
        return AgentSnapshot(messages: messages, subagents: subagents)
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

    func send(sessionId: String, text: String, clientMessageId: String, preset: ModelPreset?) async throws {
        var body: [String: Any] = ["text": text, "client_message_id": clientMessageId]
        if let preset, preset.temperature != nil || preset.maxTokens != nil {
            var options: [String: Any] = [:]
            if let temp = preset.temperature { options["temperature"] = temp }
            if let tokens = preset.maxTokens { options["max_tokens"] = tokens }
            body["model_options"] = options
        }
        _ = try await request("POST", "/v1/sessions/\(segment(sessionId))/messages", body: body)
    }

    func spawn(sessionId: String, prompt: String) async throws {
        _ = try await request("POST", "/v1/sessions/\(segment(sessionId))/subagents", body: ["prompt": prompt])
    }

    func steer(id: String, text: String) async throws {
        _ = try await request("POST", "/v1/subagents/\(segment(id))/steer", body: ["text": text])
    }

    func stopSubagent(id: String) async throws {
        _ = try await request("POST", "/v1/subagents/\(segment(id))/cancel", body: [:])
    }
}
