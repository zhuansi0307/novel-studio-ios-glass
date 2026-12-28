import BackgroundTasks
import Observation
import SwiftUI
import UIKit
import UserNotifications

enum AppTab: Hashable {
    case chats, tasks, library, settings, search
}

enum Route: Hashable {
    case chat(String)
    case book(Book)
    case reader(system: String, chapters: [Chapter], index: Int, title: String)
    case folder(system: String, path: String)
    case file(system: String, path: String)
    /// 章节详情：写手记录、修改记录入口。
    case chapterInfo(system: String, book: String, chapter: Chapter)
    /// 书稿版本（润色稿 / 手工修改）。
    case versions(system: String, book: String)
    case version(system: String, book: String, id: String)
    /// 文件的修改记录。
    case fileHistory(system: String, path: String)
    case fileRecord(system: String, path: String, id: String)
    /// 二创拆解（book 为空时列出拆文库全部原著）。
    case analysis(book: String)
}

enum ConnectionState: Equatable {
    case idle, connecting, online
    case offline(String)
}

struct NewChatPreset: Equatable {
    var system: String?
    var book: String?
    var mode: String?
    var style: String? = nil
    /// 预填的第一句话（例如拆解命令）。
    var text: String? = nil
}

@Observable
@MainActor
final class StudioStore {
    static let refreshTaskID = "com.norval.novelstudio.refresh"

    let api = APIClient()
    let activities = LiveActivityManager()

    // 会话
    var serverText: String
    var isLoggedIn: Bool
    var connection: ConnectionState = .idle
    var bootstrap: Bootstrap? = nil
    var chats: [ChatMeta] = []
    var details: [String: ChatDetail] = [:]
    var lastAssistant: [String: ChatMessage] = [:]
    var booksVersion: [String: Int] = [:]
    var tasksVersion = 0
    /// 这次启动后有没有从服务器拿到过最新的 bootstrap（没有时界面显示的是缓存）。
    var bootstrapFresh = false
    /// 上次和服务器同步成功的时间。
    var lastSync: Date? = nil

    // 界面
    var selectedTab: AppTab = .chats
    var chatsPath: [Route] = []
    var showNewChat = false
    /// 正在开新聊天（按钮转圈，防连点）。
    var openingChat = false
    var newChatPreset: NewChatPreset? = nil
    var toast: String? = nil
    /// 当前显示着的内页（聊天、阅读器、作品、文件）数量；大于 0 时收起标签栏配件。
    var detailScreens = 0
    // 插画图库：启动时先清晰展示一张新图，再模糊成背景
    var gallery: [GalleryItem] = []
    var galleryGenerating = false
    var galleryError = ""
    var galleryStyles: [GalleryStyle] = []
    var gallerySelected: [String] = []
    var galleryGeneratingStyle = ""
    @ObservationIgnored var galleryStyleSave: Task<Void, Never>? = nil
    /// 背景插画：清晰版、半模糊、全模糊三张，打开时从清晰慢慢过渡到模糊（像 iOS 桌面）
    var backgroundSharp: UIImage? = nil
    var backgroundSoft: UIImage? = nil
    var backgroundImage: UIImage? = nil
    var backgroundRevealAt: Date? = nil
    var backgroundId = ""
    @ObservationIgnored var backgroundedAt: Date? = nil
    // 偏好
    var liveActivitiesEnabled: Bool {
        didSet {
            UserDefaults.standard.set(liveActivitiesEnabled, forKey: "pref.liveActivities")
            if liveActivitiesEnabled { syncAllActivities() } else { activities.endAll() }
        }
    }
    var notifyEnabled: Bool {
        didSet {
            UserDefaults.standard.set(notifyEnabled, forKey: "pref.notify")
            if notifyEnabled { requestNotificationPermission() }
        }
    }
    var defaultModel: String {
        didSet { UserDefaults.standard.set(defaultModel, forKey: "pref.model") }
    }
    var defaultEffort: String {
        didSet { UserDefaults.standard.set(defaultEffort, forKey: "pref.effort") }
    }
    /// 新聊天默认的模式（上次选的）。
    var defaultStyle: String {
        get { ChatStyle.normalize(UserDefaults.standard.string(forKey: "pref.chatStyle")) }
        set { UserDefaults.standard.set(newValue, forKey: "pref.chatStyle") }
    }
    /// 新聊天默认用的 Claude 账号（空 = 服务器默认账号）。
    var defaultAccount: String {
        didSet { UserDefaults.standard.set(defaultAccount, forKey: "pref.account") }
    }
    /// 启动后在后台预载最近几个聊天，点开就是最新的。
    var prefetchEnabled: Bool {
        didSet { UserDefaults.standard.set(prefetchEnabled, forKey: "pref.prefetch") }
    }
    /// 后台把所有作品的章节都下到本机（只下新章和改过的章）。
    var offlineBooksEnabled: Bool {
        didSet {
            UserDefaults.standard.set(offlineBooksEnabled, forKey: "pref.offlineBooks")
            if offlineBooksEnabled { scheduleBooksPrefetch() }
        }
    }

    @ObservationIgnored private var seq = 0
    @ObservationIgnored private var epoch = ""
    @ObservationIgnored private var pollTask: Task<Void, Never>?
    @ObservationIgnored private var bgTask: UIBackgroundTaskIdentifier = .invalid
    @ObservationIgnored private(set) var isActive = true
    @ObservationIgnored private var persistIds: Set<String> = []
    @ObservationIgnored private var persistTask: Task<Void, Never>?
    @ObservationIgnored private var prefetchTask: Task<Void, Never>?
    @ObservationIgnored private var booksPrefetchTask: Task<Void, Never>?
    /// 当前屏幕上开着的聊天（断线重连后只刷新这些）。
    @ObservationIgnored private var visibleChats: [String: Int] = [:]
    var cache: ResponseCache { api.cache }
    /// 调试构建的离线演示模式（不发任何网络请求）。
    @ObservationIgnored var demoMode = false

    init() {
        let d = UserDefaults.standard
        d.register(defaults: ["pref.liveActivities": true, "pref.notify": true, "pref.model": "opus", "pref.effort": "",
                              "pref.prefetch": true, "pref.liveBackground": true, "pref.offlineBooks": true])
        serverText = StudioCredentials.serverString ?? ""
        liveActivitiesEnabled = d.bool(forKey: "pref.liveActivities")
        notifyEnabled = d.bool(forKey: "pref.notify")
        defaultModel = d.string(forKey: "pref.model") ?? "opus"
        defaultEffort = d.string(forKey: "pref.effort") ?? ""
        defaultAccount = d.string(forKey: "pref.account") ?? ""
        prefetchEnabled = d.bool(forKey: "pref.prefetch")
        offlineBooksEnabled = d.bool(forKey: "pref.offlineBooks")
        let token = StudioCredentials.token
        isLoggedIn = token != nil && StudioCredentials.server != nil
        api.baseURL = StudioCredentials.server
        api.token = token
        api.cache.setScope(StudioCredentials.serverString)
        // 先摆出上次的书架和聊天列表，网络回来再换成最新的
        if isLoggedIn, let j = api.cache.json(CacheKey.bootstrap), !j["chats"].isNull {
            let b = Bootstrap(json: j)
            bootstrap = b
            chats = b.chats.sorted { $0.updated > $1.updated }
            lastSync = api.cache.updatedAt(CacheKey.bootstrap)
        }
    }

    // MARK: - 派生数据

    var systems: [StudioSystem] {
        let list = bootstrap?.systems ?? []
        return list.isEmpty ? StudioSystem.fallback : list
    }

    var models: [NamedOption] {
        let list = bootstrap?.models ?? []
        return list.isEmpty ? [NamedOption(id: "opus", name: "Opus"), NamedOption(id: "sonnet", name: "Sonnet")] : list
    }

    var efforts: [NamedOption] {
        let list = bootstrap?.efforts ?? []
        return list.isEmpty ? [NamedOption(id: "", name: "默认")] : list
    }

    var longContext: Int { bootstrap?.longContext ?? 150_000 }

    var runningChats: [ChatMeta] { chats.filter(\.running) }

    var activeTaskCount: Int { chats.filter { $0.isTask && ($0.running || $0.queued) }.count }

    var connectionLabel: String {
        switch connection {
        case .idle: return "未连接"
        case .connecting: return "连接中…"
        case .online: return "已连接"
        case .offline(let message): return "连接中断：" + message
        }
    }

    /// 界面上显示的是缓存而不是最新内容。
    var showingCache: Bool {
        guard bootstrap != nil else { return false }
        if case .offline = connection { return true }
        return !bootstrapFresh
    }

    func system(_ id: String) -> StudioSystem? { systems.first { $0.id == id } }
    func systemShort(_ id: String) -> String { system(id)?.short ?? id }
    func commands(for system: String) -> [StudioCommand] { self.system(system)?.commands ?? [] }
    func modelName(_ id: String) -> String { models.first { $0.id == id }?.name ?? (id.isEmpty ? "默认模型" : id) }
    func effortName(_ id: String) -> String { efforts.first { $0.id == id }?.name ?? id }

    func modelLabel(_ meta: ChatMeta) -> String {
        if meta.engine == "antigravity" {
            return "Antigravity · " + agyName(meta.mainModel)
        }
        let account = accounts.count > 1 ? accountName(meta.account) + " · " : ""
        return account + modelName(meta.model) + (meta.effort.isEmpty ? "" : " · " + effortName(meta.effort))
    }

    /// 新聊天页显示用：一份选择对应的模型名。
    func modelLabel(for selection: EngineSelection) -> String {
        if selection.main.engine == "antigravity" { return "Antigravity · " + agyName(selection.main.model) }
        return modelName(selection.model) + (selection.effort.isEmpty ? "" : " · " + effortName(selection.effort))
    }

    // MARK: - 主任务引擎与写手

    var agyModels: [NamedOption] { bootstrap?.agyModels ?? [] }
    var accounts: [NamedOption] { bootstrap?.accounts ?? [] }
    var geminiModels: [NamedOption] {
        let list = bootstrap?.geminiModels ?? []
        return list.isEmpty ? [NamedOption(id: "", name: "按设置默认")] : list
    }
    var geminiThinking: [NamedOption] {
        let list = bootstrap?.geminiThinking ?? []
        return list.isEmpty ? [NamedOption(id: "", name: "按设置默认")] : list
    }
    var writers: [NamedOption] {
        let list = bootstrap?.writers ?? []
        return list.isEmpty ? [NamedOption(id: "", name: "沿用工作区默认"), NamedOption(id: "claude", name: "Claude Code"),
                               NamedOption(id: "antigravity", name: "Antigravity CLI"),
                               NamedOption(id: "gemini_browser", name: "Google AI Studio 网页")] : list
    }

    func agyName(_ id: String) -> String {
        id.isEmpty ? "账户默认" : (agyModels.first { $0.id == id }?.name ?? id)
    }

    func accountName(_ id: String) -> String {
        let target = id.isEmpty ? (bootstrap?.defaultAccount ?? "") : id
        return accounts.first { $0.id == target }?.name ?? accounts.first?.name ?? "默认账号"
    }

    /// 消息头上显示的模型名：Antigravity 的消息 model 字段是 Antigravity 模型 id。
    func displayModel(_ id: String, engine: String) -> String {
        engine == "antigravity" ? agyName(id) : modelName(id)
    }

    func workspaceMain(_ system: String) -> MainEngine { bootstrap?.workspaceMains[system] ?? MainEngine() }
    func workspaceWriter(_ system: String) -> WriterConfig { bootstrap?.workspaceWriters[system] ?? WriterConfig() }

    /// 和网页版一样的写手说明：空 backend 显示工作区默认的实际写手。
    func writerDescription(_ w: WriterConfig, system: String) -> String {
        let base = workspaceWriter(system)
        let active = w.backend.isEmpty ? base : w
        if WriterConfig.isBrowser(active.backend) {
            let model = !active.gmodel.isEmpty ? active.gmodel : (!base.gmodel.isEmpty ? base.gmodel : "自动")
            let thinking = !active.gthinking.isEmpty ? active.gthinking : (!base.gthinking.isEmpty ? base.gthinking : "低")
            return "AI Studio 网页 · \(model) · \(thinking)档"
        }
        if active.backend == "antigravity" { return "Antigravity CLI · " + agyName(active.amodel) }
        return "Claude Code · " + (active.cmodel.isEmpty ? "跟随主模型" : modelName(active.cmodel))
    }

    /// 新聊天 / 新任务的初始选择：主任务引擎用工作区默认，写手沿用工作区默认。
    func newSelection(system: String) -> EngineSelection {
        EngineSelection(main: workspaceMain(system), model: defaultModel, effort: defaultEffort,
                        account: defaultAccount, writer: WriterConfig())
    }

    /// 工作区默认的完整选择（设置页编辑用）。
    func workspaceSelection(system: String) -> EngineSelection {
        EngineSelection(main: workspaceMain(system), model: defaultModel, effort: defaultEffort,
                        account: defaultAccount, writer: workspaceWriter(system))
    }

    func selection(for meta: ChatMeta) -> EngineSelection {
        EngineSelection(main: MainEngine(engine: meta.engine, model: meta.mainModel),
                        model: meta.model.isEmpty ? defaultModel : meta.model, effort: meta.effort,
                        account: meta.account, writer: meta.writer)
    }

    /// 改一个聊天的主任务引擎、模型和写手。出错时抛出，让设置面板留着。
    func applySelection(_ id: String, _ selection: EngineSelection) async throws {
        let j = try await api.call("POST", "/api/chats/\(id)/update", body: selection.fields)
        let meta = ChatMeta(json: j["chat"])
        if !meta.id.isEmpty { upsertMeta(meta, fromEvent: false) }
    }

    /// 保存工作区默认：主任务引擎和写手存到服务器（网页版同步生效），Claude 模型 / 强度 / 账号记在本机。
    func saveWorkspaceDefaults(system: String, selection: EngineSelection) async throws {
        let m = try await api.call("POST", "/api/settings/workspace-main", body: ["system": system, "main": selection.main.dict])
        bootstrap?.workspaceMains[system] = MainEngine(json: m["main"])
        let w = try await api.call("POST", "/api/settings/workspace-writer", body: ["system": system, "writer": selection.writer.dict])
        bootstrap?.workspaceWriters[system] = WriterConfig(json: w["writer"])
        defaultModel = selection.model
        defaultEffort = selection.effort
        defaultAccount = selection.account
    }

    func reloadAccounts() async {
        guard let j = try? await api.call("GET", "/api/accounts") else { return }
        bootstrap?.accounts = j["accounts"].array.map(NamedOption.init(json:)).filter { !$0.id.isEmpty }
        if let d = j["default"].string { bootstrap?.defaultAccount = d }
    }

    private static let activeWriterPhases: Set<String> = ["preparing", "connecting", "calling", "sent", "generating", "retrying", "checking"]

    func stepText(for chatId: String) -> String {
        let last = lastAssistant[chatId]
        let meta = chats.first(where: { $0.id == chatId })
        let phaseKey = last?.writerPhase ?? meta?.writerPhase ?? ""
        if Self.activeWriterPhases.contains(phaseKey), let label = WriterPhase.label(phaseKey) {
            return "写手：" + label
        }
        if let step = last?.activity.last { return LiveActivityManager.cleanStep(step) }
        if let last, !last.text.isEmpty { return "正在回复…" }
        return "思考中…"
    }

    func runStart(for chatId: String) -> Date? {
        guard let last = lastAssistant[chatId], last.isRunning else { return nil }
        return last.date
    }

    // MARK: - 登录

    static func normalizeServer(_ raw: String) -> String {
        var t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty && !t.contains("://") { t = "http://" + t }
        while t.hasSuffix("/") { t.removeLast() }
        return t
    }

    func login(server: String, password: String) async throws {
        let normalized = Self.normalizeServer(server)
        guard let url = URL(string: normalized), url.scheme != nil, url.host() != nil else {
            throw APIError(status: 0, message: "服务器地址不对，例如 https://studio.example.com 或 http://1.2.3.4:8850")
        }
        api.baseURL = url
        api.token = nil
        let token = try await api.login(password: password)
        api.cache.setScope(normalized)
        StudioCredentials.save(server: normalized, token: token)
        api.token = token
        serverText = normalized
        isLoggedIn = true
        if notifyEnabled { requestNotificationPermission() }
        await start()
    }

    func logout(clearCache: Bool = true) {
        demoMode = false
        pollTask?.cancel()
        pollTask = nil
        prefetchTask?.cancel()
        booksPrefetchTask?.cancel()
        persistTask?.cancel()
        persistTask = nil
        persistIds = []
        bootstrapFresh = false
        lastSync = nil
        if clearCache {
            let cache = api.cache
            Task { await cache.clearAll() }
        }
        StudioCredentials.clearToken()
        api.token = nil
        isLoggedIn = false
        bootstrap = nil
        chats = []
        details = [:]
        lastAssistant = [:]
        chatsPath = []
        selectedTab = .chats
        connection = .idle
        activities.endAll()
    }

    private func expire() {
        logout(clearCache: false)
        toast = "登录已过期，请重新登录"
    }

    func start() async {
        guard isLoggedIn else { return }
        await reloadBootstrap()
        startPolling()
        await seedActivities()
    }

    func reloadBootstrap() async {
        if connection != .online { connection = .connecting }
        do {
            let b = Bootstrap(json: try await api.get("/api/bootstrap", cacheKey: CacheKey.bootstrap))
            bootstrap = b
            seq = b.seq
            epoch = b.epoch
            withAnimation(.smooth(duration: 0.35)) { chats = sortChats(b.chats) }
            bootstrapFresh = true
            lastSync = Date()
            connection = .online
            // 只刷新屏幕上开着的聊天；其他的等点开时再增量拉
            for id in visibleChats.keys { await loadChat(id, silent: true) }
            schedulePrefetch()
            Task { await refreshGallery() }
        } catch {
            handleBackground(error)
        }
    }

    func report(_ error: Error) {
        if let e = error as? APIError, e.isUnauthorized { expire(); return }
        if (error as? URLError)?.code == .cancelled || error is CancellationError { return }
        toast = error.localizedDescription
    }

    /// 页面上已经有缓存时：网络问题只标记离线，不弹提示；服务器报错照常提示。
    func report(_ error: Error, hasCache: Bool) {
        if hasCache, !(error is APIError) {
            handleBackground(error)
        } else {
            report(error)
        }
    }

    private func handleBackground(_ error: Error) {
        if let e = error as? APIError, e.isUnauthorized { expire(); return }
        if (error as? URLError)?.code == .cancelled || error is CancellationError { return }
        connection = .offline(error.localizedDescription)
    }

    private func sortChats(_ list: [ChatMeta]) -> [ChatMeta] {
        list.sorted { $0.updated > $1.updated }
    }

    // MARK: - 推送（长轮询）

    func startPolling() {
        guard !demoMode else { return }
        pollTask?.cancel()
        pollTask = Task { [weak self] in await self?.pollLoop() }
    }

    private func pollLoop() async {
        var delay: Double = 1
        while !Task.isCancelled && isLoggedIn {
            do {
                if !bootstrapFresh {
                    await reloadBootstrap()
                    if !bootstrapFresh { throw APIError(status: 0, message: "连不上写作台") }
                }
                let j = try await api.call("GET", "/api/poll", query: ["since": String(seq), "epoch": epoch], timeout: 35)
                if Task.isCancelled { return }
                if j["reset"].bool {
                    await reloadBootstrap()
                    try? await Task.sleep(for: .milliseconds(300))
                    continue
                }
                for event in j["events"].array { apply(event: event) }
                if let s = j["seq"].int { seq = s }
                if let e = j["pollEpoch"].string { epoch = e }
                connection = .online
                delay = 1
            } catch {
                if Task.isCancelled { return }
                if let e = error as? APIError, e.isUnauthorized { expire(); return }
                if (error as? URLError)?.code == .cancelled { return }
                connection = .offline(error.localizedDescription)
                try? await Task.sleep(for: .seconds(delay))
                delay = min(delay * 2, 20)
            }
        }
    }

    private func apply(event e: JSON) {
        let chatId = e["chat"].string
        let data = e["data"]
        switch e["kind"].str {
        case "meta":
            upsertMeta(ChatMeta(json: data), fromEvent: true)
        case "msg":
            guard let chatId else { return }
            upsertMessage(ChatMessage(json: data), in: chatId)
        case "reload":
            if let chatId, details[chatId] != nil {
                Task { await loadChat(chatId) }
            }
        case "gone":
            let id = data["id"].str
            api.cache.remove(CacheKey.chat(id))
            chats.removeAll { $0.id == id }
            details[id] = nil
            lastAssistant[id] = nil
            activities.endMissing(keeping: Set(chats.map(\.id)))
            tasksVersion += 1
        case "workspace-main":
            bootstrap?.workspaceMains[data["system"].str] = MainEngine(json: data["main"])
        case "workspace-writer":
            bootstrap?.workspaceWriters[data["system"].str] = WriterConfig(json: data["writer"])
        case "accounts":
            Task { await reloadAccounts() }
        case "gallery":
            // 服务器画好了新图 / 开始画 / 失败：刷新图库，新图提前下到本机
            Task { await refreshGallery() }
        case "books":
            let system = data["system"].str
            booksVersion[system, default: 0] += 1
            // AI 写完 / 改了章节：几秒后把新内容下到本机
            scheduleBooksPrefetch(delay: 4)
        default:
            break
        }
    }

    private func upsertMeta(_ meta: ChatMeta, fromEvent: Bool) {
        guard !meta.id.isEmpty else { return }
        let old = chats.first { $0.id == meta.id }
        var merged = meta
        if !fromEvent, merged.writerPhase == nil { merged.writerPhase = old?.writerPhase }
        if let i = chats.firstIndex(where: { $0.id == meta.id }) {
            chats[i] = merged
        } else {
            chats.append(merged)
        }
        chats = sortChats(chats)
        if var d = details[meta.id] {
            d.meta = merged
            details[meta.id] = d
            persistChat(meta.id)
        }
        if merged.isTask || old?.isTask == true { tasksVersion += 1 }
        if fromEvent, let old, old.running, !merged.running { runFinished(merged) }
        syncActivity(for: merged)
    }

    private func upsertMessage(_ message: ChatMessage, in chatId: String) {
        guard !message.id.isEmpty else { return }
        if message.role == "assistant" { lastAssistant[chatId] = message.trimmed }
        if var d = details[chatId] {
            if let rid = message.requestId {
                d.messages.removeAll { $0.pending && $0.requestId == rid }
            }
            if let i = d.messages.firstIndex(where: { $0.id == message.id }) {
                d.messages[i] = message
            } else {
                d.messages.append(message)
            }
            details[chatId] = d
            persistChat(chatId)
        }
        if let meta = chats.first(where: { $0.id == chatId }) { syncActivity(for: meta) }
    }

    // MARK: - 实时活动与通知

    private func syncActivity(for meta: ChatMeta) {
        guard liveActivitiesEnabled else { return }
        activities.sync(meta: meta, last: lastAssistant[meta.id], systemShort: systemShort(meta.system), canStart: isActive)
    }

    func syncAllActivities() {
        for meta in chats where meta.running || activities.trackedChatIds.contains(meta.id) {
            syncActivity(for: meta)
        }
    }

    /// 启动 / 回到前台：补齐正在运行的聊天的最新一步，并收尾已经结束的活动。
    func seedActivities() async {
        guard liveActivitiesEnabled, isLoggedIn, bootstrap != nil else { return }
        guard !demoMode else { syncAllActivities(); return }
        let tracked = Set(activities.trackedChatIds)
        for meta in chats where (meta.running || tracked.contains(meta.id)) && lastAssistant[meta.id] == nil {
            if let d = try? await fetchChat(meta.id),
               let last = d.messages.last(where: { $0.role == "assistant" }) {
                lastAssistant[meta.id] = last.trimmed
            }
        }
        activities.endMissing(keeping: Set(chats.map(\.id)))
        syncAllActivities()
    }

    private func runFinished(_ meta: ChatMeta) {
        guard notifyEnabled else { return }
        let viewing = isActive && selectedTab == .chats && chatsPath.last == .chat(meta.id)
        if viewing { return }
        let last = lastAssistant[meta.id]
        let content = UNMutableNotificationContent()
        content.title = meta.title
        switch last?.status {
        case "error":
            content.subtitle = "出错了"
            content.body = String((last?.error ?? "").prefix(200))
        case "stopped":
            content.subtitle = "已停止"
        default:
            content.subtitle = meta.isTask ? "任务完成" : "回复完成"
            content.body = last?.tailLine ?? ""
        }
        content.sound = .default
        content.userInfo = ["chat": meta.id]
        let request = UNNotificationRequest(identifier: "done-\(meta.id)-\(Int(Date().timeIntervalSince1970))",
                                            content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request, withCompletionHandler: nil)
    }

    func requestNotificationPermission() {
        Task {
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
        }
    }

    // MARK: - 前后台

    func scenePhaseChanged(_ phase: ScenePhase) {
        switch phase {
        case .active:
            isActive = true
            endBackgroundTask()
            // 在后台放了十分钟以上再回来，也算一次「打开」：有新插画就展示
            if isLoggedIn, !demoMode, let since = backgroundedAt, Date().timeIntervalSince(since) > 600 {
                prepareLaunchGallery()
            }
            backgroundedAt = nil
            if isLoggedIn && bootstrap != nil {
                startPolling()
                Task { await seedActivities() }
            }
        case .background:
            isActive = false
            backgroundedAt = Date()
            flushPersist()
            persistBootstrap()
            beginBackgroundTask()
            scheduleAppRefresh()
        default:
            break
        }
    }

    private func beginBackgroundTask() {
        guard bgTask == .invalid else { return }
        bgTask = UIApplication.shared.beginBackgroundTask(withName: "studio-poll") { [weak self] in
            MainActor.assumeIsolated { self?.endBackgroundTask() }
        }
    }

    private func endBackgroundTask() {
        guard bgTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(bgTask)
        bgTask = .invalid
    }

    func scheduleAppRefresh() {
        guard isLoggedIn, chats.contains(where: { $0.running || $0.queued }) else { return }
        let request = BGAppRefreshTaskRequest(identifier: Self.refreshTaskID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 5 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    /// 系统给的后台刷新：拉一次事件，更新灵动岛。
    func backgroundRefresh() async {
        guard isLoggedIn, bootstrap != nil else { return }
        do {
            let j = try await api.call("GET", "/api/poll", query: ["since": String(seq), "epoch": epoch], timeout: 22)
            if j["reset"].bool {
                await reloadBootstrap()
                for meta in chats where activities.trackedChatIds.contains(meta.id) {
                    if let d = try? await fetchChat(meta.id),
                       let last = d.messages.last(where: { $0.role == "assistant" }) {
                        lastAssistant[meta.id] = last.trimmed
                    }
                }
                syncAllActivities()
            } else {
                for event in j["events"].array { apply(event: event) }
                if let s = j["seq"].int { seq = s }
            }
        } catch {}
        scheduleAppRefresh()
    }

    // MARK: - 路由

    func openChat(_ id: String) {
        selectedTab = .chats
        chatsPath = [.chat(id)]
    }

    /// 点一下直接开新聊天：没指定作品就接着用最近那个聊天的工作区和作品，模式用上次选的。
    func quickNewChat(system: String? = nil, book: String? = nil) {
        guard !openingChat else { return }
        let recent = chats.filter { !$0.isTask && (system == nil || $0.system == system) }.max { $0.updated < $1.updated }
        let sys = system ?? recent?.system ?? "webnovel"
        let target = book ?? recent?.book ?? ""
        // 刚开的空聊天还没说话：直接回到那个，不攒一堆空的
        if let empty = chats.first(where: {
            !$0.isTask && $0.system == sys && $0.book == target && details[$0.id]?.messages.isEmpty == true
        }) {
            openChat(empty.id)
            return
        }
        openingChat = true
        Task {
            do {
                let id = try await createChat(system: sys, book: target, style: defaultStyle, text: "", selection: newSelection(system: sys))
                openChat(id)
            } catch {
                report(error)
            }
            openingChat = false
        }
    }

    func presentNewChat(_ preset: NewChatPreset? = nil) {
        newChatPreset = preset
        showNewChat = true
    }

    func handle(url: URL) {
        guard url.scheme == "novelstudio" else { return }
        if url.host() == "chat", let id = url.pathComponents.dropFirst().first, !id.isEmpty {
            openChat(id)
        }
    }

    // MARK: - 聊天

    static func requestId() -> String {
        (0..<16).map { _ in String(format: "%02x", UInt8.random(in: 0...255)) }.joined()
    }

    /// 一次只拉最后这么多条；缓存里有更早的就拼起来。
    static let chatTail = 40

    func fetchChat(_ id: String) async throws -> ChatDetail {
        ChatDetail(json: try await api.get("/api/chats/\(id)", query: ["tail": String(Self.chatTail)])["chat"])
    }

    func chatAppeared(_ id: String) { visibleChats[id, default: 0] += 1 }

    func chatDisappeared(_ id: String) {
        let n = (visibleChats[id] ?? 1) - 1
        visibleChats[id] = n > 0 ? n : nil
        flushPersist()
    }

    /// 从磁盘缓存读聊天记录（后台线程解析，大聊天几百 KB 也不卡界面）。
    func restoreChat(_ id: String) async {
        guard details[id] == nil else { return }
        let key = CacheKey.chat(id)
        let cached = await Task.detached(priority: .userInitiated) { () -> ChatDetail? in
            guard let j = ResponseCache.shared.json(key), !j["id"].str.isEmpty else { return nil }
            return ChatDetail(json: j)
        }.value
        guard details[id] == nil, let cached else { return }
        details[id] = cached
        if let last = cached.messages.last(where: { $0.role == "assistant" }), lastAssistant[id] == nil {
            lastAssistant[id] = last.trimmed
        }
    }

    /// 打开聊天：先摆缓存，再问服务器。没变化时服务器只回几百字节；变了就只拉最后 40 条，和缓存拼起来。
    /// full = true 时拉全部（「载入更早的消息」）。
    func loadChat(_ id: String, full: Bool = false, silent: Bool = false) async {
        guard !demoMode else { return }
        await restoreChat(id)
        let base = details[id]
        var query: [String: String] = [:]
        if !full {
            query["tail"] = String(Self.chatTail)
            if let base, !base.meta.running, base.meta.updated > 0, !base.messages.isEmpty {
                query["since"] = JSON.number(base.meta.updated).str
            }
        }
        do {
            let j = try await api.get("/api/chats/\(id)", query: query, timeout: 60)
            var d = ChatDetail(json: j["chat"])
            guard !d.meta.id.isEmpty else { return }
            let current = details[id] ?? base
            if j["unchanged"].bool, let current {
                d.messages = current.messages
                d.olderCount = current.olderCount
            } else if j["total"].int != nil, let offset = j["offset"].int, offset > 0 {
                d.olderCount = offset
                if let current, let first = d.messages.first,
                   let k = current.messages.firstIndex(where: { $0.id == first.id }),
                   current.olderCount + k == offset {
                    // 缓存和服务器对得上：缓存里更早的部分 + 服务器的最后几十条
                    d.messages = Array(current.messages[..<k].filter { !$0.pending }) + d.messages
                    d.olderCount = current.olderCount
                }
            }
            if let old = details[id] {
                let pending = old.messages.filter { p in p.pending && !d.messages.contains { $0.requestId == p.requestId } }
                d.messages += pending
            }
            details[id] = d
            upsertMeta(d.meta, fromEvent: false)
            if let last = d.messages.last(where: { $0.role == "assistant" }) {
                lastAssistant[id] = last.trimmed
                if let meta = chats.first(where: { $0.id == id }) { syncActivity(for: meta) }
            }
            persistChat(id, soon: true)
        } catch {
            if let e = error as? APIError {
                if e.isUnauthorized { expire(); return }
                if e.status == 404 {
                    chats.removeAll { $0.id == id }
                    details[id] = nil
                    api.cache.remove(CacheKey.chat(id))
                }
                if !silent { report(error) }
            } else if silent || details[id] != nil {
                // 网络问题但有缓存可看：只标记离线，不弹错误
                handleBackground(error)
            } else {
                report(error)
            }
        }
    }

    // MARK: - 缓存落盘

    /// 聊天有变化：攒两秒一起写盘（AI 输出时每秒都在变）。
    private func persistChat(_ id: String, soon: Bool = false) {
        guard !demoMode else { return }
        persistIds.insert(id)
        if soon {
            flushPersist()
            return
        }
        guard persistTask == nil else { return }
        persistTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2.5))
            guard !Task.isCancelled, let self else { return }
            self.persistTask = nil
            self.flushPersist()
        }
    }

    func flushPersist() {
        persistTask?.cancel()
        persistTask = nil
        let ids = persistIds
        persistIds = []
        for id in ids {
            guard let d = details[id] else { continue }
            let key = CacheKey.chat(id)
            Task.detached(priority: .utility) {
                if let data = d.encoded() { ResponseCache.shared.store(key, data) }
            }
        }
    }

    /// 把当前的聊天列表写回 bootstrap 缓存，下次启动直接是最新的样子。
    func persistBootstrap() {
        guard !demoMode, bootstrapFresh else { return }
        let list = JSON(any: chats.map(\.dict))
        Task.detached(priority: .utility) {
            let cache = ResponseCache.shared
            guard let j = cache.json(CacheKey.bootstrap) else { return }
            cache.store(CacheKey.bootstrap, json: j.setting("chats", list))
        }
    }

    // MARK: - 预载

    private func schedulePrefetch() {
        guard prefetchEnabled, !demoMode else { return }
        prefetchTask?.cancel()
        prefetchTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.2))
            guard !Task.isCancelled else { return }
            await self?.prefetch()
        }
    }

    /// 后台把最近的聊天和两边的书架拉到本地。没变化的聊天服务器只回几百字节。
    private func prefetch() async {
        let recent = chats.sorted { $0.updated > $1.updated }.prefix(20)
        for meta in recent {
            if Task.isCancelled || !isActive { return }
            if let d = details[meta.id], d.meta.updated == meta.updated, !meta.running { continue }
            await loadChat(meta.id, silent: true)
        }
        for system in systems {
            if Task.isCancelled { return }
            _ = try? await loadBooks(system.id)
        }
        scheduleBooksPrefetch(delay: 0.5)
    }

    private func scheduleBooksPrefetch(delay: Double = 1) {
        guard offlineBooksEnabled, !demoMode, isLoggedIn else { return }
        booksPrefetchTask?.cancel()
        booksPrefetchTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            await self?.prefetchBooks()
        }
    }

    /// 所有作品的章节目录和正文都下到本机。一次一章，只下本机没有或服务器上改过的。
    private func prefetchBooks() async {
        for system in systems {
            guard let books = try? await loadBooks(system.id) else { continue }
            for book in books where book.kind != "ref" {
                if Task.isCancelled || !isActive { return }
                guard let chapters = try? await loadChapters(system: system.id, book: book.rel) else { continue }
                let todo = await chaptersNeedingDownload(system: system.id, chapters: chapters)
                for chapter in todo {
                    if Task.isCancelled || !isActive { return }
                    _ = try? await readFile(system: system.id, path: chapter.path)
                }
            }
        }
    }

    /// 本机没有、或者和服务器版本对不上的章节（比修改时间；老服务器没给时间就比字数）。在后台线程读缓存。
    func chaptersNeedingDownload(system: String, chapters: [Chapter]) async -> [Chapter] {
        let list = chapters.filter(\.readable)
        return await Task.detached(priority: .utility) { () -> [Chapter] in
            list.filter { chapter in
                guard let j = ResponseCache.shared.json(CacheKey.file(system, chapter.path)), j["text"].string != nil else { return true }
                if chapter.mtime > 0 { return (j["mtime"].double ?? 0) != chapter.mtime }
                return (j["words"].int ?? -1) != chapter.words
            }
        }.value
    }

    func send(text: String, to chatId: String) async throws {
        guard let d = details[chatId] else { return }
        let rid = Self.requestId()
        withAnimation(.smooth(duration: 0.3)) {
            details[chatId]?.messages.append(ChatMessage(localUser: text, requestId: rid))
        }
        #if DEBUG
        if demoMode {
            // 演示模式（界面自动化测试用）：当作服务器已收到
            try? await Task.sleep(for: .milliseconds(300))
            if let i = details[chatId]?.messages.firstIndex(where: { $0.requestId == rid }) {
                details[chatId]?.messages[i].pending = false
            }
            return
        }
        #endif
        do {
            let j = try await api.call("POST", "/api/chats/\(chatId)/send",
                                       body: ["text": text, "style": d.meta.style, "requestId": rid], timeout: 60)
            let message = ChatMessage(json: j["message"])
            if !message.id.isEmpty { upsertMessage(message, in: chatId) }
        } catch {
            details[chatId]?.messages.removeAll { $0.pending && $0.requestId == rid }
            throw error
        }
    }

    func createChat(system: String, book: String, style: String, text: String, selection: EngineSelection) async throws -> String {
        var body = selection.fields
        body["system"] = system
        body["book"] = book
        body["style"] = style
        defaultStyle = style
        body["requestId"] = Self.requestId()
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { body["text"] = trimmed }
        #if DEBUG
        if demoMode {
            let meta = ChatMeta(json: JSON(any: ["id": Self.requestId(), "title": "新聊天", "system": system, "book": book, "style": style,
                                                 "updated": Date().timeIntervalSince1970 * 1000] as [String: Any]))
            var d = ChatDetail(json: JSON(any: meta.dict))
            d.messages = []
            details[meta.id] = d
            upsertMeta(meta, fromEvent: false)
            return meta.id
        }
        #endif
        let j = try await api.call("POST", "/api/chats", body: body, timeout: 60)
        let d = ChatDetail(json: j["chat"])
        guard !d.meta.id.isEmpty else { throw APIError(status: 0, message: "没有创建成功") }
        details[d.meta.id] = d
        if let last = d.messages.last(where: { $0.role == "assistant" }) { lastAssistant[d.meta.id] = last.trimmed }
        upsertMeta(d.meta, fromEvent: false)
        persistChat(d.meta.id, soon: true)
        return d.meta.id
    }

    func stop(_ id: String) async {
        do { try await api.call("POST", "/api/chats/\(id)/stop") } catch { report(error) }
    }

    func fresh(_ id: String) async {
        do { try await api.call("POST", "/api/chats/\(id)/fresh") } catch { report(error) }
    }

    /// 先改本地（界面立刻变），服务器回来后以服务器为准；失败时改回去。跨境网络等一个来回要几百毫秒，点了不能干等。
    private func applyLocal(_ id: String, _ change: (inout ChatMeta) -> Void) {
        withAnimation(.snappy(duration: 0.25)) {
            if let i = chats.firstIndex(where: { $0.id == id }) { change(&chats[i]) }
            if var d = details[id] {
                change(&d.meta)
                details[id] = d
            }
        }
    }

    func update(_ id: String, _ fields: [String: Any]) async {
        let before = chats.first { $0.id == id } ?? details[id]?.meta
        applyLocal(id) { m in
            if let pinned = fields["pinned"] as? Bool { m.pinned = pinned }
            if let title = fields["title"] as? String, !title.trimmingCharacters(in: .whitespaces).isEmpty { m.title = title }
            if let book = fields["book"] as? String { m.book = book }
        }
        do {
            let j = try await api.call("POST", "/api/chats/\(id)/update", body: fields)
            let meta = ChatMeta(json: j["chat"])
            if !meta.id.isEmpty { upsertMeta(meta, fromEvent: false) }
        } catch {
            if let before { applyLocal(id) { $0 = before } }
            report(error)
        }
    }

    /// 切换模式（可编辑 / 只读）：先改本地，再告诉服务器；也记成新聊天的默认。
    func setStyle(_ id: String, _ style: String) async {
        let previous = chats.first { $0.id == id }?.style ?? details[id]?.meta.style
        applyLocal(id) { $0.style = style }
        defaultStyle = style
        do {
            let j = try await api.call("POST", "/api/chats/\(id)/update", body: ["style": style])
            let meta = ChatMeta(json: j["chat"])
            if !meta.id.isEmpty { upsertMeta(meta, fromEvent: false) }
        } catch {
            if let previous { applyLocal(id) { $0.style = previous } }
            report(error)
        }
    }

    /// 「写进去」：就在这个聊天里让 AI 把聊定的内容写进设定集、大纲、人物卡。messageId 为空 = 以最新一条为准。
    func applyReply(chatId: String, messageId: String?) async throws {
        let rid = Self.requestId()
        let label = messageId == nil ? "写进去" : "把这条写进去"
        withAnimation(.smooth(duration: 0.3)) {
            details[chatId]?.messages.append(ChatMessage(localUser: label, requestId: rid))
        }
        var body: [String: Any] = ["requestId": rid]
        if let messageId { body["apply"] = messageId } else { body["apply"] = true }
        if let style = details[chatId]?.meta.style { body["style"] = style }
        do {
            let j = try await api.call("POST", "/api/chats/\(chatId)/send", body: body, timeout: 60)
            let message = ChatMessage(json: j["message"])
            if !message.id.isEmpty { upsertMessage(message, in: chatId) }
        } catch {
            details[chatId]?.messages.removeAll { $0.pending && $0.requestId == rid }
            throw error
        }
    }

    func setMode(_ id: String, _ mode: String) async {
        let previous = chats.first { $0.id == id }?.mode ?? details[id]?.meta.mode
        applyLocal(id) { $0.mode = mode }
        do {
            let j = try await api.call("POST", "/api/chats/\(id)/mode", body: ["mode": mode])
            let meta = ChatMeta(json: j["chat"])
            if !meta.id.isEmpty { upsertMeta(meta, fromEvent: false) }
        } catch {
            if let previous { applyLocal(id) { $0.mode = previous } }
            report(error)
        }
    }

    func delete(_ id: String) async -> Bool {
        do {
            try await api.call("DELETE", "/api/chats/\(id)")
            api.cache.remove(CacheKey.chat(id))
            withAnimation(.smooth) { chats.removeAll { $0.id == id } }
            details[id] = nil
            lastAssistant[id] = nil
            chatsPath.removeAll { $0 == .chat(id) }
            activities.endMissing(keeping: Set(chats.map(\.id)))
            return true
        } catch {
            report(error)
            return false
        }
    }

    /// 压缩上下文：发 /compact，AI 把前面的对话整理成摘要再继续（和网页版一样）。
    func compact(_ id: String) async {
        do { try await send(text: "/compact", to: id) } catch { report(error) }
    }

    /// 多选删除：按工作区分批调 /api/chats/bulk-delete；在跑的聊天会被跳过。返回给用户看的结果。
    func bulkDelete(_ ids: Set<String>) async -> String {
        let targets = chats.filter { ids.contains($0.id) && !$0.running && !$0.isTask }
        var deleted: [String] = []
        var runningCount = 0
        var failedCount = 0
        for (system, group) in Dictionary(grouping: targets, by: \.system) {
            do {
                let j = try await api.call("POST", "/api/chats/bulk-delete",
                                           body: ["system": system, "book": "", "ids": group.map(\.id)], timeout: 120)
                deleted += j["deleted"].array.compactMap(\.string)
                runningCount += j["running"].array.count
                failedCount += j["failed"].array.count
            } catch {
                report(error)
                failedCount += group.count
            }
        }
        removeChats(deleted)
        let parts = [
            deleted.isEmpty ? nil : "已删除 \(deleted.count) 个聊天",
            runningCount > 0 ? "\(runningCount) 个正在运行，没删" : nil,
            failedCount > 0 ? "\(failedCount) 个删除失败" : nil,
        ].compactMap { $0 }
        return parts.isEmpty ? "没有可删除的聊天" : parts.joined(separator: "，")
    }

    private func removeChats(_ ids: [String]) {
        guard !ids.isEmpty else { return }
        let set = Set(ids)
        for id in ids {
            api.cache.remove(CacheKey.chat(id))
            details[id] = nil
            lastAssistant[id] = nil
        }
        withAnimation(.smooth) { chats.removeAll { set.contains($0.id) } }
        chatsPath.removeAll { route in
            if case .chat(let id) = route { return set.contains(id) }
            return false
        }
        activities.endMissing(keeping: Set(chats.map(\.id)))
        tasksVersion += 1
    }

    /// 永久删除作品（要输入书名确认，服务器同时删掉绑定在这本书上的聊天和任务）。返回删掉的聊天数。
    func deleteBook(system: String, rel: String, confirm: String) async throws -> Int {
        let j = try await api.call("POST", "/api/books/delete", body: ["system": system, "rel": rel, "confirm": confirm], timeout: 120)
        api.cache.remove(CacheKey.chapters(system, rel))
        removeChats(chats.filter { $0.system == system && $0.book == rel }.map(\.id))
        booksVersion[system, default: 0] += 1
        return j["chatsRemoved"].int ?? 0
    }

    /// AI 回复里的文件路径 → 工作区里的相对路径（规则同网页版）。打不开的返回 nil。
    func resolveChatPath(_ raw: String, chat: ChatMeta) -> (path: String, isDir: Bool)? {
        var file = raw
        if file.lowercased().hasPrefix("file://") { file = String(file.dropFirst(7)) }
        file = file.components(separatedBy: CharacterSet(charactersIn: "?#")).first ?? file
        file = file.removingPercentEncoding ?? file
        if file.contains("\\") || file.split(separator: "/").contains("..") || file.hasPrefix("~") { return nil }
        while file.hasPrefix("./") { file.removeFirst(2) }
        let last = file.split(separator: "/").last.map(String.init) ?? file
        let isDir = file.hasSuffix("/") || last.range(of: #"\.[A-Za-z0-9]{1,6}$"#, options: .regularExpression) == nil
        while file.hasSuffix("/") { file.removeLast() }
        if file.hasPrefix("/") {
            var root = system(chat.system)?.dir ?? ""
            while root.hasSuffix("/") { root.removeLast() }
            guard !root.isEmpty else { return nil }
            if file == root { return ("", true) }
            guard file.hasPrefix(root + "/") else { return nil }
            file = String(file.dropFirst(root.count + 1))
        } else if !chat.book.isEmpty && !file.hasPrefix(chat.book + "/") {
            // 「正文/第0001章.md」这类书内路径：补上书的目录
            let first = file.split(separator: "/").first.map(String.init) ?? file
            let inBook: Set<String> = ["正文", "大纲", "支线", "约束", "设定集", "设定", "审查报告", "参考原文", "追踪", "_设定草稿", ".webnovel", ".story-system"]
            if inBook.contains(first) || !file.contains("/") { file = chat.book + "/" + file }
        }
        return (file, isDir)
    }

    func cancelTask(_ id: String) async {
        do { try await api.call("POST", "/api/chats/\(id)/cancel") } catch { report(error) }
    }

    /// 剧情讨论 → 应用最新一条建议，返回新开的执行聊天。
    func applyDiscussion(chatId: String, messageId: String, note: String) async throws -> String {
        var body: [String: Any] = ["message": messageId, "confirm": true]
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { body["note"] = trimmed }
        let j = try await api.call("POST", "/api/chats/\(chatId)/apply", body: body, timeout: 60)
        let meta = ChatMeta(json: j["chat"])
        if !meta.id.isEmpty { upsertMeta(meta, fromEvent: false) }
        return meta.id
    }

    // MARK: - 任务

    func cachedTasks(system: String?) -> [TaskItem]? {
        let key = CacheKey.tasks(system?.isEmpty == false ? system : nil)
        return cache.json(key).map { $0["tasks"].array.map(TaskItem.init(json:)) }
    }

    func loadTasks(system: String?) async throws -> [TaskItem] {
        var query: [String: String] = [:]
        if let system, !system.isEmpty { query["system"] = system }
        let key = CacheKey.tasks(system?.isEmpty == false ? system : nil)
        if demoMode { return cachedTasks(system: system) ?? [] }
        return try await api.get("/api/tasks", query: query, cacheKey: key)["tasks"].array.map(TaskItem.init(json:))
    }

    func createTask(system: String, type: String, params: [String: String], selection: EngineSelection) async throws -> (id: String, position: Int) {
        var body = selection.fields
        body["system"] = system
        body["type"] = type
        body["params"] = params
        let j = try await api.call("POST", "/api/tasks", body: body, timeout: 60)
        let meta = ChatMeta(json: j["chat"])
        if !meta.id.isEmpty { upsertMeta(meta, fromEvent: false) }
        tasksVersion += 1
        return (meta.id, j["position"].int ?? 0)
    }

    // MARK: - 作品与文件

    func cachedBooks(_ system: String) -> [Book]? {
        cache.json(CacheKey.books(system)).map { $0["books"].array.map { Book(system: system, json: $0) } }
    }

    func loadBooks(_ system: String) async throws -> [Book] {
        if demoMode { return cachedBooks(system) ?? [] }
        return try await api.get("/api/books", query: ["system": system], cacheKey: CacheKey.books(system))["books"].array
            .map { Book(system: system, json: $0) }
    }

    func cachedChapters(system: String, book: String) -> [Chapter]? {
        cache.json(CacheKey.chapters(system, book)).map { $0["chapters"].array.map(Chapter.init(json:)) }
    }

    func loadChapters(system: String, book: String) async throws -> [Chapter] {
        if demoMode { return cachedChapters(system: system, book: book) ?? [] }
        return try await api.get("/api/chapters", query: ["system": system, "book": book],
                          cacheKey: CacheKey.chapters(system, book))["chapters"].array.map(Chapter.init(json:))
    }

    func cachedFiles(system: String, path: String, all: Bool = false) -> [FileEntry]? {
        cache.json(CacheKey.files(system, path, all: all)).map { $0["entries"].array.map(FileEntry.init(json:)) }
    }

    func listFiles(system: String, path: String, all: Bool = false) async throws -> [FileEntry] {
        if demoMode { return cachedFiles(system: system, path: path, all: all) ?? [] }
        var query = ["system": system, "path": path]
        if all { query["all"] = "1" }
        return try await api.get("/api/files", query: query, cacheKey: CacheKey.files(system, path, all: all))["entries"].array
            .map(FileEntry.init(json:))
    }

    func cachedFile(system: String, path: String) -> FileContent? {
        guard let j = cache.json(CacheKey.file(system, path)), j["text"].string != nil else { return nil }
        return FileContent(json: j)
    }

    func isFileCached(system: String, path: String) -> Bool {
        cache.contains(CacheKey.file(system, path))
    }

    func readFile(system: String, path: String) async throws -> FileContent {
        if demoMode, let cached = cachedFile(system: system, path: path) { return cached }
        return FileContent(json: try await api.get("/api/file", query: ["system": system, "path": path],
                                            cacheKey: CacheKey.file(system, path), timeout: 60))
    }

    /// 后台预读一章（阅读器翻页用），失败就算了。
    func prefetchFile(system: String, path: String) {
        guard !demoMode, !path.isEmpty, !isFileCached(system: system, path: path) else { return }
        Task { _ = try? await readFile(system: system, path: path) }
    }

    func saveFile(system: String, path: String, text: String, mtime: Double, note: String = "") async throws -> Double {
        var body: [String: Any] = ["system": system, "path": path, "text": text]
        if mtime > 0 { body["mtime"] = mtime }
        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedNote.isEmpty { body["note"] = String(trimmedNote.prefix(200)) }
        let j = try await api.call("PUT", "/api/file", body: body, timeout: 60)
        let newMtime = j["mtime"].double ?? 0
        // 缓存里换成刚保存的版本，阅读器马上看到改动
        cache.store(CacheKey.file(system, path), json: JSON(any: [
            "path": path, "text": text, "mtime": newMtime, "words": Fmt.countWords(text),
        ] as [String: Any]))
        return newMtime
    }

    // MARK: - 书稿版本

    func cachedVersions(system: String, book: String) -> [VersionSummary]? {
        cache.json("versions/\(system)/\(book)").map { $0["versions"].array.map(VersionSummary.init(json:)) }
    }

    func loadVersions(system: String, book: String, chapter: String = "") async throws -> [VersionSummary] {
        if demoMode { return cachedVersions(system: system, book: book) ?? [] }
        var query = ["system": system, "book": book]
        if !chapter.isEmpty { query["chapter"] = chapter }
        let key = chapter.isEmpty ? "versions/\(system)/\(book)" : nil
        return try await api.get("/api/manuscripts", query: query, cacheKey: key)["versions"].array.map(VersionSummary.init(json:))
    }

    func loadVersion(system: String, book: String, id: String) async throws -> VersionDetail {
        if demoMode, let cached = cachedVersion(system: system, book: book, id: id) { return cached }
        return VersionDetail(json: try await api.get("/api/manuscripts", query: ["system": system, "book": book, "id": id],
                                              cacheKey: "version/\(system)/\(book)/\(id)", timeout: 60))
    }

    func cachedVersion(system: String, book: String, id: String) -> VersionDetail? {
        cache.json("version/\(system)/\(book)/\(id)").map(VersionDetail.init(json:))
    }

    /// 采用某一稿（原稿 / 润色稿 / 深度稿），服务器会把它写回正文。
    func chooseVersion(system: String, book: String, id: String, choice: String) async throws {
        try await api.call("POST", "/api/manuscripts", body: ["system": system, "book": book, "id": id, "choice": choice], timeout: 60)
        booksVersion[system, default: 0] += 1
    }

    /// 基于某一稿手工修改：服务器另存一条手工修改记录并写回正文。
    func saveVersionEdit(system: String, book: String, id: String, sourceVariant: String, text: String, note: String) async throws -> Bool {
        let j = try await api.call("POST", "/api/manuscripts", body: [
            "system": system, "book": book, "id": id, "saveEdit": true, "sourceVariant": sourceVariant,
            "text": text, "note": String(note.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200)),
        ], timeout: 60)
        booksVersion[system, default: 0] += 1
        return !j["unchanged"].bool
    }

    func deleteVersion(system: String, book: String, id: String) async throws {
        try await api.call("POST", "/api/manuscripts", body: ["system": system, "book": book, "id": id, "remove": true])
        api.cache.remove("version/\(system)/\(book)/\(id)")
        booksVersion[system, default: 0] += 1
    }

    /// 下载整本书的某一稿（txt），存到临时目录给分享面板用。
    func downloadVersion(system: String, book: String, id: String, variant: String, label: String) async throws -> URL {
        let data = try await api.raw("GET", "/api/manuscripts", query: ["system": system, "book": book, "id": id, "download": variant], timeout: 300)
        let name = (book.split(separator: "/").last.map(String.init) ?? book) + "-" + label + ".txt"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try data.write(to: url, options: .atomic)
        return url
    }

    func clearWriterHistory(system: String, book: String, chapter: Int) async throws {
        try await api.call("POST", "/api/chapters/writer-history/clear", body: ["system": system, "book": book, "chapter": chapter])
        booksVersion[system, default: 0] += 1
    }

    // MARK: - 参考原文

    func cachedRefs(book: String) -> RefsInfo? {
        cache.json("refs/" + book).map(RefsInfo.init(json:))
    }

    func loadRefs(book: String) async throws -> RefsInfo {
        RefsInfo(json: try await api.get("/api/refs", query: ["system": "webnovel", "book": book], cacheKey: "refs/" + book))
    }

    func saveRefBudget(book: String, tokens: Int) async throws {
        try await api.call("POST", "/api/refs/budget", body: ["book": book, "tokens": tokens])
    }

    func deleteRef(book: String, name: String) async throws {
        try await api.call("POST", "/api/refs/delete", body: ["system": "webnovel", "book": book, "name": name])
    }

    // MARK: - 拆解与文件修改记录

    func loadAnalysis(book: String) async throws -> JSON {
        try await api.get("/api/analysis", query: book.isEmpty ? [:] : ["book": book], cacheKey: "analysis/" + book)
    }

    func cachedAnalysis(book: String) -> JSON? { cache.json("analysis/" + book) }

    func fileHistory(system: String, path: String) async throws -> JSON {
        try await api.get("/api/file/history", query: ["system": system, "path": path])
    }

    func fileRecord(system: String, path: String, id: String) async throws -> JSON {
        try await api.get("/api/file/history", query: ["system": system, "path": path, "id": id], timeout: 60)
    }

    /// 普通文件恢复到某条记录的修改前 / 修改后（当前内容会先另存一条记录）。
    func restoreFile(system: String, path: String, id: String, variant: String) async throws {
        try await api.call("POST", "/api/file/restore", body: ["system": system, "path": path, "id": id, "variant": variant])
        api.cache.remove(CacheKey.file(system, path))
    }

    // MARK: - AI 朗读（/api/reader/*，同网页版阅读页）

    func readerSettings() async throws -> JSON {
        try await api.get("/api/reader/settings", cacheKey: "reader/settings")
    }

    func saveReaderKey(_ key: String) async throws {
        try await api.call("PUT", "/api/reader/settings", body: ["apiKey": key.trimmingCharacters(in: .whitespacesAndNewlines)])
    }

    func readerChapter(system: String, book: String, file: String) async throws -> JSON {
        try await api.get("/api/reader/chapter", query: ["system": system, "book": book, "file": file], timeout: 60)
    }

    func audioState(_ id: String) async throws -> JSON {
        try await api.call("GET", "/api/reader/audio/state", query: ["id": id])
    }

    func synthesize(system: String, book: String, file: String, revision: String, index: Int, retry: Bool) async throws -> JSON {
        try await api.call("POST", "/api/reader/synthesize", body: [
            "system": system, "book": book, "file": file, "revision": revision, "index": index, "retry": retry,
        ], timeout: 60)
    }

    func chapterAudio(system: String, book: String, file: String, revision: String, retry: Bool) async throws -> JSON {
        try await api.call("POST", "/api/reader/chapter-audio", body: [
            "system": system, "book": book, "file": file, "revision": revision, "retry": retry,
        ], timeout: 60)
    }

    func inferCast(system: String, book: String, file: String, revision: String) async throws {
        try await api.call("POST", "/api/reader/cast/infer", body: [
            "system": system, "book": book, "file": file, "revision": revision,
        ], timeout: 180)
    }

    func saveCast(system: String, book: String, file: String, revision: String,
                  roles: [String: String], assignments: [String: String]) async throws {
        try await api.call("PUT", "/api/reader/cast", body: [
            "system": system, "book": book, "file": file, "revision": revision, "roles": roles, "assignments": assignments,
        ], timeout: 60)
    }

    private nonisolated static var audioDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("StudioAudio", isDirectory: true)
    }

    /// 本机缓存总大小：接口缓存 + 朗读音频。
    func cacheUsage() async -> Int {
        let base = await cache.diskUsage()
        let dir = Self.audioDirectory
        let audio = await Task.detached(priority: .utility) { () -> Int in
            let urls = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey])) ?? []
            return urls.reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
        }.value
        return base + audio
    }

    func clearAllCaches() async {
        await cache.clearAll()
        let dir = Self.audioDirectory
        _ = await Task.detached(priority: .utility) { try? FileManager.default.removeItem(at: dir) }.value
    }

    /// 朗读音频下载到本机（Application Support/StudioAudio），同一段只下一次，断网也能重听。
    func audioFile(_ id: String) async throws -> URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("StudioAudio", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appendingPathComponent(id + ".wav")
        if FileManager.default.fileExists(atPath: file.path) { return file }
        let data = try await api.raw("GET", "/api/reader/audio", query: ["id": id], timeout: 600)
        try data.write(to: file, options: .atomic)
        var url = file
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
        return file
    }

    // MARK: - 设置（和网页版共用服务器上的配置）

    func loadServerSettings() async throws -> JSON {
        try await api.get("/api/settings")
    }

    /// 检索服务等环境变量。密钥显示成掩码，原样传回表示不改。
    func saveEnv(system: String, rows: [(key: String, value: String)]) async throws {
        try await api.call("POST", "/api/settings/env", body: [
            "system": system, "merge": true, "rows": rows.map { ["key": $0.key, "value": $0.value] },
        ])
    }

    func loadAccountsList() async throws -> JSON {
        try await api.get("/api/accounts")
    }

    /// 保存服务商账号（订阅账号是内置的，不在列表里）。
    func saveAccounts(list: [[String: Any]], defaultId: String) async throws {
        let j = try await api.call("POST", "/api/accounts", body: ["list": list, "default": defaultId], timeout: 60)
        bootstrap?.accounts = j["accounts"].array.map(NamedOption.init(json:)).filter { !$0.id.isEmpty }
        bootstrap?.defaultAccount = j["default"].str
    }

    /// 用这个账号真跑一次最短的调用，确认地址、密钥、模型都对（最多两分钟）。
    func testAccount(id: String) async throws -> (ok: Bool, message: String) {
        let j = try await api.call("POST", "/api/accounts/test", body: ["id": id], timeout: 150)
        return (j["ok"].bool, j["message"].string ?? (j["ok"].bool ? "可以用" : "不可用"))
    }

    func checkAIStudio() async throws -> (ok: Bool, message: String) {
        let j = try await api.call("POST", "/api/settings/gemini-check", body: [:], timeout: 60)
        let status = j["status"].str
        return (status == "ok" || status == "busy", j["message"].string ?? "检查失败")
    }

    /// 重新从服务器上的 Antigravity CLI 读模型列表。
    func refreshAgyModels() async throws -> Int {
        let j = try await api.call("POST", "/api/settings/antigravity-models", body: [:], timeout: 40)
        let models = j["models"].array.map(NamedOption.init(json:)).filter { !$0.id.isEmpty }
        bootstrap?.agyModels = models
        return models.count
    }

    func aiStudioSchemas() async throws -> JSON {
        try await api.get("/api/settings/ai-studio-structure", timeout: 60)["schemas"]
    }

    func loadPromptDocs() async throws -> [JSON] {
        try await api.get("/api/settings/prompts")["prompts"].array
    }

    func savePromptDoc(id: String, text: String) async throws {
        try await api.call("POST", "/api/settings/prompts", body: ["id": id, "text": text])
    }

    func resetPromptDoc(id: String) async throws {
        try await api.call("POST", "/api/settings/prompts", body: ["id": id, "reset": true])
    }

    func loadPolishPrompt(system: String) async throws -> (text: String, revision: String) {
        let j = try await api.get("/api/polish-prompt", query: ["system": system])
        return (j["text"].str, j["revision"].str)
    }

    /// 保存润色提示词；别处改过时服务器回 409（版本号对不上）。
    func savePolishPrompt(system: String, text: String, revision: String) async throws -> String {
        let j = try await api.call("PUT", "/api/polish-prompt", body: ["system": system, "text": text, "revision": revision])
        return j["revision"].str
    }

    /// 把自己写的规则追加到润色提示词的「## 选段提炼」小节（同网页版：已有的不重复写，冲突时读最新版再追加一次）。
    func appendPolishRules(system: String, rules: [String]) async throws -> Int {
        for attempt in 0..<2 {
            let current = try await loadPolishPrompt(system: system)
            let result = Self.appendRules(current.text, rules)
            if result.added == 0 { return 0 }
            do {
                _ = try await savePolishPrompt(system: system, text: result.text, revision: current.revision)
                return result.added
            } catch let e as APIError where e.status == 409 && attempt == 0 {
                continue
            }
        }
        return 0
    }

    static func appendRules(_ text: String, _ rules: [String]) -> (text: String, added: Int) {
        let heading = "## 选段提炼"
        func normalized(_ rule: String) -> String {
            var r = rule.trimmingCharacters(in: .whitespaces)
            if r.hasPrefix("- ") || r.hasPrefix("* ") { r.removeFirst(2) }
            while let last = r.last, "。！!".contains(last) || last.isWhitespace { r.removeLast() }
            return r.trimmingCharacters(in: .whitespaces)
        }
        var existing = Set(text.components(separatedBy: "\n").map(normalized))
        var added: [String] = []
        for rule in rules {
            let key = normalized(rule)
            if key.isEmpty || existing.contains(key) { continue }
            existing.insert(key)
            added.append(rule)
        }
        guard !added.isEmpty else { return (text, 0) }
        let bullets = added.map { "- " + $0 }.joined(separator: "\n")
        var trimmed = text
        while let last = trimmed.last, last.isWhitespace { trimmed.removeLast() }
        var lines = trimmed.components(separatedBy: "\n")
        guard let at = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == heading }) else {
            return ([trimmed, heading, bullets].filter { !$0.isEmpty }.joined(separator: "\n\n") + "\n", added.count)
        }
        guard let next = lines.indices.first(where: { $0 > at && ($0 < lines.count) && lines[$0].range(of: #"^#{1,2}\s"#, options: .regularExpression) != nil }) else {
            return (trimmed + "\n" + bullets + "\n", added.count)
        }
        var before = lines[..<next].joined(separator: "\n")
        while let last = before.last, last.isWhitespace { before.removeLast() }
        lines = Array(lines[next...])
        return (before + "\n" + bullets + "\n\n" + lines.joined(separator: "\n") + "\n", added.count)
    }

    func upload(system: String, dir: String, name: String, data: Data) async throws {
        try await api.call("POST", "/api/upload", body: [
            "system": system, "dir": dir, "name": name, "data": data.base64EncodedString(),
        ], timeout: 300)
    }

    func mkdir(system: String, path: String) async throws {
        try await api.call("POST", "/api/mkdir", body: ["system": system, "path": path])
    }
}

/// 通知点开后跳到对应聊天。
final class NotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationDelegate()
    var onOpen: (@MainActor (String) -> Void)?

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let id = response.notification.request.content.userInfo["chat"] as? String
        completionHandler()
        guard let id else { return }
        Task { @MainActor in self.onOpen?(id) }
    }
}
