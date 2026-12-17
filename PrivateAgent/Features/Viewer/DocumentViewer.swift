import QuickLook
import SwiftUI
import UniformTypeIdentifiers

// 对照 Android Documents.kt：文件查看器 + 大小限制
private let MB = 1024 * 1024

internal func copyLimited(from input: InputStream, to output: OutputStream, limit: Int) throws {
    let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: 16384)
    defer { buffer.deallocate() }
    var total = 0
    while input.hasBytesAvailable {
        let count = input.read(buffer, maxLength: 16384)
        if count <= 0 { break }
        total += count
        if total > limit { throw ApiError("文件超出预览大小限制") }
        output.write(buffer, maxLength: count)
    }
}

struct DocumentViewer: View {
    @Environment(\.palette) private var c
    let url: URL
    let close: () -> Void

    @State private var name = "文件预览"
    @State private var text: String? = nil
    @State private var markdown = false
    @State private var error = ""
    @State private var previewURL: URL? = nil
    @State private var loading = true

    private var ext: String { (name as NSString).pathExtension.lowercased() }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ToolButton(icon: AppIcon.close, label: "关闭预览", onClick: close)
                Text(name)
                    .font(AppType.titleMedium)
                    .foregroundStyle(c.onSurface)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                ToolButton(icon: AppIcon.openInNew, label: "使用其他应用打开") {
                    UIApplication.shared.open(url)
                }
            }
            .padding(6)

            Group {
                if loading {
                    ProgressView().progressViewStyle(.linear).frame(maxWidth: .infinity)
                } else if !error.isBlank {
                    Text(error)
                        .font(AppType.bodyMedium)
                        .foregroundStyle(c.onSurfaceVariant)
                        .padding(22)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                } else if let text {
                    if text.isBlank {
                        Text("文档没有可预览的内容").font(AppType.bodyMedium).padding(20)
                    } else {
                        ScrollView {
                            if markdown {
                                MarkdownView(text)
                                    .padding(20)
                            } else {
                                Text(text)
                                    .font(AppType.bodyLarge)
                                    .foregroundStyle(c.onSurface)
                                    .textSelection(.enabled)
                                    .padding(20)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                } else if let previewURL {
                    QuickLookPreview(url: previewURL)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .task { await load() }
    }

    private func load() async {
        loading = true
        error = ""
        text = nil
        markdown = false
        previewURL = nil
        name = url.lastPathComponent.isEmpty ? "文档" : url.lastPathComponent
        do {
            let ext = (name as NSString).pathExtension.lowercased()
            let type = UTType(filenameExtension: ext)
            let textLike = markdown || ["txt", "log", "csv", "json", "xml", "kt", "py"].contains(ext)
                || type?.conforms(to: .text) == true
            if ext == "doc" {
                throw ApiError("旧版 DOC 请用其他应用打开")
            } else if ext == "pdf" || type?.conforms(to: .pdf) == true {
                try stage(limit: 48 * MB)
                previewURL = stagedURL
            } else if ext == "docx" {
                try stage(limit: 20 * MB)
                previewURL = stagedURL
            } else if textLike {
                try stage(limit: 512 * 1024)
                let data = try Data(contentsOf: stagedURL!)
                text = String(data: data, encoding: .utf8) ?? ""
                markdown = ["md", "markdown"].contains(ext)
            } else {
                throw ApiError("暂不支持此格式")
            }
        } catch let api as ApiError {
            error = api.message
        } catch {
            self.error = "无法读取文件，请确认文件完整且未加密"
        }
        loading = false
    }

    @State private var stagedURL: URL?

    private func stage(limit: Int) throws {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        guard let input = InputStream(url: url) else { throw ApiError("无法打开文件") }
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("preview-\(UUID().uuidString).\(url.pathExtension)")
        try? FileManager.default.removeItem(at: tmp)
        FileManager.default.createFile(atPath: tmp.path, contents: nil)
        guard let output = OutputStream(url: tmp, append: false) else { throw ApiError("无法打开文件") }
        input.open()
        output.open()
        defer { input.close(); output.close() }
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: 16384)
        defer { buffer.deallocate() }
        var total = 0
        while input.hasBytesAvailable {
            let count = input.read(buffer, maxLength: 16384)
            if count <= 0 { break }
            total += count
            if total > limit { throw ApiError("文件超出预览大小限制") }
            output.write(buffer, maxLength: count)
        }
        stagedURL = tmp
    }
}

struct QuickLookPreview: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> QLPreviewController {
        let controller = QLPreviewController()
        controller.dataSource = context.coordinator
        return controller
    }
    func updateUIViewController(_ controller: QLPreviewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(url: url) }

    final class Coordinator: NSObject, QLPreviewControllerDataSource {
        let url: URL
        init(url: URL) { self.url = url }
        func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }
        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem {
            url as NSURL
        }
    }
}

/// 文件选择（DocumentPicker）——对应 Android rememberFilePicker
@MainActor
final class DocumentPickerPresenter: ObservableObject {
    static let shared = DocumentPickerPresenter()
    @Published var picking = false
    @Published var pickedURL: URL?

    func pick() {
        picking = true
    }
}

struct DocumentPickerSheet: UIViewControllerRepresentable {
    let onPick: (URL) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let controller = UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: true)
        controller.delegate = context.coordinator
        controller.allowsMultipleSelection = false
        return controller
    }
    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: (URL) -> Void
        init(onPick: @escaping (URL) -> Void) { self.onPick = onPick }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            if let url = urls.first { onPick(url) }
        }
    }
}
