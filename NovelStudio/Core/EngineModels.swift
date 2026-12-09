import Foundation

/// 主任务引擎：Claude Code 或 Antigravity CLI。model 是 Antigravity 的模型，空 = 账户默认。
struct MainEngine: Hashable {
    var engine: String
    var model: String

    init(engine: String = "claude", model: String = "") {
        self.engine = engine == "antigravity" ? "antigravity" : "claude"
        self.model = model
    }

    init(json j: JSON) {
        self.init(engine: j["engine"].str, model: j["model"].str)
    }

    var isAntigravity: Bool { engine == "antigravity" }
    var dict: [String: Any] { ["engine": engine, "model": model] }
}

/// 手动润色写手。backend 为空 = 沿用工作区默认；model 是 Claude 档位（opus / sonnet / haiku）。
struct PolishConfig: Hashable {
    var backend = ""
    var model = "sonnet"
    var amodel = ""
    var gmodel = ""
    var gthinking = ""

    init() {}

    init(json j: JSON) {
        backend = j["backend"].str
        model = j["model"].string ?? "sonnet"
        amodel = j["amodel"].str
        gmodel = j["gmodel"].str
        gthinking = j["gthinking"].str
    }

    var dict: [String: Any] {
        ["backend": backend, "model": model, "amodel": amodel, "gmodel": gmodel, "gthinking": gthinking]
    }
}

/// 正文写手。backend 为空 = 沿用工作区默认；claude 用 cmodel（空 = 跟随主模型），antigravity 用 amodel，
/// AI Studio 网页用 gmodel / gthinking。
struct WriterConfig: Hashable {
    var backend = ""
    var cmodel = ""
    var amodel = ""
    var gmodel = ""
    var gthinking = ""
    var freshChapter = false
    var polish = PolishConfig()

    init() {}

    init(json j: JSON) {
        backend = j["backend"].str
        cmodel = j["cmodel"].str
        amodel = j["amodel"].str
        gmodel = j["gmodel"].str
        gthinking = j["gthinking"].str
        freshChapter = j["freshChapter"].bool
        polish = PolishConfig(json: j["polish"])
    }

    var dict: [String: Any] {
        ["backend": backend, "cmodel": cmodel, "amodel": amodel, "gmodel": gmodel, "gthinking": gthinking,
         "freshChapter": freshChapter, "polish": polish.dict]
    }

    /// 两个 Google 标识（gemini_web / gemini_browser）都是 AI Studio 网页。
    static func isBrowser(_ backend: String) -> Bool { backend == "gemini_browser" || backend == "gemini_web" }
}

/// 一次「模型与写手」选择，和网页版同一套字段：主任务引擎 + Claude 模型 / 思考强度 / 账号 + 写手。
struct EngineSelection: Hashable {
    var main = MainEngine()
    var model = "opus"
    var effort = ""
    var account = ""
    var writer = WriterConfig()

    /// 聊天 /update、新建聊天、发起任务都收这几个字段。
    var fields: [String: Any] {
        ["main": main.dict, "model": model, "effort": effort, "account": account, "writer": writer.dict]
    }
}
