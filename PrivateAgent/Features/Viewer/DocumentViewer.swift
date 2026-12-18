import QuickLook
import SwiftUI
import UniformTypeIdentifiers

// 对照 Android Documents.kt：文件查看器 + 大小限制
private let MB = 1024 * 1024

internal func copyLimited(from input: InputStream, to output: OutputStream, limit: Int) throws {
    let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: 16384)
    defer { buffer.deallocate() }
    var total = 0
    while true {
        try Task.checkCancellation()
        let count = input.read(buffer, maxLength: 16384)
        if count == 0 { return }
        if count < 0 { throw ApiError("无法读取文件") }
        total += count
        if total > limit { throw ApiError("文件超出预览大小限制") }
        var written = 0
        while written < count {
            let n = output.write(buffer.advanced(by: written), maxLength: count - written)
            guard n > 0 else { throw ApiError("无法写入预览文件") }
            written += n
        }
    }
}

enum PreviewFormat: Equatable {
    case markdown, text, pdf, word

    init(url: URL) throws {
        let ext = url.pathExtension.lowercased()
        switch ext {
        case "md", "markdown": self = .markdown
        case "pdf": self = .pdf
        case "doc", "docx": self = .word
        case "txt", "log", "csv", "json", "xml", "kt", "py": self = .text
        default:
            guard UTType(filenameExtension: ext)?.conforms(to: .text) == true else {
                throw ApiError("暂不支持此格式")
            }
            self = .text
        }
    }

    var limit: Int {
        switch self {
        case .pdf: return 48 * MB
        case .word: return 20 * MB
        case .markdown, .text: return 512 * 1024
        }
    }
}

struct PreviewFile: Sendable {
    let url: URL
    let text: String?
    let markdown: Bool

    private init(url: URL, text: String?, markdown: Bool) {
        self.url = url
        self.text = text
        self.markdown = markdown
    }

    static func prepare(_ source: URL) async throws -> PreviewFile {
        let format = try PreviewFormat(url: source)
        let accessing = source.startAccessingSecurityScopedResource()
        defer { if accessing { source.stopAccessingSecurityScopedResource() } }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        let tmp = directory.appendingPathComponent(source.lastPathComponent)
        do {
            guard let input = InputStream(url: source), let output = OutputStream(url: tmp, append: false) else {
                throw ApiError("无法打开文件")
            }
            do {
                input.open()
                output.open()
                defer { input.close(); output.close() }
                try copyLimited(from: input, to: output, limit: format.limit)
            }
            let text: String?
            if format == .text || format == .markdown {
                let data = try Data(contentsOf: tmp)
                guard let decoded = String(data: data, encoding: .utf8) else {
                    throw ApiError("无法识别文本编码，请使用 UTF-8 格式")
                }
                text = decoded
            } else {
                text = nil
            }
            try Task.checkCancellation()
            return PreviewFile(url: tmp, text: text, markdown: format == .markdown)
        } catch {
            try? FileManager.default.removeItem(at: directory)
            throw error
        }
    }

    func remove() {
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
    }
}

struct DocumentViewer: View {
    let url: URL
    let close: () -> Void

    @State private var file: PreviewFile?
    @State private var sharing = false
    @State private var error = ""

    var body: some View {
        NavigationStack {
            Group {
                if !error.isBlank {
                    ContentUnavailableView("无法预览", systemImage: "doc.badge.ellipsis", description: Text(error))
                } else if let file, let text = file.text {
                    if text.isBlank {
                        ContentUnavailableView("空文档", systemImage: "doc")
                    } else {
                        ScrollView {
                            if file.markdown {
                                MarkdownView(text)
                                    .padding(20)
                            } else {
                                Text(text)
                                    .font(.body)
                                    .textSelection(.enabled)
                                    .padding(20)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                } else if let file {
                    QuickLookPreview(url: file.url)
                } else {
                    ProgressView("正在读取文档")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .navigationTitle(url.lastPathComponent)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { CloseButton(action: close) }
                ToolbarItem(placement: .primaryAction) {
                    Button("分享文件", systemImage: "square.and.arrow.up") { sharing = true }
                        .disabled(file == nil)
                }
            }
        }
        .sheet(isPresented: $sharing) {
            if let file { ShareSheet(items: [file.url]) }
        }
        .task(id: url) {
            guard file == nil else { return }
            do {
                let prepared = try await PreviewFile.prepare(url)
                guard !Task.isCancelled else { prepared.remove(); return }
                file = prepared
            } catch is CancellationError {
                return
            } catch {
                self.error = (error as? ApiError)?.message ?? "无法读取文件，请确认文件完整且未加密"
            }
        }
        .onDisappear {
            file?.remove()
            file = nil
        }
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

    func pick() {
        picking = true
    }
}
