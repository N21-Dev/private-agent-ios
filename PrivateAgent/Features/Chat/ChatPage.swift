import SwiftUI
import UIKit

// MARK: - 聊天页（对照 Chat.kt）

struct ChatPage: View {
    @Environment(\.palette) private var c
    @ObservedObject var vm: AgentStore
    let typingOnly: Bool
    let onAgents: () -> Void
    let onModels: () -> Void
    let onSettings: () -> Void

    @State private var previousLastId: String? = nil
    @State private var focusToken = 0

    private var last: AgentMessage? { vm.messages.last }

    var body: some View {
        GeometryReader { geo in
            let compact = geo.size.height < 332
            let oneLine = geo.size.height < 180
            let showInlineTools = geo.size.width >= 480
            VStack(spacing: 0) {
                ZStack(alignment: .bottom) {
                    if typingOnly {
                        typingHeader
                    } else if last == nil {
                        EmptyChat(vm: vm, settings: onSettings) { suggestion in
                            vm.draft = suggestion
                            focusToken += 1
                        }
                    } else {
                        MessageList(vm: vm, focusToken: $focusToken)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                if vm.selectedSession != nil && (vm.connected || vm.isPreview) {
                    Composer(vm: vm, compact: compact, oneLine: oneLine, showInlineTools: showInlineTools,
                             focusToken: focusToken, agents: onAgents, models: onModels)
                        .id(vm.selectedId)
                } else if !vm.working {
                    let hasService = vm.connected
                    PrimaryButton(title: hasService ? "新建会话" : "连接 NAS", action: {
                        if hasService { vm.newSession() } else { onSettings() }
                    })
                    .padding(20)
                }
            }
            .onChange(of: last?.id) { _, _ in handleAutoScroll() }
        }
    }

    private var typingHeader: some View {
        let title = (vm.selectedSession?.title ?? "").isBlank ? "新会话" : (vm.selectedSession?.title ?? "新会话")
        let context: String
        if !vm.quote.isBlank {
            let first = vm.quote.split(separator: "\n", omittingEmptySubsequences: false).first.map(String.init) ?? ""
            context = "引用 · \(first)"
        } else if vm.connected {
            context = title
        } else {
            context = "\(title) · \(vm.connectionLabel)"
        }
        return Text(context)
            .font(AppType.bodySmall)
            .foregroundStyle(c.onSurfaceVariant)
            .lineLimit(1)
            .truncationMode(.tail)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 26)
            .frame(maxHeight: .infinity, alignment: .center)
    }

    private func handleAutoScroll() {
        guard let last else { return }
        if last.id != previousLastId {
            previousLastId = last.id
        }
    }
}

// MARK: - 消息列表

private struct MessageList: View {
    @Environment(\.palette) private var c
    @ObservedObject var vm: AgentStore
    @Binding var focusToken: Int

    @State private var scrollTarget: String = "bottom"
    @State private var showJump = false
    @State private var previousLastId: String? = nil
    @State private var previousCount = 0
    @State private var lastBottomY: CGFloat = 0

    var body: some View {
        ZStack(alignment: .bottom) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 24) {
                        ForEach(vm.messages) { msg in
                            Group {
                                if msg.role == "user" {
                                    UserBubble(text: msg.content)
                                } else {
                                    AnswerView(message: msg, preview: vm.isPreview, canQuote: vm.canEdit, feedback: vm.feedback) {
                                        vm.feedback.select()
                                        vm.quote = msg.content
                                        focusToken += 1
                                    }
                                }
                            }
                            .id(msg.id)
                        }
                        Color.clear.frame(height: 1).id("bottom")
                    }
                    .padding(.leading, 20)
                    .padding(.trailing, 20)
                    .padding(.top, 16)
                    .padding(.bottom, 8)
                }
                .onAppear {
                    onJump(false)
                    if !vm.isPreview, let last = vm.messages.last {
                        proxy.scrollTo(last.id, anchor: .bottom)
                    }
                    previousLastId = vm.messages.last?.id
                    previousCount = vm.messages.count
                }
                .onChange(of: vm.messages.last?.id) { _, newId in
                    guard let newId, newId != previousLastId else { return }
                    let last = vm.messages.last
                    let isFirst = previousLastId == nil
                    if (isFirst && !vm.isPreview) || last?.role == "user" {
                        withAnimation(.easeOut(duration: 0.25)) {
                            proxy.scrollTo(newId, anchor: .bottom)
                        }
                    }
                    previousLastId = newId
                }
                .onChange(of: vm.messages.count) { _, count in
                    if count > previousCount {
                        onJump(count > 8)
                    }
                    previousCount = count
                }
                .onChange(of: vm.selectedId) { _, _ in
                    previousLastId = vm.messages.last?.id
                    previousCount = vm.messages.count
                    onJump(false)
                }
            }
            if showJump {
                Button {
                    onJump(false)
                } label: {
                    Image(systemName: AppIcon.arrowDownward)
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(c.onSecondaryContainer)
                        .frame(width: 40, height: 40)
                        .background(c.secondaryContainer, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("回到最新消息")
                .padding(.bottom, 8)
            }
        }
    }

    private func onJump(_ visible: Bool) {
        showJump = visible
    }
}

// MARK: - 空态

private struct EmptyChat: View {
    @Environment(\.palette) private var c
    @ObservedObject var vm: AgentStore
    let settings: () -> Void
    let onPick: (String) -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                Spacer(minLength: 40)
                Mark(64)
                Spacer().frame(height: 20)
                Text(vm.working ? "正在同步" : (!vm.connected && !vm.isPreview ? "连接已断开" : "今天想聊什么？"))
                    .font(AppType.headlineSmall)
                    .foregroundStyle(c.onSurface)
                if vm.isPreview {
                    TextActionButton(title: "连接 NAS", action: settings)
                }
                if vm.selectedSession != nil && (vm.connected || vm.isPreview) {
                    Spacer().frame(height: 20)
                    VStack(spacing: 0) {
                        MenuRowView(icon: AppIcon.calendarToday, text: "整理今日安排") { onPick("帮我整理一下今天的日程和待办。") }
                        MenuRowView(icon: AppIcon.dns, text: "查看 NAS 状态") { onPick("帮我检查 NAS 的存储空间和服务运行情况。") }
                        MenuRowView(icon: AppIcon.lightbulb, text: "梳理一个想法") { onPick("帮我梳理一下这个想法，先问我几个关键问题。") }
                    }
                    .frame(maxWidth: 360)
                }
                Spacer(minLength: 40)
            }
            .padding(24)
            .frame(maxWidth: .infinity)
        }
    }
}

// MARK: - 用户气泡

struct UserBubble: View {
    @Environment(\.palette) private var c
    let text: String

    var body: some View {
        HStack {
            Spacer(minLength: 36)
            Text(text)
                .font(AppType.bodyLarge)
                .foregroundStyle(c.onSurface)
                .textSelection(.enabled)
                .padding(.horizontal, 16)
                .padding(.vertical, 11)
                .background(c.surfaceContainer, in: UnevenRoundedRectangle(
                    topLeadingRadius: 23, bottomLeadingRadius: 23, bottomTrailingRadius: 8, topTrailingRadius: 23,
                    style: .continuous))
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

// MARK: - 回答

struct AnswerView: View {
    @Environment(\.palette) private var c
    let message: AgentMessage
    let preview: Bool
    let canQuote: Bool
    let feedback: HapticsEngine
    let quote: () -> Void

    @State private var showShare = false

    private var timeline: Timeline? { timelineOf(message.content) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            RunHeaderView(message: message, feedback: feedback)
            if !message.content.isBlank {
                Spacer().frame(height: 12)
                if let timeline {
                    TimelineAnswerView(timeline: timeline, panorama: preview && message.id == "river-walk")
                } else {
                    MarkdownView(message.content)
                }
                HStack(spacing: 0) {
                    ToolButton(icon: AppIcon.contentCopy, label: "复制回复", size: 19, tint: c.onSurfaceVariant) {
                        UIPasteboard.general.string = message.content
                        feedback.select()
                        ViewerRouter.shared.showToast("已复制")
                    }
                    ToolButton(icon: AppIcon.reply, label: "引用回复", enabled: canQuote, size: 22, tint: c.onSurfaceVariant, onClick: quote)
                    ToolButton(icon: AppIcon.share, label: "分享回复", size: 19, tint: c.onSurfaceVariant) {
                        showShare = true
                    }
                }
                .padding(.top, 4)
                .offset(x: -12)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .sheet(isPresented: $showShare) {
            ShareSheet(items: [message.content])
        }
    }
}

// MARK: - 时间线回答（对照 TimelineAnswer）

private struct TimelineAnswerView: View {
    @Environment(\.palette) private var c
    let timeline: Timeline
    let panorama: Bool

    @ScaledMetric(relativeTo: .body) private var fontScale: CGFloat = 1

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let intro = timeline.intro {
                Text(intro)
                    .font(AppType.bodyLarge)
                    .foregroundStyle(c.onSurface)
                    .textSelection(.enabled)
                Spacer().frame(height: 14)
            }
            if panorama {
                Image("Riverside")
                    .resizable()
                    .aspectRatio(2.95, contentMode: .fill)
                    .frame(maxWidth: .infinity)
                    .aspectRatio(2.95, contentMode: .fit)
                    .frame(height: (UIScreen.main.bounds.width - 40) / 2.95)
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .accessibilityLabel("傍晚的广州塔、海心桥和珠江")
                Spacer().frame(height: 18)
            }
            let stacked = fontScale > 1.35
            VStack(spacing: 0) {
                ForEach(Array(timeline.entries.enumerated()), id: \.offset) { index, entry in
                    TimelineRow(entry: entry, index: index, isLast: index == timeline.entries.count - 1,
                                stacked: stacked)
                }
            }
        }
    }
}

private struct TimelineRow: View {
    @Environment(\.palette) private var c
    let entry: TimeEntry
    let index: Int
    let isLast: Bool
    let stacked: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            if !stacked {
                Text(entry.time)
                    .font(AppType.titleSmall)
                    .foregroundStyle(c.primary)
                    .frame(width: 60, alignment: .leading)
            }
            VStack(alignment: .leading, spacing: 0) {
                if stacked {
                    Text(entry.time)
                        .font(AppType.titleSmall)
                        .foregroundStyle(c.primary)
                }
                Text(entry.title)
                    .font(AppType.titleMedium)
                    .foregroundStyle(c.onSurface)
                Text(entry.description)
                    .font(AppType.bodyMedium)
                    .foregroundStyle(c.onSurfaceVariant)
                    .padding(.top, 2)
            }
            .padding(.leading, stacked ? 0 : 16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .textSelection(.enabled)
        .padding(.leading, 23)
        .padding(.bottom, isLast ? 0 : 14)
        .background(alignment: .topLeading) {
            TimelineRail(index: index, isLast: isLast)
        }
    }
}

private struct TimelineRail: View {
    @Environment(\.palette) private var c
    let index: Int
    let isLast: Bool

    var body: some View {
        Canvas { context, size in
            let x: CGFloat = 5
            let y: CGFloat = AppType.titleSmallLineHeight / 2
            if index > 0 {
                var top = Path()
                top.move(to: CGPoint(x: x, y: 0))
                top.addLine(to: CGPoint(x: x, y: y - 7))
                context.stroke(top, with: .color(c.outlineVariant), lineWidth: 1.5)
            }
            if !isLast {
                var bottom = Path()
                bottom.move(to: CGPoint(x: x, y: y + 7))
                bottom.addLine(to: CGPoint(x: x, y: size.height))
                context.stroke(bottom, with: .color(c.outlineVariant), lineWidth: 1.5)
            }
            context.fill(Path(ellipseIn: CGRect(x: x - 3.6, y: y - 3.6, width: 7.2, height: 7.2)), with: .color(c.primary))
        }
        .frame(width: 23)
    }
}
