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
            "main": {"engine": "claude"}, "task": null, "updated": \(now - 3600000), "created": \(now - 7200000), "running": false, "queued": false, "ctx": 22000, "pinned": false},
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
    }
}
#endif
