import CoreHaptics
import SwiftUI
import UIKit

enum Pulse: CaseIterable {
    case tick, open, close, sent, done, error

    private var shape: [Float] {
        switch self {
        case .tick: return []
        case .open: return [0.08, 0.32, 0.60, 0.76, 0]
        case .close: return [0.65, 0.39, 0.18, 0]
        case .sent: return [0.18, 0.82, 0.34, 0]
        case .done: return [0.20, 0.55, 0.12, 0.15, 0.82, 0.40, 0]
        case .error: return [0.9, 0.54, 0, 0, 0.96, 0.48, 0]
        }
    }

    func amplitudes(strength: Float) -> [Int] {
        let level = min(max(strength, 0), 1)
        return shape.map { Int(($0 * level * 255).rounded()) }
    }

    func pattern(strength: Float, duration: Float, sharpness: Float) throws -> CHHapticPattern {
        let levels = amplitudes(strength: strength)
        let seconds = Double(duration) / 1000
        let event = CHHapticEvent(eventType: .hapticContinuous, parameters: [
            .init(parameterID: .hapticIntensity, value: 1),
            .init(parameterID: .hapticSharpness, value: sharpness)
        ], relativeTime: 0, duration: seconds)
        let curve = CHHapticParameterCurve(parameterID: .hapticIntensityControl, controlPoints:
            levels.enumerated().map { index, level in
                .init(relativeTime: seconds * Double(index) / Double(max(1, levels.count - 1)),
                      value: Float(level) / 255)
            }, relativeTime: 0)
        return try CHHapticPattern(events: [event], parameterCurves: [curve])
    }
}

@MainActor
final class HapticsEngine: ObservableObject {
    private let defaults = UserDefaults.standard
    private var engine: CHHapticEngine?
    private var lastTick = 0.0
    var recording = false
    let canShape = CHHapticEngine.capabilitiesForHardware().supportsHaptics

    @Published private(set) var enabled: Bool
    @Published private(set) var strength: Float
    @Published private(set) var duration: Float
    @Published private(set) var sharpness: Float

    init() {
        let prefs = UserDefaults.standard
        prefs.register(defaults: ["interaction.touch_feedback": true, "interaction.strength": 0.65,
                                  "interaction.duration": 60, "interaction.sharpness": 0.5])
        enabled = prefs.bool(forKey: "interaction.touch_feedback")
        strength = min(max(prefs.float(forKey: "interaction.strength"), 0.15), 1)
        duration = min(max(prefs.float(forKey: "interaction.duration"), 30), 150)
        sharpness = min(max(prefs.float(forKey: "interaction.sharpness"), 0), 1)
    }

    func suspend() {
        engine?.stop(completionHandler: nil)
        engine = nil
    }

    func toggle(_ value: Bool) {
        enabled = value
        defaults.set(value, forKey: "interaction.touch_feedback")
        if !value { suspend() }
    }

    func tune(level: Float? = nil, millis: Float? = nil, sharp: Float? = nil) {
        if let level { strength = min(max(level, 0.15), 1) }
        if let millis { duration = min(max(millis, 30), 150) }
        if let sharp { sharpness = min(max(sharp, 0), 1) }
        defaults.set(strength, forKey: "interaction.strength")
        defaults.set(duration, forKey: "interaction.duration")
        defaults.set(sharpness, forKey: "interaction.sharpness")
    }

    func select() { play(.tick) }
    func expand(_ open: Bool) { play(open ? .open : .close) }
    func sent() { play(.sent) }
    func confirm() { play(.done) }
    func reject() { play(.error) }

    private func play(_ pulse: Pulse) {
        guard enabled, !recording, UIApplication.shared.applicationState == .active else { return }
        if pulse == .tick {
            let now = ProcessInfo.processInfo.systemUptime
            guard now - lastTick >= 0.08 else { return }
            lastTick = now
            UISelectionFeedbackGenerator().selectionChanged()
            return
        }
        if canShape {
            do {
                if engine == nil {
                    let newEngine = try CHHapticEngine()
                    newEngine.playsHapticsOnly = true
                    newEngine.isAutoShutdownEnabled = true
                    engine = newEngine
                }
                if let engine {
                    // A previous pattern may have ended with automatic shutdown.
                    try engine.start()
                    let pattern = try pulse.pattern(strength: strength, duration: duration, sharpness: sharpness)
                    let player = try engine.makePlayer(with: pattern)
                    try player.start(atTime: CHHapticTimeImmediate)
                    return
                }
            } catch { suspend() }
        }
        switch pulse {
        case .tick: break
        case .open, .close, .sent:
            UIImpactFeedbackGenerator(style: pulse == .sent ? .light : .soft)
                .impactOccurred(intensity: CGFloat(strength))
        case .done: UINotificationFeedbackGenerator().notificationOccurred(.success)
        case .error: UINotificationFeedbackGenerator().notificationOccurred(.error)
        }
    }
}

struct HapticPage: View {
    @ObservedObject var feedback: HapticsEngine
    @State private var preview = ""
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Form {
            Section {
                Toggle(isOn: Binding(get: { feedback.enabled }, set: feedback.toggle)) {
                    Label("操作触感", systemImage: "waveform")
                }
            }
            if feedback.canShape {
                Section("自定义触感") {
                    slider("力度", value: feedback.strength, range: 0.15...1) { feedback.tune(level: $0) }
                    slider("时长", value: feedback.duration, range: 30...150, milliseconds: true) {
                        feedback.tune(millis: $0)
                    }
                    slider("锐度", value: feedback.sharpness, range: 0...1) { feedback.tune(sharp: $0) }
                    Button("恢复默认值") {
                        feedback.tune(level: 0.65, millis: 60, sharp: 0.5)
                        feedback.confirm()
                    }
                }
                .disabled(!feedback.enabled)
            }
            Section {
                sample("展开", "chevron.down") { feedback.expand(true) }
                sample("收起", "chevron.up") { feedback.expand(false) }
                sample("消息发送", "arrow.up.circle", feedback.sent)
                sample("操作完成", "checkmark.circle", feedback.confirm)
                sample("操作失败", "exclamationmark.circle", feedback.reject)
            } header: { Text("试触") } footer: {
                if !feedback.canShape { Text("此设备使用系统支持的触感反馈。") }
            }
            .disabled(!feedback.enabled)
        }
        .navigationTitle("触感反馈")
        .task(id: preview) {
            guard !preview.isEmpty else { return }
            try? await Task.sleep(for: .milliseconds(450))
            if !Task.isCancelled { preview = "" }
        }
    }

    private func sample(_ name: String, _ icon: String, _ action: @escaping () -> Void) -> some View {
        Button {
            preview = name
            action()
        } label: {
            HStack {
                Label(name, systemImage: icon)
                Spacer()
                Image(systemName: "waveform")
                    .foregroundStyle(preview == name ? Color.accentColor : .secondary)
                    .symbolEffect(.bounce, options: .nonRepeating, value: !reduceMotion && preview == name)
                    .accessibilityHidden(true)
            }
        }
    }

    private func slider(_ label: String, value: Float, range: ClosedRange<Float>,
                        milliseconds: Bool = false, update: @escaping (Float) -> Void) -> some View {
        let number = milliseconds ? "\(Int(value.rounded())) ms" : "\(Int((value * 100).rounded()))%"
        return VStack(spacing: 4) {
            LabeledContent(label) { Text(number).monospacedDigit() }.accessibilityHidden(true)
            Slider(value: Binding(get: { value }, set: update), in: range, step: milliseconds ? 5 : 0.05) {
                Text(label)
            } onEditingChanged: { editing in
                if !editing { feedback.sent() }
            }
            .accessibilityValue(number)
        }
        .padding(.vertical, 4)
    }
}
