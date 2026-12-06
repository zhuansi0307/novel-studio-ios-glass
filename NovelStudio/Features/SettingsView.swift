import ActivityKit
import SwiftUI

struct SettingsView: View {
    @Environment(StudioStore.self) private var store
    @AppStorage("reader.fontSize") private var fontSize: Double = 19
    @AppStorage("reader.serif") private var serif = true
    @State private var confirmLogout = false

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

                Section("新聊天默认") {
                    Picker("模型", selection: $store.defaultModel) {
                        ForEach(store.models) { option in
                            Text(option.name).tag(option.id)
                        }
                        if !store.models.contains(where: { $0.id == store.defaultModel }) {
                            Text(store.defaultModel).tag(store.defaultModel)
                        }
                    }
                    Picker("思考强度", selection: $store.defaultEffort) {
                        ForEach(store.efforts) { option in
                            Text(option.name).tag(option.id)
                        }
                    }
                }

                Section("阅读") {
                    Stepper(value: $fontSize, in: 14...32, step: 1) {
                        Text("正文字号 \(Int(fontSize))")
                    }
                    Toggle("衬线字体（宋体风格）", isOn: $serif)
                }

                Section {
                    Button("退出登录", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {
                        confirmLogout = true
                    }
                } footer: {
                    Text("版本 \(appVersion)")
                }
            }
            .scrollContentBackground(.hidden)
            .background { AmbientBackground() }
            .navigationTitle("设置")
            .confirmationDialog("退出登录？", isPresented: $confirmLogout, titleVisibility: .visible) {
                Button("退出", role: .destructive) { store.logout() }
            }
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
            }
            .scrollContentBackground(.hidden)
            .background { AmbientBackground() }
            .navigationTitle("搜索")
            .searchable(text: $query, prompt: "聊天标题、作品名")
            .navigationDestination(for: Route.self) { RouteView(route: $0) }
            .task {
                var all: [Book] = []
                for system in store.systems {
                    if let list = try? await store.loadBooks(system.id) { all += list }
                }
                books = all
            }
        }
    }
}
