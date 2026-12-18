import SwiftUI

struct MarkdownTable {
    let header: [String]
    let alignments: [TextAlignment]
    private(set) var rows: [[String]] = []

    init?(header: String, delimiter: String) {
        guard delimiter.contains("-"), let markers = Self.cells(delimiter),
              let names = Self.cells(header), names.count == markers.count else { return nil }
        var alignment: [TextAlignment] = []
        for marker in markers {
            let left = marker.hasPrefix(":")
            let right = marker.hasSuffix(":")
            let rule = marker.dropFirst(left ? 1 : 0).dropLast(right ? 1 : 0)
            guard !rule.isEmpty, rule.allSatisfy({ $0 == "-" }) else { return nil }
            alignment.append(right ? (left ? .center : .trailing) : .leading)
        }
        self.header = names
        self.alignments = alignment
    }

    mutating func append(_ line: String) -> Bool {
        guard var row = Self.cells(line), row.count <= header.count else { return false }
        row.append(contentsOf: repeatElement("", count: header.count - row.count))
        rows.append(row)
        return true
    }

    // Only unescaped pipes outside inline code separate columns. Keep empty interior cells.
    private static func cells(_ line: String) -> [String]? {
        guard line.contains("|") else { return nil }
        var rest = line.trimmingCharacters(in: .whitespaces)[...]
        var values: [String] = []
        var cell = ""
        var hasPipe = false
        if rest.first == "|" {
            rest.removeFirst()
            hasPipe = true
        }
        while let character = rest.popFirst() {
            if character == "\\", rest.first == "|" || rest.first == "\\" {
                cell.append(rest.removeFirst())
            } else if character == "`", let end = rest.firstIndex(of: "`") {
                cell.append("`")
                cell += rest[...end].replacingOccurrences(of: "\\|", with: "|")
                rest = rest[rest.index(after: end)...]
            } else if character == "|" {
                values.append(cell.trimmingCharacters(in: .whitespaces))
                cell = ""
                hasPipe = true
            } else {
                cell.append(character)
            }
        }
        if !cell.isEmpty { values.append(cell.trimmingCharacters(in: .whitespaces)) }
        return hasPipe && !values.isEmpty ? values : nil
    }
}
