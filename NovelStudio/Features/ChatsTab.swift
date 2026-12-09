import SwiftUI

struct ChatsTab: View {
    @Environment(StudioStore.self) private var store
    @State private var filter = ""
    @State private var renaming: ChatMeta? = nil
    @State private var renameText = ""
    @State private var deleting: ChatMeta? = nil
    @State private var selecting = false
    @State private var selected: Set<String> = []
    @State private var confirmBulk = false
    @State private var bulkBusy = false
    @Namespace private var zoom
    private var visibleChats: [ChatMeta] {
        store.chats
            .filter { !$0.isTask && (filter.isEmpty || $0.system == filter) }
            .sorted { a, b in a.pinned != b.pinned ? a.pinned : a.updated > b.updated }
    }

    var body: some View {
        @Bindable var store = store
        NavigationStack(path: $store.chatsPath) {
            ScrollView {
                LazyVStack(spacing: 12) {
                    CacheBanner()
                    SystemFilterBar(selection: $filter, systems: store.systems)
                        .padding(.bottom, 4)
                    let list = visibleChats
                    if list.isEmpty {
                        ContentUnavailableView {
                            Label(store.bootstrap == nil ? "正在连接写作台" : "还没有聊天", systemImage: "bubble.left.and.text.bubble.right")
                        } description: {
                            Text(store.bootstrap == nil ? store.connectionLabel : "点右上角开一个新聊天，或者从「作品」里选一本书开始。")
                        }
                        .padding(.top, 40)
                    }
                    ForEach(list) { chat in
                        Group {
                            if selecting {
                                Button {
                                    toggle(chat)
                                } label: {
                                    ChatCard(chat: chat)
                                        .overlay(alignment: .topTrailing) { checkmark(chat) }
                                        .opacity(chat.running ? 0.5 : 1)
                                }
                                .buttonStyle(.plain)
                                .disabled(chat.running)
                            } else {
                                NavigationLink(value: Route.chat(chat.id)) {
                                    ChatCard(chat: chat)
                                        .matchedTransitionSource(id: "chat-" + chat.id, in: zoom)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .cardScrollEffect()
                        .transition(AnyTransition.opacity.combined(with: .scale(scale: 0.96)))
                        .contextMenu {
                            Button(chat.pinned ? "取消置顶" : "置顶", systemImage: chat.pinned ? "pin.slash" : "pin") {
                                Task { await store.update(chat.id, ["pinned": !chat.pinned]) }
                            }
                            Button("重命名", systemImage: "pencil") {
                                renameText = chat.title
                                renaming = chat
                            }
                            if chat.running {
                                Button("停止", systemImage: "stop.circle") {
                                    Task { await store.stop(chat.id) }
                                }
                            }
                            Divider()
                            Button("多选…", systemImage: "checkmark.circle") {
                                withAnimation(.smooth) {
                                    selecting = true
                                    selected = chat.running ? [] : [chat.id]
                                }
                            }
                            Button("永久删除…", systemImage: "trash", role: .destructive) {
                                deleting = chat
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
                .animation(.smooth(duration: 0.35), value: visibleChats.map(\.id))
                .animation(.smooth(duration: 0.35), value: store.showingCache)
            }
            .background { AmbientBackground() }
            .navigationTitle(selecting ? "已选 \(selected.count) 个" : "聊天")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if selecting {
                        Button(allSelected ? "全不选" : "全选") {
                            withAnimation(.smooth) {
                                selected = allSelected ? [] : Set(visibleChats.filter { !$0.running }.map(\.id))
                            }
                        }
                    } else {
                        SyncBadge()
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if selecting {
                        Button("完成") {
                            withAnimation(.smooth) { selecting = false; selected = [] }
                        }
                        .buttonStyle(.glassProminent)
                    } else {
                        Menu {
                            Button("新聊天", systemImage: "square.and.pencil") {
                                store.presentNewChat(NewChatPreset(system: filter.isEmpty ? nil : filter))
                            }
                            Button("多选删除", systemImage: "checkmark.circle") {
                                withAnimation(.smooth) { selecting = true; selected = [] }
                            }
                        } label: {
                            Image(systemName: "square.and.pencil")
                        } primaryAction: {
                            store.presentNewChat(NewChatPreset(system: filter.isEmpty ? nil : filter))
                        }
                        .accessibilityLabel("新聊天（长按多选）")
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if selecting {
                    Button(role: .destructive) {
                        confirmBulk = true
                    } label: {
                        HStack(spacing: 8) {
                            if bulkBusy { ProgressView().tint(.white) } else { Image(systemName: "trash") }
                            Text(bulkBusy ? "删除中…" : "永久删除 \(selected.count) 个聊天")
                                .contentTransition(.numericText(value: Double(selected.count)))
                        }
                        .font(.headline)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.tint(Color.red.opacity(selected.isEmpty ? 0.3 : 0.85)).interactive(), in: Capsule())
                    .disabled(selected.isEmpty || bulkBusy)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 8)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .confirmationDialog("永久删除 \(selected.count) 个聊天？", isPresented: $confirmBulk, titleVisibility: .visible) {
                Button("永久删除", role: .destructive) { bulkDelete() }
            } message: {
                Text("会删掉选中聊天的消息和运行记录，以及服务器上 AI 的对话记录。删除后无法恢复，书里的文件不受影响。")
            }
            .refreshable { await store.reloadBootstrap() }
            .navigationDestination(for: Route.self) { RouteView(route: $0, zoom: zoom) }
            .alert("重命名聊天", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
                TextField("标题", text: $renameText)
                Button("取消", role: .cancel) { renaming = nil }
                Button("保存") {
                    if let chat = renaming, !renameText.trimmingCharacters(in: .whitespaces).isEmpty {
                        let title = renameText
                        Task { await store.update(chat.id, ["title": title]) }
                    }
                    renaming = nil
                }
            }
            .confirmationDialog("永久删除「\(deleting?.title ?? "")」？", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                                titleVisibility: .visible) {
                Button("永久删除", role: .destructive) {
                    if let chat = deleting { Task { _ = await store.delete(chat.id) } }
                    deleting = nil
                }
            } message: {
                Text("会删掉这个聊天的全部记录：消息、每次运行的输入输出，以及服务器上 AI 的对话记录。删了不能恢复。书里已经写好的文件不受影响。")
            }
        }
    }

    private var allSelected: Bool {
        let ids = visibleChats.filter { !$0.running }.map(\.id)
        return !ids.isEmpty && ids.allSatisfy { selected.contains($0) }
    }

    private func toggle(_ chat: ChatMeta) {
        withAnimation(.bouncy(duration: 0.3)) {
            if selected.contains(chat.id) { selected.remove(chat.id) } else { selected.insert(chat.id) }
        }
    }

    private func checkmark(_ chat: ChatMeta) -> some View {
        Image(systemName: selected.contains(chat.id) ? "checkmark.circle.fill" : "circle")
            .font(.title3)
            .foregroundStyle(selected.contains(chat.id) ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
            .contentTransition(.symbolEffect(.replace))
            .padding(12)
    }

    private func bulkDelete() {
        let ids = selected
        bulkBusy = true
        Task {
            let summary = await store.bulkDelete(ids)
            bulkBusy = false
            withAnimation(.smooth) {
                selecting = false
                selected = []
            }
            store.toast = summary
        }
    }
}

struct ChatCard: View {
    @Environment(StudioStore.self) private var store
    let chat: ChatMeta

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            SystemBadge(system: chat.system, short: store.systemShort(chat.system), discussion: chat.isDiscussion)
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    if chat.pinned {
                        Image(systemName: "pin.fill")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    }
                    Text(chat.title)
                        .font(.headline)
                        .lineLimit(1)
                    Spacer(minLength: 6)
                    Text(chat.updatedDate, format: .relative(presentation: .named))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                HStack(spacing: 8) {
                    if !chat.book.isEmpty {
                        Label(chat.bookName, systemImage: "book.closed")
                            .lineLimit(1)
                    }
                    Text(store.modelLabel(chat))
                        .lineLimit(1)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                if chat.running {
                    HStack(spacing: 6) {
                        Image(systemName: "sparkles")
                            .symbolEffect(.breathe, isActive: true)
                        Text(store.stepText(for: chat.id))
                            .lineLimit(1)
                            .contentTransition(.opacity)
                            .animation(.smooth, value: store.stepText(for: chat.id))
                    }
                    .font(.caption)
                    .foregroundStyle(.tint)
                } else if chat.queued {
                    Label("排队中", systemImage: "hourglass")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
        }
        .padding(14)
        .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .runningGlow(chat.running, color: SystemStyle.color(chat.system))
        .animation(.smooth, value: chat.running)
    }
}

struct RouteView: View {
    let route: Route
    var zoom: Namespace.ID? = nil

    var body: some View {
        content.modifier(ZoomDestination(id: zoomID, namespace: zoom))
    }

    private var zoomID: String? {
        switch route {
        case .chat(let id): return "chat-" + id
        case .book(let book): return "book-" + book.id
        default: return nil
        }
    }

    @ViewBuilder
    private var content: some View {
        switch route {
        case .chat(let id):
            ChatView(chatId: id)
        case .book(let book):
            BookDetailView(book: book)
        case .reader(let system, let chapters, let index, let title):
            ReaderView(system: system, chapters: chapters, index: index, bookTitle: title)
        case .folder(let system, let path):
            FolderView(system: system, path: path)
        case .file(let system, let path):
            FileEditorView(system: system, path: path)
        case .chapterInfo(let system, let book, let chapter):
            ChapterInfoView(system: system, book: book, chapter: chapter)
        case .versions(let system, let book):
            VersionsView(system: system, book: book)
        case .version(let system, let book, let id):
            VersionDetailView(system: system, book: book, id: id)
        case .fileHistory(let system, let path):
            FileHistoryView(system: system, path: path)
        case .fileRecord(let system, let path, let id):
            FileRecordView(system: system, path: path, id: id)
        case .analysis(let book):
            AnalysisView(book: book)
        }
    }
}
