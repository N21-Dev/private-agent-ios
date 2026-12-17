import SwiftUI

// MARK: - 查看器路由（浏览器 / 文档预览 / 轻提示）

struct ViewerRoute: Identifiable, Equatable {
    let id = UUID()
    let url: String
}

struct DocumentRoute: Identifiable, Equatable {
    let id = UUID()
    let url: URL
}

@MainActor
final class ViewerRouter: ObservableObject {
    static let shared = ViewerRouter()
    @Published var browserRoute: ViewerRoute?
    @Published var documentRoute: DocumentRoute?
    @Published var toast: String = ""
    private var toastTask: Task<Void, Never>?

    func openBrowser(_ link: String = "") {
        if link.isBlank {
            browserRoute = ViewerRoute(url: "")
            return
        }
        guard let url = Endpoint.webAddress(link) else {
            showToast("仅支持 HTTPS 网页")
            return
        }
        browserRoute = ViewerRoute(url: url)
    }

    func openDocument(_ url: URL) {
        documentRoute = DocumentRoute(url: url)
    }

    func showToast(_ message: String) {
        toast = message
        toastTask?.cancel()
        toastTask = Task {
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            if !Task.isCancelled { toast = "" }
        }
    }
}
