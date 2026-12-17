import SwiftUI

// MARK: - 输入区（对照 Composer）

struct Composer: View {
    @Environment(\.palette) private var c
    @ObservedObject var vm: AgentStore
    let compact: Bool
    let oneLine: Bool
    let showInlineTools: Bool
    let focusToken: Int
    let agents: () -> Void
    let models: () -> Void

    @State private var tools = false
    @State private var locating = false
    @StateObject private var voice = VoiceController()
    @State private var showVoicePrompt = false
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
                    } else if compact {
                        ToolButton(icon: AppIcon.addLocationAlt, label: "添加大致位置", enabled: vm.canEdit) { locating = true }
                    }
                    if compact && !vm.quote.isEmpty {
                        ToolButton(icon: AppIcon.close, label: "取消引用", size: 16) { vm.quote = "" }
                    }
                    if voice.active {
                        Text("语音识别中 · \(elapsedSeconds(from: voice.started)) 秒")
                            .font(AppType.bodyMedium)
                            .foregroundStyle(c.primary)
                            .padding(.leading, 12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        ToolButton(icon: AppIcon.close, label: "取消语音", onClick: { voice.cancel() })
                    } else {
                        inputField
                    }
                    if compact {
                        if showInlineTools {
                            ModelPicker(vm: vm, iconOnly: true, manage: models)
                            VoiceButton(voice: voice)
                        }
                        sendButton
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
        .sheet(isPresented: $showVoicePrompt) {
            VoicePermissionPrompt(voice: voice)
        }
        .onChange(of: focusToken) { _, _ in
            inputFocused = true
        }
        .onChange(of: voice.needsPermission) { _, need in
            showVoicePrompt = need
        }
        .onAppear { voice.bind(vm: vm) }
        .onDisappear { voice.cancel() }
        .onReceive(NotificationCenter.default.publisher(for: .voiceFinished)) { _ in
            vm.feedback.confirm()
        }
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
        ZStack(alignment: .topLeading) {
            ToolButton(icon: AppIcon.add, label: "更多操作", size: 24) {
                vm.feedback.expand(true)
                tools = true
            }
            if tools {
                Color.clear.frame(width: 1, height: 1)
                DropdownItemsView(vm: vm, attached: attached, dismiss: { tools = false },
                                  pickFile: { DocumentPickerPresenter.shared.pick() },
                                  openBrowser: { ViewerRouter.shared.openBrowser() },
                                  locating: { locating = true },
                                  agents: agents)
                    .offset(y: -260)
                    .zIndex(20)
            }
        }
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
        }
        .buttonStyle(.plain)
        .disabled(!available)
        .accessibilityLabel(attached == nil ? "发送消息" : "发送含位置的消息")
    }
}

// MARK: - 更多操作菜单项

struct DropdownItemsView: View {
    @Environment(\.palette) private var c
    @ObservedObject var vm: AgentStore
    let attached: MessageLocation?
    let dismiss: () -> Void
    let pickFile: () -> Void
    let openBrowser: () -> Void
    let locating: () -> Void
    let agents: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.001).frame(width: 2000, height: 2000).offset(x: -1000, y: -1000)
                .contentShape(Rectangle()).onTapGesture(perform: dismiss)
            VStack(alignment: .leading, spacing: 0) {
                DropdownItem(text: "文件查看器", leading: AppIcon.folderOpen) { dismiss(); pickFile() }
                DropdownItem(text: "浏览器", leading: AppIcon.language) { dismiss(); openBrowser() }
                DropdownItem(text: attached == nil ? "添加大致位置" : "更新大致位置", leading: AppIcon.locationOn, enabled: vm.canEdit) {
                    dismiss(); locating()
                }
                DropdownItem(text: "子助手", leading: AppIcon.hub) { dismiss(); agents() }
                DropdownItem(text: "创建分支", leading: AppIcon.callSplit, enabled: vm.canEdit) {
                    dismiss(); vm.forkSession()
                }
            }
            .frame(width: 220)
            .background(c.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(c.outlineVariant.opacity(0.6), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.18), radius: 16, y: 6)
        }
    }
}

// MARK: - 模型选择器

struct ModelPicker: View {
    @Environment(\.palette) private var c
    @ObservedObject var vm: AgentStore
    let iconOnly: Bool
    let manage: () -> Void

    @State private var expanded = false

    private var name: String {
        let value = vm.selectedSession?.model ?? ""
        return value.isBlank ? "默认模型" : value
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if iconOnly {
                ToolButton(icon: AppIcon.layers, label: "切换模型", enabled: vm.canEdit, size: 20, tint: c.primary) {
                    expanded = true
                }
            } else {
                Button {
                    expanded = true
                } label: {
                    HStack(spacing: 0) {
                        Image(systemName: AppIcon.layers)
                            .font(.system(size: 15))
                            .foregroundStyle(c.primary)
                            .frame(width: 18, height: 18)
                        Text(vm.modelLabel(name))
                            .font(AppType.labelMedium)
                            .foregroundStyle(c.onSurface)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .padding(.horizontal, 6)
                        Image(systemName: AppIcon.expandMore)
                            .font(.system(size: 13))
                            .foregroundStyle(c.onSurface)
                            .frame(width: 17, height: 17)
                    }
                    .padding(.horizontal, 8)
                    .frame(minHeight: 48)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!vm.canEdit)
                .accessibilityLabel("切换模型")
            }
            if expanded {
                ZStack(alignment: .topLeading) {
                    Color.black.opacity(0.001).frame(width: 2000, height: 2000).offset(x: -1000, y: -1000)
                        .contentShape(Rectangle()).onTapGesture { expanded = false }
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(vm.modelIds, id: \.self) { model in
                            DropdownItem(text: vm.modelLabel(model), trailing: name == model ? AppIcon.check : nil) {
                                expanded = false
                                if model != vm.selectedSession?.model {
                                    vm.feedback.select()
                                    vm.changeModel(model)
                                }
                            }
                        }
                        DropdownItem(text: "模型管理", leading: AppIcon.tune) {
                            expanded = false
                            manage()
                        }
                    }
                    .frame(width: 220)
                    .background(c.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(c.outlineVariant.opacity(0.6), lineWidth: 0.5))
                    .shadow(color: .black.opacity(0.18), radius: 16, y: 6)
                    .offset(y: -min(CGFloat(vm.modelIds.count + 1) * 48 + 16, 280))
                }
                .zIndex(20)
            }
        }
    }
}
