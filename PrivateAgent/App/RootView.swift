import SwiftUI

private enum Panel: String, Identifiable {
    case history, settings, connection, models, alerts, haptics
    var id: String { rawValue }
}

struct RootView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var type
    @StateObject private var vm = AgentStore()
    @State private var panel: Panel?
    @State private var renaming = false
    @State private var name = ""

    private var title: String {
        guard let current = vm.selectedSession else { return "私人助手" }
        return current.title.isBlank ? "新会话" : current.title
    }

    var body: some View {
        NavigationStack {
            ChatPage(vm: vm, onModels: { panel = .models }, onSettings: { panel = .connection })
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("会话列表", systemImage: "sidebar.left") { panel = .history }
                    }
                    ToolbarItem(placement: .principal) { conversationMenu }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("新建会话", systemImage: "square.and.pencil", action: create)
                            .disabled(!vm.canEdit)
                    }
                }
                .overlay(alignment: .top) { if panel == nil { NoticeView() } }
        }
        .sheet(item: $panel) { destination in
            NavigationStack {
                screen(destination)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { CloseButton { panel = nil } }
                    }
                    .navigationDestination(for: Panel.self) { screen($0) }
            }
            .overlay(alignment: .top) { NoticeView().padding(.top, 48) }
            .presentationDragIndicator(.visible)
        }
        .alert("重命名会话", isPresented: $renaming) {
            TextField("会话名称", text: $name)
            Button("取消", role: .cancel) {}
            Button("保存") { vm.renameSession(name) }
                .disabled(name.isBlank || name.count > 40)
        } message: {
            Text("最多 40 个字")
        }
        .onChange(of: vm.notice) { _, text in
            guard !text.isEmpty else { return }
            ViewerRouter.shared.showToast(text)
            vm.dismissNotice()
        }
        .onAppear {
            if scenePhase == .active { vm.startSync() }
            #if DEBUG && targetEnvironment(simulator)
            if vm.isPreview, let route = ProcessInfo.processInfo.environment["PREVIEW_PANEL"] {
                panel = Panel(rawValue: route)
            }
            #endif
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { vm.startSync() } else { vm.stopSync() }
            if phase == .background { vm.feedback.suspend() }
        }
    }

    private var conversationMenu: some View {
        Menu {
            Section(vm.connectionLabel) {
                Button("重命名", systemImage: "pencil") {
                    name = vm.selectedSession?.title ?? ""
                    renaming = true
                }
                Button("创建分支", systemImage: "arrow.triangle.branch") { vm.forkSession() }
            }
            .disabled(!vm.canEdit || vm.selectedSession == nil)
            ModelOptions(vm: vm, manage: { panel = .models })
            Section {
                Button("连接设置", systemImage: "server.rack") { panel = .connection }
                Button("设置", systemImage: "gearshape") { panel = .settings }
            }
        } label: {
            VStack(spacing: 1) {
                HStack(spacing: 4) {
                    Text(title).font(.headline)
                    Image(systemName: "chevron.down").font(.caption2.bold()).foregroundStyle(.secondary)
                }
                if !type.isAccessibilitySize {
                    HStack(spacing: 4) {
                        if vm.working {
                            ProgressView().controlSize(.mini)
                        } else {
                            Image(systemName: vm.connected ? "checkmark.circle.fill" : (vm.isPreview ? "eye" : "wifi.slash"))
                                .foregroundStyle(vm.connected ? Color.green : Color.secondary)
                        }
                        Text(vm.connectionLabel)
                        if let model = vm.selectedSession?.model, !model.isBlank {
                            Text("· \(vm.modelLabel(model))")
                        }
                    }
                    .font(.caption2).foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            .frame(maxWidth: 210, minHeight: 44)
            .contentShape(Rectangle())
        }
        .foregroundStyle(.primary)
        .accessibilityLabel(title)
        .accessibilityValue("\(vm.connectionLabel)，\(vm.modelLabel(vm.selectedSession?.model ?? ""))")
        .accessibilityHint("会话操作与模型选择")
    }

    @ViewBuilder
    private func screen(_ destination: Panel) -> some View {
        switch destination {
        case .history:
            HistoryView(vm: vm, create: create) { id in
                if id != vm.selectedId { vm.feedback.select() }
                vm.selectSession(id)
                panel = nil
            }
        case .settings:
            Form {
                Section {
                    NavigationLink(value: Panel.connection) {
                        LabeledContent {
                            Text(vm.connectionLabel)
                        } label: {
                            Label("连接设置", systemImage: "server.rack")
                        }
                    }
                    NavigationLink(value: Panel.models) { Label("模型与预设", systemImage: "square.stack.3d.up") }
                }
                Section {
                    NavigationLink(value: Panel.alerts) { Label("消息通知", systemImage: "bell.badge") }
                    NavigationLink(value: Panel.haptics) { Label("触感反馈", systemImage: "waveform") }
                }
            }
            .navigationTitle("设置")
        case .connection: ConnectionPage(vm: vm)
        case .models: ModelsPage(vm: vm)
        case .alerts: AlertsPage(vm: vm)
        case .haptics: HapticPage(feedback: vm.feedback)
        }
    }

    private func create() {
        vm.feedback.select()
        vm.newSession()
        panel = nil
    }
}

private struct HistoryView: View {
    @ObservedObject var vm: AgentStore
    let create: () -> Void
    let select: (String) -> Void
    @State private var search = ""

    private var matches: [AgentSession] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return query.isEmpty ? vm.sessions : vm.sessions.filter { $0.title.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        List {
            if search.isBlank {
                Section {
                    NavigationLink(value: Panel.settings) {
                        HStack(spacing: 12) {
                            Mark(38)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("私人助手").font(.headline)
                                Text(vm.connectionLabel).font(.subheadline).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text("设置").foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 4)
                    }
                    if !vm.connected {
                        NavigationLink(value: Panel.connection) {
                            Label("连接 NAS", systemImage: "server.rack")
                        }
                    }
                }
            }
            Section(search.isBlank ? "最近会话" : "搜索结果") {
                ForEach(matches) { item in
                    let active = vm.selectedId == item.id
                    Button {
                        select(item.id)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: active ? "checkmark.circle.fill" : "bubble.left")
                                .foregroundStyle(active ? Color.accentColor : .secondary)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.title.isBlank ? "新会话" : item.title).lineLimit(2)
                                Text(vm.modelLabel(item.model)).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                            Text(shortDate(item.updatedAt)).font(.caption).foregroundStyle(.secondary)
                        }
                        .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).disabled(!vm.canEdit)
                    .accessibilityAddTraits(active ? .isSelected : [])
                }
                if matches.isEmpty {
                    if search.isBlank {
                        ContentUnavailableView("暂无会话", systemImage: "bubble.left.and.bubble.right")
                    } else {
                        ContentUnavailableView.search(text: search)
                    }
                }
            }
        }
        .navigationTitle("会话")
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "搜索会话")
        .scrollDismissesKeyboard(.interactively)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("新建会话", systemImage: "square.and.pencil", action: create).disabled(!vm.canEdit)
            }
        }
    }

    private func shortDate(_ value: String) -> String {
        guard let date = try? Date(value, strategy: .iso8601) else { return String(value.prefix(10)) }
        if Calendar.current.isDateInToday(date) { return date.formatted(date: .omitted, time: .shortened) }
        if Calendar.current.isDateInYesterday(date) { return "昨天" }
        return date.formatted(.dateTime.month().day())
    }
}
