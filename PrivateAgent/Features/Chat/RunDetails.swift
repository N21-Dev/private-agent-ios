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
        RunDisclosure(available: !message.steps.isEmpty, title: "执行过程", feedback: feedback) {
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
                    RunDisclosure(available: !step.summary.isBlank, title: step.title, feedback: feedback) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Image(systemName: step.tool != nil ? "wrench.and.screwdriver" :
                                    (step.kind == "update" ? "bubble.left" : "sparkles"))
                                .font(.footnote).foregroundStyle(.secondary).frame(width: 20).accessibilityHidden(true)
                            let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                                : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
                            layout {
                                Text(step.title).font(.subheadline)
                                if step.running {
                                    Text("进行中").font(.caption).foregroundStyle(.tint)
                                } else {
                                    if step.failed { Text("失败").font(.caption).foregroundStyle(.red) }
                                    if let duration = step.durationLabel {
                                        Text(duration).font(.caption).monospacedDigit().foregroundStyle(.primary.opacity(0.7))
                                    }
                                }
                            }
                        }
                    } detail: {
                        Text(step.summary).font(.subheadline).foregroundStyle(.primary.opacity(0.75))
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
        let activeTool = message.steps.last { $0.running && $0.tool != nil }?.tool
        let value = (activeTool ?? statusName(message.status)) + (seconds.map { "\(separator)已运行 \($0) 秒" } ?? "")
        return HStack(spacing: 5) {
            if message.status.inProgress { ProgressView().controlSize(.mini) }
            Text(value).monospacedDigit()
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .contentTransition(reduceMotion ? .identity : .numericText())
                .animation(reduceMotion ? nil : .smooth(duration: 0.18), value: seconds)
        }
        .font(.caption)
        .foregroundStyle(message.status == "failed" ? Color.red : (message.status.inProgress ? .accentColor : .primary.opacity(0.7)))
    }
}

private struct RunDisclosure<Label: View, Detail: View>: View {
    let available: Bool
    let title: String
    let feedback: HapticsEngine
    @ViewBuilder let label: () -> Label
    @ViewBuilder let detail: () -> Detail
    @State private var open = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    #if DEBUG && targetEnvironment(simulator)
    private var previewExpanded: Bool {
        ProcessInfo.processInfo.arguments.contains("-expandSteps")
    }
    #endif

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                label().accessibilityElement(children: .combine)
                if available {
                    Button {
                        feedback.expand(!open)
                        withAnimation(reduceMotion ? nil : .snappy(duration: 0.26)) { open.toggle() }
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.caption2.bold()).foregroundStyle(.secondary)
                            .rotationEffect(.degrees(open ? 90 : 0))
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressFeedback())
                    .accessibilityLabel(title)
                    .accessibilityValue(open ? "已展开" : "已收起")
                    .help((open ? "收起" : "展开") + title)
                }
            }
            .frame(minHeight: 44)
            if available && open { detail().transition(.opacity) }
        }
        #if DEBUG && targetEnvironment(simulator)
        .onAppear { if previewExpanded { open = true } }
        #endif
    }
}
