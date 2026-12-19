import Combine
import Foundation

// MARK: - 数据模型（对照 Android Models.kt / AgentApi.kt / MessageLocation.kt / ConnectionStore.kt / ViewerActivity.kt）

struct AgentSession: Identifiable, Equatable, Sendable {
    let id: String
    var title: String
    var model: String
    var updatedAt: String = ""
}

struct RunStep: Equatable, Sendable {
    let tool: String?
    let seconds: Int?
    let summary: String
    var kind: String = "thinking"
    var milliseconds: Int? = nil
    var running = false
    var failed = false

    var title: String {
        if let tool { return tool }
        if kind == "update" { return "进度说明" }
        return kind == "model" ? "模型响应" : "分析"
    }

    var durationLabel: String? {
        if let milliseconds {
            if milliseconds < 1000 {
                return milliseconds == 0 ? "不足 1 毫秒" : "\(milliseconds) 毫秒"
            }
            let seconds = Double(milliseconds) / 1000
            return seconds.formatted(.number.precision(.fractionLength(0...1))) + " 秒"
        }
        return seconds.map { "\($0) 秒" }
    }
}

struct AgentAttachment: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let mime: String
    let data: Data
}

struct AgentMessage: Identifiable, Equatable, Sendable {
    let id: String
    let role: String
    var content: String
    var createdAt: String = ""
    var status: String = "completed"
    var elapsedSeconds: Int? = nil
    var steps: [RunStep] = []
    var name: String = "私人助手"
}

struct AgentSnapshot: Equatable, Sendable {
    var messages: [AgentMessage]

    // The API never deletes or reorders messages. A late reply can update a row above the last one.
    func applying(_ changes: AgentSnapshot) -> AgentSnapshot {
        guard !changes.messages.isEmpty else { return self }
        var merged = self
        let positions = Dictionary(uniqueKeysWithValues: messages.indices.map { (messages[$0].id, $0) })
        for message in changes.messages {
            if let index = positions[message.id] {
                merged.messages[index] = message
            } else {
                merged.messages.append(message)
            }
        }
        return merged
    }
}

struct ModelPreset: Equatable, Sendable {
    let id: String
    var label: String
    var temperature: Double?
    var maxTokens: Int?
}

extension String {
    var isBlank: Bool { trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    var inProgress: Bool { self == "running" || self == "queued" }
}

func statusName(_ status: String) -> String {
    switch status {
    case "running": return "进行中"
    case "queued": return "排队中"
    case "completed": return "已完成"
    case "cancelled": return "已停止"
    case "failed": return "失败"
    default: return status
    }
}

func validModel(_ id: String, temperature: String, tokens: String) -> Bool {
    let idOk = !id.isBlank && id.count <= 160 && !id.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) }
    let tempOk: Bool = {
        if temperature.isBlank { return true }
        guard let value = Double(temperature) else { return false }
        return value >= 0.0 && value <= 2.0
    }()
    let tokensOk: Bool = {
        if tokens.isBlank { return true }
        guard let value = Int(tokens) else { return false }
        return value >= 1 && value <= 1048576
    }()
    return idOk && tempOk && tokensOk
}

extension Array where Element == AgentMessage {
    func latestReply() -> String {
        last { $0.role == "assistant" && $0.status == "completed" && !$0.content.isBlank }?.id ?? ""
    }

    func hasNewReply(before: String, latest: String? = nil) -> Bool {
        let reply = latest ?? latestReply()
        return !reply.isEmpty && reply != before && (before.isEmpty || contains { $0.id == before })
    }
}

// MARK: - JSON 解析

private func intValue(_ any: Any?) -> Int? {
    guard let number = any as? NSNumber else { return nil }
    if CFGetTypeID(number) == CFBooleanGetTypeID() { return nil }
    return number.intValue
}

private func seconds(_ json: [String: Any]) -> Int? {
    guard let value = intValue(json["elapsed_seconds"]), value >= 0 else { return nil }
    return value
}

extension AgentMessage {
    static func parse(_ item: [String: Any]) throws -> AgentMessage {
        guard let id = item["id"] as? String else { throw ApiError("响应缺少 id") }
        guard let role = item["role"] as? String else { throw ApiError("响应缺少 role") }
        var steps: [RunStep] = []
        if let rawSteps = item["steps"] as? [[String: Any]] {
            for step in rawSteps {
                let type = step["type"] as? String ?? ""
                let tool: String?
                switch type {
                case "tool":
                    let name = step["name"] as? String ?? ""
                    tool = name.isBlank ? "工具" : name
                case "thinking", "model", "update":
                    tool = nil
                default:
                    continue
                }
                let ms = intValue(step["elapsed_ms"])
                steps.append(RunStep(tool: tool, seconds: seconds(step), summary: step["summary"] as? String ?? "",
                                     kind: type, milliseconds: ms.flatMap { $0 >= 0 ? $0 : nil },
                                     running: step["status"] as? String == "running" &&
                                         (item["status"] as? String)?.inProgress == true,
                                     failed: step["status"] as? String == "failed"))
            }
        }
        let name = (item["name"] as? String ?? "")
        return AgentMessage(
            id: id,
            role: role,
            content: item["content"] as? String ?? "",
            createdAt: item["created_at"] as? String ?? "",
            status: item["status"] as? String ?? "completed",
            elapsedSeconds: seconds(item),
            steps: steps,
            name: name.isBlank ? "私人助手" : name
        )
    }
}

struct ApiError: Error, LocalizedError, Equatable {
    let message: String
    let statusCode: Int?
    init(_ message: String, statusCode: Int? = nil) {
        self.message = message
        self.statusCode = statusCode
    }
    var errorDescription: String? { message }
}

// MARK: - 模型预设（本机）

final class PresetsStore: ObservableObject {
    @Published private(set) var entries: [String: ModelPreset] = [:]
    @Published private(set) var defaultId: String?
    private var scope = ""
    private let defaults = UserDefaults.standard
    private let storageKey = "models_store"

    init(endpoint: String) { load(endpoint) }

    private func all() -> [String: String] {
        defaults.dictionary(forKey: storageKey) as? [String: String] ?? [:]
    }

    private func persist(_ value: String) {
        var map = all()
        map[scope] = value
        defaults.set(map, forKey: storageKey)
    }

    func load(_ endpoint: String) {
        scope = endpoint
        entries = [:]
        defaultId = nil
        let raw = all()[scope] ?? "{}"
        guard let data = raw.data(using: .utf8),
              let dataObj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        var loaded: [String: ModelPreset] = [:]
        if let list = dataObj["presets"] as? [String: Any] {
            for (id, value) in list {
                guard let row = value as? [String: Any] else { continue }
                let label = row["label"] as? String ?? ""
                let temp = (row["temperature"] as? NSNumber)?.doubleValue
                let tokens = intValue(row["max_tokens"])
                loaded[id] = ModelPreset(id: id, label: label, temperature: temp, maxTokens: tokens)
            }
        }
        entries = loaded
        let def = dataObj["default"] as? String
        defaultId = def.flatMap { loaded[$0] != nil ? $0 : nil }
    }

    func save(_ model: ModelPreset, makeDefault: Bool, remove: Bool = false) {
        if remove {
            entries.removeValue(forKey: model.id)
        } else {
            entries[model.id] = model
        }
        if makeDefault && !remove {
            defaultId = model.id
        } else if model.id == defaultId {
            defaultId = nil
        }
        var list: [String: Any] = [:]
        for (id, entry) in entries {
            var row: [String: Any] = ["label": entry.label]
            if let temp = entry.temperature { row["temperature"] = temp } else { row["temperature"] = NSNull() }
            if let tokens = entry.maxTokens { row["max_tokens"] = tokens } else { row["max_tokens"] = NSNull() }
            list[id] = row
        }
        let payload: [String: Any] = ["default": defaultId ?? NSNull(), "presets": list]
        if let data = try? JSONSerialization.data(withJSONObject: payload),
           let text = String(data: data, encoding: .utf8) {
            persist(text)
        }
    }
}

// MARK: - 端点校验（对照 normalizeEndpoint / webAddress）

enum Endpoint {
    private static func httpsComponents(_ value: String) -> URLComponents? {
        guard let comps = URLComponents(string: value),
              comps.scheme?.lowercased() == "https",
              let host = comps.host, !host.isEmpty,
              host.rangeOfCharacter(from: .whitespacesAndNewlines) == nil,
              host.rangeOfCharacter(from: CharacterSet(charactersIn: "/\\?#@")) == nil,
              comps.url != nil else { return nil }
        // Foundation reports no port range for "https://host:", even though the colon is present.
        guard let parsed = comps.string, let hostRange = comps.rangeOfHost else { return nil }
        if parsed[hostRange.upperBound...].hasPrefix(":") {
            guard let port = comps.port, (1...65535).contains(port) else { return nil }
        }
        return comps
    }

    static func normalize(_ input: String) throws -> String {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var comps = httpsComponents(trimmed) else {
            throw ApiError("请输入有效的 HTTPS 地址和端口")
        }
        if comps.user != nil || comps.password != nil || comps.query != nil || comps.fragment != nil {
            throw ApiError("地址不能包含账号、查询参数或片段")
        }
        let path = comps.percentEncodedPath
        if !path.isEmpty && path != "/" {
            throw ApiError("只填写服务根地址")
        }
        comps.path = ""
        guard let result = comps.string else { throw ApiError("无效地址") }
        return result
    }

    static func webAddress(_ input: String) -> String? {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let explicitScheme = value.prefix { !"/?#".contains($0) }.hasSuffix(":") && value.contains("://")
        let candidate = explicitScheme ? value : "https://\(value)"
        guard let comps = httpsComponents(candidate),
              comps.user == nil, comps.password == nil else { return nil }
        return comps.string
    }
}

// MARK: - 位置（对照 MessageLocation.kt）

struct MessageLocation: Equatable, Sendable {
    let coordinates: String
    private let obtainedAtMs: Int64

    func isFresh(_ nowMs: Int64) -> Bool {
        let delta = nowMs - obtainedAtMs
        return delta >= 0 && delta <= 300_000
    }

    static func fromFix(latitude: Double, longitude: Double, obtainedAtMs: Int64, nowMs: Int64) -> MessageLocation? {
        guard latitude.isFinite, longitude.isFinite else { return nil }
        guard latitude >= -90.0 && latitude <= 90.0, longitude >= -180.0 && longitude <= 180.0 else { return nil }
        let delta = nowMs - obtainedAtMs
        guard delta >= 0 && delta <= 120_000 else { return nil }
        let text = String(format: "%.2f, %.2f", locale: Locale(identifier: "en_US_POSIX"), latitude, longitude)
        return MessageLocation(coordinates: text, obtainedAtMs: obtainedAtMs)
    }
}

func outgoingText(_ text: String, quote: String, location: MessageLocation?) -> String {
    var parts: [String] = []
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if !trimmed.isEmpty { parts.append(trimmed) }
    if let location {
        parts.append("[本次分享的大致位置（纬度, 经度）：\(location.coordinates)]")
    }
    let body = parts.joined(separator: "\n\n")
    if quote.isEmpty { return body }
    let quoted = quote.split(separator: "\n", omittingEmptySubsequences: false).map { "> \($0)" }.joined(separator: "\n")
    return quoted + "\n\n" + body
}
