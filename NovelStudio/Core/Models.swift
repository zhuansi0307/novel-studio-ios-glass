import Foundation

struct NamedOption: Identifiable, Hashable {
    let id: String
    let name: String

    init(id: String, name: String) {
        self.id = id
        self.name = name
    }

    init(json j: JSON) {
        id = j["id"].str
        name = j["name"].string ?? j["id"].str
    }
}

struct StudioCommand: Identifiable, Hashable {
    var id: String { label + "|" + text }
    let label: String
    let text: String
}

struct StudioSystem: Identifiable, Hashable {
    let id: String
    let name: String
    let short: String
    let commands: [StudioCommand]
    let ready: Bool
    /// 工作区在服务器上的绝对路径（AI 回复里的绝对路径要按它换成相对路径）。
    var dir: String = ""

    static let fallback: [StudioSystem] = [
        StudioSystem(id: "webnovel", name: "原创 · webnovel", short: "原创", commands: [], ready: true),
        StudioSystem(id: "ohstory", name: "二创 · oh-story", short: "二创", commands: [], ready: true),
    ]
}

struct TaskField: Identifiable, Hashable {
    var id: String { key }
    let key: String
    let type: String
    let label: String
}

struct TaskDef: Identifiable, Hashable {
    let id: String
    let label: String
    let desc: String
    let fields: [TaskField]
    let writer: Bool
}

struct Bootstrap {
    var seq: Int
    var epoch: String
    var models: [NamedOption]
    var efforts: [NamedOption]
    var systems: [StudioSystem]
    var tasks: [String: [TaskDef]]
    var longContext: Int
    var chats: [ChatMeta]
    /// Antigravity CLI 可选模型。
    var agyModels: [NamedOption]
    /// Claude 账号（订阅或 Anthropic 兼容接口）。
    var accounts: [NamedOption]
    var defaultAccount: String
    /// 正文写手后端。
    var writers: [NamedOption]
    /// 各工作区新聊天 / 新任务默认的主任务引擎和写手。
    var workspaceMains: [String: MainEngine]
    var workspaceWriters: [String: WriterConfig]
    var geminiModels: [NamedOption]
    var geminiThinking: [NamedOption]

    init(json j: JSON) {
        seq = j["seq"].int ?? 0
        epoch = j["pollEpoch"].str
        models = j["models"].array.map(NamedOption.init(json:))
        efforts = j["efforts"].array.map(NamedOption.init(json:))
        longContext = j["longContext"].int ?? 150_000
        let order = ["webnovel", "ohstory"]
        systems = j["systems"].object.map { key, s in
            StudioSystem(
                id: key,
                name: s["name"].string ?? key,
                short: s["short"].string ?? key,
                commands: s["commands"].array.map { StudioCommand(label: $0["label"].str, text: $0["text"].str) },
                ready: s["ready"].bool,
                dir: s["dir"].str
            )
        }.sorted { a, b in
            let ra = order.firstIndex(of: a.id) ?? 99
            let rb = order.firstIndex(of: b.id) ?? 99
            return ra != rb ? ra < rb : a.id < b.id
        }
        var tasks: [String: [TaskDef]] = [:]
        for (key, list) in j["tasks"].object {
            tasks[key] = list.array.map { t in
                TaskDef(
                    id: t["id"].str,
                    label: t["label"].str,
                    desc: t["desc"].str,
                    fields: t["fields"].array.map { TaskField(key: $0["key"].str, type: $0["type"].str, label: $0["label"].str) },
                    writer: t["writer"].bool
                )
            }
        }
        self.tasks = tasks
        chats = j["chats"].array.map(ChatMeta.init(json:))
        agyModels = j["agyModels"].array.map(NamedOption.init(json:)).filter { !$0.id.isEmpty }
        accounts = j["accounts"].array.map(NamedOption.init(json:)).filter { !$0.id.isEmpty }
        defaultAccount = j["defaultAccount"].str
        writers = j["writers"].array.map(NamedOption.init(json:))
        workspaceMains = j["workspaceMains"].object.mapValues(MainEngine.init(json:))
        workspaceWriters = j["workspaceWriters"].object.mapValues(WriterConfig.init(json:))
        geminiModels = j["geminiModels"].array.map(NamedOption.init(json:))
        geminiThinking = j["geminiThinking"].array.filter { !$0["disabled"].bool }.map(NamedOption.init(json:))
    }
}

enum WriterPhase {
    static let labels: [String: String] = [
        "preparing": "准备稿件", "connecting": "连接写手网页", "calling": "等待写手回复",
        "sent": "已发送，等待网页回应", "generating": "已收到正文片段", "retrying": "写手出错，正在重试",
        "checking": "已收到，检查正文", "ready": "书稿版本已保存", "saved": "正文已保存",
        "returned": "写手调用已结束", "failed": "写手未完成",
    ]

    static func label(_ phase: String?) -> String? {
        guard let phase, !phase.isEmpty else { return nil }
        return labels[phase] ?? phase
    }
}

struct ChatMeta: Identifiable, Hashable {
    let id: String
    var title: String
    var system: String
    var book: String
    var model: String
    var effort: String
    var mode: String
    var engine: String
    var mainModel: String
    var taskType: String?
    var taskLabel: String?
    var updated: Double
    var created: Double
    var running: Bool
    var queued: Bool
    var ctx: Int
    var pinned: Bool
    var writerPhase: String?
    var account: String
    var writer: WriterConfig

    init(json j: JSON) {
        id = j["id"].str
        title = j["title"].string ?? "新聊天"
        system = j["system"].string ?? "webnovel"
        book = j["book"].str
        model = j["model"].str
        effort = j["effort"].str
        mode = j["mode"].string ?? "work"
        engine = j["main"]["engine"].string ?? "claude"
        mainModel = j["main"]["model"].str
        let task = j["task"]
        taskType = task.isNull ? nil : (task["type"].string ?? "task")
        taskLabel = task["label"].string
        updated = j["updated"].double ?? 0
        created = j["created"].double ?? 0
        running = j["running"].bool
        queued = j["queued"].bool
        ctx = j["ctx"].int ?? 0
        pinned = j["pinned"].bool
        writerPhase = j["writerProgress"]["phase"].string
        account = j["account"].str
        writer = WriterConfig(json: j["writer"])
    }

    var isDiscussion: Bool { mode == "discussion" }
    var isTask: Bool { taskType != nil }
    var updatedDate: Date { Date(timeIntervalSince1970: updated / 1000) }
    var bookName: String { book.split(separator: "/").last.map(String.init) ?? book }

    /// 与服务器同样的字段名，缓存落盘后还能用 init(json:) 读回来。
    var dict: [String: Any] {
        var d: [String: Any] = [
            "id": id, "title": title, "system": system, "book": book, "model": model, "effort": effort,
            "mode": mode, "main": ["engine": engine, "model": mainModel] as [String: Any],
            "updated": updated, "created": created, "running": running, "queued": queued,
            "ctx": ctx, "pinned": pinned, "account": account, "writer": writer.dict,
        ]
        if let taskType {
            var t: [String: Any] = ["type": taskType]
            if let taskLabel { t["label"] = taskLabel }
            d["task"] = t
        } else {
            d["task"] = NSNull()
        }
        if let writerPhase { d["writerProgress"] = ["phase": writerPhase] }
        return d
    }
}

struct ChatMessage: Identifiable, Hashable {
    let id: String
    var role: String
    var text: String
    var activity: [String]
    var status: String
    var ts: Double
    var finished: Double?
    var model: String
    var error: String?
    var writerPhase: String?
    var writerName: String?
    var cost: Double?
    var discussion: Bool
    var compact: Bool
    var requestId: String?
    var engine: String
    var account: String?
    var pending = false

    init(json j: JSON) {
        id = j["id"].str
        role = j["role"].string ?? "system"
        text = j["text"].str
        activity = j["activity"].array.compactMap(\.string)
        status = j["status"].str
        ts = j["ts"].double ?? 0
        finished = j["finished"].double
        model = j["model"].str
        error = j["error"].string
        writerPhase = j["writer"]["phase"].string
        writerName = j["writerName"].string
        cost = j["cost"].double
        discussion = j["discussion"].bool
        compact = j["compact"].bool
        requestId = j["requestId"].string
        engine = j["engine"].string ?? "claude"
        account = j["account"].string
    }

    init(localUser text: String, requestId: String) {
        id = "local-" + requestId
        role = "user"
        self.text = text
        activity = []
        status = ""
        ts = Date().timeIntervalSince1970 * 1000
        model = ""
        discussion = false
        compact = false
        self.requestId = requestId
        engine = ""
        pending = true
    }

    var isRunning: Bool { status == "running" }
    var date: Date { Date(timeIntervalSince1970: ts / 1000) }

    /// 列表里的身份：自己发的消息用 requestId，这样「发送中」的本地气泡和服务器回来的同一条不会闪一下。
    var stableId: String {
        if role == "user", let requestId, !requestId.isEmpty { return "r-" + requestId }
        return id
    }

    var dict: [String: Any] {
        var d: [String: Any] = [
            "id": id, "role": role, "text": text, "activity": activity, "status": status, "ts": ts,
            "model": model, "discussion": discussion, "compact": compact, "engine": engine,
        ]
        if let finished { d["finished"] = finished }
        if let error { d["error"] = error }
        if let writerPhase { d["writer"] = ["phase": writerPhase] }
        if let writerName { d["writerName"] = writerName }
        if let cost { d["cost"] = cost }
        if let requestId { d["requestId"] = requestId }
        if let account { d["account"] = account }
        return d
    }
    var finishedDate: Date? { finished.map { Date(timeIntervalSince1970: $0 / 1000) } }

    /// 只留实时活动和列表需要的部分，避免把整章正文常驻内存。
    var trimmed: ChatMessage {
        var copy = self
        if copy.text.count > 400 { copy.text = String(copy.text.suffix(400)) }
        return copy
    }

    /// 回复末尾一句话，用于通知和灵动岛。
    var tailLine: String {
        let lines = text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.allSatisfy { "-*_#|".contains($0) } }
        let last = lines.last.map { $0.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "#", with: "") } ?? ""
        return String(last.trimmingCharacters(in: .whitespaces).prefix(80))
    }
}

struct ChatDetail {
    var meta: ChatMeta
    var messages: [ChatMessage]
    /// 服务器上比 messages 更早、还没载入的消息条数（增量加载只拿最后几十条）。
    var olderCount = 0

    init(json j: JSON) {
        meta = ChatMeta(json: j)
        messages = j["messages"].array.map(ChatMessage.init(json:))
        olderCount = j["olderCount"].int ?? 0
    }

    /// 落盘用：不存「发送中」的本地消息。
    func encoded() -> Data? {
        var d = meta.dict
        d["messages"] = messages.filter { !$0.pending }.map(\.dict)
        d["olderCount"] = olderCount
        return try? JSONSerialization.data(withJSONObject: d)
    }
}

struct Book: Identifiable, Hashable {
    var id: String { system + "|" + rel }
    let system: String
    let rel: String
    let name: String
    let kind: String
    let genre: String
    let chapters: Int
    let words: Int
    let last: Double
    let indexed: Bool

    init(system: String, json j: JSON) {
        self.system = system
        rel = j["rel"].str
        name = j["name"].string ?? j["rel"].str
        kind = j["kind"].string ?? "book"
        genre = j["genre"].str
        chapters = j["chapters"].int ?? 0
        words = j["words"].int ?? 0
        last = j["last"].double ?? 0
        indexed = j["indexed"].bool
    }

    var kindLabel: String {
        switch kind {
        case "short": return "短篇"
        case "ref": return "拆文库"
        default: return system == "ohstory" ? "长篇" : "作品"
        }
    }

    var lastDate: Date { Date(timeIntervalSince1970: last / 1000) }
}

struct Chapter: Identifiable, Hashable {
    var id: String { "\(n ?? -1)|\(name)" }
    let n: Int?
    let name: String
    let path: String
    let words: Int
    /// 正文文件的修改时间（毫秒），用来判断本机缓存是不是最新。
    let mtime: Double
    /// 这一章正文的写手、写手记录（起草 / 修改 / 润色每次一条）、修改与润色版本数。
    let writer: WriterInfo?
    let records: [ChapterRecord]
    let versionCount: Int

    init(json j: JSON) {
        n = j["n"].int
        name = j["name"].str
        path = j["path"].str
        words = j["words"].int ?? 0
        mtime = j["mtime"].double ?? 0
        writer = WriterInfo(json: j["writer"])
        records = j["records"].array.map(ChapterRecord.init(json:))
        versionCount = j["versionCount"].int ?? 0
    }

    static func stripExt(_ name: String) -> String {
        var t = name
        for ext in [".md", ".txt"] where t.lowercased().hasSuffix(ext) { t.removeLast(ext.count) }
        return t
    }

    var readable: Bool { !path.isEmpty }

    var displayTitle: String {
        var t = name
        for ext in [".md", ".txt"] where t.hasSuffix(ext) { t.removeLast(ext.count) }
        return t
    }
}

struct FileEntry: Identifiable, Hashable {
    var id: String { name }
    let name: String
    let dir: Bool
    let size: Int
    let mtime: Double
    let text: Bool

    init(json j: JSON) {
        name = j["name"].str
        dir = j["dir"].bool
        size = j["size"].int ?? 0
        mtime = j["mtime"].double ?? 0
        text = j["text"].bool
    }
}

struct FileContent {
    let path: String
    let text: String
    let mtime: Double
    let words: Int
    /// 修改记录条数（正文章节是书稿版本，其他文件是手工修改记录）。
    let historyCount: Int
    let isChapter: Bool
    let book: String

    init(json j: JSON) {
        path = j["path"].str
        text = j["text"].str
        mtime = j["mtime"].double ?? 0
        words = j["words"].int ?? 0
        historyCount = j["historyCount"].int ?? 0
        isChapter = j["isChapter"].bool
        book = j["book"].str
    }
}

struct TaskProgress: Hashable {
    let kind: String
    let done: Int
    let total: Int
    let stagesDone: Int
    let note: String
    let indexed: Bool
    let name: String

    init(json j: JSON) {
        kind = j["kind"].str
        done = j["done"].int ?? 0
        total = j["total"].int ?? 0
        stagesDone = j["stagesDone"].int ?? 0
        note = j["note"].str
        indexed = j["indexed"].bool
        name = j["name"].str
    }
}

struct TaskItem: Identifiable, Hashable {
    var id: String { meta.id }
    let meta: ChatMeta
    let status: String
    let position: Int
    let step: String
    let steps: Int
    let started: Double
    let finished: Double
    let progress: TaskProgress?

    init(json j: JSON) {
        meta = ChatMeta(json: j)
        status = j["status"].string ?? "done"
        position = j["position"].int ?? 0
        step = j["step"].str
        steps = j["steps"].int ?? 0
        started = j["started"].double ?? 0
        finished = j["finished"].double ?? 0
        progress = j["progress"].isNull ? nil : TaskProgress(json: j["progress"])
    }
}

enum Fmt {
    static func words(_ n: Int) -> String {
        n >= 10_000 ? String(format: "%.1f 万字", Double(n) / 10_000) : "\(n) 字"
    }

    static func bytes(_ n: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(n), countStyle: .file)
    }

    static func date(_ ms: Double) -> Date {
        Date(timeIntervalSince1970: ms / 1000)
    }

    static func joinPath(_ base: String, _ name: String) -> String {
        base.isEmpty ? name : base + "/" + name
    }

    /// 与服务器一致：汉字数 + 英文/数字词数。
    static func countWords(_ s: String) -> Int {
        var count = 0
        var inWord = false
        for scalar in s.unicodeScalars {
            if scalar.value >= 0x4E00 && scalar.value <= 0x9FFF {
                count += 1
                inWord = false
            } else if scalar.isASCII && (CharacterSet.alphanumerics.contains(scalar)) {
                if !inWord { count += 1 }
                inWord = true
            } else {
                inWord = false
            }
        }
        return count
    }
}
