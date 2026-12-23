import SwiftUI
import UIKit

struct ChatPage: View {
    @ObservedObject var vm: AgentStore
    let onModels: () -> Void
    let onSettings: () -> Void
    @State private var focusToken = 0

    var body: some View {
        VStack(spacing: 0) {
            if vm.messages.isEmpty {
                emptyChat
            } else {
                MessageList(vm: vm, focusToken: $focusToken)
                    .id(vm.selectedId)
            }
            if vm.selectedSession != nil && (vm.connected || vm.isPreview) {
                Composer(vm: vm, focusToken: focusToken, models: onModels)
                    .id(vm.selectedId)
                    .layoutPriority(1)
            } else if !vm.working && !vm.connected {
                Button("连接 NAS", action: onSettings)
                    .buttonStyle(.borderedProminent).controlSize(.large).padding()
            }
        }
        .frame(maxWidth: 720)
        .frame(maxWidth: .infinity)
    }

    private var emptyChat: some View {
        ScrollView {
            VStack(spacing: 20) {
                Mark(56)
                Text(vm.working ? "正在同步" : (vm.isPreview || vm.connected ? "今天想聊什么？" : "连接已断开"))
                    .font(.title2.bold()).multilineTextAlignment(.center)
                if vm.isPreview {
                    Button("连接 NAS", systemImage: "server.rack", action: onSettings)
                        .buttonStyle(.bordered)
                }
                if vm.canEdit && vm.selectedSession != nil {
                    VStack(alignment: .leading, spacing: 6) {
                        idea("calendar", "整理今日安排", "帮我整理一下今天的日程和待办。")
                        idea("server.rack", "查看 NAS 状态", "帮我检查 NAS 的存储空间和服务运行情况。")
                        idea("lightbulb", "梳理一个想法", "帮我梳理一下这个想法，先问我几个关键问题。")
                    }
                }
            }
            .padding(.horizontal, 24).padding(.vertical, 40)
            .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.center)
        .scrollDismissesKeyboard(.interactively)
    }

    private func idea(_ symbol: String, _ title: String, _ text: String) -> some View {
        Button {
            vm.feedback.select()
            vm.draft = text
            focusToken += 1
        } label: {
            Label(title, systemImage: symbol).frame(minHeight: 44)
        }
        .buttonStyle(PressFeedback())
        .foregroundStyle(.secondary)
    }
}

struct ChatViewport: Equatable, Sendable {
    let contentHeight: CGFloat
    let visibleHeight: CGFloat
    let atBottom: Bool
    private let pastEnd: Bool
    private let distance: CGFloat

    init(frame: CGRect, visibleHeight: CGFloat) {
        self.contentHeight = frame.height
        self.visibleHeight = visibleHeight
        pastEnd = frame.height > 0 && frame.maxY <= 0
        distance = frame.maxY - visibleHeight
        atBottom = !pastEnd && frame.maxY <= visibleHeight + 12
    }

    func needsJumpButton(wasVisible: Bool) -> Bool {
        !pastEnd && distance > (wasVisible ? 12 : 48)
    }

    func shouldFollow(from previous: ChatViewport?, preview: Bool) -> Bool {
        guard !atBottom, visibleHeight > 0, contentHeight > 0 else { return false }
        if pastEnd { return previous?.pastEnd != true }
        guard let previous else { return !preview }
        return previous.atBottom && (contentHeight != previous.contentHeight || visibleHeight != previous.visibleHeight)
    }
}

private struct MessageList: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject var vm: AgentStore
    @Binding var focusToken: Int
    @State private var scrollRequest = 0
    @State private var viewport: ChatViewport?
    @State private var showJump = false
    private static let bottomAnchor = "transcript-bottom"

    var body: some View {
        ScrollViewReader { proxy in
            // Keep scroll geometry independent of the jump control.
            transcript(proxy).overlay(alignment: .bottomTrailing) {
                if showJump {
                    ToolButton(icon: "arrow.down", label: "回到最新消息", size: 17) {
                        jumpToLatest(proxy)
                    }
                    .floatingSurface(Circle()).padding(.trailing, 14).padding(.bottom, 6)
                    .transition(.opacity)
                }
            }
        }
    }

    private func jumpToLatest(_ proxy: ScrollViewProxy) {
        vm.feedback.select()
        let before = viewport
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.28)) {
            scrollToLatest(proxy)
        }
        // 兜底：动画滚动完全没有产生位移时直接跳一次，避免按钮看着“没反应”。
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(420))
            guard viewport == before else { return }
            scrollToLatest(proxy)
        }
    }

    private func scrollToLatest(_ proxy: ScrollViewProxy) {
        proxy.scrollTo(Self.bottomAnchor, anchor: .bottom)
    }

    private func transcript(_ proxy: ScrollViewProxy) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                LazyVStack(alignment: .leading, spacing: 22) {
                    ForEach(vm.messages) { msg in
                        VStack(alignment: .leading, spacing: 0) {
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
                    }
                }
                .padding(.horizontal, 20).padding(.top, 18)
                // 常驻锚点：懒加载里最后一条可能没被实例化，scrollTo(last.id) 会静默失效。
                Color.clear.frame(height: 1).id(Self.bottomAnchor)
            }
            .onGeometryChange(for: ChatViewport.self) { geo in
                ChatViewport(frame: geo.frame(in: .scrollView),
                             visibleHeight: geo.bounds(of: .scrollView)?.height ?? 0)
            } action: { current in
                guard current.visibleHeight > 0, current.contentHeight > 0 else { return }
                let follow = current.shouldFollow(from: viewport, preview: vm.isPreview)
                viewport = current
                showJump = !follow && current.needsJumpButton(wasVisible: showJump)
                if follow { scrollRequest += 1 }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .onChange(of: vm.messages.last?.id) { _, id in
            guard id != nil else { return }
            // 只在用户发送或当前已贴底时跟随；运行状态更新不反复抢夺滚动位置。
            if vm.messages.last?.role == "user" || viewport?.atBottom == true {
                showJump = false
                scrollRequest += 1
            }
        }
        // Coalesce the send and keyboard resize, then target a real row in the updated stack.
        .task(id: scrollRequest) {
            guard scrollRequest > 0 else { return }
            try? await Task.sleep(for: .milliseconds(35))
            guard !Task.isCancelled else { return }
            scrollToLatest(proxy)
        }
    }
}

private struct UserBubble: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.body).lineSpacing(2).textSelection(.enabled)
            .padding(.horizontal, 15).padding(.vertical, 10)
            .background(Color(uiColor: .secondarySystemBackground),
                        in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .padding(.leading, 32)
            .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

private struct AnswerView: View {
    let message: AgentMessage
    let preview: Bool
    let canQuote: Bool
    let feedback: HapticsEngine
    let quote: () -> Void
    @State private var copied = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            RunHeaderView(feedback: feedback, message: message)
            if !message.content.isBlank {
                if let timeline = timelineOf(message.content) {
                    TimelineAnswerView(timeline: timeline, panorama: preview && message.id == "river-walk")
                } else {
                    MarkdownView(message.content)
                }
                HStack(spacing: 2) {
                    ToolButton(icon: copied ? "checkmark" : "doc.on.doc", label: copied ? "已复制" : "复制回复",
                               size: 17, tint: copied ? .accentColor : .secondary) {
                        UIPasteboard.general.string = message.content
                        feedback.select()
                        copied = true
                        UIAccessibility.post(notification: .announcement, argument: "已复制")
                    }
                    .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                    .task(id: copied) {
                        guard copied else { return }
                        try? await Task.sleep(for: .seconds(1.5))
                        if !Task.isCancelled { copied = false }
                    }
                    ToolButton(icon: "arrowshape.turn.up.left", label: "引用回复", enabled: canQuote,
                               size: 18, tint: .secondary, onClick: quote)
                    ShareLink(item: message.content) {
                        Image(systemName: "square.and.arrow.up")
                            .font(.system(size: 17, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(PressFeedback())
                    .accessibilityLabel("分享回复")
                }
                .padding(.leading, -10)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct TimelineAnswerView: View {
    let timeline: Timeline
    let panorama: Bool
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            if let intro = timeline.intro { Text(intro).textSelection(.enabled) }
            if panorama {
                Color.clear.aspectRatio(2.65, contentMode: .fit)
                    .overlay { Image("Riverside").resizable().scaledToFill() }
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("傍晚的广州塔、海心桥和珠江")
            }
            VStack(alignment: .leading, spacing: 0) {
                ForEach(timeline.entries.indices, id: \.self) { index in
                    let entry = timeline.entries[index]
                    let last = index == timeline.entries.count - 1
                    HStack(alignment: .top, spacing: 12) {
                        VStack(spacing: 0) {
                            Circle().fill(Color.accentColor).frame(width: 8, height: 8)
                                .padding(.top, 7)
                            if !last { Rectangle().fill(Color.accentColor.opacity(0.24)).frame(width: 1) }
                        }
                        .frame(width: 10)
                        .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 3) {
                            let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 3))
                                : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 10))
                            layout {
                                Text(entry.time).font(.subheadline.weight(.medium)).monospacedDigit()
                                    .foregroundStyle(.tint)
                                Text(entry.title).font(.headline)
                            }
                            Text(entry.description).font(.subheadline).foregroundStyle(.primary.opacity(0.7))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.bottom, last ? 0 : 16)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityElement(children: .combine)
                }
            }
            .textSelection(.enabled)
        }
    }
}
