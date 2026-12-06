import SwiftUI

struct LibraryTab: View {
    @Environment(StudioStore.self) private var store
    @State private var system = "webnovel"
    @State private var books: [Book] = []
    @State private var loaded = false
    @State private var path: [Route] = []

    private struct BookGroup: Identifiable {
        let id: String
        let title: String
        let books: [Book]
    }

    private var groups: [BookGroup] {
        let order = ["book", "short", "ref"]
        let grouped = Dictionary(grouping: books, by: \.kind)
        return order.compactMap { kind in
            guard let list = grouped[kind], !list.isEmpty else { return nil }
            return BookGroup(id: kind, title: list[0].kindLabel, books: list)
        }
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    SystemFilterBar(selection: $system, systems: store.systems, includeAll: false)
                        .padding(.bottom, 4)
                    if !loaded {
                        ProgressView().frame(maxWidth: .infinity).padding(.top, 60)
                    } else if books.isEmpty {
                        ContentUnavailableView {
                            Label("这里还没有作品", systemImage: "books.vertical")
                        } description: {
                            Text(system == "webnovel" ? "在聊天里用「新建作品」（/webnovel-init）开一本书。" : "在聊天里用「开书/规划」或「导入已有小说」。")
                        }
                        .padding(.top, 40)
                    }
                    ForEach(groups) { group in
                        if groups.count > 1 {
                            Text(group.title)
                                .font(.title3.bold())
                                .padding(.top, 8)
                                .padding(.leading, 4)
                        }
                        ForEach(group.books) { book in
                            NavigationLink(value: Route.book(book)) {
                                BookCard(book: book)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .background { AmbientBackground() }
            .navigationTitle("作品")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("打开工作区文件夹", systemImage: "folder") {
                            path.append(.folder(system: system, path: ""))
                        }
                        Button("新聊天", systemImage: "square.and.pencil") {
                            store.presentNewChat(NewChatPreset(system: system))
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                    }
                }
            }
            .refreshable { await reload() }
            .task(id: "\(system)|\(store.booksVersion[system] ?? 0)") { await reload() }
            .navigationDestination(for: Route.self) { RouteView(route: $0) }
        }
    }

    private func reload() async {
        do {
            books = try await store.loadBooks(system)
        } catch {
            store.report(error)
        }
        loaded = true
    }
}

struct BookCard: View {
    @Environment(StudioStore.self) private var store
    let book: Book

    var body: some View {
        HStack(spacing: 14) {
            BookSpine(title: book.name, system: book.system, kind: book.kind)
            VStack(alignment: .leading, spacing: 6) {
                Text(book.name)
                    .font(.headline)
                    .lineLimit(2)
                HStack(spacing: 8) {
                    GlassChip(text: book.kindLabel, tint: SystemStyle.color(book.system))
                    if !book.genre.isEmpty {
                        Text(book.genre).lineLimit(1)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                HStack(spacing: 10) {
                    if book.kind == "ref" {
                        Label(book.indexed ? "文风索引已建" : "未建索引", systemImage: book.indexed ? "checkmark.seal" : "circle.dashed")
                    } else {
                        Label("\(book.chapters) 章", systemImage: "doc.text")
                        Text(Fmt.words(book.words))
                    }
                    Spacer(minLength: 4)
                    if book.last > 0 {
                        Text(book.lastDate, format: .relative(presentation: .named))
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

/// 书脊：渐变色块 + 竖排书名首字。
struct BookSpine: View {
    let title: String
    let system: String
    let kind: String

    var body: some View {
        ZStack {
            SystemStyle.gradient(system, discussion: kind == "ref")
            VStack(spacing: 2) {
                ForEach(Array(title.prefix(3).enumerated()), id: \.offset) { _, ch in
                    Text(String(ch))
                }
            }
            .font(.system(size: 15, weight: .bold, design: .serif))
            .foregroundStyle(.white)
        }
        .frame(width: 52, height: 72)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(alignment: .leading) {
            Rectangle().fill(.white.opacity(0.25)).frame(width: 3)
                .clipShape(RoundedRectangle(cornerRadius: 1))
                .padding(.vertical, 6)
                .padding(.leading, 5)
        }
        .shadow(color: .black.opacity(0.15), radius: 6, y: 3)
    }
}

struct BookDetailView: View {
    @Environment(StudioStore.self) private var store
    let book: Book

    @State private var section = 0
    @State private var chapters: [Chapter] = []
    @State private var loaded = false
    @State private var confirmWrite = false
    @State private var showTask = false

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                hero
                Picker("内容", selection: $section) {
                    Text(book.kind == "ref" ? "拆解" : "章节").tag(0)
                    Text("文件").tag(1)
                }
                .pickerStyle(.segmented)
                if section == 0 {
                    if book.kind == "ref" {
                        FolderListContent(system: book.system, path: book.rel)
                    } else {
                        chapterList
                    }
                } else {
                    FolderListContent(system: book.system, path: book.rel)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background { AmbientBackground() }
        .navigationTitle(book.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .task(id: "\(book.id)|\(store.booksVersion[book.system] ?? 0)") { await loadChapters() }
        .refreshable { await loadChapters() }
        .confirmationDialog("写下一章？", isPresented: $confirmWrite, titleVisibility: .visible) {
            Button("用默认设置写 1 章") { quickWrite() }
            Button("调整参数…") { showTask = true }
        } message: {
            Text("会作为固定任务排队执行，进度在「任务」和灵动岛里看。")
        }
        .sheet(isPresented: $showTask) {
            NewTaskSheet(initialSystem: book.system, defaultModel: store.defaultModel, defaultEffort: store.defaultEffort,
                         preset: ["book": book.rel, "count": "1"], type: "write")
        }
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 16) {
                BookSpine(title: book.name, system: book.system, kind: book.kind)
                    .scaleEffect(1.15)
                    .padding(6)
                VStack(alignment: .leading, spacing: 6) {
                    Text(book.name)
                        .font(.title2.bold())
                        .lineLimit(2)
                    Text([store.systemShort(book.system), book.kindLabel, book.genre].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    if book.kind != "ref" {
                        Text("\(book.chapters) 章 · \(Fmt.words(book.words))")
                            .font(.subheadline.monospacedDigit())
                    }
                }
            }
            if book.kind != "ref" {
                GlassEffectContainer(spacing: 10) {
                    HStack(spacing: 10) {
                        Button {
                            confirmWrite = true
                        } label: {
                            Label("写下一章", systemImage: "pencil.and.scribble")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.glassProminent)
                        Button {
                            store.presentNewChat(NewChatPreset(system: book.system, book: book.rel, mode: "work"))
                        } label: {
                            Label("聊天", systemImage: "bubble.left")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.glass)
                        Button {
                            store.presentNewChat(NewChatPreset(system: book.system, book: book.rel, mode: "discussion"))
                        } label: {
                            Label("聊剧情", systemImage: "bubble.left.and.bubble.right")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.glass)
                    }
                    .controlSize(.large)
                    .labelStyle(.titleAndIcon)
                    .font(.subheadline.weight(.semibold))
                }
            }
        }
        .padding(16)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
    }

    @ViewBuilder
    private var chapterList: some View {
        if !loaded {
            ProgressView().frame(maxWidth: .infinity).padding(.top, 30)
        } else if chapters.isEmpty {
            ContentUnavailableView("还没有章节", systemImage: "doc.text", description: Text("正文目录里还没有章节文件。"))
        } else {
            ForEach(Array(chapters.enumerated()), id: \.element.id) { index, chapter in
                if chapter.readable {
                    NavigationLink(value: Route.reader(system: book.system, chapters: chapters, index: index, title: book.name)) {
                        ChapterRow(chapter: chapter)
                    }
                    .buttonStyle(.plain)
                } else {
                    ChapterRow(chapter: chapter).opacity(0.55)
                }
            }
        }
    }

    private func loadChapters() async {
        guard book.kind != "ref" else { loaded = true; return }
        do {
            chapters = try await store.loadChapters(system: book.system, book: book.rel)
        } catch {
            store.report(error)
        }
        loaded = true
    }

    private func quickWrite() {
        Task {
            do {
                let result = try await store.createTask(system: book.system, type: "write",
                                                        params: ["book": book.rel, "count": "1", "note": ""],
                                                        model: store.defaultModel, effort: store.defaultEffort)
                store.toast = result.position > 1 ? "已加入队列，排第 \(result.position) 位" : "开始写下一章"
            } catch {
                store.report(error)
            }
        }
    }
}

struct ChapterRow: View {
    let chapter: Chapter

    var body: some View {
        HStack(spacing: 12) {
            Text(chapter.n.map { "\($0)" } ?? "·")
                .font(.system(.callout, design: .rounded).weight(.bold).monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(minWidth: 34)
            VStack(alignment: .leading, spacing: 3) {
                Text(chapter.displayTitle)
                    .font(.body)
                    .lineLimit(1)
                if chapter.words > 0 {
                    Text("\(chapter.words) 字")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 4)
            if chapter.readable {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}
