import SwiftUI

// MARK: - 章节的写手记录

/// 这一章正文是谁写的（回执里的写手、模型、思考等级）。
struct WriterInfo: Hashable {
    let who: String
    let model: String
    let thinking: String

    init?(json j: JSON) {
        guard !j.isNull, !j["who"].str.isEmpty || !j["model"].str.isEmpty else { return nil }
        who = j["who"].str
        model = j["model"].str
        thinking = j["thinking"].str
    }

    var text: String {
        [who, model, thinking.isEmpty ? "" : "思考" + thinking].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

struct RecordFile: Hashable, Identifiable {
    var id: String { path }
    let path: String
    let name: String
    let size: Int
    let text: Bool

    init(json j: JSON) {
        path = j["path"].str
        name = j["name"].str
        size = j["size"].int ?? 0
        text = j["text"].bool
    }
}

/// 一次写手运行（起草、修改、润色）留下的记录。
struct ChapterRecord: Hashable, Identifiable {
    var id: String { dir }
    let label: String
    let dir: String
    let status: String
    let submission: String
    let writer: WriterInfo?
    let files: [RecordFile]

    init(json j: JSON) {
        label = j["label"].str
        dir = j["dir"].str
        status = j["status"].str
        submission = j["submission"].str
        writer = WriterInfo(json: j["writer"])
        files = j["files"].array.map(RecordFile.init(json:))
    }

    var statusLabel: String {
        if submission == "not_sent" { return "未发出" }
        return ["completed": "已收稿", "partial": "部分完成", "failed": "调用失败", "blocked": "已暂停", "prepared": "准备中"][status] ?? ""
    }

    private static let names: [(String, String)] = [
        ("writer_prompt.md", ""), ("参考原文.md", "参考原文"),
        ("gemini/message.txt", "发给 Gemini 的提示词"), ("gemini/task_package.txt", "发给 Gemini 的任务包（附细纲、角色、设定原文）"),
        ("gemini/reference_text.txt", "发给 Gemini 的参考原文"), ("gemini/current_chapter.txt", "发给 Gemini 的现有正文（改章时）"),
        ("gemini_raw.md", "Gemini 原始回复"), ("gemini_交付摘要.md", "交付摘要（情节点、新增申报）"),
        ("gemini_回执.json", "Gemini 回执（用的模型、思考等级）"), ("writer_task.json", "本次使用的材料"),
        ("writer_raw_output.md", "写手原始输出"), ("deslop_prompt.md", "深度去 AI 味提示词"),
        ("deslop_raw_output.md", "深度去 AI 味原始输出"), ("deslop_review.md", "深度去 AI 味复扫"), ("receipt.json", "执笔回执"),
    ]

    /// 按网页版的顺序和名字列出能看的文件。
    var labeledFiles: [(file: RecordFile, label: String)] {
        let order = Self.names.map(\.0)
        let received = ["completed", "partial"].contains(status)
        let sent = received || ["submitted", "received"].contains(submission)
        let hasPrompt = files.contains { $0.name == "writer_prompt.md" }
        let known = files.filter { order.contains($0.name) }
            .sorted { (order.firstIndex(of: $0.name) ?? 0) < (order.firstIndex(of: $1.name) ?? 0) }
            .map { f -> (file: RecordFile, label: String) in
                if f.name == "writer_prompt.md" { return (f, sent ? "完整发稿提示词" : "本次准备的提示词") }
                return (f, Self.names.first { $0.0 == f.name }?.1 ?? f.name)
            }
        let rest = files.filter { f in
            !order.contains(f.name) && f.text && !f.name.hasPrefix("snapshots/") && !(hasPrompt && f.name == "prompt.md")
        }.map { f -> (file: RecordFile, label: String) in (f, f.name == "prompt.md" ? "任务包（交给写手的提示词）" : f.name) }
        return known + rest
    }
}

// MARK: - 书稿版本（润色稿 / 手工修改）

struct VersionSummary: Hashable, Identifiable {
    let id: String
    let kind: String
    let chapter: String
    let created: Double
    let decision: String
    let model: String
    let note: String
    let request: String
    let referenceIncluded: Bool?
    let referenceChars: Int
    let beforeWords: Int?
    let afterWords: Int?
    let deepAvailable: Bool
    let deepStatus: String
    let deepMessage: String

    init(json j: JSON) {
        id = j["id"].str
        kind = j["kind"].str == "manual" ? "manual" : "polish"
        chapter = j["chapter"].str
        created = j["created"].double ?? 0
        decision = j["decision"].str
        model = j["model"].str
        note = j["note"].str
        request = j["request"].str
        referenceIncluded = j["reference_included"].isNull ? nil : j["reference_included"].bool
        referenceChars = j["reference_chars"].int ?? 0
        beforeWords = j["stats"]["beforeWords"].int
        afterWords = j["stats"]["afterWords"].int
        deepAvailable = j["deep_deslop"]["available"].bool
        deepStatus = j["deep_deslop"]["status"].str
        deepMessage = j["deep_deslop"]["message"].str
    }

    var isManual: Bool { kind == "manual" }
    var chapterTitle: String { Chapter.stripExt(chapter) }
    var createdDate: Date { Date(timeIntervalSince1970: created / 1000) }

    /// 这份记录里有哪几稿（顺序固定）。
    var variants: [(key: String, label: String)] {
        var list: [(key: String, label: String)] = isManual
            ? [("before", "修改前"), ("after", "修改后")]
            : [("before", "原稿"), ("after", deepAvailable ? "常规润色稿" : "润色稿")]
        if deepAvailable { list.append(("deep", "深度去 AI 味稿")) }
        return list
    }

    func variantLabel(_ key: String) -> String { variants.first { $0.key == key }?.label ?? key }

    var stateLabel: String {
        if isManual { return ["before": "已恢复修改前", "after": "已保存修改"][decision] ?? "手工记录" }
        return ["after": "已采用润色稿", "before": "保留原稿", "deep": "已采用深度稿"][decision] ?? "待选择"
    }

    var meta: String {
        var parts: [String] = []
        if isManual {
            if !note.isEmpty { parts.append("备注：" + note) }
        } else {
            if !model.isEmpty { parts.append(model) }
            if referenceIncluded == true { parts.append("含参考原文") }
            if deepAvailable { parts.append("3 版") }
        }
        if let b = beforeWords, let a = afterWords {
            let d = a - b
            parts.append("\(d >= 0 ? "+" : "")\(d) 字")
        }
        parts.append(createdDate.formatted(date: .abbreviated, time: .shortened))
        return parts.joined(separator: " · ")
    }
}

struct VersionDetail {
    let summary: VersionSummary
    let before: String
    let after: String
    let deep: String?
    let current: String?

    init(json j: JSON) {
        summary = VersionSummary(json: j)
        before = j["before"].str
        after = j["after"].str
        deep = j["deep"].string
        current = j["current"].string
    }

    func text(_ variant: String) -> String {
        switch variant {
        case "before": return before
        case "deep": return deep ?? ""
        case "current": return current ?? ""
        default: return after
        }
    }
}

// MARK: - 参考原文

struct RefFile: Hashable, Identifiable {
    var id: String { path }
    let name: String
    let path: String
    let chars: Int

    init(json j: JSON) {
        name = j["name"].str
        path = j["path"].str
        chars = j["chars"].int ?? 0
    }
}

struct RefsInfo {
    let files: [RefFile]
    let limit: Int
    let tokens: Int?
    let minTokens: Int
    let maxTokens: Int

    init(json j: JSON) {
        files = j["files"].array.map(RefFile.init(json:))
        limit = j["limit"].int ?? 80_000
        tokens = j["budget"]["tokens"].int
        minTokens = j["budget"]["min"].int ?? 10_000
        maxTokens = j["budget"]["max"].int ?? 500_000
    }
}

// MARK: - 对比

/// 逐段对比：先按段落找增删，再在改过的段落里按字标出增删（和网页版的「逐段对比」一样的思路）。
struct DiffRow: Identifiable {
    enum Kind { case same, added, removed, changed }
    let id: Int
    let kind: Kind
    let left: String
    let right: String
    /// changed 行：合在一起的逐字标注（删的红色划线，加的绿色底）。
    let inline: AttributedString?
}

struct DiffResult {
    let rows: [DiffRow]
    let added: Int
    let removed: Int
    var changedCount: Int { rows.filter { $0.kind != .same }.count }
}

enum TextDiff {
    static func paragraphs(_ s: String) -> [String] {
        s.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    static func compare(_ old: String, _ new: String) -> DiffResult {
        let a = paragraphs(old), b = paragraphs(new)
        let diff = b.difference(from: a)
        var removedAt = Set<Int>(), insertedAt = Set<Int>()
        for change in diff {
            switch change {
            case .remove(let offset, _, _): removedAt.insert(offset)
            case .insert(let offset, _, _): insertedAt.insert(offset)
            }
        }
        var rows: [DiffRow] = []
        var i = 0, j = 0, added = 0, removed = 0
        while i < a.count || j < b.count {
            let rm = i < a.count && removedAt.contains(i)
            let ins = j < b.count && insertedAt.contains(j)
            if rm && ins {
                let (styled, plus, minus) = inline(a[i], b[j])
                rows.append(DiffRow(id: rows.count, kind: .changed, left: a[i], right: b[j], inline: styled))
                added += plus; removed += minus
                i += 1; j += 1
            } else if rm {
                rows.append(DiffRow(id: rows.count, kind: .removed, left: a[i], right: "", inline: nil))
                removed += count(a[i]); i += 1
            } else if ins {
                rows.append(DiffRow(id: rows.count, kind: .added, left: "", right: b[j], inline: nil))
                added += count(b[j]); j += 1
            } else if i < a.count && j < b.count {
                rows.append(DiffRow(id: rows.count, kind: .same, left: a[i], right: b[j], inline: nil))
                i += 1; j += 1
            } else {
                break
            }
        }
        return DiffResult(rows: rows, added: added, removed: removed)
    }

    private static func count(_ s: String) -> Int { s.filter { !$0.isWhitespace }.count }

    /// 段内逐字对比。
    private static func inline(_ old: String, _ new: String) -> (AttributedString, Int, Int) {
        let a = Array(old), b = Array(new)
        let diff = b.difference(from: a)
        var removedAt = Set<Int>(), insertedAt = Set<Int>()
        for change in diff {
            switch change {
            case .remove(let offset, _, _): removedAt.insert(offset)
            case .insert(let offset, _, _): insertedAt.insert(offset)
            }
        }
        var out = AttributedString()
        var run = "", runKind = 0  // 0 相同 1 删 2 加
        func flush() {
            guard !run.isEmpty else { return }
            var piece = AttributedString(run)
            if runKind == 1 {
                piece.swiftUI.foregroundColor = Color.red
                piece.swiftUI.strikethroughStyle = Text.LineStyle.single
                piece.swiftUI.backgroundColor = Color.red.opacity(0.12)
            } else if runKind == 2 {
                piece.swiftUI.foregroundColor = Color(red: 0.1, green: 0.55, blue: 0.25)
                piece.swiftUI.backgroundColor = Color.green.opacity(0.18)
            }
            out += piece
            run = ""
        }
        func append(_ c: Character, _ kind: Int) {
            if kind != runKind { flush(); runKind = kind }
            run.append(c)
        }
        var i = 0, j = 0, plus = 0, minus = 0
        while i < a.count || j < b.count {
            if i < a.count && removedAt.contains(i) {
                append(a[i], 1); if !a[i].isWhitespace { minus += 1 }; i += 1
            } else if j < b.count && insertedAt.contains(j) {
                append(b[j], 2); if !b[j].isWhitespace { plus += 1 }; j += 1
            } else if i < a.count && j < b.count {
                append(b[j], 0); i += 1; j += 1
            } else {
                break
            }
        }
        flush()
        return (out, plus, minus)
    }
}
