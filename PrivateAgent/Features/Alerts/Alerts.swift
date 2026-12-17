import Foundation
import BackgroundTasks
import UIKit
import UserNotifications

// 对照 Android Alerts.kt：回复通知（隐藏正文）、后台周期同步（iOS：BGAppRefreshTask，间隔 15 分钟）
// 后台任务标识，需与 Info.plist 的 BGTaskSchedulerPermittedIdentifiers 一致
let refreshTaskIdentifier = "dev.xiaoyn.privateagent.refresh"

final class ReplyAlerts: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    private let defaults = UserDefaults.standard
    private let center = UNUserNotificationCenter.current()
    private var lastScheduledAt: Date?

    @Published private(set) var enabled: Bool
    @Published private(set) var session: String
    @Published private(set) var lastId: String

    private let enabledKey = "alerts.enabled"
    private let sessionKey = "alerts.session"
    private let lastKey = "alerts.last"

    override init() {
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
        lastScheduledAt = Date()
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
        if same && !latest.isEmpty && (before.isEmpty || messages.contains { $0.id == before }) {
            show()
        }
    }

    func show(test: Bool = false) {
        guard enabled else { return }
        let request = UNMutableNotificationContent()
        request.title = "私人助手"
        request.body = test ? "测试通知已送达" : "收到一条新回复"
        request.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: test ? 0.1 : 0.1, repeats: false)
        let notification = UNNotificationRequest(identifier: test ? "test" : "reply", content: request, trigger: trigger)
        center.add(notification)
    }

    /// 前台也展示横幅（等效 Android 通知在应用内也可见）
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }

    /// 后台刷新回调
    @MainActor
    static func performRefresh(_ task: BGAppRefreshTask) {
        let alerts = ReplyAlerts()
        alerts.schedule()
        let session = alerts.session
        let before = alerts.lastId
        let work = Task {
            defer { task.setTaskCompleted(success: true) }
            guard alerts.enabled, !session.isBlank, await alerts.allowed() else { return }
            let store = ConnectionStore()
            let config = store.load()
            if config.token.isBlank { return }
            do {
                let snapshot = try await AgentApi(baseUrl: config.url, token: config.token).snapshot(sessionId: session)
                let latest = ReplyAlerts()
                if latest.session == session, latest.lastId == before {
                    latest.observe(id: session, messages: snapshot.messages)
                }
            } catch {
                // 后续调度重试；不记录凭据或消息
            }
        }
        task.expirationHandler = { work.cancel() }
    }
}
