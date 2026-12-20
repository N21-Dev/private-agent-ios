import SwiftUI
import UserNotifications
import UIKit

struct AlertsPage: View {
    @ObservedObject var vm: AgentStore

    @State private var checked = false

    var body: some View {
        Form {
            Section {
                Toggle(isOn: Binding(get: { checked }, set: { value in
                    Task { await update(value) }
                })) { Label("回复通知", systemImage: "bell") }
                if checked {
                    Button("发送测试通知", systemImage: "paperplane") { vm.alerts.show(test: true) }
                }
            } footer: {
                Text("仅提醒主会话的新回复，不显示正文。后台同步由系统安排，通知可能延迟。")
            }
            Section {
                Button("系统通知设置", systemImage: "gearshape") {
                    if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
            }
        }
        .navigationTitle("消息通知")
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
