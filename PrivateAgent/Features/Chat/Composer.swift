import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import UIKit

struct Composer: View {
    @ObservedObject var vm: AgentStore
    let focusToken: Int
    let models: () -> Void
    @StateObject private var voice = VoiceController()
    @State private var locating = false
    @State private var picking = false
    @State private var showingLibrary = false
    @State private var importingMedia = false
    @State private var photoItems: [PhotosPickerItem] = []
    @FocusState private var focused: Bool
    @Environment(\.scenePhase) private var phase
    @Environment(\.verticalSizeClass) private var vertical
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var hasContent: Bool { !vm.draft.isBlank || vm.location != nil || !vm.attachments.isEmpty }
    private var hint: String {
        if type.isAccessibilitySize { return vm.isPreview ? "预览" : "消息" }
        if !vm.isPreview, let last = vm.messages.last, last.role == "assistant",
           last.status == "running" || last.status == "queued" { return "可随时插话或修改要求" }
        return vm.isPreview ? "输入消息（仅本地）" : "给私人助手发消息"
    }
    private var motion: Animation? { reduceMotion ? nil : .snappy(duration: 0.23) }

    var body: some View {
        HStack(alignment: .bottom, spacing: 10) {
            if !voice.active { addMenu }
            VStack(spacing: 0) {
                if voice.active {
                    recording
                } else {
                    if !vm.quote.isEmpty {
                        attachment("quote.opening", vm.quote, "取消引用") { vm.quote = "" }
                    }
                    ForEach(vm.attachments) { item in
                        attachment("paperclip", item.name, "移除附件") { vm.removeAttachment(item.id) }
                    }
                    if let fix = vm.location {
                        attachment("location.fill", fix.coordinates, "移除位置") { vm.location = nil }
                    }
                    HStack(alignment: .bottom, spacing: 0) {
                        TextField("消息输入框", text: $vm.draft,
                                  prompt: Text(hint).foregroundColor(.secondary), axis: .vertical)
                            .font(.body)
                            .textFieldStyle(.plain)
                            .lineLimit(1...(vertical == .compact ? 2 : (type.isAccessibilitySize ? 3 : 5)))
                            .focused($focused)
                            .id(vm.composerRevision)
                            .accessibilityLabel(vm.isPreview ? "消息输入框，仅本地预览" : "消息输入框")
                            .background(InputAssistantDisabler())
                            .padding(.leading, 16).padding(.vertical, 10)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        if hasContent {
                            Button(action: vm.send) {
                                Image(systemName: "arrow.up")
                                    .font(.system(size: 18, weight: .bold))
                                    .foregroundStyle(.white)
                                    .frame(width: 34, height: 34)
                                    .background(Color(uiColor: .systemBlue), in: Circle())
                                    .frame(width: 44, height: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(PressFeedback())
                            .disabled(!vm.canSend)
                            .opacity(vm.canSend ? 1 : 0.4)
                            .accessibilityLabel(vm.location == nil ? "发送消息" : "发送含位置的消息")
                            .transition(reduceMotion ? .opacity : .scale(scale: 0.72).combined(with: .opacity))
                        } else {
                            ToolButton(icon: "mic", label: "语音输入", enabled: vm.canEdit, tint: .secondary) {
                                focused = false
                                voice.start()
                            }
                            .transition(.opacity)
                        }
                    }
                }
            }
            .padding(2)
            .floatingSurface(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .animation(motion, value: hasContent)
            .animation(motion, value: voice.active)
            .animation(motion, value: vm.quote.isEmpty)
            .animation(motion, value: vm.location != nil)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, vertical == .compact ? 3 : 8)
        .photosPicker(isPresented: $showingLibrary, selection: $photoItems,
                      maxSelectionCount: max(1, 8 - vm.attachments.count),
                      matching: .any(of: [.images, .videos]))
        .fileImporter(isPresented: $picking, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
            if case .success(let urls) = result {
                for url in urls {
                    guard let data = try? Data(contentsOf: url), let type = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType else { continue }
                    vm.addAttachment(AgentAttachment(id: UUID().uuidString, name: url.lastPathComponent, mime: type, data: data))
                }
            }
        }
        .onChange(of: photoItems) { _, items in
            guard !items.isEmpty, !importingMedia else { return }
            importingMedia = true
            let session = vm.selectedId
            Task { @MainActor in
                defer { photoItems = []; importingMedia = false }
                for item in items {
                    let data = try? await item.loadTransferable(type: Data.self)
                    guard session == vm.selectedId else { return }
                    guard let data, !data.isEmpty else {
                        vm.notice = "无法读取所选图片或视频，请确认已下载到本机，或尝试选择文件。"
                        continue
                    }
                    let format = item.supportedContentTypes.first { $0.conforms(to: .movie) || $0.conforms(to: .image) }
                    let movie = format?.conforms(to: .movie) == true
                    let mime = format?.preferredMIMEType ?? (movie ? "video/mp4" : "image/jpeg")
                    let ext = format?.preferredFilenameExtension ?? (movie ? "mp4" : "jpg")
                    let name = (movie ? "视频." : "图片.") + ext
                    vm.addAttachment(AgentAttachment(id: UUID().uuidString, name: name, mime: mime, data: data))
                }
            }
        }
        .sheet(isPresented: $locating) {
            LocationDialog(vm: vm) { locating = false }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $voice.needsPermission) { VoicePermissionPrompt(voice: voice) }
        .onChange(of: focusToken) { _, _ in focused = true }
        .onChange(of: vm.composerRevision) { _, _ in
            guard focused else { return }
            DispatchQueue.main.async { focused = true }
        }
        .onChange(of: phase) { _, value in
            if value == .background { voice.cancel() }
        }
        .onAppear {
            voice.bind(vm: vm)
            #if DEBUG && targetEnvironment(simulator)
            if vm.isPreview && ProcessInfo.processInfo.arguments.contains("-focusComposer") {
                if ProcessInfo.processInfo.arguments.contains("-sampleDraft") {
                    vm.draft = "输"
                }
                focused = true
            }
            #endif
        }
        .onDisappear { voice.cancel() }
        #if DEBUG && targetEnvironment(simulator)
        .task {
            guard vm.isPreview, ProcessInfo.processInfo.arguments.contains("-sampleSend") else { return }
            vm.draft = "最近一次备份是什么时候？"
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled, vm.isPreview, vm.selectedId == "preview-2" else { return }
            vm.send()
            vm.messages.append(AgentMessage(id: "backup-progress", role: "assistant", content: "正在核对备份记录。",
                                            status: "running", elapsedSeconds: 0))
        }
        #endif
    }

    private var addMenu: some View {
        Menu {
            Button(importingMedia ? "正在读取媒体…" : "图片或视频", systemImage: "photo.on.rectangle") {
                focused = false
                showingLibrary = true
            }.disabled(importingMedia)
            Button("选择文件", systemImage: "folder") { picking = true }
            Button("浏览器", systemImage: "safari") { ViewerRouter.shared.openBrowser() }
            Button(vm.location == nil ? "添加大致位置" : "更新大致位置", systemImage: "location") {
                focused = false
                locating = true
            }.disabled(!vm.canEdit)
            if hasContent {
                Button("语音输入", systemImage: "mic") {
                    focused = false
                    voice.start()
                }.disabled(!vm.canEdit)
            }
            Menu("切换模型", systemImage: "square.stack.3d.up") {
                ModelOptions(vm: vm, manage: models)
            }
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 21, weight: .medium))
                .foregroundStyle(.primary)
                .frame(width: 48, height: 48)
                .floatingSurface(Circle())
                .contentShape(Rectangle())
        }
        .accessibilityLabel("更多操作")
    }

    private func attachment(_ icon: String, _ text: String, _ label: String,
                            remove: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).foregroundStyle(.tint)
            Text(text).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            ToolButton(icon: "xmark.circle.fill", label: label, tint: .secondary) {
                vm.feedback.select()
                remove()
            }
        }
        .font(.subheadline)
        .padding(.leading, 16)
        .overlay(alignment: .bottom) { Divider().padding(.horizontal, 14) }
    }

    private var recording: some View {
        HStack(spacing: 6) {
            ToolButton(icon: "xmark", label: "取消语音", onClick: voice.cancel)
            Image(systemName: "waveform").foregroundStyle(.red)
                .symbolEffect(.variableColor.iterative, isActive: !voice.finishing && !reduceMotion)
                .accessibilityHidden(true)
            ElapsedTicker(start: voice.started) { seconds in
                Text(voice.finishing ? "正在转写" : "录音中  \(seconds) 秒")
                    .monospacedDigit().font(.callout).lineLimit(1)
            }
            Spacer(minLength: 0)
            if voice.finishing {
                ProgressView().frame(width: 44, height: 44)
            } else {
                ToolButton(icon: "stop.circle.fill", label: "结束并转写", size: 28,
                           tint: .red, onClick: voice.finish)
            }
        }
    }
}


private struct InputAssistantDisabler: UIViewRepresentable {
    func makeUIView(context: Context) -> AssistantDisablingView { AssistantDisablingView() }
    func updateUIView(_ uiView: AssistantDisablingView, context: Context) {}
}

private final class AssistantDisablingView: UIView {
    override func didMoveToWindow() {
        super.didMoveToWindow()
        DispatchQueue.main.async { [weak self] in self?.disableInputAssistants() }
    }

    private func disableInputAssistants() {
        guard let root = window else { return }
        func visit(_ view: UIView) {
            if let input = view as? UITextField {
                input.inputAssistantItem.leadingBarButtonGroups = []
                input.inputAssistantItem.trailingBarButtonGroups = []
            } else if let input = view as? UITextView {
                input.inputAssistantItem.leadingBarButtonGroups = []
                input.inputAssistantItem.trailingBarButtonGroups = []
            }
            view.subviews.forEach(visit)
        }
        visit(root)
    }
}

struct ModelOptions: View {
    @ObservedObject var vm: AgentStore
    let manage: () -> Void
    var body: some View {
        Section("模型") {
            Picker("当前模型", selection: Binding(get: { vm.selectedSession?.model ?? "" }, set: { model in
                guard model != vm.selectedSession?.model else { return }
                vm.feedback.select()
                vm.changeModel(model)
            })) {
                ForEach(vm.modelIds, id: \.self) { id in
                    Text(vm.modelLabel(id)).tag(id)
                }
            }
            .pickerStyle(.inline)
            .disabled(!vm.canEdit || vm.selectedSession == nil)
            Button("模型与预设", systemImage: "slider.horizontal.3", action: manage)
        }
    }
}
