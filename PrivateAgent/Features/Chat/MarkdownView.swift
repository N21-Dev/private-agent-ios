import SwiftUI

// MARK: - 轻量 Markdown 渲染（对照 Android Markwon：标题/粗体/斜体/代码/链接/列表/引用/分隔线）

private struct InlineSegment: Hashable {
    enum Kind: Hashable { case text, bold, italic, code, link(String) }
    let kind: Kind
    let text: String
}

private struct MarkdownBlock: Identifiable {
    enum Kind {
        case heading(Int, [InlineSegment])
        case paragraph([InlineSegment])
        case bullet([InlineSegment])
        case ordered(String, [InlineSegment])
        case quote([InlineSegment])
        case codeBlock(String)
        case divider
    }
    let id: Int
    let kind: Kind
}

private func parseInline(_ text: String) -> [InlineSegment] {
    var result: [InlineSegment] = []
    var buffer = ""
    var i = text.startIndex

    func flush() {
        if !buffer.isEmpty {
            result.append(InlineSegment(kind: .text, text: buffer))
            buffer = ""
        }
    }

    while i < text.endIndex {
        let ch = text[i]
        if ch == "`" {
            if let close = text[text.index(after: i)...].firstIndex(of: "`") {
                flush()
                let inner = String(text[text.index(after: i)..<close])
                result.append(InlineSegment(kind: .code, text: inner))
                i = text.index(after: close)
                continue
            }
        }
        if ch == "[" {
            if let close = text[i...].firstIndex(of: "]") {
                let afterClose = text.index(after: close)
                if afterClose < text.endIndex, text[afterClose] == "(",
                   let closeParen = text[afterClose...].firstIndex(of: ")") {
                    let label = String(text[text.index(after: i)..<close])
                    let link = String(text[text.index(after: afterClose)..<closeParen])
                    flush()
                    result.append(InlineSegment(kind: .link(link), text: label))
                    i = text.index(after: closeParen)
                    continue
                }
            }
        }
        if text[i...].hasPrefix("**") {
            let start = text.index(i, offsetBy: 2)
            if let close = text[start...].range(of: "**") {
                flush()
                let inner = String(text[start..<close.lowerBound])
                result.append(InlineSegment(kind: .bold, text: inner))
                i = close.upperBound
                continue
            }
        }
        if ch == "*" || ch == "_" {
            let after = text.index(after: i)
            if after < text.endIndex, text[after] != " ", let close = text[after...].firstIndex(of: ch),
               close != after {
                flush()
                let inner = String(text[after..<close])
                result.append(InlineSegment(kind: .italic, text: inner))
                i = text.index(after: close)
                continue
            }
        }
        buffer.append(ch)
        i = text.index(after: i)
    }
    flush()
    return result
}

private func parseMarkdownBlocks(_ markdown: String) -> [MarkdownBlock] {
    let normalized = markdown.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
    let lines = normalized.components(separatedBy: "\n")
    var blocks: [MarkdownBlock] = []
    var idx = 0
    var counter = 0
    func add(_ kind: MarkdownBlock.Kind) {
        blocks.append(MarkdownBlock(id: counter, kind: kind))
        counter += 1
    }

    while idx < lines.count {
        let line = lines[idx]
        let trimmed = line.trimmingCharacters(in: .whitespaces)

        if trimmed.isEmpty { idx += 1; continue }

        if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
            let fence = String(trimmed.prefix(3))
            idx += 1
            var code: [String] = []
            while idx < lines.count {
                let l = lines[idx].trimmingCharacters(in: .whitespaces)
                if l.hasPrefix(fence) { idx += 1; break }
                code.append(lines[idx])
                idx += 1
            }
            add(.codeBlock(code.joined(separator: "\n")))
            continue
        }
        if trimmed == "---" || trimmed == "***" || trimmed == "___" {
            add(.divider); idx += 1; continue
        }
        if trimmed.hasPrefix("#") {
            var level = 0
            for c in trimmed { if c == "#" { level += 1 } else { break } }
            if level >= 1 && level <= 6 {
                let after = trimmed.dropFirst(level)
                if after.hasPrefix(" ") || after.isEmpty {
                    add(.heading(min(level, 3), parseInline(String(after).trimmingCharacters(in: .whitespaces))))
                    idx += 1
                    continue
                }
            }
        }
        if trimmed.hasPrefix("> ") || trimmed == ">" {
            var quoteLines: [String] = []
            while idx < lines.count {
                let t = lines[idx].trimmingCharacters(in: .whitespaces)
                if t.hasPrefix("> ") { quoteLines.append(String(t.dropFirst(2))) }
                else if t == ">" { quoteLines.append("") }
                else { break }
                idx += 1
            }
            add(.quote(parseInline(quoteLines.joined(separator: "\n"))))
            continue
        }
        if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") || trimmed.hasPrefix("+ ") {
            add(.bullet(parseInline(String(trimmed.dropFirst(2)))))
            idx += 1
            continue
        }
        // 有序列表
        let digits = trimmed.prefix { $0.isNumber }
        if !digits.isEmpty, trimmed.count > digits.count {
            let rest = trimmed.dropFirst(digits.count)
            if rest.hasPrefix(". ") || rest.hasPrefix(") ") {
                add(.ordered(String(digits), parseInline(String(rest.dropFirst(2)))))
                idx += 1
                continue
            }
        }
        // 段落：合并连续普通行
        var para: [String] = [trimmed]
        idx += 1
        while idx < lines.count {
            let next = lines[idx].trimmingCharacters(in: .whitespaces)
            if next.isEmpty || next.hasPrefix("#") || next.hasPrefix("```") || next.hasPrefix("- ")
                || next.hasPrefix("* ") || next.hasPrefix("> ") || next == "---" { break }
            let d = next.prefix { $0.isNumber }
            if !d.isEmpty, next.dropFirst(d.count).hasPrefix(". ") { break }
            para.append(next)
            idx += 1
        }
        add(.paragraph(parseInline(para.joined(separator: "\n"))))
    }
    return blocks
}

struct MarkdownView: View {
    @Environment(\.palette) private var c
    let content: String

    @State private var blocks: [MarkdownBlock] = []

    init(_ content: String) {
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(blocks) { block in
                blockView(block.kind)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear { blocks = parseMarkdownBlocks(content) }
        .onChange(of: content) { _, value in blocks = parseMarkdownBlocks(value) }
        .environment(\.openURL, OpenURLAction { url in
            ViewerRouter.shared.openBrowser(url.absoluteString)
            return .handled
        })
    }

    @ViewBuilder
    private func blockView(_ kind: MarkdownBlock.Kind) -> some View {
        switch kind {
        case .heading(let level, let segs):
            let font: Font = level == 1 ? AppType.headlineSmall : (level == 2 ? AppType.titleLarge : AppType.titleMedium)
            Text(inline(segs)).font(font).foregroundStyle(c.onSurface)
        case .paragraph(let segs):
            Text(inline(segs))
                .font(AppType.bodyLarge)
                .foregroundStyle(c.onSurface)
                .lineSpacing(AppType.bodyLargeLineHeight - 19)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        case .bullet(let segs):
            HStack(alignment: .top, spacing: 8) {
                Text("•").font(AppType.bodyLarge).foregroundStyle(c.onSurface)
                Text(inline(segs)).font(AppType.bodyLarge).foregroundStyle(c.onSurface)
                    .lineSpacing(AppType.bodyLargeLineHeight - 19)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .textSelection(.enabled)
        case .ordered(let number, let segs):
            HStack(alignment: .top, spacing: 6) {
                Text("\(number).").font(AppType.bodyLarge).foregroundStyle(c.onSurface)
                Text(inline(segs)).font(AppType.bodyLarge).foregroundStyle(c.onSurface)
                    .lineSpacing(AppType.bodyLargeLineHeight - 19)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .textSelection(.enabled)
        case .quote(let segs):
            HStack(alignment: .top, spacing: 10) {
                Rectangle().fill(c.outlineVariant).frame(width: 3)
                Text(inline(segs)).font(AppType.bodyLarge).foregroundStyle(c.onSurfaceVariant)
            }
        case .codeBlock(let code):
            Text(code)
                .font(.system(size: 14, design: .monospaced))
                .foregroundStyle(c.onSurface)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(c.surfaceContainer, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .textSelection(.enabled)
        case .divider:
            Rectangle().fill(c.outlineVariant).frame(height: 1)
        }
    }

    private func inline(_ segs: [InlineSegment]) -> AttributedString {
        var out = AttributedString()
        for seg in segs {
            switch seg.kind {
            case .text:
                out += AttributedString(seg.text)
            case .bold:
                var a = AttributedString(seg.text)
                a.font = .system(size: 16, weight: .semibold)
                out += a
            case .italic:
                var a = AttributedString(seg.text)
                a.font = .system(size: 16).italic()
                out += a
            case .code:
                var a = AttributedString(seg.text)
                a.font = .system(size: 14, design: .monospaced)
                a.backgroundColor = c.surfaceContainerHigh
                out += a
            case .link(let url):
                var a = AttributedString(seg.text)
                a.foregroundColor = c.primary
                a.underlineStyle = .single
                if let parsed = URL(string: url) {
                    a.link = parsed
                }
                out += a
            }
        }
        return out
    }
}
