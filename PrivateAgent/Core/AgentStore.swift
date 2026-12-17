import Foundation
import UIKit

// 对照 Android AgentViewModel.kt
@MainActor
final class AgentStore: ObservableObject {
    let feedback = HapticsEngine()
    let alerts: ReplyAlerts
    private let store = ConnectionStore()
    private var api: AgentApi?
    private var previewHistory: [String: AgentSnapshot] = [:]
    private var drafts: [String: String] = [:]
    private var quotes: [String: String] = [:]
    private var pendingMessage: (session: String, clean: String, clientId: String)?
    private var syncTask: Task<Void, Never>?
    private var pollTask: Task<Void, Never>?

    @Published var config: ConnectionConfig
    @Published var connected = false
    @Published var working = false
    @Published var notice = ""
    @Published var location: MessageLocation? {
        didSet { /* 位置只在选中会话内有效，切换会话时清空（见 selectSession） */ }
    }
    @Published private(set) var selectedId = ""

    @Published var sessions: [AgentSession] = []
    @Published var messages: [AgentMessage] = []
    @Published var subagents: [Subagent] = []
    @Published var models: [String] = []
    @Published var presets: PresetsStore

    var draft: String {
        get { drafts[selectedId] ?? "" }
        set { drafts[selectedId] = newValue; objectWillChange.send() }
    }
    var quote: String {
        get { quotes[selectedId] ?? "" }
        set {
            let value = String(newValue.prefix(1500))
            quotes[selectedId] = value
            objectWillChange.send()
        }
    }

    var modelIds: [String] {
        var seen = Set<String>()
        var result: [String] = []
        let combined = models + Array(presets.entries.keys) + (selectedSession?.model.map { [$0] } ?? [])
        for id in combined where !id.isBlank && !seen.contains(id) {
            seen.insert(id)
            result.append(id)
        }
        return result
    }

    func modelLabel(_ id: String) -> String {
        let label = presets.entries[id]?.label ?? ""
        return label.isBlank ? id : label
    }

    var isPreview: Bool { config.url.isBlank }
    var selectedSession: AgentSession? { sessions.first { $0.id == selectedId } }
    var canEdit: Bool { !working && (connected || isPreview) }
    var connectionLabel: String {
        if isPreview { return "本地预览" }
        if connected { return "已连接" }
        if working { return "连接中" }
        return "未连接"
    }

    init() {
        let initial = store.load()
        config = initial
        alerts = ReplyAlerts()
        presets = PresetsStore(endpoint: initial.url)
        if isPreview {
            showSamples()
        } else if !initial.token.isBlank {
            connectSaved()
        }
    }

    private func showSamples() {
        models = ["主模型", "备用模型"]
        sessions = sampleSessions
        previewHistory = sampleConversations()
        selectSession(sessions.first!.id)
    }

    private func clearWorkspace() {
        alerts.reset()
        drafts = [:]
        quotes = [:]
        previewHistory = [:]
        pendingMessage = nil
        selectedId = ""
        sessions = []
        models = []
        display(AgentSnapshot(messages: [], subagents: []))
    }

    private func display(_ snapshot: AgentSnapshot) {
        if messages != snapshot.messages {
            messages = snapshot.messages
        }
        if subagents != snapshot.subagents {
            subagents = snapshot.subagents
        }
    }

    func dismissNotice() {
        notice = ""
    }

    private func setSelected(_ id: String) {
        if selectedId != id { location = nil }
        selectedId = id
    }

    // MARK: - 连接

    func connect(url: String, token: String) {
        let endpoint: String
        do {
            endpoint = try Endpoint.normalize(url)
        } catch {
            notice = (error as? ApiError)?.message ?? "无效地址"
            return
        }
        if token.isBlank {
            notice = "请输入访问令牌"
            return
        }
        runAction(onError: { self.connected = false }) {
            let newConfig = ConnectionConfig(url: endpoint, token: token.trimmingCharacters(in: .whitespacesAndNewlines))
            self.store.save(newConfig)
            if self.config != newConfig { self.clearWorkspace() }
            self.config = newConfig
            self.presets.load(endpoint)
            self.connected = false
            let client = AgentApi(baseUrl: endpoint, token: newConfig.token)
            self.api = client
            try await client.health()
            try await self.loadRemote()
            self.connected = true
            self.feedback.confirm()
            self.notice = "已连接"
        }
    }

    func connectSaved() {
        let current = config
        if current.url.isBlank || current.token.isBlank { return }
        runAction(onError: { self.connected = false }, silent: true) {
            let client = AgentApi(baseUrl: current.url, token: current.token)
            self.api = client
            try await client.health()
            try await self.loadRemote()
            self.connected = true
            self.notice = "已连接"
        }
    }

    func disconnect() {
        if working { return }
        syncTask?.cancel()
        store.clear()
        config = ConnectionConfig(url: "", token: "")
        presets.load("")
        api = nil
        connected = false
        clearWorkspace()
        showSamples()
        notice = "连接信息已清除"
    }

    // MARK: - 会话

    private func savePreview() {
        if !selectedId.isBlank {
            previewHistory[selectedId] = AgentSnapshot(messages: messages, subagents: subagents)
        }
    }

    func selectSession(_ id: String) {
        if !canEdit || selectedId == id { return }
        if isPreview { savePreview() }
        setSelected(id)
        display(previewHistory[id] ?? AgentSnapshot(messages: [], subagents: []))
        if connected { refresh() }
    }

    func refresh(quiet: Bool = false) {
        if !connected || working { return }
        if quiet {
            if let task = syncTask, !task.isCancelled { return }
            syncTask = Task { [weak self] in
                guard let self else { return }
                do {
                    let before = await self.messages.last
                    let id = await self.selectedId
                    try await self.loadRemote()
                    let latest = await self.messages.last
                    if !Task.isCancelled, id == await self.selectedId, let before,
                       latest?.role == "assistant", latest?.id != before.id,
                       await self.messages.contains(where: { $0.id == before.id }) {
                        self.feedback.select()
                    }
                } catch is CancellationError {
                    // 取消不处理
                } catch {
                    self.connected = false
                    self.notice = "同步中断，请重新连接"
                }
            }
            return
        }
        runAction(onError: { self.connected = false }) { try await self.loadRemote() }
    }

    private func loadRemote() async throws {
        guard let client = api else { return }
        let remoteSessions = try await client.sessions()
        let remoteModels = try await client.models()
        let next = remoteSessions.first { $0.id == selectedId } ?? remoteSessions.first
        let snapshot = try await next.map { try await client.snapshot(sessionId: $0.id) }
        if sessions != remoteSessions { sessions = remoteSessions }
        if models != remoteModels { models = remoteModels }
        setSelected(next?.id ?? "")
        display(snapshot ?? AgentSnapshot(messages: [], subagents: []))
        if let snapshot, !selectedId.isBlank {
            alerts.observe(id: selectedId, messages: snapshot.messages)
        }
    }

    func newSession() {
        if !connected {
            if !isPreview { notice = "请先重新连接"; return }
            let model = presets.defaultId ?? selectedSession?.model ?? "主模型"
            savePreview()
            let id = UUID().uuidString
            sessions.insert(AgentSession(id: id, title: "新会话", model: model, updatedAt: "刚刚"), at: 0)
            setSelected(id)
            messages = []
            subagents = []
            return
        }
        runAction {
            self.setSelected(try await self.api!.createSession(model: self.presets.defaultId ?? self.selectedSession?.model ?? ""))
            try await self.loadRemote()
        }
    }

    func forkSession() {
        guard let current = selectedSession else { return }
        if !connected {
            if !isPreview { notice = "请先重新连接"; return }
            let copy = messages
            savePreview()
            let id = UUID().uuidString
            sessions.insert(AgentSession(id: id, title: "\(current.title) · 分支", model: current.model, updatedAt: "刚刚"), at: 0)
            setSelected(id)
            messages = copy
            subagents = []
            return
        }
        runAction {
            self.setSelected(try await self.api!.forkSession(id: current.id))
            try await self.loadRemote()
        }
    }

    func renameSession(_ title: String) {
        guard let current = selectedSession else { return }
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.isBlank || clean.count > 40 {
            notice = "名称需为 1–40 个字"
            return
        }
        if !connected {
            if !isPreview { notice = "请先重新连接"; return }
            if let index = sessions.firstIndex(of: current) {
                sessions[index].title = clean
            }
            return
        }
        runAction {
            try await self.api!.updateSession(id: current.id, title: clean)
            try await self.loadRemote()
        }
    }

    func changeModel(_ model: String) {
        guard let current = selectedSession else { return }
        if !connected {
            if !isPreview { notice = "请先重新连接"; return }
            if let index = sessions.firstIndex(of: current) {
                sessions[index].model = model
            }
            return
        }
        runAction {
            try await self.api!.updateSession(id: current.id, model: model)
            try await self.loadRemote()
        }
    }

    // MARK: - 发送 / 子助手

    func send() {
        guard let session = selectedSession else { return }
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        let attached = location
        if (text.isEmpty && attached == nil) || !canEdit { return }
        if let attached, !attached.isFresh(monotonicNowMs()) {
            location = nil
            feedback.reject()
            notice = "位置已过期，消息未发送。请重新添加位置。"
            return
        }
        let reference = quotes[selectedId] ?? ""
        let clean = outgoingText(text, quote: reference, location: attached)
        drafts[selectedId] = ""
        quotes[selectedId] = ""
        location = nil
        if isPreview {
            if messages.isEmpty && session.title == "新会话" {
                let firstLine = text.split(separator: "\n", omittingEmptySubsequences: false).first.map(String.init) ?? ""
                let title = String(firstLine.prefix(16))
                renameSession(title.isEmpty ? "位置分享" : title)
            }
            messages.append(AgentMessage(id: UUID().uuidString, role: "user", content: clean))
            feedback.confirm()
            notice = "本地预览：消息没有发送给 Agent"
            return
        }
        runAction(onError: {
            let existing = self.drafts[session.id] ?? ""
            let combined = [text, existing].filter { !$0.isBlank }.joined(separator: "\n")
            self.drafts[session.id] = combined
            self.quotes[session.id] = reference
            if self.selectedId == session.id && self.location == nil { self.location = attached }
        }) {
            let clientId: String
            if let pending = self.pendingMessage, pending.session == session.id, pending.clean == clean {
                clientId = pending.clientId
            } else {
                clientId = UUID().uuidString
            }
            self.pendingMessage = (session.id, clean, clientId)
            try await self.api!.send(sessionId: session.id, text: clean, clientMessageId: clientId,
                                     preset: self.presets.entries[session.model])
            self.pendingMessage = nil
            self.feedback.confirm()
            do {
                try await self.loadRemote()
            } catch {
                self.notice = "消息已接收，刷新暂时失败：\((error as? ApiError)?.message ?? error.localizedDescription)"
            }
        }
    }

    func spawn(_ prompt: String) {
        let clean = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.isEmpty { return }
        if !connected {
            notice = isPreview ? "连接 Agent 后才能派出子助手" : "请先重新连接"
            return
        }
        runAction {
            try await self.api!.spawn(sessionId: self.selectedId, prompt: clean)
            try await self.loadRemote()
        }
    }

    func steer(_ id: String, text: String) {
        if !connected {
            notice = "连接 Agent 后才能追加要求"
            return
        }
        runAction {
            try await self.api!.steer(id: id, text: text.trimmingCharacters(in: .whitespacesAndNewlines))
            try await self.loadRemote()
        }
    }

    func stopSubagent(_ id: String) {
        if !connected {
            if !isPreview { notice = "请先重新连接"; return }
            if let index = subagents.firstIndex(where: { $0.id == id }) {
                subagents[index].status = "cancelled"
                feedback.confirm()
            }
            return
        }
        runAction {
            try await self.api!.stopSubagent(id: id)
            self.feedback.confirm()
            try await self.loadRemote()
        }
    }

    // MARK: - 轮询（对应 Android 3 秒前台轮询）

    func startPolling() {
        stopPolling()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                if Task.isCancelled { break }
                if let self, await self.connected, await !self.working {
                    await self.refresh(quiet: true)
                }
            }
        }
    }

    func stopPolling() {
        pollTask?.cancel()
        pollTask = nil
    }

    // MARK: - 动作包装

    private func runAction(onError: (() -> Void)? = nil, silent: Bool = false,
                           block: @escaping () async throws -> Void) {
        if working { return }
        syncTask?.cancel()
        Task { [weak self] in
            guard let self else { return }
            self.working = true
            do {
                try await block()
            } catch is CancellationError {
                // 不提示
            } catch {
                if !silent { self.feedback.reject() }
                self.notice = (error as? ApiError)?.message ?? error.localizedDescription
                onError?()
            }
            self.working = false
        }
    }
}

func monotonicNowMs() -> Int64 {
    Int64(ProcessInfo.processInfo.systemUptime * 1000)
}
