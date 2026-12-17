import SwiftUI
import UserNotifications
import UIKit

// 对照 Android AlertsPage
struct AlertsPage: View {
    @Environment(\.palette) private var c
    @ObservedObject var vm: AgentStore

    @State private var checked = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ToggleRowView(icon: AppIcon.notificationsNone, label: "回复通知", checked: checked) { value in
                    Task { await update(value) }
                }
                Text("仅提醒最近打开的会话，通知不展示正文。后台由系统定期同步，可能延迟。")
                    .font(AppType.bodySmall)
                    .foregroundStyle(c.onSurfaceVariant)
                    .padding(10)
                if checked {
                    MenuRowView(icon: AppIcon.send, text: "发送测试通知") { vm.alerts.show(test: true) }
                }
                MenuRowView(icon: AppIcon.settings, text: "系统通知设置") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
            }
            .padding(20)
        }
        .task { await refreshPermission() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            Task { await refreshPermission() }
        }
    }

    private func refreshPermission() async {
        let allowed = await vm.alerts.allowed()
        checked = vm.alerts.enabled && allowed
    }

    @MainActor
    private func update(_ value: Bool) async {
        var next = value
        if value, !(await vm.alerts.allowed()) {
            next = await vm.alerts.requestPermission()
        }
        checked = next
        vm.alerts.toggle(next)
        if next && vm.connected {
            vm.alerts.observe(id: vm.selectedId, messages: vm.messages)
        }
    }
}
