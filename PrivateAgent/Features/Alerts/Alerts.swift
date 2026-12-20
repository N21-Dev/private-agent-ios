import Combine
import Foundation
import BackgroundTasks
import UIKit
import UserNotifications

// 对照 Android Alerts.kt：回复通知（隐藏正文）、后台周期同步（iOS：BGAppRefreshTask，间隔 15 分钟）
// 后台任务标识，需与 Info.plist 的 BGTaskSchedulerPermittedIdentifiers 一致
let refreshTaskIdentifier = "dev.xiaoyn.privateagent.refresh"

@MainActor
final class ReplyAlerts: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    static let shared = ReplyAlerts()
    private let defaults = UserDefaults.standard
    private let center = UNUserNotificationCenter.current()

    @Published private(set) var enabled: Bool
    @Published private(set) var session: String
    @Published private(set) var lastId: String

    private let enabledKey = "alerts.enabled"
    private let sessionKey = "alerts.session"
    private let lastKey = "alerts.last"

    private override init() {
        enabled = defaults.bool(forKey: "alerts.enabled")
        session = defaults.string(forKey: "alerts.session") ?? ""
        lastId = defaults.string(forKey: "alerts.last") ?? ""
        super.init()
        center.delegate = self
        if enabled && !session.isEmpty { schedule() }
    }

    func allowed() async -> Bool {
        let settings = await center.notificationSettings()
        return settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
    }

    func requestPermission() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    func schedule() {
        let request = BGAppRefreshTaskRequest(identifier: refreshTaskIdentifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    func reset() {
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: refreshTaskIdentifier)
        center.removeAllPendingNotificationRequests()
        center.removeAllDeliveredNotifications()
        defaults.removeObject(forKey: sessionKey)
        defaults.removeObject(forKey: lastKey)
        session = ""
        lastId = ""
    }

    func toggle(_ value: Bool) {
        enabled = value
        defaults.set(value, forKey: enabledKey)
        if !value { reset() }
    }

    func observe(id: String, messages: [AgentMessage]) {
        guard enabled, !id.isBlank else { return }
        let latest = messages.latestReply()
        let same = session == id
        let before = lastId
        if same && before == latest { return }
        defaults.set(id, forKey: sessionKey)
        defaults.set(latest, forKey: lastKey)
        session = id
        lastId = latest
        schedule()
        if same && messages.hasNewReply(before: before, latest: latest) {
            show()
        }
    }

    func show(test: Bool = false) {
        guard enabled else { return }
        let request = UNMutableNotificationContent()
        request.title = "私人助手"
        request.body = test ? "测试通知已送达" : "收到一条新回复"
        request.sound = .default
        let notification = UNNotificationRequest(identifier: test ? "test" : "reply", content: request, trigger: nil)
        center.add(notification)
    }

    /// 前台也展示横幅（等效 Android 通知在应用内也可见）
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }

    /// 后台刷新回调
    static func performRefresh(_ task: BGAppRefreshTask) {
        let alerts = shared
        guard alerts.enabled, !alerts.session.isBlank else {
            task.setTaskCompleted(success: true)
            return
        }
        alerts.schedule()
        let session = alerts.session
        let before = alerts.lastId
        let work = Task {
            var success = true
            defer { task.setTaskCompleted(success: success && !Task.isCancelled) }
            guard await alerts.allowed(), !Task.isCancelled else { return }
            let store = ConnectionStore()
            let config = store.load()
            if config.token.isBlank { return }
            do {
                let client = AgentApi(baseUrl: config.url, token: config.token)
                // 单主会话：用 /v1/sync 取后端固定的主会话，上次记住的旧编号也会被纠正。
                if let workspace = try await client.sync(preferredId: session),
                   !Task.isCancelled, alerts.session == session, alerts.lastId == before, store.load() == config {
                    alerts.observe(id: workspace.selectedId, messages: workspace.snapshot.messages)
                }
            } catch {
                success = false
            }
        }
        task.expirationHandler = { work.cancel() }
    }
}
