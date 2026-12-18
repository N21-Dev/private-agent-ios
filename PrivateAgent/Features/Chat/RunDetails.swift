import SwiftUI

struct ElapsedTicker<Content: View>: View {
    let start: Double
    @ViewBuilder let content: (Int) -> Content
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TimelineView(.animation(minimumInterval: 1, paused: scenePhase != .active)) { _ in
            content(max(0, Int(ProcessInfo.processInfo.systemUptime - start)))
        }
    }
}

struct RunHeaderView: View {
    let feedback: HapticsEngine
    let message: AgentMessage
    @State private var sampledAt = ProcessInfo.processInfo.systemUptime
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        RunDisclosure(available: !message.steps.isEmpty, feedback: feedback) {
            HStack(spacing: 10) {
                Mark(34)
                VStack(alignment: .leading, spacing: 2) {
                    Text(message.name).font(.subheadline.weight(.semibold))
                    if message.status.inProgress {
                        ElapsedTicker(start: sampledAt) { seconds in
                            status((message.elapsedSeconds ?? 0) + seconds)
                        }
                        .onChange(of: message.elapsedSeconds) { _, _ in
                            sampledAt = ProcessInfo.processInfo.systemUptime
                        }
                    } else {
                        status(message.elapsedSeconds)
                    }
                }
            }
        } detail: {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(message.steps.indices, id: \.self) { index in
                    let step = message.steps[index]
                    RunDisclosure(available: !step.summary.isBlank, feedback: feedback) {
                        HStack(spacing: 8) {
                            Image(systemName: step.tool == nil ? "sparkles" : "wrench.and.screwdriver")
                                .font(.footnote).foregroundStyle(.secondary).frame(width: 20)
                            Text(step.tool ?? "分析").font(.subheadline)
                            if let seconds = step.seconds {
                                Text("\(seconds) 秒").font(.caption).monospacedDigit().foregroundStyle(.secondary)
                            }
                        }
                    } detail: {
                        Text(step.summary).font(.subheadline).foregroundStyle(.secondary)
                            .textSelection(.enabled)
                            .padding(.leading, 28).padding(.bottom, 10)
                    }
                }
            }
            .padding(.leading, 16)
            .overlay(alignment: .leading) { Rectangle().fill(.quaternary).frame(width: 2) }
            .padding(.leading, 16).padding(.vertical, 6)
        }
    }

    private func status(_ seconds: Int?) -> some View {
        let separator = type.isAccessibilitySize ? "\n" : " · "
        let value = statusName(message.status) + (seconds.map { "\(separator)已运行 \($0) 秒" } ?? "")
        return HStack(spacing: 5) {
            if message.status.inProgress { ProgressView().controlSize(.mini) }
            Text(value).monospacedDigit()
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .contentTransition(reduceMotion ? .identity : .numericText())
                .animation(reduceMotion ? nil : .smooth(duration: 0.18), value: seconds)
        }
        .font(.caption)
        .foregroundStyle(message.status == "failed" ? Color.red : (message.status.inProgress ? .accentColor : .secondary))
    }
}

private struct RunDisclosure<Label: View, Detail: View>: View {
    let available: Bool
    let feedback: HapticsEngine
    @ViewBuilder let label: () -> Label
    @ViewBuilder let detail: () -> Detail
    @State private var open = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if available {
                Button {
                    feedback.expand(!open)
                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.26)) { open.toggle() }
                } label: {
                    HStack(spacing: 8) {
                        label()
                        Image(systemName: "chevron.right")
                            .font(.caption2.bold()).foregroundStyle(.secondary)
                            .rotationEffect(.degrees(open ? 90 : 0))
                            .accessibilityHidden(true)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(open ? "已展开" : "已收起")
                if open { detail().transition(.opacity) }
            } else {
                label().frame(minHeight: 44).accessibilityElement(children: .combine)
            }
        }
    }
}
