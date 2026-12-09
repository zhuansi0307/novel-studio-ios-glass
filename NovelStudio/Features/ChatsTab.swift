import SwiftUI

struct ChatsTab: View {
    @Environment(StudioStore.self) private var store
    @State private var filter = ""
    @State private var renaming: ChatMeta? = nil
    @State private var renameText = ""
    @State private var deleting: ChatMeta? = nil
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
                        NavigationLink(value: Route.chat(chat.id)) {
                            ChatCard(chat: chat)
                                .matchedTransitionSource(id: "chat-" + chat.id, in: zoom)
                        }
                        .buttonStyle(.plain)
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
                            Button("删除", systemImage: "trash", role: .destructive) {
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
            .navigationTitle("聊天")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    SyncBadge()
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        store.presentNewChat(NewChatPreset(system: filter.isEmpty ? nil : filter))
                    } label: {
                        Image(systemName: "square.and.pencil")
                    }
                    .accessibilityLabel("新聊天")
                }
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
            .confirmationDialog("删除这个聊天？", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                                titleVisibility: .visible) {
                Button("删除", role: .destructive) {
                    if let chat = deleting { Task { _ = await store.delete(chat.id) } }
                    deleting = nil
                }
            } message: {
                Text("会连同运行记录和 AI 那边的对话记录一起删掉，不能恢复。")
            }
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
        }
    }
}
