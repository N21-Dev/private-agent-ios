import SwiftUI

// MARK: - 运行过程（对照 RunDetails.kt）

/// 每秒刷新一次经过秒数（对照 elapsedTime composable）
struct ElapsedTicker<Content: View>: View {
    let start: Double
    let content: (Int) -> Content
    @State private var seconds = 0
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        content(seconds)
            .onAppear { tick() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { tick() }
            }
            .task(id: start) {
                while !Task.isCancelled {
                    let elapsedMs = max(0.0, (ProcessInfo.processInfo.systemUptime - start) * 1000)
                    seconds = Int(elapsedMs) / 1000
                    let waitMs = 1000 - Int(elapsedMs) % 1000
                    try? await Task.sleep(nanoseconds: UInt64(max(1, waitMs)) * 1_000_000)
                }
            }
    }

    private func tick() {
        let elapsedMs = max(0.0, (ProcessInfo.processInfo.systemUptime - start) * 1000)
        seconds = Int(elapsedMs) / 1000
    }
}

private struct ChevronView: View {
    @Environment(\.palette) private var c
    let open: Bool
    var body: some View {
        Image(systemName: AppIcon.chevronRight)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(c.onSurfaceVariant)
            .frame(width: 18, height: 18)
            .rotationEffect(.degrees(open ? 90 : 0))
            .animation(AppMotion.chevron, value: open)
    }
}

/// 对照 Reveal：expandVertically spring(.90, 435) + fadeIn 165 / shrink 185 + fadeOut 120
private struct Reveal<Content: View>: View {
    let open: Bool
    @ViewBuilder let content: () -> Content

    var body: some View {
        if open {
            content()
                .transition(.asymmetric(
                    insertion: .opacity.animation(AppMotion.revealFade)
                        .combined(with: .offset(y: -8).animation(AppMotion.reveal)),
                    removal: .opacity.animation(AppMotion.revealOutFade)
                        .combined(with: .offset(y: -6).animation(AppMotion.revealOut))
                ))
        }
    }
}

struct RunHeaderView: View {
    @Environment(\.palette) private var c
    @ObservedObject var feedback: HapticsEngine
    let message: AgentMessage

    @State private var open = false
    @State private var sampledAt = ProcessInfo.processInfo.systemUptime

    private var running: Bool { message.status.inProgress }

    private var displayStatus: String {
        if running {
            let base = message.elapsedSeconds ?? 0
            return statusName(message.status) + " · 已运行 \(base) 秒"
        }
        let seconds = message.elapsedSeconds.map { " · 已运行 \($0) 秒" } ?? ""
        return statusName(message.status) + seconds
    }

    var body: some View {
        let available = !message.steps.isEmpty
        VStack(spacing: 0) {
            Group {
                if running {
                    ElapsedTicker(start: sampledAt) { seconds in
                        let elapsed = (message.elapsedSeconds ?? 0) + seconds
                        headerRow(available: available, status: statusName(message.status) + " · 已运行 \(elapsed) 秒")
                    }
                    .onChange(of: message.elapsedSeconds) { _, _ in sampledAt = ProcessInfo.processInfo.systemUptime }
                } else {
                    headerRow(available: available, status: displayStatus)
                }
            }
            Reveal(open: open && available) {
                HStack(alignment: .top, spacing: 0) {
                    Rectangle().fill(c.outlineVariant).frame(width: 2)
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(message.steps.enumerated()), id: \.offset) { index, step in
                            StepRowView(step: step, feedback: feedback)
                                .id("\(message.id)-\(index)-\(step.tool ?? "")")
                        }
                    }
                    .padding(.leading, 18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.leading, 18)
                .padding(.top, 6)
                .padding(.bottom, 6)
            }
        }
    }

    private func headerRow(available: Bool, status: String) -> some View {
        Button {
            guard available else { return }
            feedback.expand(!open)
            withAnimation(AppMotion.reveal) { open.toggle() }
        } label: {
            HStack(spacing: 0) {
                Mark(37)
                VStack(alignment: .leading, spacing: 0) {
                    Text(message.name)
                        .font(AppType.titleMedium)
                        .foregroundStyle(c.onSurface)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    HStack(spacing: 4) {
                        Text(status)
                            .font(AppType.bodySmall)
                            .monospacedDigit()
                            .foregroundStyle(running ? c.primary : (message.status == "failed" ? c.error : c.onSurfaceVariant))
                        if available {
                            Spacer().frame(width: 4)
                            ChevronView(open: open)
                        }
                        Spacer(minLength: 0)
                    }
                }
                .padding(.leading, 11)
            }
            .frame(minHeight: 50)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!available)
        .accessibilityLabel("\(message.name)，\(status)")
        .accessibilityValue(available ? (open ? "运行过程已展开" : "运行过程已收起") : "")
    }
}

private struct StepRowView: View {
    @Environment(\.palette) private var c
    let step: RunStep
    @ObservedObject var feedback: HapticsEngine

    @State private var open = false

    var body: some View {
        let available = !step.summary.isBlank
        let base = step.tool.map { "调用 \($0)" } ?? "思考"
        let label = base + (step.seconds.map { " · \($0) 秒" } ?? "")
        VStack(alignment: .leading, spacing: 0) {
            Button {
                guard available else { return }
                feedback.expand(!open)
                withAnimation(AppMotion.reveal) { open.toggle() }
            } label: {
                HStack(spacing: 0) {
                    Image(systemName: step.tool != nil ? AppIcon.build : AppIcon.lightbulb)
                        .font(.system(size: 14))
                        .foregroundStyle(c.onSurfaceVariant)
                        .frame(width: 17, height: 17)
                    Text(label)
                        .font(AppType.bodyMedium)
                        .foregroundStyle(c.onSurface)
                        .padding(.horizontal, 9)
                    if available {
                        Spacer(minLength: 4)
                        ChevronView(open: open)
                    }
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 48)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!available)
            .accessibilityLabel(label)
            .accessibilityValue(available ? (open ? "详情已展开" : "详情已收起") : "")

            Reveal(open: open && available) {
                Text(step.summary)
                    .font(AppType.bodyMedium)
                    .foregroundStyle(c.onSurfaceVariant)
                    .textSelection(.enabled)
                    .padding(.leading, 26)
                    .padding(.bottom, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}
