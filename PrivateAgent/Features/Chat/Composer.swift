import SwiftUI

// MARK: - 输入区（对照 Composer）

struct Composer: View {
    @Environment(\.palette) private var c
    @ObservedObject var vm: AgentStore
    let compact: Bool
    let oneLine: Bool
    let showInlineTools: Bool
    let focusToken: Int
    let models: () -> Void

    @State private var locating = false
    @StateObject private var voice = VoiceController()
    @Environment(\.scenePhase) private var scenePhase
    @FocusState private var inputFocused: Bool

    private var attached: MessageLocation? { vm.location }

    private var available: Bool {
        vm.canEdit && !voice.active && (!vm.draft.isBlank || attached != nil)
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                if let attached, !compact {
                    HStack(spacing: 0) {
                        Image(systemName: AppIcon.locationOn)
                            .font(.system(size: 16))
                            .foregroundStyle(c.primary)
                            .frame(width: 20, height: 20)
                        Text("大致位置 · \(attached.coordinates)")
                            .font(AppType.bodySmall)
                            .foregroundStyle(c.primary)
                            .padding(.horizontal, 8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        ToolButton(icon: AppIcon.close, label: "移除位置", size: 16) {
                            vm.location = nil
                            vm.feedback.select()
                        }
                    }
                    .padding(.leading, 12)
                }
                if !vm.quote.isEmpty && !compact {
                    HStack(spacing: 0) {
                        Image(systemName: AppIcon.formatQuote)
                            .font(.system(size: 14))
                            .foregroundStyle(c.primary)
                            .frame(width: 18, height: 18)
                        Text(vm.quote)
                            .font(AppType.bodySmall)
                            .foregroundStyle(c.onSurfaceVariant)
                            .lineLimit(1)
                            .padding(.horizontal, 8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        ToolButton(icon: AppIcon.close, label: "取消引用", size: 16) { vm.quote = "" }
                    }
                    .padding(.leading, 12)
                }
                HStack(spacing: 0) {
                    if compact && attached != nil {
                        ToolButton(icon: AppIcon.wrongLocation, label: "移除位置", tint: c.primary) {
                            vm.location = nil
                            vm.feedback.select()
                        }
                    } else if compact && !voice.active {
                        toolsMenu
                    }
                    if compact && !vm.quote.isEmpty {
                        ToolButton(icon: AppIcon.close, label: "取消引用", size: 16) { vm.quote = "" }
                    }
                    if voice.active {
                        ElapsedTicker(start: voice.started) { seconds in
                            Text(voice.finishing ? "正在转写" : "录音中 · \(seconds) 秒")
                                .font(AppType.bodyMedium)
                                .monospacedDigit()
                                .foregroundStyle(c.primary)
                                .padding(.leading, 12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        ToolButton(icon: AppIcon.close, label: "取消语音", onClick: { voice.cancel() })
                    } else {
                        inputField
                    }
                    if compact {
                        if showInlineTools && !voice.active {
                            ModelPicker(vm: vm, iconOnly: true, manage: models)
                        }
                        if showInlineTools || voice.active {
                            VoiceButton(voice: voice)
                        }
                        if !voice.active { sendButton }
                    }
                }
                if !compact {
                    HStack(spacing: 0) {
                        toolsMenu
                        ModelPicker(vm: vm, iconOnly: false, manage: models)
                            .frame(maxWidth: .infinity, alignment: .center)
                        VoiceButton(voice: voice)
                        sendButton
                    }
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .background(c.surfaceContainerLow, in: RoundedRectangle(cornerRadius: 30, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 30, style: .continuous)
                    .stroke(inputFocused || voice.active ? c.primary.opacity(0.46) : c.outlineVariant.opacity(0.64), lineWidth: 1)
                    .animation(.easeInOut(duration: 0.18), value: inputFocused)
            )
            .padding(.horizontal, 14)
            .padding(.vertical, compact ? 2 : 8)
        }
        .sheet(isPresented: $locating) {
            LocationDialog(vm: vm) { locating = false }
        }
        .sheet(isPresented: $voice.needsPermission) {
            VoicePermissionPrompt(voice: voice)
        }
        .onChange(of: focusToken) { _, _ in
            inputFocused = true
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { voice.cancel() }
        }
        .onAppear { voice.bind(vm: vm) }
        .onDisappear { voice.cancel() }
    }

    private var inputField: some View {
        ZStack(alignment: .leading) {
            if vm.draft.isEmpty {
                Text(vm.isPreview ? "输入消息（仅本地）" : "给私人助手发消息")
                    .font(AppType.bodyLarge)
                    .foregroundStyle(c.onSurfaceVariant)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            TextField("", text: Binding(get: { vm.draft }, set: { vm.draft = $0 }), axis: .vertical)
                .font(AppType.bodyLarge)
                .foregroundStyle(c.onSurface)
                .lineLimit(oneLine ? 1 : (compact ? 2 : 5))
                .tint(c.primary)
                .focused($inputFocused)
                .accessibilityLabel("消息输入框")
                .padding(.horizontal, 12)
                .padding(.vertical, oneLine ? 0 : 8)
                .frame(minHeight: 48, alignment: .leading)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 0)
    }

    private var toolsMenu: some View {
        Menu {
            Button("文件查看器", systemImage: AppIcon.folderOpen) { DocumentPickerPresenter.shared.pick() }
            Button("浏览器", systemImage: AppIcon.language) { ViewerRouter.shared.openBrowser() }
            Button(attached == nil ? "添加大致位置" : "更新大致位置", systemImage: AppIcon.locationOn) {
                locating = true
            }
            .disabled(!vm.canEdit)
            if compact && !showInlineTools {
                Button("语音输入", systemImage: AppIcon.micNone) { voice.start() }
                Button("模型管理", systemImage: AppIcon.layers, action: models)
            }
            Divider()
            Button("创建分支", systemImage: AppIcon.callSplit) { vm.forkSession() }
                .disabled(!vm.canEdit)
        } label: {
            Image(systemName: AppIcon.add)
                .font(.system(size: 24))
                .foregroundStyle(c.onSurface)
                .frame(width: 48, height: 48)
                .contentShape(Rectangle())
        }
        .disabled(voice.active)
        .accessibilityLabel("更多操作")
    }

    private var sendButton: some View {
        Button {
            vm.send()
        } label: {
            Image(systemName: AppIcon.arrowUpward)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(available ? c.onPrimary : c.onSurfaceVariant)
                .frame(width: 40, height: 40)
                .background(available ? c.primary : c.surfaceContainerHighest, in: Circle())
                .scaleEffect(available ? 1.0 : 0.92)
                .animation(AppMotion.send, value: available)
                .frame(width: 48, height: 48)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!available)
        .accessibilityLabel(attached == nil ? "发送消息" : "发送含位置的消息")
    }
}

// MARK: - 模型选择器

struct ModelPicker: View {
    @Environment(\.palette) private var c
    @ObservedObject var vm: AgentStore
    let iconOnly: Bool
    let manage: () -> Void

    private var name: String {
        let value = vm.selectedSession?.model ?? ""
        return value.isBlank ? "默认模型" : value
    }

    var body: some View {
        Menu {
            ForEach(vm.modelIds, id: \.self) { model in
                Button {
                    if model != vm.selectedSession?.model {
                        vm.feedback.select()
                        vm.changeModel(model)
                    }
                } label: {
                    if model == vm.selectedSession?.model {
                        Label(vm.modelLabel(model), systemImage: AppIcon.check)
                    } else {
                        Text(vm.modelLabel(model))
                    }
                }
            }
            Divider()
            Button("模型管理", systemImage: AppIcon.tune, action: manage)
        } label: {
            if iconOnly {
                Image(systemName: AppIcon.layers)
                    .font(.system(size: 20))
                    .foregroundStyle(c.primary)
                    .frame(width: 48, height: 48)
            } else {
                HStack(spacing: 6) {
                    Image(systemName: AppIcon.layers).font(.system(size: 15)).foregroundStyle(c.primary)
                    Text(vm.modelLabel(name))
                        .font(AppType.labelMedium)
                        .foregroundStyle(c.onSurface)
                        .lineLimit(1)
                    Image(systemName: AppIcon.expandMore).font(.system(size: 13)).foregroundStyle(c.onSurface)
                }
                .padding(.horizontal, 8)
                .frame(minHeight: 48)
                .contentShape(Rectangle())
            }
        }
        .disabled(!vm.canEdit)
        .accessibilityLabel("切换模型")
        .accessibilityValue(vm.modelLabel(name))
    }
}
