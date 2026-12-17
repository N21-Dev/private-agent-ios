import BackgroundTasks
import SwiftUI
import UIKit

@main
struct PrivateAgentApp: App {
    @StateObject private var router = ViewerRouter.shared
    @StateObject private var picker = DocumentPickerPresenter.shared

    init() {
        // BGTaskScheduler 必须在启动早期注册
        BGTaskScheduler.shared.register(forTaskWithIdentifier: refreshTaskIdentifier, using: nil) { task in
            guard let refresh = task as? BGAppRefreshTask else { task.setTaskCompleted(success: false); return }
            Task { @MainActor in ReplyAlerts.performRefresh(refresh) }
        }
    }

    var body: some Scene {
        WindowGroup {
            PaletteReader { palette in
                RootView()
                    .environment(\.palette, palette)
                    .tint(palette.primary)
            }
            .sheet(item: $router.browserRoute) { route in
                BrowserScreen(initial: route.url) { router.browserRoute = nil }
            }
            .sheet(item: $router.documentRoute) { route in
                DocumentViewer(url: route.url) { router.documentRoute = nil }
            }
            .sheet(isPresented: $picker.picking) {
                DocumentPickerSheet { url in
                    picker.picking = false
                    router.openDocument(url)
                }
            }
        }
    }
}
