import CoreHaptics
import SwiftUI
import UIKit

// 对照 Android TouchFeedback.kt：五种脉冲 + 可调力度/时长，iOS 用 CoreHaptics（强度/锐度）表达
enum Pulse: CaseIterable {
    case tick, open, close, done, error

    /// 归一化包络（与 Android 相同，0 表示静默收尾）
    var shape: [Float] {
        switch self {
        case .tick: return []
        case .open: return [0.20, 0.48, 0.78, 0.32, 0]
        case .close: return [0.65, 0.40, 0.20, 0]
        case .done: return [0.32, 0.78, 1.0, 0.54, 0.18, 0]
        case .error: return [0.85, 0.30, 0.0, 0.90, 0.44, 0]
        }
    }

    func amplitudes(strength: Float) -> [Int] {
        let clamped = min(max(strength, 0), 1)
        return shape.map { Int((($0 * clamped * 255).rounded())) }
    }
}

@MainActor
final class HapticsEngine: ObservableObject {
    private let defaults = UserDefaults.standard
    private var engine: CHHapticEngine?
    private var lastTick = 0.0

    let supportsCoreHaptics: Bool = CHHapticEngine.capabilitiesForHardware().supportsHaptics
    let canShape: Bool

    @Published var strength: Float
    @Published var duration: Float
    @Published var sharpness: Float
    @Published var enabled: Bool

    init() {
        let defaults = UserDefaults.standard
        let rawStrength: Float = defaults.object(forKey: "interaction.strength") != nil ? defaults.float(forKey: "interaction.strength") : 0.65
        let rawDuration: Float = defaults.object(forKey: "interaction.duration") != nil ? defaults.float(forKey: "interaction.duration") : 60
        let rawSharpness: Float = defaults.object(forKey: "interaction.sharpness") != nil ? defaults.float(forKey: "interaction.sharpness") : 0.5
        strength = min(max(rawStrength, 0.15), 1.0)
        duration = min(max(rawDuration, 30), 150)
        sharpness = min(max(rawSharpness, 0), 1.0)
        if defaults.object(forKey: "interaction.touch_feedback") == nil {
            enabled = true
        } else {
            enabled = defaults.bool(forKey: "interaction.touch_feedback")
        }
        canShape = supportsCoreHaptics
        prepareEngine()
    }

    private func prepareEngine() {
        guard supportsCoreHaptics else { return }
        do {
            let e = try CHHapticEngine()
            e.isAutoShutdownEnabled = true
            e.stoppedHandler = { _ in }
            e.resetHandler = { [weak self] in
                Task { @MainActor in self?.restartEngine() }
            }
            try e.start()
            engine = e
        } catch {
            engine = nil
        }
    }

    private func restartEngine() {
        do {
            try engine?.start()
        } catch {
            prepareEngine()
        }
    }

    func toggle(_ value: Bool) {
        enabled = value
        defaults.set(value, forKey: "interaction.touch_feedback")
        if value { confirm() } else { engine?.stop(completionHandler: nil) }
    }

    func tune(level: Float? = nil, millis: Float? = nil, sharp: Float? = nil) {
        if let level { strength = min(max(level, 0.15), 1.0) }
        if let millis { duration = min(max(millis, 30), 150) }
        if let sharp { sharpness = min(max(sharp, 0), 1.0) }
        defaults.set(strength, forKey: "interaction.strength")
        defaults.set(duration, forKey: "interaction.duration")
        defaults.set(sharpness, forKey: "interaction.sharpness")
        confirm()
    }

    func select() { play(.tick) }
    func expand(_ open: Bool) { play(open ? .open : .close) }
    func confirm() { play(.done) }
    func reject() { play(.error) }

    private func play(_ pulse: Pulse) {
        let now = ProcessInfo.processInfo.systemUptime
        if pulse == .tick {
            if now - lastTick < 0.08 { return }
            lastTick = now
        }
        guard enabled else { return }
        guard pulse != .tick, canShape, let engine else {
            fallback(pulse)
            return
        }
        do {
            let pattern = try pattern(for: pulse)
            let player = try engine.makePlayer(with: pattern)
            try player.start(atTime: CHHapticTimeImmediate)
        } catch {
            fallback(pulse)
        }
    }

    private func pattern(for pulse: Pulse) throws -> CHHapticPattern {
        let amplitudes = pulse.amplitudes(strength: strength)
        let count = amplitudes.count
        let segmentMs = max(1.0, Double(duration) / Double(count))
        var events: [CHHapticEvent] = []
        for (index, amp) in amplitudes.enumerated() {
            if amp <= 0 { continue } // 静默段：不产生事件，保持时间轴上的间隔
            let time = Double(index) * segmentMs / 1000.0
            events.append(CHHapticEvent(
                eventType: .hapticTransient,
                parameters: [
                    .init(parameterID: .hapticIntensity, value: Float(amp) / 255.0),
                    .init(parameterID: .hapticSharpness, value: sharpness),
                ],
                relativeTime: time
            ))
        }
        if events.isEmpty {
            events.append(CHHapticEvent(eventType: .hapticTransient, parameters: [
                .init(parameterID: .hapticIntensity, value: 0.1),
                .init(parameterID: .hapticSharpness, value: sharpness),
            ], relativeTime: 0))
        }
        return try CHHapticPattern(events: events, parameters: [])
    }

    /// 设备不支持 CoreHaptics 或脉冲为 TICK 时使用系统触感
    private func fallback(_ pulse: Pulse) {
        switch pulse {
        case .tick:
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        case .open:
            UIImpactFeedbackGenerator(style: .medium).impactOccurred(intensity: CGFloat(strength))
        case .close:
            UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: CGFloat(strength))
        case .done:
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        case .error:
            UINotificationFeedbackGenerator().notificationOccurred(.error)
        }
    }
}

// MARK: - 触感调节页（对照 HapticPage）

struct HapticPage: View {
    @Environment(\.palette) private var c
    @ObservedObject var feedback: HapticsEngine

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                ToggleRowView(icon: AppIcon.vibration, label: "操作触感", checked: feedback.enabled,
                              onChange: feedback.toggle)
                if feedback.canShape {
                    TuningView(label: "力度", value: feedback.strength, range: 0.15...1.0, enabled: feedback.enabled,
                               format: { "\(Int(($0 * 100).rounded()))%" }) { feedback.tune(level: $0) }
                    TuningView(label: "时长", value: feedback.duration, range: 30...150, enabled: feedback.enabled,
                               format: { "\(Int($0.rounded())) ms" }) { feedback.tune(millis: $0) }
                    TuningView(label: "锐度", value: feedback.sharpness, range: 0...1.0, enabled: feedback.enabled,
                               format: { "\(Int(($0 * 100).rounded()))%" }) { feedback.tune(sharp: $0) }
                } else {
                    Text("当前设备使用系统触感")
                        .font(AppType.bodyMedium)
                        .foregroundStyle(c.onSurfaceVariant)
                }
                SectionLabelView(text: "试触")
                MenuRowView(icon: AppIcon.vibration, text: "渐强展开", enabled: feedback.enabled) { feedback.expand(true) }
                MenuRowView(icon: AppIcon.vibration, text: "渐弱收起", enabled: feedback.enabled) { feedback.expand(false) }
                MenuRowView(icon: AppIcon.vibration, text: "完成", enabled: feedback.enabled) { feedback.confirm() }
                MenuRowView(icon: AppIcon.vibration, text: "出错", enabled: feedback.enabled) { feedback.reject() }
            }
            .padding(22)
        }
    }
}

/// 滑条：参照 Android 自定义轨道（高 32 圆角填充），无 thumb
struct TuningView: View {
    @Environment(\.palette) private var c
    let label: String
    let value: Float
    let range: ClosedRange<Float>
    let enabled: Bool
    let format: (Float) -> String
    let save: (Float) -> Void

    @State private var pending: Float = 0
    @State private var dragging = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(label).font(AppType.bodyMedium).foregroundStyle(c.onSurface)
                Spacer()
                Text(format(pending)).font(AppType.bodyMedium).foregroundStyle(c.primary)
            }
            GeometryReader { geo in
                let width = geo.size.width
                let fraction = range.upperBound > range.lowerBound
                    ? CGFloat((min(max(pending, range.lowerBound), range.upperBound) - range.lowerBound) / (range.upperBound - range.lowerBound))
                    : 0
                ZStack(alignment: .leading) {
                    Capsule().fill(c.surfaceContainer).frame(height: 32)
                    Capsule()
                        .fill(enabled ? c.primary : c.outlineVariant)
                        .frame(width: max(0, width * (dragging ? fraction : fraction)), height: 32)
                }
                .frame(height: 32)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { gesture in
                            guard enabled else { return }
                            dragging = true
                            let f = min(max(gesture.location.x / width, 0), 1)
                            pending = range.lowerBound + Float(f) * (range.upperBound - range.lowerBound)
                        }
                        .onEnded { _ in
                            guard enabled else { return }
                            dragging = false
                            save(pending)
                        }
                )
            }
            .frame(height: 32)
        }
        .onAppear { pending = value }
        .onChange(of: value) { _, newValue in
            if !dragging { pending = newValue }
        }
    }
}
