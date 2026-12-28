import ActivityKit
import SwiftUI

struct SettingsView: View {
    @Environment(StudioStore.self) private var store
    @AppStorage("reader.fontSize") private var fontSize: Double = 19
    @AppStorage("reader.serif") private var serif = true
    @AppStorage("pref.liveBackground") private var liveBackground = true
    @AppStorage("pref.theme") private var theme = "auto"
    @AppStorage("pref.backdrop") private var backdrop = "color"
    @AppStorage("gallery.reveal") private var galleryReveal = true
    @State private var confirmLogout = false
    @State private var cacheBytes: Int? = nil
    @State private var clearing = false

    private func engineSummary(_ system: String) -> String {
        let main = store.workspaceMain(system)
        return main.isAntigravity ? "Antigravity · " + store.agyName(main.model) : "Claude · " + store.modelName(store.defaultModel)
    }

    private var appVersion: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let b = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "\(v) (\(b))"
    }

    var body: some View {
        @Bindable var store = store
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 14) {
                        AppGlyph(size: 54)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("写作台").font(.title3.bold())
                            HStack(spacing: 6) {
                                ConnectionDot()
                                Text(store.connectionLabel)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                        }
                    }
                    .padding(.vertical, 6)
                    LabeledContent("服务器") {
                        Text(store.serverText)
                            .font(.footnote.monospaced())
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Button("重新连接", systemImage: "arrow.clockwise") {
                        Task { await store.start() }
                    }
                }
                .glassRows()

                Section {
                    Toggle(isOn: $store.liveActivitiesEnabled) {
                        Label("灵动岛与锁屏实时活动", systemImage: "circle.dashed.inset.filled")
                    }
                    Toggle(isOn: $store.notifyEnabled) {
                        Label("AI 完成时通知", systemImage: "bell.badge")
                    }
                    if !ActivityAuthorizationInfo().areActivitiesEnabled {
                        Label("系统设置里关闭了本 App 的实时活动", systemImage: "exclamationmark.triangle")
                            .font(.footnote)
                            .foregroundStyle(.orange)
                    }
                } header: {
                    Text("实时活动")
                } footer: {
                    Text("AI 在跑时，灵动岛显示当前步骤和计时，展开后可以直接停止。iOS 只允许 App 在前台和刚切到后台的一小段时间里刷新内容；锁屏久了计时照走，步骤会在下次打开 App 时补上。")
                }
                .glassRows()

                Section {
                    ForEach(store.systems) { s in
                        NavigationLink {
                            WorkspaceDefaultsView(system: s.id)
                        } label: {
                            LabeledContent {
                                Text(engineSummary(s.id))
                                    .lineLimit(1)
                            } label: {
                                Label(s.short + "工作区", systemImage: s.id == "ohstory" ? "sparkles.rectangle.stack" : "book")
                            }
                        }
                    }
                } header: {
                    Text("模型与写手（工作区默认）")
                } footer: {
                    Text("新聊天和新任务默认用这里的主任务引擎（Claude Code 或 Antigravity CLI）和正文写手；和网页版共用，改了两边都生效。在聊天里点模型标签改也是改这一份，全部聊天一起生效。")
                }
                .glassRows()

                Section {
                    NavigationLink { AccountsView() } label: {
                        Label("连接与账号", systemImage: "person.badge.key")
                    }
                    NavigationLink { WriterServicesView() } label: {
                        Label("写手服务（AI Studio、Antigravity）", systemImage: "server.rack")
                    }
                    NavigationLink { RetrievalSettingsView(system: "webnovel") } label: {
                        Label("原创检索", systemImage: "magnifyingglass")
                    }
                    NavigationLink { RetrievalSettingsView(system: "ohstory") } label: {
                        Label("二创检索", systemImage: "magnifyingglass")
                    }
                    NavigationLink { PromptDocsView() } label: {
                        Label("提示词（写手说明、润色提示词）", systemImage: "text.quote")
                    }
                } header: {
                    Text("写作台设置")
                } footer: {
                    Text("这些设置存在服务器上，和网页版共用，改了两边都生效。")
                }
                .glassRows()

                Section {
                    Picker("外观", selection: $theme) {
                        Text("跟随系统").tag("auto")
                        Text("浅色").tag("light")
                        Text("深色").tag("dark")
                    }
                    .pickerStyle(.segmented)
                    Picker("背景", selection: $backdrop) {
                        Text("彩色 / 插画").tag("color")
                        Text("黑白墨水").tag("ink")
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text("外观")
                } footer: {
                    Text("黑白墨水：浅色是白纸黑墨，深色是黑底白墨。选了墨水就不显示插画，换回来插画还在。")
                }
                .glassRows()

                Section {
                    Toggle("每次打开换上新插画", isOn: $galleryReveal)
                    NavigationLink {
                        GalleryView()
                    } label: {
                        HStack {
                            Label("插画图库", systemImage: "photo.on.rectangle.angled")
                            Spacer()
                            if store.galleryGenerating {
                                Text("正在画…").font(.caption).foregroundStyle(.secondary)
                            } else if !store.gallery.isEmpty {
                                Text("\(store.gallery.count) 张").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    if store.backgroundImage != nil {
                        Button("恢复渐变背景", systemImage: "circle.lefthalf.filled") { store.clearBackground() }
                    }
                } header: {
                    Text("插画背景")
                } footer: {
                    Text("服务器用 Gemini 网页按人物卡画插画（不画主角），始终备好一张新的。每次打开直接换成背景，不挡界面：背景先清晰，透过玻璃能看清，一两秒后像 iOS 桌面一样慢慢模糊下去；换上后就在后台画下一张。喜欢的在图库里点「用作背景」固定，固定后不再自动换。图都存在本机。")
                }
                .glassRows()

                Section("阅读") {
                    Stepper(value: $fontSize, in: 14...32, step: 1) {
                        Text("正文字号 \(Int(fontSize))")
                    }
                    Toggle("衬线字体（宋体风格）", isOn: $serif)
                }
                .glassRows()

                Section {
                    Toggle(isOn: $liveBackground) {
                        Label("流动背景", systemImage: "drop.halffull")
                    }
                    Toggle(isOn: $store.prefetchEnabled) {
                        Label("启动时预载最近聊天", systemImage: "bolt.horizontal")
                    }
                    Toggle(isOn: $store.offlineBooksEnabled) {
                        Label("所有作品自动离线", systemImage: "books.vertical")
                    }
                    LabeledContent {
                        if let cacheBytes {
                            Text(Fmt.bytes(cacheBytes))
                                .monospacedDigit()
                                .contentTransition(.numericText(value: Double(cacheBytes)))
                        } else {
                            ProgressView().controlSize(.small)
                        }
                    } label: {
                        Label("本机缓存", systemImage: "internaldrive")
                    }
                    Button(role: .destructive) {
                        clearing = true
                        Task {
                            await store.clearAllCaches()
                            withAnimation { cacheBytes = 0 }
                            clearing = false
                            store.toast = "缓存已清除"
                        }
                    } label: {
                        Label(clearing ? "正在清除…" : "清除缓存", systemImage: "trash")
                    }
                    .disabled(clearing)
                } header: {
                    Text("缓存与动效")
                } footer: {
                    Text("聊天记录、书架、章节和文件都存在本机：打开先显示缓存，后台再同步最新内容，断网也能看。缓存不设上限，系统空间紧张时也不会被清掉，只有点「清除缓存」或退出登录才删。「所有作品自动离线」会在后台把每本书的章节都下到本机，之后只下新写的和改过的章；AI 写完新章几秒后自动下好。流动背景在系统开启「减弱动态效果」时自动静止。")
                }
                .glassRows()

                Section {
                    Button("退出登录", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {
                        confirmLogout = true
                    }
                } footer: {
                    Text("版本 \(appVersion)")
                }
                .glassRows()
            }
            .scrollContentBackground(.hidden)
            .ambientBackground()
            .navigationTitle("设置")
            .confirmationDialog("退出登录？", isPresented: $confirmLogout, titleVisibility: .visible) {
                Button("退出", role: .destructive) { store.logout() }
            } message: {
                Text("会同时清掉本机缓存。")
            }
            .task { cacheBytes = await store.cacheUsage() }
        }
    }
}

struct SearchTab: View {
    @Environment(StudioStore.self) private var store
    @State private var query = ""
    @State private var path: [Route] = []
    @State private var books: [Book] = []

    private var q: String { query.trimmingCharacters(in: .whitespaces).lowercased() }

    private var matchingChats: [ChatMeta] {
        guard !q.isEmpty else { return Array(store.chats.prefix(10)) }
        return store.chats.filter {
            $0.title.lowercased().contains(q) || $0.book.lowercased().contains(q) || ($0.taskLabel ?? "").contains(q)
        }
    }

    private var matchingBooks: [Book] {
        guard !q.isEmpty else { return [] }
        return books.filter { $0.name.lowercased().contains(q) || $0.rel.lowercased().contains(q) }
    }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if !matchingBooks.isEmpty {
                    Section("作品") {
                        ForEach(matchingBooks) { book in
                            NavigationLink(value: Route.book(book)) {
                                HStack(spacing: 12) {
                                    SystemBadge(system: book.system, short: store.systemShort(book.system), size: 32)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(book.name)
                                        Text("\(book.kindLabel) · \(Fmt.words(book.words))")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }
                    .glassRows()
                }
                Section(q.isEmpty ? "最近的聊天与任务" : "聊天与任务") {
                    ForEach(matchingChats) { chat in
                        NavigationLink(value: Route.chat(chat.id)) {
                            HStack(spacing: 12) {
                                SystemBadge(system: chat.system, short: store.systemShort(chat.system), discussion: chat.isDiscussion, size: 32)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(chat.title).lineLimit(1)
                                    Text([chat.taskLabel ?? "", chat.bookName].filter { !$0.isEmpty }.joined(separator: " · "))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer()
                                if chat.running { ProgressView().controlSize(.small) }
                            }
                        }
                    }
                }
                .glassRows()
            }
            .scrollContentBackground(.hidden)
            .ambientBackground()
            .navigationTitle("搜索")
            .searchable(text: $query, prompt: "聊天标题、作品名")
            .navigationDestination(for: Route.self) { RouteView(route: $0) }
            .task {
                // 先用缓存的书架，搜索立刻可用
                books = store.systems.flatMap { store.cachedBooks($0.id) ?? [] }
                var all: [Book] = []
                for system in store.systems {
                    if let list = try? await store.loadBooks(system.id) { all += list }
                }
                if !all.isEmpty { books = all }
            }
        }
    }
}
