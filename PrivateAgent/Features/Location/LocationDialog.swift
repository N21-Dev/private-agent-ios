import CoreLocation
import SwiftUI
import UIKit

// 对照 Android LocationDialog.kt：单次大致位置（coarse），15 秒超时，状态机同 Android

private enum LocateStep: Equatable {
    case permission, denied, disabled, searching, failed, ready
}

@MainActor
private final class LocationFixer: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published var step: LocateStep = .permission
    @Published var result: MessageLocation?
    @Published var authorization: CLAuthorizationStatus

    private let manager: CLLocationManager
    private var continuation: CheckedContinuation<CLLocation?, Never>?
    private var timeoutTask: Task<Void, Never>?

    override init() {
        let manager = CLLocationManager()
        self.manager = manager
        self.authorization = manager.authorizationStatus
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    func requestPermission() {
        manager.requestWhenInUseAuthorization()
    }

    func start() async {
        switch manager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse:
            guard CLLocationManager.locationServicesEnabled() else {
                step = .disabled
                return
            }
            step = .searching
            let fix = await currentLocation()
            if let fix {
                let nowMs = monotonicNowMs()
                let obtainedMs = Int64(fix.timestamp.timeIntervalSince1970 * 1000)
                // 转换成 monotonic 时间轴：按当前系统时间差
                let ageMs = Int64(Date().timeIntervalSince(fix.timestamp) * 1000)
                if let location = MessageLocation.fromFix(latitude: fix.coordinate.latitude,
                                                          longitude: fix.coordinate.longitude,
                                                          obtainedAtMs: nowMs - ageMs, nowMs: nowMs) {
                    result = location
                    step = .ready
                } else {
                    step = .failed
                }
                _ = obtainedMs
            } else {
                step = .failed
            }
        case .notDetermined:
            step = .permission
        case .denied, .restricted:
            step = .denied
        @unknown default:
            step = .denied
        }
    }

    private func currentLocation() async -> CLLocation? {
        await withTaskGroup(of: CLLocation?.self) { group in
            group.addTask { @MainActor in
                await withCheckedContinuation { (cont: CheckedContinuation<CLLocation?, Never>) in
                    self.continuation = cont
                    self.manager.requestLocation()
                    self.timeoutTask = Task {
                        try? await Task.sleep(nanoseconds: 15_000_000_000)
                        if !Task.isCancelled { self.finish(nil) }
                    }
                }
            }
            group.addTask {
                try? await Task.sleep(nanoseconds: 15_500_000_000)
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    private func finish(_ location: CLLocation?) {
        timeoutTask?.cancel()
        timeoutTask = nil
        let cont = continuation
        continuation = nil
        cont?.resume(returning: location)
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let last = locations.last
        Task { @MainActor in self.finish(last) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in self.finish(nil) }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in self.authorization = status }
    }
}

struct LocationDialog: View {
    @Environment(\.palette) private var c
    @ObservedObject var vm: AgentStore
    @StateObject private var fixer = LocationFixer()
    let dismiss: () -> Void

    var body: some View {
        DialogShell(onDismiss: dismiss) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 8) {
                    Image(systemName: AppIcon.locationOn)
                        .font(.system(size: 24))
                        .foregroundStyle(c.primary)
                    Text("本次大致位置").font(AppType.titleLarge).foregroundStyle(c.onSurface)
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if fixer.step == .searching {
                            ProgressView().progressViewStyle(.linear).frame(maxWidth: .infinity)
                        }
                        if fixer.step == .ready, let result = fixer.result {
                            Text(result.coordinates)
                                .font(AppType.titleLarge)
                                .foregroundStyle(c.primary)
                        }
                        Text(message(for: fixer.step))
                            .font(AppType.bodyMedium)
                            .foregroundStyle(c.onSurfaceVariant)
                    }
                }
                .frame(maxHeight: 200)
                HStack {
                    Spacer()
                    TextActionButton(title: "取消", color: c.onSurfaceVariant, action: dismiss)
                    switch fixer.step {
                    case .permission:
                        TextActionButton(title: "继续") { fixer.requestPermission() }
                    case .denied, .disabled:
                        TextActionButton(title: "去设置") {
                            let urlString: String
                            if fixer.step == .disabled {
                                urlString = UIApplication.openSettingsURLString
                            } else {
                                urlString = UIApplication.openSettingsURLString
                            }
                            dismiss()
                            if let url = URL(string: urlString) {
                                UIApplication.shared.open(url)
                            }
                        }
                    case .failed:
                        TextActionButton(title: "重试") {
                            Task { await fixer.start() }
                        }
                    case .ready:
                        TextActionButton(title: "添加到消息", enabled: vm.canEdit) {
                            guard let fix = fixer.result else { return }
                            if !fix.isFresh(monotonicNowMs()) {
                                Task { await fixer.start() }
                            } else {
                                vm.location = fix
                                vm.feedback.select()
                                dismiss()
                            }
                        }
                    case .searching:
                        EmptyView()
                    }
                }
            }
        }
        .onAppear {
            Task { await fixer.start() }
        }
        .onChange(of: fixer.authorization) { _, status in
            if status == .authorizedWhenInUse || status == .authorizedAlways {
                Task { await fixer.start() }
            } else if status == .denied || status == .restricted {
                fixer.step = .denied
                vm.feedback.reject()
            }
        }
        .onChange(of: fixer.step) { _, step in
            if step == .failed || step == .denied || step == .disabled {
                vm.feedback.reject()
            }
        }
    }

    private func message(for step: LocateStep) -> String {
        switch step {
        case .permission: return "允许读取一次系统大致位置？你可以先查看坐标，再决定是否添加。"
        case .denied: return "没有位置权限。可以在应用设置中允许大致位置，或直接输入地名。"
        case .disabled: return "系统定位已关闭。开启后可重新添加，也可以直接输入地名。"
        case .searching: return "正在获取大致位置…"
        case .failed: return "暂时无法定位，请稍后重试或直接输入地名。"
        case .ready: return vm.isPreview
            ? "本地预览，坐标只会加入这条示例消息。"
            : "发送后，大致经纬度会作为消息正文交给助手，并保留在会话记录中。"
        }
    }
}
