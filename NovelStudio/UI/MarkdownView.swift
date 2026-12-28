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
    /// 解析时就把行内样式算好，渲染时不再重复解析。
    let styled: AttributedString

    static func inline(_ s: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: FileLinks.rewrite(s), options: options)) ?? AttributedString(s)
    }

    static func parse(_ source: String) -> [MarkdownBlock] {
        var blocks: [MarkdownBlock] = []
        var paragraph: [String] = []
        var quote: [String] = []
        var table: [[String]] = []
        var code: [String]?

        func add(_ kind: Kind, _ text: String) {
            let styled: AttributedString
            switch kind {
            case .code, .rule, .table: styled = AttributedString()
            default: styled = MarkdownBlock.inline(text)
            }
            blocks.append(MarkdownBlock(id: blocks.count, kind: kind, text: text, styled: styled))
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

/// AI 回复里的文件路径变成可点的链接（studio-file:路径），点了在聊天里打开那个文件或文件夹。
/// 识别规则照网页版：`代码` 里像路径的、[文字](路径) 里不是网址的。
enum FileLinks {
    static let scheme = "studio-file"

    private static let codeRE = try! NSRegularExpression(pattern: "`([^`\\n]+)`")
    private static let linkRE = try! NSRegularExpression(pattern: "\\[([^\\]\\n]+)\\]\\(([^)\\s]+)\\)")
    private static let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789/._-~")
    private static let bookFolders = ["正文", "大纲", "支线", "约束", "设定集", "设定", "审查报告", "参考原文", "追踪", "拆文库", "待拆", "长篇", "短篇", "_设定草稿"]

    static func looksLikePath(_ t: String) -> Bool {
        guard t.count > 1, t.rangeOfCharacter(from: .whitespacesAndNewlines) == nil else { return false }
        let lower = t.lowercased()
        if lower.hasPrefix("file://") || t.hasPrefix("~/") || t.hasPrefix("./") || t.hasPrefix("../") { return true }
        if ["/opt/", "/home/", "/root/", "/tmp/", "/var/", "/srv/"].contains(where: { t.hasPrefix($0) }) { return true }
        if t.range(of: #"^\.[\w-]+/"#, options: .regularExpression) != nil { return true }
        if t.hasSuffix("/") && t.count > 1 { return true }
        if bookFolders.contains(where: { t == $0 || t.hasPrefix($0 + "/") }) { return true }
        if t.range(of: #"\.(md|txt|json|jsonl|py|js|db|yaml|yml)$"#, options: [.regularExpression, .caseInsensitive]) != nil {
            return t.contains("/") || t.range(of: #"^[\w.-]+$"#, options: .regularExpression) != nil || t.hasSuffix(".md")
        }
        return false
    }

    static func label(_ path: String) -> String {
        var p = path
        while p.hasSuffix("/") { p.removeLast() }
        var last = p.split(separator: "/").last.map(String.init) ?? p
        for ext in [".md", ".txt"] where last.lowercased().hasSuffix(ext) { last.removeLast(ext.count) }
        return last.isEmpty ? path : last
    }

    static func url(_ path: String) -> String {
        scheme + ":" + (path.addingPercentEncoding(withAllowedCharacters: allowed) ?? path)
    }

    /// 从 studio-file: 链接取回原路径。
    static func path(from url: URL) -> String? {
        guard url.scheme == scheme else { return nil }
        let raw = url.absoluteString.dropFirst(scheme.count + 1)
        return String(raw).removingPercentEncoding
    }

    private static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "[", with: "［").replacingOccurrences(of: "]", with: "］")
    }

    static func rewrite(_ s: String) -> String {
        guard s.contains("`") || s.contains("](") else { return s }
        var out = replace(linkRE, in: s) { g in
            let target = g[2]
            let lower = target.lowercased()
            if lower.hasPrefix("http://") || lower.hasPrefix("https://") || lower.hasPrefix("mailto:") { return nil }
            if target.hasPrefix("~") { return nil }
            return "[\(escape(g[1]))](\(url(target)))"
        }
        out = replace(codeRE, in: out) { g in
            let code = g[1]
            guard looksLikePath(code), !code.hasPrefix("~"), code.contains("/") || code.hasSuffix(".md") || code.hasSuffix(".txt") else { return nil }
            return "[\(escape(label(code)))](\(url(code)))"
        }
        return out
    }

    private static func replace(_ re: NSRegularExpression, in s: String, _ transform: ([String]) -> String?) -> String {
        let ns = s as NSString
        let matches = re.matches(in: s, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return s }
        let out = NSMutableString(string: s)
        for m in matches.reversed() {
            var groups: [String] = []
            for i in 0..<m.numberOfRanges {
                let r = m.range(at: i)
                groups.append(r.location == NSNotFound ? "" : ns.substring(with: r))
            }
            if let rep = transform(groups) { out.replaceCharacters(in: m.range, with: rep) }
        }
        return out as String
    }
}

/// 解析结果缓存：同一段文字只解析一次。聊天里 AI 每秒推一次新内容，只有正在写的那条会重新解析。
final class MarkdownCache: @unchecked Sendable {
    static let shared = MarkdownCache()
    private final class Box {
        let blocks: [MarkdownBlock]
        init(_ blocks: [MarkdownBlock]) { self.blocks = blocks }
    }
    private let cache = NSCache<NSString, Box>()

    init() { cache.countLimit = 400 }

    func blocks(_ text: String) -> [MarkdownBlock] {
        let key = text as NSString
        if let hit = cache.object(forKey: key) { return hit.blocks }
        let blocks = MarkdownBlock.parse(text)
        cache.setObject(Box(blocks), forKey: key)
        return blocks
    }
}

struct MarkdownView: View, Equatable {
    let text: String
    var baseFont: Font = .body

    static func == (a: MarkdownView, b: MarkdownView) -> Bool { a.text == b.text && a.baseFont == b.baseFont }

    var body: some View {
        let blocks = MarkdownCache.shared.blocks(text)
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
            Text(b.styled)
                .font(level <= 1 ? .title2.bold() : (level == 2 ? .title3.bold() : .headline))
                .padding(.top, 4)
        case .paragraph:
            Text(b.styled)
                .font(baseFont)
                .lineSpacing(5)
                .fixedSize(horizontal: false, vertical: true)
        case .bullet(let level):
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("•").foregroundStyle(.secondary)
                Text(b.styled).font(baseFont).lineSpacing(4)
            }
            .padding(.leading, CGFloat(level) * 16)
        case .ordered(let marker, let level):
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(marker).monospacedDigit().foregroundStyle(.secondary)
                Text(b.styled).font(baseFont).lineSpacing(4)
            }
            .padding(.leading, CGFloat(level) * 16)
        case .quote:
            HStack(alignment: .top, spacing: 10) {
                RoundedRectangle(cornerRadius: 2).fill(.tint).frame(width: 3)
                Text(b.styled).font(baseFont).foregroundStyle(.secondary).lineSpacing(4)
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
