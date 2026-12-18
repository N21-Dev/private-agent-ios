import SwiftUI

struct ConnectionPage: View {
    @ObservedObject var vm: AgentStore
    @State private var address = ""
    @State private var token = ""
    @State private var visible = false
    @State private var confirm = false
    @State private var validate = false
    @FocusState private var focus: Field?
    private enum Field { case address, token }

    private var url: String? { try? Endpoint.normalize(address) }
    private var saved: Bool { url == vm.config.url && !vm.config.token.isEmpty }
    private var deviceToken: String { token.isBlank && saved ? vm.config.token : token }
    private var prompt: String { saved ? "已保存在钥匙串" : "设备访问令牌" }

    var body: some View {
        Form {
            Section {
                LabeledContent {
                    Text(vm.connectionLabel)
                } label: {
                    Label("私人助手", systemImage: "server.rack")
                }
            }
            Section {
                TextField("https://agent.example.com", text: $address)
                    .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    .focused($focus, equals: .address)
                    .accessibilityLabel("服务地址").submitLabel(.next)
                    .onSubmit { focus = .token }
                if validate && url == nil {
                    Text("请输入有效的 HTTPS 根地址").font(.footnote).foregroundStyle(.red)
                }
            } header: { Text("服务地址") }
            Section {
                HStack {
                    Group {
                        if visible { TextField(prompt, text: $token) }
                        else { SecureField(prompt, text: $token) }
                    }
                    .focused($focus, equals: .token)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .accessibilityLabel("设备访问令牌")
                    .submitLabel(.go).onSubmit(connect)
                    if !token.isEmpty {
                        ToolButton(icon: visible ? "eye.slash" : "eye", label: visible ? "隐藏令牌" : "显示令牌",
                                   tint: .secondary) { visible.toggle() }
                    }
                }
                if validate && deviceToken.isBlank {
                    Text("请输入本设备的访问令牌").font(.footnote).foregroundStyle(.red)
                }
            } header: {
                Text("设备令牌")
            } footer: {
                Text("仅使用 NAS 分配给这台设备的令牌。连接成功后保存在本机钥匙串。")
            }
            Section {
                Button(action: connect) {
                    HStack {
                        if vm.working { ProgressView() }
                        Text(vm.working ? "连接中" : (vm.connected ? "重新连接" : "连接 NAS"))
                    }
                    .frame(maxWidth: .infinity, minHeight: 32)
                }
            }
            if !vm.isPreview {
                Section {
                    Button("清除连接信息", role: .destructive) { confirm = true }
                        .confirmationDialog("清除连接信息？", isPresented: $confirm, titleVisibility: .visible) {
                            Button("清除", role: .destructive) { vm.disconnect() }
                            Button("取消", role: .cancel) {}
                        } message: {
                            Text("将清除本机地址、令牌和草稿。NAS 上的会话会保留。")
                        }
                }
            }
        }
        .disabled(vm.working)
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("连接设置")
        .onAppear { address = vm.config.url }
        .onChange(of: vm.config) { _, config in
            address = config.url
            token = ""
            visible = false
            validate = false
        }
        .onChange(of: vm.working) { _, busy in
            if !busy && vm.connected && saved && token == vm.config.token { token = "" }
        }
    }

    private func connect() {
        validate = true
        guard url != nil else { focus = .address; vm.feedback.reject(); return }
        guard !deviceToken.isBlank else { focus = .token; vm.feedback.reject(); return }
        focus = nil
        visible = false
        vm.connect(url: address, token: deviceToken)
    }
}

private struct EditableModel: Identifiable {
    let id: String
}

struct ModelsPage: View {
    @ObservedObject var vm: AgentStore
    @ObservedObject private var presets: PresetsStore
    @State private var editing: EditableModel?

    init(vm: AgentStore) {
        self.vm = vm
        self.presets = vm.presets
    }

    var body: some View {
        List {
            Section {
                ForEach(vm.modelIds, id: \.self) { id in
                    modelRow(id)
                }
                Button("添加模型预设", systemImage: "plus") { editing = EditableModel(id: "") }
            } header: {
                Text(vm.isPreview ? "本地预览" : "当前 NAS")
            } footer: {
                Text("预设只保存在本机。实际可用的模型由 NAS 提供。")
            }
        }
        .navigationTitle("模型与预设")
        .sheet(item: $editing) { item in
            NavigationStack { ModelEditor(vm: vm, initial: item.id) }
        }
    }

    private func modelRow(_ id: String) -> some View {
        let current = vm.selectedSession?.model == id
        let label = vm.modelLabel(id)
        return HStack {
            Button {
                guard !current else { return }
                vm.feedback.select()
                vm.changeModel(id)
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(label)
                        if label != id { Text(id).font(.caption).foregroundStyle(.secondary) }
                        if presets.defaultId == id {
                            Label("新会话默认", systemImage: "star.fill").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    if current { Image(systemName: "checkmark").foregroundStyle(.tint) }
                }
                .frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!vm.canEdit || vm.selectedSession == nil)
            .accessibilityAddTraits(current ? .isSelected : [])
            ToolButton(icon: "info.circle", label: "配置 \(label)", tint: .accentColor) {
                editing = EditableModel(id: id)
            }
        }
    }
}

private struct ModelEditor: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var vm: AgentStore
    let initial: String
    @State private var id = ""
    @State private var label = ""
    @State private var temp = ""
    @State private var tokens = ""
    @State private var makeDefault = false
    @State private var removing = false

    private var preset: ModelPreset? { vm.presets.entries[initial] }
    private var cleanID: String { id.trimmingCharacters(in: .whitespaces) }
    private var duplicate: Bool { initial.isEmpty && vm.modelIds.contains(cleanID) }
    private var temperature: String { temp.replacingOccurrences(of: ",", with: ".") }
    private var valid: Bool { validModel(cleanID, temperature: temperature, tokens: tokens) }

    var body: some View {
        Form {
            Section("模型") {
                TextField("模型 ID", text: $id)
                    .autocorrectionDisabled().textInputAutocapitalization(.never).disabled(!initial.isEmpty)
                if duplicate { Text("模型已存在").foregroundStyle(.red).font(.footnote) }
                TextField("显示名称", text: $label)
            }
            Section {
                LabeledContent("温度") {
                    TextField("默认", text: $temp).keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing).accessibilityLabel("温度")
                }
                LabeledContent("最大输出") {
                    TextField("默认", text: $tokens).keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing).accessibilityLabel("最大输出 tokens")
                }
            } header: { Text("生成参数") } footer: {
                Text("温度 0–2，最大输出 1–1,048,576 tokens。留空使用模型默认值。")
            }
            Toggle("作为新会话默认模型", isOn: $makeDefault)
            if let preset {
                Button("移除本机预设", role: .destructive) { removing = true }
                    .confirmationDialog("移除本机预设？", isPresented: $removing, titleVisibility: .visible) {
                        Button("移除", role: .destructive) {
                            vm.presets.save(preset, makeDefault: false, remove: true)
                            dismiss()
                        }
                    }
            }
        }
        .navigationTitle(initial.isEmpty ? "添加模型预设" : "模型配置")
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.interactively)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("保存") {
                    let model = ModelPreset(id: cleanID, label: label.trimmingCharacters(in: .whitespaces),
                                            temperature: Double(temperature), maxTokens: Int(tokens))
                    vm.presets.save(model, makeDefault: makeDefault)
                    vm.feedback.confirm()
                    dismiss()
                }.disabled(duplicate || !valid || label.count > 40)
            }
        }
        .onAppear {
            id = initial
            label = preset?.label ?? ""
            temp = preset?.temperature.map { String($0) } ?? ""
            tokens = preset?.maxTokens.map(String.init) ?? ""
            makeDefault = vm.presets.defaultId == initial
        }
    }
}
