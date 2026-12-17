import AVFoundation
import Speech
import SwiftUI

// 对照 Android Voice.kt：系统语音识别，60 秒自动结束，5 秒后取消，失败震动提示

enum SpeechPermission {
    case authorized, denied, undetermined
}

@MainActor
final class VoiceController: NSObject, ObservableObject, SFSpeechRecognizerDelegate {
    @Published var active = false
    @Published var started: Double = 0
    @Published var needsPermission = false

    private var eventSink: ((String) -> Void)?
    private var failSink: (() -> Void)?
    private var expandSink: ((Bool) -> Void)?
    private var currentSession: () -> String = { "" }

    private var recognizer: SFSpeechRecognizer?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var audioEngine: AVAudioEngine?
    private var autoTimer: Task<Void, Never>?

    func bind(vm: AgentStore) {
        eventSink = { [weak vm] phrase in vm?.draft += phrase }
        failSink = { [weak vm] in vm?.feedback.reject() }
        expandSink = { [weak vm] open in vm?.feedback.expand(open) }
        currentSession = { [weak vm] in vm?.selectedId ?? "" }
    }

    func cancel() {
        autoTimer?.cancel()
        task?.cancel()
        task = nil
        request?.endAudio()
        request = nil
        if let engine = audioEngine {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
        }
        audioEngine = nil
        active = false
        started = 0
    }

    func finish() {
        request?.endAudio()
    }

    func start() {
        if active { return }
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized:
            break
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

    func requestPermissionsAndStart() async {
        let speech = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in continuation.resume(returning: status) }
        }
        guard speech == .authorized else {
            needsPermission = false
            ViewerRouter.shared.showToast("未授权语音识别")
            return
        }
        let mic = await AVAudioApplication.requestRecordPermission()
        needsPermission = false
        guard mic else {
            ViewerRouter.shared.showToast("未授权麦克风")
            return
        }
        startRecording()
    }

    private func fail(_ message: String) {
        cancel()
        failSink?()
        ViewerRouter.shared.showToast(message)
    }

    private func startRecording() {
        let session = currentSession()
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
            try audioSession.setCategory(.record, mode: .measurement, options: [.duckOthers])
            try audioSession.setActive(true, options: .notifyOthersOnDeactivation)
            let node = engine.inputNode
            let format = node.outputFormat(forBus: 0)
            node.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
                self?.request?.append(buffer)
            }
            engine.prepare()
            try engine.start()
        } catch {
            fail("系统语音识别不可用")
            return
        }
        started = ProcessInfo.processInfo.systemUptime
        active = true
        expandSink?(true)
        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            Task { @MainActor in
                guard let self else { return }
                if error != nil {
                    if self.active { self.fail("语音识别未完成，请重试") }
                    return
                }
                if let result, result.isFinal {
                    let phrase = result.bestTranscription.formattedString
                    let wasActive = self.active
                    self.cancel()
                    if wasActive, !phrase.isBlank, self.currentSession() == session {
                        self.eventSink?(phrase)
                        // 成功完成反馈（对应 feedback.confirm）
                        NotificationCenter.default.post(name: .voiceFinished, object: nil)
                    }
                }
            }
        }
        autoTimer = Task {
            try? await Task.sleep(nanoseconds: 60_000_000_000)
            if !Task.isCancelled { self.finish() }
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            if !Task.isCancelled { self.cancel() }
        }
    }
}

extension Notification.Name {
    static let voiceFinished = Notification.Name("voiceFinished")
}

struct VoiceButton: View {
    @Environment(\.palette) private var c
    @ObservedObject var voice: VoiceController

    var body: some View {
        if voice.active {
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
                Task { await voice.requestPermissionsAndStart() }
            }
            .buttonStyle(.borderedProminent)
            Button("取消") { voice.needsPermission = false }
        }
        .padding(24)
        .presentationDetents([.height(200)])
    }
}
