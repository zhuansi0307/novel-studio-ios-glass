#if DEBUG
import Foundation

/// 仅调试构建：模拟器冒烟测试用的离线演示数据（启动参数 -demo）。
extension StudioStore {
    static var isDemoLaunch: Bool { ProcessInfo.processInfo.arguments.contains("-demo") }

    func loadDemo() {
        demoMode = true
        let now = Date().timeIntervalSince1970 * 1000
        let bootText = """
        {"seq": 1, "pollEpoch": "demo", "longContext": 150000,
         "agyModels": [{"id": "gemini-4-neon-medium", "name": "Gemini 4 Neon (Medium)"}, {"id": "gemini-4-neon-high", "name": "Gemini 4 Neon (High)"},
                       {"id": "claude-opus-5-5-high", "name": "Claude Opus 5.5 (High)"}],
         "accounts": [{"id": "subscription", "name": "Claude 订阅"}], "defaultAccount": "subscription",
         "writers": [{"id": "", "name": "沿用工作区默认"}, {"id": "claude", "name": "Claude Code"}, {"id": "antigravity", "name": "Antigravity CLI"},
                     {"id": "gemini_web", "name": "Google AI Studio 网页"}, {"id": "gemini_browser", "name": "Google AI Studio 网页"}],
         "geminiModels": [{"id": "", "name": "按设置默认"}, {"id": "自动", "name": "自动"}, {"id": "4 Hydrogen", "name": "4 Hydrogen"}, {"id": "4 Neon", "name": "4 Neon"}],
         "geminiThinking": [{"id": "", "name": "按设置默认"}, {"id": "低", "name": "低"}, {"id": "中", "name": "中"}, {"id": "高", "name": "高"}],
         "workspaceMains": {"webnovel": {"engine": "antigravity", "model": "gemini-4-neon-medium"}, "ohstory": {"engine": "claude", "model": ""}},
         "workspaceWriters": {"webnovel": {"backend": "antigravity", "amodel": "gemini-4-neon-medium", "polish": {"backend": "antigravity", "model": "sonnet"}},
                              "ohstory": {"backend": "claude", "polish": {"model": "sonnet"}}},
         "models": [{"id": "opus", "name": "Opus"}, {"id": "sonnet", "name": "Sonnet"}, {"id": "haiku", "name": "Haiku"}],
         "efforts": [{"id": "", "name": "默认"}, {"id": "high", "name": "高"}],
         "systems": {
           "webnovel": {"name": "原创 · webnovel", "short": "原创", "ready": true,
             "commands": [{"label": "写下一章", "text": "/webnovel-write "}, {"label": "规划大纲", "text": "/webnovel-plan "}, {"label": "审查", "text": "/webnovel-review "}, {"label": "查设定", "text": "/webnovel-query "}]},
           "ohstory": {"name": "二创 · oh-story", "short": "二创", "ready": true,
             "commands": [{"label": "写下一章", "text": "/story-long-write 继续写"}, {"label": "去 AI 味", "text": "/story-deslop "}]}
         },
         "tasks": {"webnovel": [{"id": "write", "label": "写章节", "desc": "上下文 → 起草 → 审查 → 提交", "writer": true,
            "fields": [{"key": "book", "type": "book", "label": "作品"}, {"key": "count", "type": "count", "label": "写几章"}, {"key": "note", "type": "note", "label": "这次的要求（可空）"}]}]},
         "chats": [
           {"id": "a1b2c3d4e5f6", "title": "第十二章 雾港夜渡", "system": "webnovel", "book": "雾港纪事", "model": "opus", "effort": "high", "mode": "work",
            "main": {"engine": "claude"}, "task": null, "updated": \(now - 20000), "created": \(now - 900000), "running": true, "queued": false, "ctx": 61000, "pinned": true,
            "writerProgress": {"phase": "generating"}},
           {"id": "b2c3d4e5f6a1", "title": "主角动机再讨论", "system": "webnovel", "book": "雾港纪事", "model": "sonnet", "effort": "", "mode": "discussion",
            "main": {"engine": "antigravity", "model": "gemini-4-neon-medium"}, "task": null, "updated": \(now - 3600000), "created": \(now - 7200000), "running": false, "queued": false, "ctx": 22000, "pinned": false},
           {"id": "c3d4e5f6a1b2", "title": "长安旧梦 · 去 AI 味", "system": "ohstory", "book": "长篇/长安旧梦", "model": "opus", "effort": "", "mode": "work",
            "main": {"engine": "claude"}, "task": null, "updated": \(now - 86400000), "created": \(now - 90000000), "running": false, "queued": false, "ctx": 0, "pinned": false},
           {"id": "d4e5f6a1b2c3", "title": "写章节 · 雾港纪事", "system": "webnovel", "book": "雾港纪事", "model": "opus", "effort": "", "mode": "work",
            "main": {"engine": "claude"}, "task": {"type": "write", "label": "写章节"}, "updated": \(now - 60000), "created": \(now - 60000), "running": false, "queued": true, "ctx": 0, "pinned": false}
         ]}
        """
        let chatText = """
        {"id": "a1b2c3d4e5f6", "title": "第十二章 雾港夜渡", "system": "webnovel", "book": "雾港纪事", "model": "opus", "effort": "high", "mode": "work",
         "main": {"engine": "claude"}, "updated": \(now - 20000), "created": \(now - 900000), "running": true, "queued": false, "ctx": 61000, "pinned": true,
         "messages": [
           {"id": "m1", "role": "user", "text": "/webnovel-write 接着写第十二章，节奏快一点，结尾留钩子。", "ts": \(now - 900000)},
           {"id": "m2", "role": "assistant", "status": "done", "model": "opus", "ts": \(now - 899000), "finished": \(now - 640000),
            "activity": ["📖 读 大纲/第1卷-详细大纲.md", "🔎 搜 雾港", "🤖 派助手：整理上下文", "📝 写 正文/第0012章.md"],
            "text": "## 第十二章已提交\\n\\n本章围绕**夜渡**展开，按大纲完成三个节点：\\n\\n1. 码头对峙，沈砚亮出旧船票\\n2. 雾中追逐，引出灯塔守夜人\\n3. 结尾：船票背面浮现第二个名字\\n\\n| 检查项 | 结果 |\\n|---|---|\\n| 设定一致性 | 通过 |\\n| 时间线 | 通过 |\\n| 字数 | 4,212 |\\n\\n> 下一章建议从守夜人的视角切入。"},
           {"id": "m3", "role": "system", "text": "模型换成 Opus，思考强度「高」", "ts": \(now - 300000)},
           {"id": "m4", "role": "user", "text": "很好，继续写第十三章。", "ts": \(now - 200000)},
           {"id": "m5", "role": "assistant", "status": "running", "model": "opus", "ts": \(now - 190000),
            "activity": ["📖 读 正文/第0012章.md", "🧩 用技能 webnovel-write", "💻 执笔脚本：起草第十三章"],
            "writer": {"phase": "generating"}, "writerName": "Google AI Studio 网页", "text": ""}
         ]}
        """
        guard let boot = try? JSON.parse(Data(bootText.utf8)), let chat = try? JSON.parse(Data(chatText.utf8)) else {
            toast = "演示数据解析失败"
            return
        }
        let b = Bootstrap(json: boot)
        bootstrap = b
        chats = b.chats.sorted { $0.updated > $1.updated }
        let detail = ChatDetail(json: chat)
        details[detail.meta.id] = detail
        if let last = detail.messages.last(where: { $0.role == "assistant" }) {
            lastAssistant[detail.meta.id] = last.trimmed
        }
        connection = .online
        bootstrapFresh = true
        lastSync = Date()
        isLoggedIn = true
        syncAllActivities()
        if ProcessInfo.processInfo.arguments.contains("-demoChat") {
            chatsPath = [.chat(detail.meta.id)]
        }
        if ProcessInfo.processInfo.arguments.contains("-demoNewChat") {
            presentNewChat(NewChatPreset(system: "webnovel"))
        }
        seedDemoLibrary(now: now)
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-demoLibrary") {
            selectedTab = .library
        }
        if args.contains("-demoBook"), let book = cachedBooks("webnovel")?.first {
            chatsPath = [.book(book)]
        }
        // 一个空闲的聊天（发送按钮可用），界面自动化测试从这里发消息
        if let idle = chats.first(where: { $0.id == "c3d4e5f6a1b2" }) {
            var d = ChatDetail(json: JSON(any: idle.dict))
            d.messages = [ChatMessage(json: JSON(any: [
                "id": "i1", "role": "assistant", "status": "done", "model": "opus", "ts": now - 86_400_000,
                "finished": now - 86_300_000, "text": "去 AI 味完成，删掉了 12 处套话。",
            ] as [String: Any]))]
            details[idle.id] = d
        }
        if args.contains("-demoIdleChat") {
            chatsPath = [.chat("c3d4e5f6a1b2")]
        }
        if args.contains("-demoLongChat"), var d = details["c3d4e5f6a1b2"] {
            // 长聊天：测「回到最新」和滑动
            d.messages = (1...60).map { n in
                ChatMessage(json: JSON(any: [
                    "id": "long\(n)", "role": n % 2 == 0 ? "assistant" : "user", "status": "done", "model": "opus",
                    "ts": now - Double(60 - n) * 60_000, "finished": now - Double(60 - n) * 60_000 + 30_000,
                    "text": "第 \(n) 条消息：" + String(repeating: "雾从江面上一层层漫上来，先吞了对岸的灯。", count: n % 3 + 1),
                ] as [String: Any]))
            }
            details["c3d4e5f6a1b2"] = d
            chatsPath = [.chat("c3d4e5f6a1b2")]
        }
        if args.contains("-demoVersion") {
            chatsPath = [.version(system: "webnovel", book: "雾港纪事", id: "demo-v1")]
        }
        if args.contains("-demoSettings") {
            selectedTab = .settings
        }
        if args.contains("-demoReader") {
            let chapters = cachedChapters(system: "webnovel", book: "雾港纪事") ?? []
            chatsPath = [.reader(system: "webnovel", chapters: chapters, index: max(0, chapters.count - 1), title: "雾港纪事")]
        }
    }

    /// 演示书架：一本 12 章的书，最后一章有正文（写进本机缓存，阅读器从缓存读）。
    private func seedDemoLibrary(now: Double) {
        let titles = ["雾港来信", "旧船票", "码头的灯", "账房先生", "第二个名字", "潮水", "守夜人", "空房间",
                      "鸦片船", "沉默的证人", "风灯", "雾港夜渡"]
        let book: [String: Any] = ["rel": "雾港纪事", "name": "雾港纪事", "kind": "book", "genre": "悬疑 · 民国",
                                   "chapters": titles.count, "words": 48210, "last": now - 600_000, "indexed": false]
        cache.store(CacheKey.books("webnovel"), json: JSON(any: ["books": [book]] as [String: Any]))
        var list: [[String: Any]] = []
        for (i, title) in titles.enumerated() {
            let n = i + 1
            list.append(["n": n, "name": "第\(String(format: "%04d", n))章-\(title).md",
                         "path": "雾港纪事/正文/第\(n)章.md", "words": 3800 + n * 37, "mtime": now])
        }
        cache.store(CacheKey.chapters("webnovel", "雾港纪事"), json: JSON(any: ["chapters": list] as [String: Any]))
        let text = [
            "# 第十二章 雾港夜渡",
            "入夜以后，雾从江面上一层层漫上来，先吞了对岸的灯，再吞了码头的缆桩。沈砚把旧船票折成两半，又展开，指腹在褪色的油墨上停了很久。",
            "“末班渡船十一点开。”售票窗后面的老人没有抬头，“过了点，就得等明早。”",
            "他没有答话。票根背面那行铅笔字是今天下午才浮出来的，像是有人在潮气里写给他看：灯塔，第三级台阶。",
            "渡船靠岸时发出很长一声闷响。甲板上只有两个乘客，一个裹着灰呢大衣的女人，一个提着风灯的守夜人。风灯的光在雾里只照得见一臂远。",
            "船离岸不久，守夜人忽然把灯举高了一点，照着沈砚的脸看了看，又放下。“你父亲当年也坐这班船。”他说，“也是这个时辰。”",
            "沈砚握着船票的手指收紧了。江水在船底下推来推去，声音很低，像是谁在隔壁屋里压着嗓子说话。",
            "对岸的灯塔一明一暗。他数着那光，数到第七下的时候，船票背面的字又变了：不要上岸。",
        ].joined(separator: "\n")
        // 一份润色记录：原稿 → 润色稿（版本对比页用）
        let before = [
            "入夜以后，雾从江面上一层层地漫上来，先吞了对岸的灯，然后又吞了码头的缆桩。",
            "“末班渡船十一点开。”售票窗后面的老人头也没有抬。",
            "他没有答话。",
        ].joined(separator: "\n")
        let after = [
            "入夜以后，雾从江面上一层层漫上来，先吞了对岸的灯，再吞了码头的缆桩。",
            "“末班渡船十一点开。”售票窗后面的老人没有抬头，“过了点，就得等明早。”",
            "他没有答话。",
            "票根背面那行铅笔字是今天下午才浮出来的。",
        ].joined(separator: "\n")
        let version: [String: Any] = [
            "id": "demo-v1", "kind": "polish", "chapter": "第0012章-雾港夜渡.md", "created": now - 3_600_000, "decision": "",
            "model": "gemini-4-neon-medium", "request": "节奏快一点", "reference_included": true, "reference_chars": 54_510,
            "stats": ["beforeWords": 80, "afterWords": 105], "before": before, "after": after, "current": before,
        ]
        cache.store("version/webnovel/雾港纪事/demo-v1", json: JSON(any: version))
        var summary = version
        summary["before"] = nil; summary["after"] = nil; summary["current"] = nil
        cache.store("versions/webnovel/雾港纪事", json: JSON(any: ["versions": [summary]] as [String: Any]))

        let path = "雾港纪事/正文/第12章.md"
        cache.store(CacheKey.file("webnovel", path), json: JSON(any: [
            "path": path, "text": text, "mtime": now, "words": Fmt.countWords(text),
        ] as [String: Any]))
    }
}
#endif
