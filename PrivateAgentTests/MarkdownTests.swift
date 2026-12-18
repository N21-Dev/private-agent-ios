import SwiftUI
import XCTest
@testable import PrivateAgent

final class MarkdownTests: XCTestCase {
    private let report = """
    **存储概览**
    | 目录 | 容量 | 已用 | 可用 |
    |---|---|---|---|
    | 文档（项目与资料） | 100G | 25% | 75G，充足 |
    | 照片 | 200G | 90% | **20G** |
    **备份**
    - 已完成
    """

    func testTableDoesNotSwallowAdjacentProse() {
        let blocks = parseMarkdownBlocks(report.replacingOccurrences(of: "\n", with: "\r\n"))
        guard blocks.count == 4, case .paragraph(let before) = blocks[0].kind,
              case .table(let table) = blocks[1].kind,
              case .paragraph(let after) = blocks[2].kind, case .bullet = blocks[3].kind else {
            return XCTFail("Expected introduction, table, closing text and list")
        }
        XCTAssertEqual(before.first?.text, "存储概览")
        XCTAssertEqual(after.first?.text, "备份")
        XCTAssertEqual(table.header, ["目录", "容量", "已用", "可用"])
        XCTAssertEqual(table.rows.count, 2)
        XCTAssertEqual(table.rows.last, ["照片", "200G", "90%", "**20G**"])
    }

    func testAlignmentEmptyCellsAndLiteralPipes() {
        let blocks = parseMarkdownBlocks(#"""
        A | B | C
        :--- | :---: | ---:
        a\|b | `x|y` | 5
        | | [link](https://example.org) ||
        short | row
        End
        """#)
        guard blocks.count == 2, case .table(let table) = blocks[0].kind else {
            return XCTFail("Table without outer pipes not detected")
        }
        XCTAssertEqual(table.alignments, [.leading, .center, .trailing])
        XCTAssertEqual(table.rows, [
            ["a|b", "`x|y`", "5"], ["", "[link](https://example.org)", ""], ["short", "row", ""]
        ])
    }

    func testFencesAndInvalidTablesStayLiteral() {
        for source in ["A | B\n---", "A | B\n---|---|---", "A | B\n---|value", "A | B\n---|:",
                       "A | B\n---|", "```\n\(report)\n```", "Intro\n~~~md\n\(report)\n~~~"] {
            for block in parseMarkdownBlocks(source) {
                if case .table = block.kind { XCTFail("Unexpected table: \(source)") }
            }
        }
    }

    func testTableWhileReplyIsGrowing() {
        let header = "| A | B |\n|---|---|"
        for source in [header, header + "\n| One |", header + "\n| One | Two |"] {
            guard case .table(let table)? = parseMarkdownBlocks(source).first?.kind else {
                return XCTFail("Missing partial table")
            }
            XCTAssertTrue(table.rows.allSatisfy { $0.count == 2 })
        }
        let blocks = parseMarkdownBlocks(header + "\n| One | Two |\n" + header + "\n## Notes")
        XCTAssertEqual(blocks.count, 3)
    }

    @MainActor
    func testFirstLayoutIncludesTableAndFitsChatWidth() {
        let wide = "| A | B | C | D | E |\n|---|---|---|---|---|\n|" +
            String(repeating: "long text and more words |", count: 5)
        for width: CGFloat in [335, 390, 627] {
            for size in [DynamicTypeSize.large, .accessibility5] {
                for source in [report, wide] {
                    let view = MarkdownView(source).dynamicTypeSize(size)
                        .transaction { $0.disablesAnimations = true }
                    let host = UIHostingController(rootView: view)
                    let fit = host.sizeThatFits(in: CGSize(width: width, height: 3000))
                    XCTAssertLessThanOrEqual(fit.width, width + 1)
                    XCTAssertGreaterThan(fit.height, 60)
                }
            }
        }
    }
}
