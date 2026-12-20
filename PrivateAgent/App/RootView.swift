import SwiftUI

private enum Panel: String, Identifiable {
    case settings, connection, models, alerts, haptics
    var id: String { rawValue }
}

struct RootView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var type
    @StateObject private var vm = AgentStore()
    @State private var panel: Panel?

    var body: some View {
        NavigationStack {
            ChatPage(vm: vm, onModels: { panel = .models }, onSettings: { panel = .connection })
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .principal) { conversationMenu }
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
            ModelOptions(vm: vm, manage: { panel = .models })
            Section {
                Button("连接设置", systemImage: "server.rack") { panel = .connection }
                Button("设置", systemImage: "gearshape") { panel = .settings }
            }
        } label: {
            VStack(spacing: 1) {
                HStack(spacing: 4) {
                    Text("私人助手").font(.headline)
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
        .accessibilityLabel("私人助手")
        .accessibilityValue("\(vm.connectionLabel)，\(vm.modelLabel(vm.selectedSession?.model ?? ""))")
        .accessibilityHint("模型选择与设置")
    }

    @ViewBuilder
    private func screen(_ destination: Panel) -> some View {
        switch destination {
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
}
