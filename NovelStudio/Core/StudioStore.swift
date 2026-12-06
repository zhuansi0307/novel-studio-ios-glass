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
}

enum ConnectionState: Equatable {
    case idle, connecting, online
    case offline(String)
}

struct NewChatPreset: Equatable {
    var system: String?
    var book: String?
    var mode: String?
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

    // 界面
    var selectedTab: AppTab = .chats
    var chatsPath: [Route] = []
    var showNewChat = false
    var newChatPreset: NewChatPreset? = nil
    var toast: String? = nil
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

    @ObservationIgnored private var seq = 0
    @ObservationIgnored private var epoch = ""
    @ObservationIgnored private var pollTask: Task<Void, Never>?
    @ObservationIgnored private var bgTask: UIBackgroundTaskIdentifier = .invalid
    @ObservationIgnored private(set) var isActive = true
    /// 调试构建的离线演示模式（不发任何网络请求）。
    @ObservationIgnored var demoMode = false

    init() {
        let d = UserDefaults.standard
        d.register(defaults: ["pref.liveActivities": true, "pref.notify": true, "pref.model": "opus", "pref.effort": ""])
        serverText = StudioCredentials.serverString ?? ""
        liveActivitiesEnabled = d.bool(forKey: "pref.liveActivities")
        notifyEnabled = d.bool(forKey: "pref.notify")
        defaultModel = d.string(forKey: "pref.model") ?? "opus"
        defaultEffort = d.string(forKey: "pref.effort") ?? ""
        let token = StudioCredentials.token
        isLoggedIn = token != nil && StudioCredentials.server != nil
        api.baseURL = StudioCredentials.server
        api.token = token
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

    func system(_ id: String) -> StudioSystem? { systems.first { $0.id == id } }
    func systemShort(_ id: String) -> String { system(id)?.short ?? id }
    func commands(for system: String) -> [StudioCommand] { self.system(system)?.commands ?? [] }
    func modelName(_ id: String) -> String { models.first { $0.id == id }?.name ?? (id.isEmpty ? "默认模型" : id) }
    func effortName(_ id: String) -> String { efforts.first { $0.id == id }?.name ?? id }

    func modelLabel(_ meta: ChatMeta) -> String {
        if meta.engine == "antigravity" {
            return meta.mainModel.isEmpty ? "Antigravity" : "Antigravity · " + meta.mainModel
        }
        return modelName(meta.model) + (meta.effort.isEmpty ? "" : " · " + effortName(meta.effort))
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
        StudioCredentials.save(server: normalized, token: token)
        api.token = token
        serverText = normalized
        isLoggedIn = true
        if notifyEnabled { requestNotificationPermission() }
        await start()
    }

    func logout() {
        demoMode = false
        pollTask?.cancel()
        pollTask = nil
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
        logout()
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
            let b = Bootstrap(json: try await api.call("GET", "/api/bootstrap"))
            bootstrap = b
            seq = b.seq
            epoch = b.epoch
            chats = sortChats(b.chats)
            connection = .online
            for id in details.keys { await loadChat(id) }
        } catch {
            handleBackground(error)
        }
    }

    func report(_ error: Error) {
        if let e = error as? APIError, e.isUnauthorized { expire(); return }
        if (error as? URLError)?.code == .cancelled || error is CancellationError { return }
        toast = error.localizedDescription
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
                if bootstrap == nil {
                    await reloadBootstrap()
                    if bootstrap == nil { throw APIError(status: 0, message: "连不上写作台") }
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
            chats.removeAll { $0.id == id }
            details[id] = nil
            lastAssistant[id] = nil
            activities.endMissing(keeping: Set(chats.map(\.id)))
            tasksVersion += 1
        case "books":
            let system = data["system"].str
            booksVersion[system, default: 0] += 1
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
            if isLoggedIn && bootstrap != nil {
                startPolling()
                Task { await seedActivities() }
            }
        case .background:
            isActive = false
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

    func fetchChat(_ id: String) async throws -> ChatDetail {
        ChatDetail(json: try await api.call("GET", "/api/chats/\(id)")["chat"])
    }

    func loadChat(_ id: String) async {
        guard !demoMode else { return }
        do {
            var d = try await fetchChat(id)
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
        } catch {
            if let e = error as? APIError, e.status == 404 {
                chats.removeAll { $0.id == id }
                details[id] = nil
            }
            report(error)
        }
    }

    func send(text: String, to chatId: String) async throws {
        guard let d = details[chatId] else { return }
        let rid = Self.requestId()
        details[chatId]?.messages.append(ChatMessage(localUser: text, requestId: rid))
        do {
            let j = try await api.call("POST", "/api/chats/\(chatId)/send",
                                       body: ["text": text, "mode": d.meta.mode, "requestId": rid], timeout: 60)
            let message = ChatMessage(json: j["message"])
            if !message.id.isEmpty { upsertMessage(message, in: chatId) }
        } catch {
            details[chatId]?.messages.removeAll { $0.pending && $0.requestId == rid }
            throw error
        }
    }

    func createChat(system: String, book: String, model: String, effort: String, mode: String, text: String) async throws -> String {
        var body: [String: Any] = ["system": system, "book": book, "model": model, "effort": effort,
                                   "mode": mode, "requestId": Self.requestId()]
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { body["text"] = trimmed }
        let j = try await api.call("POST", "/api/chats", body: body, timeout: 60)
        let d = ChatDetail(json: j["chat"])
        guard !d.meta.id.isEmpty else { throw APIError(status: 0, message: "没有创建成功") }
        details[d.meta.id] = d
        if let last = d.messages.last(where: { $0.role == "assistant" }) { lastAssistant[d.meta.id] = last.trimmed }
        upsertMeta(d.meta, fromEvent: false)
        return d.meta.id
    }

    func stop(_ id: String) async {
        do { try await api.call("POST", "/api/chats/\(id)/stop") } catch { report(error) }
    }

    func fresh(_ id: String) async {
        do { try await api.call("POST", "/api/chats/\(id)/fresh") } catch { report(error) }
    }

    func update(_ id: String, _ fields: [String: Any]) async {
        do {
            let j = try await api.call("POST", "/api/chats/\(id)/update", body: fields)
            let meta = ChatMeta(json: j["chat"])
            if !meta.id.isEmpty { upsertMeta(meta, fromEvent: false) }
        } catch { report(error) }
    }

    func setMode(_ id: String, _ mode: String) async {
        do {
            let j = try await api.call("POST", "/api/chats/\(id)/mode", body: ["mode": mode])
            let meta = ChatMeta(json: j["chat"])
            if !meta.id.isEmpty { upsertMeta(meta, fromEvent: false) }
        } catch { report(error) }
    }

    func delete(_ id: String) async -> Bool {
        do {
            try await api.call("DELETE", "/api/chats/\(id)")
            chats.removeAll { $0.id == id }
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

    func loadTasks(system: String?) async throws -> [TaskItem] {
        var query: [String: String] = [:]
        if let system, !system.isEmpty { query["system"] = system }
        return try await api.call("GET", "/api/tasks", query: query)["tasks"].array.map(TaskItem.init(json:))
    }

    func createTask(system: String, type: String, params: [String: String], model: String, effort: String) async throws -> (id: String, position: Int) {
        let j = try await api.call("POST", "/api/tasks", body: [
            "system": system, "type": type, "params": params, "model": model, "effort": effort,
        ], timeout: 60)
        let meta = ChatMeta(json: j["chat"])
        if !meta.id.isEmpty { upsertMeta(meta, fromEvent: false) }
        tasksVersion += 1
        return (meta.id, j["position"].int ?? 0)
    }

    // MARK: - 作品与文件

    func loadBooks(_ system: String) async throws -> [Book] {
        try await api.call("GET", "/api/books", query: ["system": system])["books"].array.map { Book(system: system, json: $0) }
    }

    func loadChapters(system: String, book: String) async throws -> [Chapter] {
        try await api.call("GET", "/api/chapters", query: ["system": system, "book": book])["chapters"].array.map(Chapter.init(json:))
    }

    func listFiles(system: String, path: String, all: Bool = false) async throws -> [FileEntry] {
        var query = ["system": system, "path": path]
        if all { query["all"] = "1" }
        return try await api.call("GET", "/api/files", query: query)["entries"].array.map(FileEntry.init(json:))
    }

    func readFile(system: String, path: String) async throws -> FileContent {
        FileContent(json: try await api.call("GET", "/api/file", query: ["system": system, "path": path], timeout: 60))
    }

    func saveFile(system: String, path: String, text: String, mtime: Double) async throws -> Double {
        var body: [String: Any] = ["system": system, "path": path, "text": text]
        if mtime > 0 { body["mtime"] = mtime }
        let j = try await api.call("PUT", "/api/file", body: body, timeout: 60)
        return j["mtime"].double ?? 0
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
