import SwiftUI
import WebKit

enum WebAddress {
    static func parse(_ input: String) -> String? { Endpoint.webAddress(input) }
}

@MainActor
final class BrowserPresenter: ObservableObject {
    static let shared = BrowserPresenter()
    @Published private(set) var route: BrowserOpen?

    func open(_ link: String, from vm: AgentStore? = nil) {
        if link.isBlank {
            route = BrowserOpen(url: "")
            return
        }
        guard let url = WebAddress.parse(link) else {
            ViewerRouter.shared.showToast("仅支持 HTTPS 网页")
            return
        }
        route = BrowserOpen(url: url)
    }

    func dismiss() { route = nil }
}

struct BrowserOpen: Identifiable, Equatable {
    let id = UUID()
    let url: String
}

struct BrowserScreen: View {
    let initial: String
    let close: () -> Void

    @State private var current = ""
    @State private var address = ""
    @State private var error = ""
    @State private var canBack = false
    @State private var canForward = false
    @State private var loading = false
    @State private var webBox = WebBox()

    @FocusState private var addressFocused: Bool

    var body: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                WebViewRepresentable(initial: initial, box: webBox,
                                     onNavigate: { url in
                                         current = url
                                         address = url
                                         loading = true
                                         error = ""
                                     },
                                     onFinish: { back, forward in
                                         canBack = back
                                         canForward = forward
                                         loading = false
                                     },
                                     onFail: {
                                         loading = false
                                         error = "网页无法打开，请检查地址或网络。"
                                     },
                                     onDownload: { url in openDownload(url) })
                if current.isBlank {
                    ContentUnavailableView("浏览器", systemImage: "safari")
                }
                if loading { ProgressView().progressViewStyle(.linear) }
                if !error.isBlank {
                    Text(error).font(.callout).foregroundStyle(.red)
                        .padding().frame(maxWidth: .infinity).background(.regularMaterial)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { CloseButton(action: close) }
                ToolbarItem(placement: .principal) {
                    TextField("输入 HTTPS 网址", text: $address)
                        .font(.callout).textFieldStyle(.roundedBorder)
                        .keyboardType(.URL).textInputAutocapitalization(.never)
                        .autocorrectionDisabled().submitLabel(.go)
                        .focused($addressFocused).onSubmit(navigate)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .accessibilityLabel("网址")
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("访问网页", systemImage: "arrow.right", action: navigate).disabled(address.isBlank)
                }
                ToolbarItemGroup(placement: .bottomBar) {
                    Button("上一页", systemImage: "chevron.left", action: webBox.goBack).disabled(!canBack)
                    Spacer()
                    Button("下一页", systemImage: "chevron.right", action: webBox.goForward).disabled(!canForward)
                    Spacer()
                    Button("刷新", systemImage: "arrow.clockwise", action: webBox.reload).disabled(current.isBlank)
                    Spacer()
                    Button("外部浏览器", systemImage: "safari") { openDownload(current) }.disabled(current.isBlank)
                }
            }
        }
        .onAppear {
            if !initial.isBlank {
                current = initial
                address = initial
            } else { addressFocused = true }
        }
    }

    private func navigate() {
        guard let url = WebAddress.parse(address) else {
            error = "请输入有效的 HTTPS 地址"
            return
        }
        addressFocused = false
        webBox.load(url)
    }
}

@MainActor
final class WebBox {
    weak var webView: WKWebView?
    func goBack() { webView?.goBack() }
    func goForward() { webView?.goForward() }
    func reload() { webView?.reload() }
    func load(_ url: String) {
        guard let url = URL(string: url) else { return }
        webView?.load(URLRequest(url: url))
    }
}

private struct WebViewRepresentable: UIViewRepresentable {
    let initial: String
    let box: WebBox
    let onNavigate: (String) -> Void
    let onFinish: (Bool, Bool) -> Void
    let onFail: () -> Void
    let onDownload: (String) -> Void

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        let onNavigate: (String) -> Void
        let onFinish: (Bool, Bool) -> Void
        let onFail: () -> Void
        let onDownload: (String) -> Void

        init(onNavigate: @escaping (String) -> Void, onFinish: @escaping (Bool, Bool) -> Void,
             onFail: @escaping () -> Void, onDownload: @escaping (String) -> Void) {
            self.onNavigate = onNavigate
            self.onFinish = onFinish
            self.onFail = onFail
            self.onDownload = onDownload
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = navigationAction.request.url else {
                decisionHandler(.cancel)
                return
            }
            let scheme = url.scheme?.lowercased() ?? ""
            if scheme != "https" && scheme != "about" {
                decisionHandler(.cancel)
                return
            }
            if scheme == "https", WebAddress.parse(url.absoluteString) == nil {
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse,
                     decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
            if !navigationResponse.isForMainFrame, let response = navigationResponse.response as? HTTPURLResponse,
               let disposition = response.value(forHTTPHeaderField: "Content-Disposition"),
               disposition.lowercased().contains("attachment"),
               let url = response.url?.absoluteString {
                onDownload(url)
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            if let url = webView.url?.absoluteString {
                onNavigate(url)
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            onFinish(webView.canGoBack, webView.canGoForward)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            if (error as NSError).code != NSURLErrorCancelled { onFail() }
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            if (error as NSError).code != NSURLErrorCancelled { onFail() }
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onNavigate: onNavigate, onFinish: onFinish, onFail: onFail, onDownload: onDownload)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        box.webView = webView
        if !initial.isBlank, let url = WebAddress.parse(initial) {
            webView.load(URLRequest(url: URL(string: url)!))
        }
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        box.webView = webView
    }
}

@MainActor
func openDownload(_ url: String) {
    guard let parsed = URL(string: url) else { return }
    UIApplication.shared.open(parsed) { ok in
        if !ok {
            Task { @MainActor in ViewerRouter.shared.showToast("没有可用的外部应用") }
        }
    }
}

struct BrowserRouteView: View {
    @ObservedObject var presenter = BrowserPresenter.shared
    var body: some View {
        if let route = presenter.route {
            BrowserScreen(initial: route.url) { presenter.dismiss() }
        }
    }
}
