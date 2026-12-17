import AVFoundation
import Speech
import SwiftUI

// 对照 Android Voice.kt：系统语音识别，60 秒自动结束，5 秒后取消，失败震动提示

@MainActor
final class VoiceController: NSObject, ObservableObject, SFSpeechRecognizerDelegate {
    @Published private(set) var active = false
    @Published private(set) var finishing = false
    @Published private(set) var started: Double = 0
    @Published var needsPermission = false

    private weak var store: AgentStore?
    private var permissionTask: Task<Void, Never>?
    private var hasInputTap = false
    private var sessionActive = false

    private var recognizer: SFSpeechRecognizer?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var audioEngine: AVAudioEngine?
    private var autoTimer: Task<Void, Never>?

    func bind(vm: AgentStore) {
        store = vm
    }

    private func stopCapture() {
        if let engine = audioEngine {
            engine.stop()
            if hasInputTap { engine.inputNode.removeTap(onBus: 0) }
            hasInputTap = false
        }
        audioEngine = nil
        if sessionActive {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            sessionActive = false
        }
    }

    func cancel() {
        permissionTask?.cancel()
        permissionTask = nil
        needsPermission = false
        autoTimer?.cancel()
        autoTimer = nil
        stopCapture()
        if !finishing { request?.endAudio() }
        request = nil
        task?.cancel()
        task = nil
        recognizer = nil
        active = false
        finishing = false
        started = 0
    }

    func finish() {
        guard active, !finishing else { return }
        finishing = true
        autoTimer?.cancel()
        stopCapture()
        request?.endAudio()
        autoTimer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled { self?.fail("语音识别超时，请重试") }
        }
    }

    func start() {
        guard !active, permissionTask == nil else { return }
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized:
            break
        case .denied, .restricted:
            ViewerRouter.shared.showToast("请在系统设置中允许语音识别")
            return
        default:
            needsPermission = true
            return
        }
        switch AVAudioApplication.shared.recordPermission {
        case .granted:
            startRecording()
        case .undetermined:
            needsPermission = true
        case .denied:
            ViewerRouter.shared.showToast("未授权麦克风")
        @unknown default:
            needsPermission = true
        }
    }

    func requestPermissionsAndStart() {
        guard permissionTask == nil else { return }
        needsPermission = false
        permissionTask = Task { [weak self] in
            guard let self else { return }
            defer { if !Task.isCancelled { self.permissionTask = nil } }
            await self.authorize()
        }
    }

    private func authorize() async {
        let speech = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in continuation.resume(returning: status) }
        }
        guard !Task.isCancelled else { return }
        guard speech == .authorized else {
            ViewerRouter.shared.showToast("未授权语音识别")
            return
        }
        let mic = await AVAudioApplication.requestRecordPermission()
        guard !Task.isCancelled else { return }
        guard mic else {
            ViewerRouter.shared.showToast("未授权麦克风")
            return
        }
        startRecording()
    }

    private func fail(_ message: String) {
        cancel()
        store?.feedback.reject()
        ViewerRouter.shared.showToast(message)
    }

    private func startRecording() {
        guard let session = store?.selectedId, !session.isEmpty else { return }
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "zh-CN")), recognizer.isAvailable else {
            fail("系统语音识别不可用")
            return
        }
        self.recognizer = recognizer
        recognizer.delegate = self
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = false
        self.request = request
        let engine = AVAudioEngine()
        audioEngine = engine
        do {
            let audioSession = AVAudioSession.sharedInstance()
            try audioSession.setCategory(.record, mode: .measurement)
            try audioSession.setActive(true)
            sessionActive = true
            let node = engine.inputNode
            let format = node.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else {
                fail("麦克风暂不可用")
                return
            }
            node.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak request] buffer, _ in
                request?.append(buffer)
            }
            hasInputTap = true
            engine.prepare()
            try engine.start()
        } catch {
            fail("系统语音识别不可用")
            return
        }
        started = ProcessInfo.processInfo.systemUptime
        active = true
        store?.feedback.expand(true)
        task = recognizer.recognitionTask(with: request) { [weak self, weak request] result, error in
            Task { @MainActor in
                guard let self, let request, self.request === request else { return }
                if error != nil {
                    if self.active { self.fail("语音识别未完成，请重试") }
                    return
                }
                if let result, result.isFinal {
                    let phrase = result.bestTranscription.formattedString
                    self.cancel()
                    if let vm = self.store, !phrase.isBlank, vm.selectedId == session {
                        vm.draft += phrase
                        vm.feedback.confirm()
                    }
                }
            }
        }
        autoTimer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(60))
            if !Task.isCancelled { self?.finish() }
        }
    }
}

struct VoiceButton: View {
    @Environment(\.palette) private var c
    @ObservedObject var voice: VoiceController

    var body: some View {
        if voice.finishing {
            ProgressView().frame(width: 48, height: 48).accessibilityLabel("正在转写")
        } else if voice.active {
            ToolButton(icon: AppIcon.stopCircle, label: "结束语音", tint: c.primary, onClick: voice.finish)
        } else {
            ToolButton(icon: AppIcon.micNone, label: "系统语音输入", onClick: voice.start)
        }
    }
}

struct VoicePermissionPrompt: View {
    @ObservedObject var voice: VoiceController

    var body: some View {
        VStack(spacing: 16) {
            Text("需要麦克风与语音识别权限")
                .font(AppType.titleMedium)
            Button("继续") {
                voice.requestPermissionsAndStart()
            }
            .buttonStyle(.borderedProminent)
            Button("取消") { voice.needsPermission = false }
        }
        .padding(24)
        .presentationDetents([.height(200)])
    }
}
