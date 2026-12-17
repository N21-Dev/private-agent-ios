import SwiftUI
import UIKit

enum Page: String, CaseIterable {
    case chat, agents, connection, models, alerts, haptics

    var title: String {
        switch self {
        case .chat: return "聊天"
        case .agents: return "子助手"
        case .connection: return "连接设置"
        case .models: return "模型管理"
        case .alerts: return "消息通知"
        case .haptics: return "触感调节"
        }
    }
}

struct RootView: View {
    @Environment(\.palette) private var c
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var vm = AgentStore()

    @State private var page: Page = .chat
    @State private var leaving: Page? = nil
    @State private var leavingDir: CGFloat = 1
    @State private var rename = false
    @State private var snackbarText = ""
    @State private var snackbarToken = 0
    @State private var drawerOpen = false
    @State private var drawerDrag: CGFloat = 0
    @ObservedObject private var router = ViewerRouter.shared

    var body: some View {
        GeometryReader { geo in
            let safe = geo.safeAreaInsets
            let usableWidth = geo.size.width - safe.leading - safe.trailing
            let wide = usableWidth >= 840 && geo.size.height - safe.top - safe.bottom >= 480

            ZStack(alignment: .leading) {
                if wide {
                    HStack(spacing: 0) {
                        HistoryView(vm: vm, onSelect: select, go: navigate)
                            .frame(width: 300)
                            .background(c.surfaceContainerLow)
                        Rectangle().fill(c.outlineVariant).frame(width: 1)
                        bodyContent(wide: true)
                    }
                } else {
                    bodyContent(wide: false)
                    if drawerOpen {
                        Color.black.opacity(0.32)
                            .ignoresSafeArea()
                            .onTapGesture { closeDrawer() }
                    }
                    let width = drawerWidth(available: usableWidth)
                    if drawerOpen || drawerDrag > 0 {
                        HistoryView(vm: vm, onSelect: { id in
                            select(id)
                        }, go: { target in
                            closeDrawer()
                            navigate(target)
                        })
                        .frame(width: width)
                        .frame(maxHeight: .infinity, alignment: .top)
                        .background(c.surface)
                        .offset(x: drawerOpen ? min(0, drawerDrag) : -width + max(0, drawerDrag))
                        .ignoresSafeArea(edges: .bottom)
                        .gesture(
                            DragGesture(minimumDistance: 10, coordinateSpace: .global)
                                .onChanged { value in
                                    if drawerOpen {
                                        drawerDrag = min(0, value.translation.width)
                                    }
                                }
                                .onEnded { value in
                                    if value.translation.width < -width / 4 { closeDrawer() } else { drawerOpen = true; drawerDrag = 0 }
                                }
                        )
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .background(c.surface.ignoresSafeArea())
        .overlay {
            if rename {
                PromptDialog(title: "重命名会话", hint: "会话名称", initial: vm.selectedSession?.title ?? "", limit: 40,
                             onDismiss: { rename = false }) { title in
                    vm.renameSession(title)
                    rename = false
                }
            }
        }
        .overlay(alignment: .bottom) {
            if !router.toast.isEmpty {
                Text(router.toast)
                    .font(AppType.bodyMedium)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(Color.black.opacity(0.8), in: Capsule())
                    .padding(.bottom, 96)
                    .transition(.opacity)
            }
        }
        .onChange(of: vm.notice) { _, notice in
            guard !notice.isEmpty else { return }
            showSnackbar(notice)
            vm.dismissNotice()
        }
        .onAppear { vm.startPolling() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { vm.startPolling() } else { vm.stopPolling() }
        }
    }

    private func select(_ id: String) {
        if id != vm.selectedId { vm.feedback.select() }
        vm.selectSession(id)
        navigate(.chat)
    }

    private func navigate(_ target: Page) {
        guard target != page else { return }
        vm.feedback.expand(target != .chat)
        let dir: CGFloat = target == .chat ? -1 : 1
        leaving = page
        leavingDir = dir
        withAnimation(AppMotion.pageIn) {
            page = target
        }
        let departing = leaving
        Task { [self] in
            try? await Task.sleep(nanoseconds: 300_000_000)
            if leaving == departing { leaving = nil }
        }
    }

    private func showSnackbar(_ text: String) {
        snackbarToken += 1
        let token = snackbarToken
        withAnimation(.easeOut(duration: 0.2)) { snackbarText = text }
        Task { [self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            if token == snackbarToken {
                withAnimation(.easeIn(duration: 0.2)) { snackbarText = "" }
            }
        }
    }

    private func drawerWidth(available: CGFloat) -> CGFloat {
        min(max(available - 44, 240), 360)
    }

    private func openDrawer() {
        withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) { drawerOpen = true }
    }

    private func closeDrawer() {
        withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) { drawerOpen = false; drawerDrag = 0 }
    }

    private func back() { navigate(.chat) }

    private func newChat() {
        vm.feedback.select()
        vm.newSession()
        navigate(.chat)
    }

    @ViewBuilder
    private func bodyContent(wide: Bool) -> some View {
        GeometryReader { geo in
            let typingOnly = page == .chat && geo.size.height < 180
            VStack(spacing: 0) {
                if !typingOnly {
                    HeaderView(vm: vm, page: page, wide: wide,
                               open: { openDrawer() },
                               back: back,
                               newChat: newChat,
                               rename: { rename = true },
                               go: { navigate($0) })
                    ZStack {
                        Rectangle().fill(Color.clear)
                        if vm.working {
                            ProgressView()
                                .progressViewStyle(.linear)
                                .tint(c.primary)
                        }
                    }
                    .frame(height: 2)
                }
                AnimatedPageHost(page: page, leaving: leaving, leavingDir: leavingDir, vm: vm,
                                 typingOnly: typingOnly,
                                 onAgents: { navigate(.agents) },
                                 onModels: { navigate(.models) },
                                 onSettings: { navigate(.connection) })
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
            }
            .overlay(alignment: .bottom) {
                if !snackbarText.isEmpty {
                    SnackbarOverlay(text: snackbarText)
                        .padding(.bottom, snackbarBottomPadding(page: page, height: geo.size.height))
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
            }
            .frame(maxWidth: 740)
            .frame(maxWidth: .infinity, alignment: .center)
        }
    }

    private func snackbarBottomPadding(page: Page, height: CGFloat) -> CGFloat {
        if page != .chat { return 8 }
        if height < 390 { return 60 }
        return 116
    }
}

/// 页面切换动画（对照 AnimatedContent：
/// 进入：offset 从 dir * width/5 到 0，tween 290 + fadeIn 205；
/// 离开：offset 从 0 到 -dir * width/10，tween 200 + fadeOut 145）
struct AnimatedPageHost: View {
    let page: Page
    let leaving: Page?
    let leavingDir: CGFloat
    @ObservedObject var vm: AgentStore
    let typingOnly: Bool
    let onAgents: () -> Void
    let onModels: () -> Void
    let onSettings: () -> Void

    @State private var enterProgress: CGFloat = 0

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            ZStack {
                if let leaving, leaving != page {
                    pageView(leaving)
                        .offset(x: leavingDir * -width / 10 * enterProgress)
                        .opacity(1 - Double(enterProgress))
                        .allowsHitTesting(false)
                }
                pageView(page)
                    .offset(x: (page == .chat ? -1 : 1) * width / 5 * (1 - enterProgress))
                    .opacity(Double(enterProgress))
            }
            .onChange(of: page) { _, _ in
                enterProgress = 0
                withAnimation(AppMotion.pageIn) { enterProgress = 1 }
            }
            .onAppear { enterProgress = 1 }
        }
    }

    @ViewBuilder
    private func pageView(_ p: Page) -> some View {
        switch p {
        case .chat:
            ChatPage(vm: vm, typingOnly: typingOnly, onAgents: onAgents, onModels: onModels, onSettings: onSettings)
        case .agents:
            WorkPage(vm: vm, onSettings: onSettings)
        case .connection:
            ConnectionPage(vm: vm)
        case .haptics:
            HapticPage(feedback: vm.feedback)
        case .models:
            ModelsPage(vm: vm)
        case .alerts:
            AlertsPage(vm: vm)
        }
    }
}

// MARK: - Header（对照 Header）

struct HeaderView: View {
    @Environment(\.palette) private var c
    @Environment(\.dynamicTypeSize) private var typeSize
    @ObservedObject var vm: AgentStore
    let page: Page
    let wide: Bool
    let open: () -> Void
    let back: () -> Void
    let newChat: () -> Void
    let rename: () -> Void
    let go: (Page) -> Void

    @State private var expanded = false

    private var chat: Bool { page == .chat }
    private var compact: Bool { typeSize > .xxxLarge }

    var body: some View {
        HStack(spacing: 0) {
            if !chat {
                ToolButton(icon: AppIcon.back, label: "返回", filled: true, onClick: back)
            } else if !wide {
                ToolButton(icon: AppIcon.shortText, label: "会话列表", size: 24, filled: true) {
                    vm.feedback.select()
                    open()
                }
            }
            if chat {
                ZStack(alignment: .topLeading) {
                    Button {
                        expanded = true
                    } label: {
                        VStack(alignment: .leading, spacing: 0) {
                            HStack(spacing: 4) {
                                Text(titleText)
                                    .font(AppType.titleMedium)
                                    .foregroundStyle(c.onSurface)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                Image(systemName: AppIcon.expandMore)
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(c.onSurfaceVariant)
                                    .frame(width: 18, height: 18)
                            }
                            HStack(spacing: 5) {
                                Circle()
                                    .fill(vm.connected ? c.secondary : (vm.isPreview ? c.primary : c.error))
                                    .frame(width: 6, height: 6)
                                Text(vm.connectionLabel)
                                    .font(AppType.labelSmall)
                                    .foregroundStyle(c.onSurfaceVariant)
                            }
                        }
                        .padding(.horizontal, 10)
                        .frame(minHeight: 48, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("会话操作")

                    if expanded {
                        ZStack(alignment: .topLeading) {
                            Color.black.opacity(0.001)
                                .frame(width: 2000, height: 2000)
                                .offset(x: -100, y: -100)
                                .contentShape(Rectangle())
                                .onTapGesture { expanded = false }
                            VStack(alignment: .leading, spacing: 0) {
                                DropdownItem(text: "重命名", leading: AppIcon.edit, enabled: vm.canEdit && vm.selectedSession != nil) {
                                    expanded = false
                                    rename()
                                }
                                DropdownItem(text: "创建分支", leading: AppIcon.callSplit, enabled: vm.canEdit && vm.selectedSession != nil) {
                                    expanded = false
                                    vm.forkSession()
                                }
                                if compact {
                                    DropdownItem(text: "新建会话", leading: AppIcon.add, enabled: vm.canEdit) {
                                        expanded = false
                                        newChat()
                                    }
                                }
                                Rectangle().fill(c.outlineVariant).frame(height: 1).padding(.vertical, 4)
                                DropdownItem(text: "连接设置", leading: AppIcon.settings) {
                                    expanded = false
                                    go(.connection)
                                }
                            }
                            .frame(width: 200)
                            .background(c.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(c.outlineVariant.opacity(0.6), lineWidth: 0.5))
                            .shadow(color: .black.opacity(0.18), radius: 16, y: 6)
                            .offset(y: 52)
                        }
                        .zIndex(10)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if !compact {
                    ToolButton(icon: AppIcon.editNote, label: "新建会话", enabled: vm.canEdit, size: 24, filled: true, onClick: newChat)
                }
            } else {
                Text(page.title)
                    .font(AppType.titleLarge)
                    .foregroundStyle(c.onSurface)
                    .padding(.leading, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if page == .agents && vm.connected {
                    ToolButton(icon: AppIcon.refresh, label: "刷新", enabled: !vm.working) { vm.refresh() }
                }
            }
        }
        .padding(.horizontal, 13)
        .frame(minHeight: 64)
    }

    private var titleText: String {
        guard let session = vm.selectedSession else { return "私人助手" }
        return session.title.isBlank ? "新会话" : session.title
    }
}

// MARK: - 侧栏 History（对照 History）

struct HistoryView: View {
    @Environment(\.palette) private var c
    @ObservedObject var vm: AgentStore
    let onSelect: (String) -> Void
    let go: (Page) -> Void

    @State private var search = ""
    @ObservedObject private var router = ViewerRouter.shared
    @ObservedObject private var picker = DocumentPickerPresenter.shared
    @ObservedObject private var keyboard = KeyboardState.shared

    private var matches: [AgentSession] {
        let q = search.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty { return vm.sessions }
        return vm.sessions.filter { $0.title.localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Mark(32)
                Text("私人助手")
                    .font(AppType.titleLarge)
                    .foregroundStyle(c.onSurface)
                    .padding(.leading, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                ToolButton(icon: AppIcon.add, label: "新建会话", enabled: vm.canEdit) {
                    vm.feedback.select()
                    vm.newSession()
                    go(.chat)
                }
            }
            .frame(minHeight: 64)

            HStack(spacing: 0) {
                Image(systemName: AppIcon.search)
                    .font(.system(size: 16))
                    .foregroundStyle(c.onSurfaceVariant)
                    .frame(width: 20, height: 20)
                ZStack(alignment: .leading) {
                    if search.isEmpty {
                        Text("搜索会话")
                            .font(AppType.bodyMedium)
                            .foregroundStyle(c.onSurfaceVariant)
                    }
                    TextField("", text: $search)
                        .font(AppType.bodyMedium)
                        .foregroundStyle(c.onSurface)
                        .submitLabel(.search)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .accessibilityLabel("搜索会话")
                }
                .padding(.horizontal, 8)
                if !search.isEmpty {
                    ToolButton(icon: AppIcon.close, label: "清除搜索", size: 16) { search = "" }
                }
            }
            .padding(.leading, 16)
            .frame(minHeight: 48)
            .background(c.surfaceContainer, in: Capsule())

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if search.isEmpty {
                        MenuRowView(icon: AppIcon.hub, text: "子助手") { go(.agents) }
                        MenuRowView(icon: AppIcon.language, text: "浏览器") { router.openBrowser() }
                        MenuRowView(icon: AppIcon.folderOpen, text: "文件查看器") { picker.pick() }
                        MenuRowView(icon: AppIcon.layers, text: "模型管理") { go(.models) }
                        MenuRowView(icon: AppIcon.notificationsNone, text: "消息通知") { go(.alerts) }
                        MenuRowView(icon: AppIcon.tune, text: "触感调节") { go(.haptics) }
                    }
                    SectionLabelView(text: search.isBlank ? "最近会话" : "搜索结果")
                    if matches.isEmpty {
                        Text("暂无会话")
                            .font(AppType.bodyMedium)
                            .foregroundStyle(c.onSurfaceVariant)
                            .padding(.vertical, 4)
                    }
                    ForEach(matches) { session in
                        let active = vm.selectedId == session.id
                        Button {
                            if vm.canEdit {
                                search = ""
                                onSelect(session.id)
                            }
                        } label: {
                            HStack(spacing: 0) {
                                Image(systemName: AppIcon.chatBubbleOutline)
                                    .font(.system(size: 16))
                                    .foregroundStyle(active ? c.onPrimaryContainer : c.onSurface)
                                    .frame(width: 19, height: 19)
                                Text(session.title.isBlank ? "新会话" : session.title)
                                    .font(AppType.bodyMedium)
                                    .foregroundStyle(active ? c.onPrimaryContainer : c.onSurface)
                                    .lineLimit(2)
                                    .truncationMode(.tail)
                                    .padding(.horizontal, 10)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Text(shortDate(session.updatedAt))
                                    .font(AppType.labelSmall)
                                    .foregroundStyle(c.onSurfaceVariant)
                            }
                            .frame(minHeight: 52)
                            .padding(10)
                            .background(active ? c.primaryContainer : Color.clear,
                                        in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(!vm.canEdit)
                        .accessibilityAddTraits(active ? .isSelected : [])
                    }
                }
                .padding(.vertical, 12)
            }
            .frame(maxHeight: .infinity)

            if !keyboard.visible {
                Rectangle().fill(c.outlineVariant).frame(height: 1)
                ToggleRowView(icon: AppIcon.vibration, label: "操作触感", checked: vm.feedback.enabled) {
                    vm.feedback.toggle($0)
                }
                MenuRowView(icon: AppIcon.settings, text: "连接设置", detail: vm.connectionLabel) { go(.connection) }
            }
        }
        .padding(.horizontal, 16)
    }
}

func shortDate(_ value: String) -> String {
    let iso = ISO8601DateFormatter()
    iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    var date = iso.date(from: value)
    if date == nil {
        iso.formatOptions = [.withInternetDateTime]
        date = iso.date(from: value)
    }
    guard let date else { return String(value.prefix(5)) }
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "M/d"
    return formatter.string(from: date)
}

// MARK: - 键盘可见性

final class KeyboardState: ObservableObject {
    static let shared = KeyboardState()
    @Published var visible = false
    private init() {
        NotificationCenter.default.addObserver(forName: UIResponder.keyboardWillShowNotification, object: nil, queue: .main) { [weak self] _ in
            self?.visible = true
        }
        NotificationCenter.default.addObserver(forName: UIResponder.keyboardWillHideNotification, object: nil, queue: .main) { [weak self] _ in
            self?.visible = false
        }
    }
}
