import Foundation

// 对照 Android Timeline.kt（org.commonmark 解析后判定整段是否为纯日程）

struct Timeline: Equatable, Sendable {
    let intro: String?
    let entries: [TimeEntry]
}

struct TimeEntry: Equatable, Sendable {
    let time: String
    let title: String
    let description: String
}

private let timedTitle = try! NSRegularExpression(pattern: "^([01]?\\d|2[0-3]):([0-5]\\d)\\s+(.+)$")

private let markdownTriggers: Set<Character> = ["*", "`", "[", "]", "_", "\\", "<", "#", "&"]

private func hasMarkdownSyntax(_ text: String) -> Bool {
    text.contains { markdownTriggers.contains($0) }
}

struct _Block {
    let lines: [String]
    let isList: Bool
}

private func blocks(of markdown: String) -> [_Block]? {
    let normalized = markdown.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
    let lines = normalized.components(separatedBy: "\n")
    var result: [_Block] = []
    var current: [String] = []

    func flush() {
        guard !current.isEmpty else { return }
        let listFlags = current.map { isListLine($0) }
        if listFlags.allSatisfy({ $0 }) {
            result.append(_Block(lines: current, isList: true))
        } else if listFlags.contains(true) {
            // 混合块：commonmark 会拆成列表与段落，视为无法确定
            result.append(_Block(lines: current, isList: false))
        } else {
            result.append(_Block(lines: current, isList: false))
        }
        current = []
    }

    for line in lines {
        if line.trimmingCharacters(in: .whitespaces).isEmpty {
            flush()
        } else {
            current.append(line)
        }
    }
    flush()

    // 围栏代码块、标题等直接拒绝
    for block in result {
        for line in block.lines {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("```") || t.hasPrefix("~~~") || t.hasPrefix("#") { return nil }
        }
        if !block.isList && block.lines.count > 1 {
            // 检查混合列表与段落的块
            let flags = block.lines.map { isListLine($0) }
            if flags.contains(true) { return nil }
        }
    }
    return result
}

private func isListLine(_ line: String) -> Bool {
    let t = line.drop(while: { $0 == " " || $0 == "\t" })
    if t.hasPrefix("- ") || t.hasPrefix("* ") || t.hasPrefix("+ ") { return true }
    var digits = 0
    var idx = t.startIndex
    while idx < t.endIndex, t[idx].isNumber, digits < 9 {
        digits += 1
        idx = t.index(after: idx)
    }
    if digits > 0, idx < t.endIndex, t[idx] == "." || t[idx] == ")" {
        let next = t.index(after: idx)
        if next < t.endIndex, t[next] == " " { return true }
    }
    return false
}

private func stripListMarker(_ line: String) -> String {
    let t = line.drop(while: { $0 == " " || $0 == "\t" })
    if t.hasPrefix("- ") || t.hasPrefix("* ") || t.hasPrefix("+ ") { return String(t.dropFirst(2)) }
    var idx = t.startIndex
    while idx < t.endIndex, t[idx].isNumber { idx = t.index(after: idx) }
    if idx < t.endIndex, t[idx] == "." || t[idx] == ")" {
        let next = t.index(after: idx)
        if next < t.endIndex { return String(t[next...].drop(while: { $0 == " " })) }
    }
    return String(t)
}

private func parseEntry(_ text: String) -> TimeEntry? {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard trimmed.hasPrefix("**") else { return nil }
    let afterOpen = trimmed.dropFirst(2)
    guard let closeRange = afterOpen.range(of: "**") else { return nil }
    let label = String(afterOpen[..<closeRange.lowerBound]).trimmingCharacters(in: .whitespaces)
    let rest = String(afterOpen[closeRange.upperBound...])
    if hasMarkdownSyntax(label) { return nil }
    let ns = label as NSString
    guard let match = timedTitle.firstMatch(in: label, range: NSRange(location: 0, length: ns.length)) else { return nil }
    let hour = ns.substring(with: match.range(at: 1))
    let minute = ns.substring(with: match.range(at: 2))
    let title = ns.substring(with: match.range(at: 3))
    // commonmark：粗体后可能是两个空格 + 硬换行，或软换行，或直接文本
    var detail = rest
    if detail.hasPrefix("\n") { detail.removeFirst() }
    detail = detail.trimmingCharacters(in: .whitespacesAndNewlines)
    if detail.isEmpty || hasMarkdownSyntax(detail) { return nil }
    let paddedHour = hour.count == 1 ? "0" + hour : hour
    return TimeEntry(time: "\(paddedHour):\(minute)", title: title, description: detail)
}

func timelineOf(_ markdown: String) -> Timeline? {
    if !markdown.contains("**") || !markdown.contains(":") || markdown.utf16.count > 12000 { return nil }
    guard let parsed = blocks(of: markdown), !parsed.isEmpty else { return nil }

    var intro: String? = nil
    var entries: [TimeEntry] = []
    for (index, block) in parsed.enumerated() {
        if block.isList {
            for line in block.lines {
                guard let entry = parseEntry(stripListMarker(line)) else { return nil }
                entries.append(entry)
            }
        } else {
            let text = block.lines.joined(separator: "\n")
            if index == 0, parsed.count > 1 {
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty, !trimmed.contains("\n"), !hasMarkdownSyntax(trimmed) {
                    intro = trimmed
                    continue
                }
            }
            guard let entry = parseEntry(text) else { return nil }
            entries.append(entry)
        }
    }
    guard entries.count >= 2, entries.count <= 24 else { return nil }
    return Timeline(intro: intro, entries: entries)
}
