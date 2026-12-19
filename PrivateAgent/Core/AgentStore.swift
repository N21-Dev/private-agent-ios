import Combine
import Foundation
import UIKit

// 对照 Android AgentViewModel.kt
@MainActor
final class AgentStore: ObservableObject {
    let feedback = HapticsEngine()
    let alerts: ReplyAlerts
    private let store: ConnectionStorage
    private let makeClient: (ConnectionConfig) -> AgentApi
    private var api: AgentApi?
    private var previewHistory: [String: AgentSnapshot] = [:]
    private var drafts: [String: String] = [:]
    private var quotes: [String: String] = [:]
    private var pendingMessage: (session: String, clean: String, clientId: String)?
    private var syncTask: Task<Void, Never>?
    private var foreground = false
    private var revision: String?
    private var loadedSessionId = ""

    @Published var config: ConnectionConfig
    @Published var connected = false
    @Published var working = false
    @Published var notice = ""
    @Published private(set) var composerRevision = 0
    @Published var location: MessageLocation?
    @Published var attachments: [AgentAttachment] = []
    @Published private(set) var selectedId = ""

    @Published var sessions: [AgentSession] = []
    @Published var messages: [AgentMessage] = []
    @Published var models: [String] = []
    @Published var presets: PresetsStore

    func addAttachment(_ attachment: AgentAttachment) {
        guard attachment.data.count <= 12 * 1024 * 1024, attachments.count < 8 else {
            notice = "附件过大或数量过多"
            return
        }
        attachments.append(attachment)
    }

    func removeAttachment(_ id: String) { attachments.removeAll { $0.id == id } }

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
        var combined = models + Array(presets.entries.keys)
        if let model = selectedSession?.model { combined.append(model) }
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
    var canSend: Bool { connected || isPreview }
    var connectionLabel: String {
        if isPreview { return "本地预览" }
        if connected { return "已连接" }
        if working { return "连接中" }
        return "未连接"
    }

    init(store: ConnectionStorage = ConnectionStore(),
         makeClient: @escaping (ConnectionConfig) -> AgentApi = { AgentApi(baseUrl: $0.url, token: $0.token) }) {
        self.store = store
        self.makeClient = makeClient
        let initial = store.load()
        config = initial
        alerts = .shared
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
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("-sampleTable") {
            previewHistory["preview-2"] = sampleStorageReport
            selectSession("preview-2")
            return
        }
        #endif
        selectSession(sessions.first!.id)
    }

    private func clearWorkspace() {
        alerts.reset()
        drafts = [:]
        quotes = [:]
        previewHistory = [:]
        pendingMessage = nil
        revision = nil
        loadedSessionId = ""
        setSelected("")
        sessions = []
        models = []
        display(AgentSnapshot(messages: []))
    }

    private func display(_ snapshot: AgentSnapshot) {
        // 增量同步只更新同 ID 消息，并保留本地刚发送的行，避免失败/重试时上下文断裂。
        let merged = messages.isEmpty ? snapshot.messages : AgentSnapshot(messages: messages).applying(snapshot).messages
        if messages != merged { messages = merged }
    }

    func dismissNotice() {
        notice = ""
    }

    private func setSelected(_ id: String) {
        guard selectedId != id else { return }
        location = nil
        selectedId = id
        if !isPreview { messages = [] }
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
        let newConfig = ConnectionConfig(url: endpoint, token: token.trimmingCharacters(in: .whitespacesAndNewlines))
        connect(newConfig, restoring: false)
    }

    func connectSaved() {
        let current = config
        if current.url.isBlank || current.token.isBlank { return }
        connect(current, restoring: true)
    }

    private func connect(_ candidate: ConnectionConfig, restoring: Bool) {
        runAction(silent: restoring) {
            let client = self.makeClient(candidate)
            let switching = self.config != candidate
            try await client.health()
            guard let workspace = try await client.sync(preferredId: switching ? "" : self.selectedId) else {
                throw ApiError("缺少初始会话")
            }
            try Task.checkCancellation()
            // Keep the previous connection and drafts until every read and the Keychain write succeed.
            if !restoring { try self.store.save(candidate) }
            if switching {
                self.clearWorkspace()
                self.config = candidate
                self.presets.load(candidate.url)
            }
            self.api = client
            self.apply(workspace)
            self.connected = true
            if !restoring { self.feedback.confirm() }
            self.notice = "已连接"
        }
    }

    func disconnect() {
        if working { return }
        do {
            try store.clear()
        } catch {
            feedback.reject()
            notice = error.localizedDescription
            return
        }
        cancelRefresh()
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
            previewHistory[selectedId] = AgentSnapshot(messages: messages)
        }
    }

    func selectSession(_ id: String) {
        if !canEdit || selectedId == id { return }
        if isPreview { savePreview() }
        setSelected(id)
        display(previewHistory[id] ?? AgentSnapshot(messages: []))
        if connected {
            runAction(onError: { self.connected = false }) { try await self.loadRemote() }
        }
    }

    private func cancelRefresh() {
        syncTask?.cancel()
        syncTask = nil
    }

    private func loadRemote(waitForChanges: Bool = false) async throws {
        guard let client = api else { return }
        let id = selectedId
        let workspace: RemoteWorkspace
        if let revision {
            let waiting = waitForChanges && id == loadedSessionId
            guard let update = try await client.sync(preferredId: id, after: waiting ? revision : nil,
                                                     baseline: waiting ? AgentSnapshot(messages: messages) : nil)
            else { return }
            workspace = update
        } else {
            workspace = try await client.workspace(preferredId: id)
        }
        try Task.checkCancellation()
        guard api === client, selectedId == id else { return }
        apply(workspace)
    }

    private func apply(_ workspace: RemoteWorkspace) {
        revision = workspace.revision
        loadedSessionId = workspace.selectedId
        if sessions != workspace.sessions { sessions = workspace.sessions }
        if models != workspace.models { models = workspace.models }
        setSelected(workspace.selectedId)
        display(workspace.snapshot)
        alerts.observe(id: selectedId, messages: workspace.snapshot.messages)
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

    // MARK: - 发送

    func send() {
        guard let session = selectedSession else { return }
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        let files = attachments
        let attached = location
        if (text.isEmpty && attached == nil && files.isEmpty) || !canSend { return }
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
        attachments = []
        // 让输入框在发送后立即重建为空白，避免聚焦中的多行输入框残留已发送文字。
        composerRevision &+= 1
        objectWillChange.send()
        if isPreview {
            if messages.isEmpty && session.title == "新会话" {
                let firstLine = text.split(separator: "\n", omittingEmptySubsequences: false).first.map(String.init) ?? ""
                let title = String(firstLine.prefix(16))
                renameSession(title.isEmpty ? "位置分享" : title)
            }
            messages.append(AgentMessage(id: UUID().uuidString, role: "user", content: clean))
            feedback.sent()
            notice = "本地预览：消息没有发送给 Agent"
            return
        }
        if working && connected {
            let clientId = UUID().uuidString
            Task { [weak self] in
                guard let self else { return }
                do {
                    try await self.api!.send(sessionId: session.id, text: clean, clientMessageId: clientId,
                                             preset: self.presets.entries[session.model], attachments: files)
                    self.feedback.sent()
                } catch {
                    self.drafts[session.id] = text
                    self.attachments = files
                    self.notice = (error as? ApiError)?.message ?? error.localizedDescription
                }
            }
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
                                     preset: self.presets.entries[session.model], attachments: files)
            self.pendingMessage = nil
            self.feedback.sent()
            // 即使前台同步已开启，也立即读取一次，避免新消息等到长轮询结束。
            do {
                try await self.loadRemote()
            } catch {
                self.notice = "消息已接收，刷新暂时失败：\((error as? ApiError)?.message ?? error.localizedDescription)"
            }
        }
    }

    // MARK: - 前台同步

    func startSync() {
        foreground = true
        resumeSync()
    }

    private func resumeSync() {
        guard foreground, connected, !working, syncTask == nil else { return }
        syncTask = Task { [weak self] in
            var failures = 0
            while !Task.isCancelled {
                guard let self, self.foreground, self.connected, !self.working else { return }
                do {
                    if self.revision == nil { try await Task.sleep(for: .seconds(3)) }
                    let before = self.messages.latestReply()
                    let id = self.selectedId
                    try await self.loadRemote(waitForChanges: true)
                    try Task.checkCancellation()
                    failures = 0
                    if id == self.selectedId, self.messages.hasNewReply(before: before) {
                        self.feedback.confirm()
                    }
                    // Coalesce rapid tool updates without delaying the first response.
                    if self.revision != nil { try await Task.sleep(for: .milliseconds(150)) }
                } catch {
                    guard !Task.isCancelled else { return }
                    failures += 1
                    let status = (error as? ApiError)?.statusCode
                    if failures >= 3 || status == 401 || status == 403 {
                        self.connected = false
                        self.notice = "同步中断，请重新连接"
                        self.syncTask = nil
                        return
                    }
                    try? await Task.sleep(for: .seconds(failures))
                }
            }
        }
    }

    func stopSync() {
        foreground = false
        cancelRefresh()
    }

    // MARK: - 动作包装

    private func runAction(onError: (() -> Void)? = nil, silent: Bool = false,
                           block: @escaping () async throws -> Void) {
        if working { return }
        cancelRefresh()
        working = true
        Task { [weak self] in
            guard let self else { return }
            defer {
                self.working = false
                self.resumeSync()
            }
            do {
                try await block()
            } catch is CancellationError {
                // 不提示
            } catch {
                if !silent { self.feedback.reject() }
                self.notice = (error as? ApiError)?.message ?? error.localizedDescription
                onError?()
            }
        }
    }
}

func monotonicNowMs() -> Int64 {
    Int64(ProcessInfo.processInfo.systemUptime * 1000)
}
