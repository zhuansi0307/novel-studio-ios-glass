import SwiftUI

/// 轻量 Markdown：标题、列表、引用、代码块、分割线、表格，行内样式交给 AttributedString。
struct MarkdownBlock: Identifiable, Hashable {
    enum Kind: Hashable {
        case heading(Int)
        case paragraph
        case bullet(Int)
        case ordered(String, Int)
        case quote
        case code
        case rule
        case table([[String]])
    }

    let id: Int
    let kind: Kind
    let text: String

    static func inline(_ s: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: s, options: options)) ?? AttributedString(s)
    }

    static func parse(_ source: String) -> [MarkdownBlock] {
        var blocks: [MarkdownBlock] = []
        var paragraph: [String] = []
        var quote: [String] = []
        var table: [[String]] = []
        var code: [String]?

        func add(_ kind: Kind, _ text: String) {
            blocks.append(MarkdownBlock(id: blocks.count, kind: kind, text: text))
        }
        func flush() {
            if !paragraph.isEmpty { add(.paragraph, paragraph.joined(separator: "\n")); paragraph = [] }
            if !quote.isEmpty { add(.quote, quote.joined(separator: "\n")); quote = [] }
            if !table.isEmpty { add(.table(table), ""); table = [] }
        }

        for raw in source.components(separatedBy: "\n") {
            let line = raw.hasSuffix("\r") ? String(raw.dropLast()) : raw
            let t = line.trimmingCharacters(in: .whitespaces)
            if var lines = code {
                if t.hasPrefix("```") {
                    add(.code, lines.joined(separator: "\n"))
                    code = nil
                } else {
                    lines.append(line)
                    code = lines
                }
                continue
            }
            if t.hasPrefix("```") { flush(); code = []; continue }
            if t.isEmpty { flush(); continue }
            if t.hasPrefix("|") && t.count > 1 {
                if !paragraph.isEmpty || !quote.isEmpty {
                    let keep = table
                    table = []
                    flush()
                    table = keep
                }
                let cells = row(t)
                if !cells.allSatisfy(isSeparator) { table.append(cells) }
                continue
            }
            if !table.isEmpty { flush() }
            if let h = heading(t) { flush(); add(.heading(h.level), h.text); continue }
            if isRule(t) { flush(); add(.rule, ""); continue }
            if t.hasPrefix(">") {
                if !paragraph.isEmpty { add(.paragraph, paragraph.joined(separator: "\n")); paragraph = [] }
                quote.append(String(t.dropFirst()).trimmingCharacters(in: .whitespaces))
                continue
            }
            if let b = bullet(line) { flush(); add(.bullet(b.level), b.text); continue }
            if let o = ordered(line) { flush(); add(.ordered(o.marker, o.level), o.text); continue }
            if !quote.isEmpty { flush() }
            paragraph.append(line)
        }
        if let lines = code { add(.code, lines.joined(separator: "\n")) }
        flush()
        return blocks
    }

    private static func heading(_ t: String) -> (level: Int, text: String)? {
        var level = 0
        for ch in t {
            if ch == "#" { level += 1 } else { break }
        }
        guard level > 0, level <= 6 else { return nil }
        let rest = t.dropFirst(level)
        guard rest.first == " " else { return nil }
        return (level, rest.trimmingCharacters(in: .whitespaces))
    }

    private static func isRule(_ t: String) -> Bool {
        let s = t.replacingOccurrences(of: " ", with: "")
        guard s.count >= 3, let first = s.first, "-*_".contains(first) else { return false }
        return s.allSatisfy { $0 == first }
    }

    private static func indentLevel(_ line: String) -> (Int, Substring) {
        let indent = line.prefix { $0 == " " || $0 == "\t" }.count
        return (min(indent / 2, 4), line.dropFirst(indent))
    }

    private static func bullet(_ line: String) -> (level: Int, text: String)? {
        let (level, t) = indentLevel(line)
        guard let first = t.first, "-*+•".contains(first) else { return nil }
        let rest = t.dropFirst()
        guard rest.first == " " else { return nil }
        return (level, rest.trimmingCharacters(in: .whitespaces))
    }

    private static func ordered(_ line: String) -> (marker: String, level: Int, text: String)? {
        let (level, t) = indentLevel(line)
        let digits = t.prefix { $0.isASCII && $0.isNumber }
        guard !digits.isEmpty, digits.count <= 3 else { return nil }
        let after = t.dropFirst(digits.count)
        guard let p = after.first else { return nil }
        let rest = after.dropFirst()
        if p == "、" {
            // 1、xxx
        } else if (p == "." || p == ")") && rest.first == " " {
            // 1. xxx
        } else {
            return nil
        }
        return (String(digits) + ".", level, rest.trimmingCharacters(in: .whitespaces))
    }

    private static func row(_ t: String) -> [String] {
        var s = Substring(t)
        if s.hasPrefix("|") { s = s.dropFirst() }
        if s.hasSuffix("|") { s = s.dropLast() }
        return s.split(separator: "|", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private static func isSeparator(_ cell: String) -> Bool {
        !cell.isEmpty && cell.allSatisfy { $0 == "-" || $0 == ":" }
    }
}

struct MarkdownView: View {
    let text: String
    var baseFont: Font = .body

    var body: some View {
        let blocks = MarkdownBlock.parse(text)
        VStack(alignment: .leading, spacing: 10) {
            ForEach(blocks) { block in
                blockView(block)
            }
        }
        .textSelection(.enabled)
    }

    @ViewBuilder
    private func blockView(_ b: MarkdownBlock) -> some View {
        switch b.kind {
        case .heading(let level):
            Text(MarkdownBlock.inline(b.text))
                .font(level <= 1 ? .title2.bold() : (level == 2 ? .title3.bold() : .headline))
                .padding(.top, 4)
        case .paragraph:
            Text(MarkdownBlock.inline(b.text))
                .font(baseFont)
                .lineSpacing(5)
                .fixedSize(horizontal: false, vertical: true)
        case .bullet(let level):
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("•").foregroundStyle(.secondary)
                Text(MarkdownBlock.inline(b.text)).font(baseFont).lineSpacing(4)
            }
            .padding(.leading, CGFloat(level) * 16)
        case .ordered(let marker, let level):
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(marker).monospacedDigit().foregroundStyle(.secondary)
                Text(MarkdownBlock.inline(b.text)).font(baseFont).lineSpacing(4)
            }
            .padding(.leading, CGFloat(level) * 16)
        case .quote:
            HStack(alignment: .top, spacing: 10) {
                RoundedRectangle(cornerRadius: 2).fill(.tint).frame(width: 3)
                Text(MarkdownBlock.inline(b.text)).font(baseFont).foregroundStyle(.secondary).lineSpacing(4)
            }
            .fixedSize(horizontal: false, vertical: true)
        case .code:
            ScrollView(.horizontal, showsIndicators: false) {
                Text(b.text)
                    .font(.callout.monospaced())
                    .padding(12)
            }
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        case .rule:
            Divider().padding(.vertical, 4)
        case .table(let rows):
            ScrollView(.horizontal, showsIndicators: false) {
                Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 8) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { index, cells in
                        GridRow {
                            ForEach(Array(cells.enumerated()), id: \.offset) { _, cell in
                                Text(MarkdownBlock.inline(cell))
                                    .font(index == 0 ? .subheadline.bold() : .subheadline)
                                    .frame(maxWidth: 280, alignment: .leading)
                            }
                        }
                        if index == 0 && rows.count > 1 { Divider() }
                    }
                }
                .padding(12)
            }
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }
}
