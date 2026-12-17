import SwiftUI
import UIKit

// MARK: - 连接设置页（对照 ConnectionPage）

struct ConnectionPage: View {
    @Environment(\.palette) private var c
    @ObservedObject var vm: AgentStore

    @State private var endpoint = ""
    @State private var token = ""
    @State private var visible = false
    @State private var confirm = false
    @State private var validate = false
    @FocusState private var urlFocused: Bool
    @FocusState private var tokenFocused: Bool

    private var url: String? { try? Endpoint.normalize(endpoint) }
    private var saved: Bool { url == vm.config.url && !vm.config.token.isEmpty }
    private var deviceToken: String { token.isBlank ? (saved ? vm.config.token : "") : token }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                Spacer().frame(height: 16)
                Mark(64)
                Text("NAS 私人助手")
                    .font(AppType.headlineSmall)
                    .foregroundStyle(c.onSurface)
                    .padding(.top, 12)
                Text(vm.connectionLabel)
                    .font(AppType.bodyMedium)
                    .foregroundStyle(vm.connected ? c.secondary : c.onSurfaceVariant)
                    .padding(.top, 4)
                Spacer().frame(height: 32)
                LabeledField(
                    label: "服务地址", text: $endpoint, placeholder: "https://agent.example.com",
                    enabled: !vm.working, isError: validate && url == nil,
                    supporting: validate && url == nil ? "请输入有效的 HTTPS 根地址" : "",
                    keyboard: .URL,
                    leading: { Image(systemName: AppIcon.dns).foregroundStyle(c.onSurfaceVariant) },
                    trailing: { EmptyView() }
                )
                .focused($urlFocused)
                .padding(.bottom, 12)
                LabeledField(
                    label: saved && token.isBlank ? "设备令牌已保存" : "设备访问令牌",
                    text: $token, enabled: !vm.working,
                    isError: validate && deviceToken.isBlank,
                    supporting: validate && deviceToken.isBlank ? "请输入此设备的访问令牌" : "",
                    secure: !visible, keyboard: .default,
                    leading: { Image(systemName: AppIcon.key).foregroundStyle(c.onSurfaceVariant) },
                    trailing: {
                        if !token.isEmpty {
                            ToolButton(icon: visible ? AppIcon.visibilityOff : AppIcon.visibility,
                                       label: visible ? "隐藏令牌" : "显示令牌", size: 18) { visible.toggle() }
                        }
                    }
                )
                .focused($tokenFocused)
                PrimaryButton(title: vm.working ? "连接中" : (vm.connected ? "重新连接" : "连接 NAS"),
                              enabled: !vm.working) {
                    validate = true
                    if url == nil || deviceToken.isBlank { vm.feedback.reject() }
                    if url == nil {
                        urlFocused = true
                    } else if deviceToken.isBlank {
                        tokenFocused = true
                    } else {
                        hideKeyboard()
                        visible = false
                        vm.connect(url: endpoint, token: deviceToken)
                    }
                }
                .padding(.top, 8)
                if !vm.isPreview {
                    TextActionButton(title: "清除连接信息", color: c.error, enabled: !vm.working) { confirm = true }
                }
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: AppIcon.lock)
                        .font(.system(size: 14))
                        .foregroundStyle(c.onSurfaceVariant)
                    Text("使用 NAS 签发的设备令牌，勿填 Telegram Bot Token。令牌加密保存在本机。")
                        .font(AppType.bodySmall)
                        .foregroundStyle(c.onSurfaceVariant)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.top, 16)
            }
            .padding(24)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .onAppear {
            endpoint = vm.config.url
            token = ""
        }
        .onChange(of: vm.config) { _, config in
            endpoint = config.url
            token = ""
            visible = false
            validate = false
        }
        .onChange(of: vm.working) { _, working in
            if !working && vm.connected && saved && token == vm.config.token {
                token = ""
                visible = false
            }
        }
        .overlay {
            if confirm {
                ConfirmDialog(title: "清除连接信息？", text: "本机保存的地址、令牌和草稿会被清除。NAS 上的会话会保留。",
                              action: "清除", dismiss: { confirm = false }) {
                    validate = false
                    confirm = false
                    vm.disconnect()
                }
            }
        }
    }
}

func hideKeyboard() {
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
}

// MARK: - 模型管理页（对照 Models.kt）

struct ModelsPage: View {
    @Environment(\.palette) private var c
    @ObservedObject var vm: AgentStore
    @State private var editing: String? = nil

    private var current: String? { vm.selectedSession?.model }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                MenuRowView(icon: AppIcon.addCircleOutline, text: "添加模型") { editing = "" }
                SectionLabelView(text: vm.isPreview ? "本地预览" : "当前 NAS")
                ForEach(vm.modelIds, id: \.self) { id in
                    let preset = vm.presets.entries[id]
                    HStack(spacing: 0) {
                        Button {
                            if vm.canEdit && current != nil && id != current {
                                vm.feedback.select()
                                vm.changeModel(id)
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 0) {
                                Text(vm.modelLabel(id))
                                    .font(AppType.titleMedium)
                                    .foregroundStyle(c.onSurface)
                                Text(caption(id: id, preset: preset))
                                    .font(AppType.bodySmall)
                                    .foregroundStyle(c.onSurfaceVariant)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .frame(minHeight: 56)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(!(vm.canEdit && current != nil))
                        if id == current {
                            Image(systemName: AppIcon.check)
                                .font(.system(size: 16))
                                .foregroundStyle(c.primary)
                                .accessibilityLabel("当前模型")
                        }
                        ToolButton(icon: AppIcon.tune, label: "配置 \(id)", size: 20) { editing = id }
                    }
                    .padding(.vertical, 6)
                }
                Text("模型 ID 由 NAS 提供。名称和偏好保存在本机，生成参数随消息发送。")
                    .font(AppType.bodySmall)
                    .foregroundStyle(c.onSurfaceVariant)
                    .padding(.top, 16)
            }
            .padding(20)
        }
        .overlay {
            if let id = editing {
                ModelEditor(vm: vm, initial: id) { editing = nil }
            }
        }
    }

    private func caption(id: String, preset: ModelPreset?) -> String {
        var parts: [String] = []
        if id != vm.modelLabel(id) { parts.append(id) }
        parts.append(vm.models.contains(id) ? "可用模型" : "本机配置")
        if id == vm.presets.defaultId { parts.append("新会话默认") }
        if let temp = preset?.temperature { parts.append("温度 \(formatNumber(temp))") }
        if let tokens = preset?.maxTokens { parts.append("\(tokens) tokens") }
        return parts.joined(separator: " · ")
    }
}

private func formatNumber(_ value: Double) -> String {
    if value == value.rounded() { return String(Int(value)) }
    return String(value)
}

private struct ModelEditor: View {
    @Environment(\.palette) private var c
    @ObservedObject var vm: AgentStore
    let initial: String
    let dismiss: () -> Void

    @State private var id = ""
    @State private var label = ""
    @State private var temp = ""
    @State private var tokens = ""
    @State private var makeDefault = false

    private var preset: ModelPreset? { vm.presets.entries[initial] }
    private var duplicate: Bool { initial.isEmpty && vm.modelIds.contains(id.trimmingCharacters(in: .whitespaces)) }

    var body: some View {
        DialogShell(onDismiss: dismiss) {
            VStack(alignment: .leading, spacing: 12) {
                Text(initial.isEmpty ? "添加模型" : "模型配置")
                    .font(AppType.titleLarge)
                    .foregroundStyle(c.onSurface)
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        LabeledField(label: duplicate ? "模型已存在" : "模型 ID", text: Binding(
                            get: { id }, set: { id = String($0.prefix(160)) }
                        ), enabled: initial.isEmpty, isError: duplicate)
                        LabeledField(label: "显示名称", text: Binding(
                            get: { label }, set: { label = String($0.prefix(40)) }
                        ))
                        LabeledField(label: "温度 0 至 2", text: Binding(
                            get: { temp }, set: { temp = String($0.prefix(8)) }
                        ), keyboard: .decimalPad)
                        LabeledField(label: "最大输出 tokens", text: Binding(
                            get: { tokens }, set: { tokens = String($0.prefix(7)) }
                        ), keyboard: .numberPad)
                        ToggleRowView(icon: AppIcon.starOutline, label: "新会话默认", checked: makeDefault) { makeDefault = $0 }
                        if let preset {
                            TextActionButton(title: "移除本机配置", color: c.error) {
                                vm.presets.save(preset, makeDefault: false, remove: true)
                                dismiss()
                            }
                        }
                    }
                }
                .frame(maxHeight: 380)
                HStack {
                    Spacer()
                    TextActionButton(title: "取消", color: c.onSurfaceVariant, action: dismiss)
                    TextActionButton(title: "保存", enabled: !duplicate && validModel(id.trimmingCharacters(in: .whitespaces), temperature: temp, tokens: tokens)) {
                        let cleanId = id.trimmingCharacters(in: .whitespaces)
                        vm.presets.save(ModelPreset(
                            id: cleanId,
                            label: label.trimmingCharacters(in: .whitespaces),
                            temperature: Double(temp),
                            maxTokens: Int(tokens)
                        ), makeDefault: makeDefault)
                        vm.feedback.confirm()
                        dismiss()
                    }
                }
            }
        }
        .onAppear {
            id = initial
            label = preset?.label ?? ""
            temp = preset?.temperature.map { formatNumber($0) } ?? ""
            tokens = preset?.maxTokens.map(String.init) ?? ""
            makeDefault = vm.presets.defaultId == initial
        }
    }
}
