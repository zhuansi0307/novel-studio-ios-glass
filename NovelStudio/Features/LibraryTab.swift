import SwiftUI

struct LibraryTab: View {
    @Environment(StudioStore.self) private var store
    @State private var system = "webnovel"
    @State private var books: [Book] = []
    @State private var shownSystem = ""
    @State private var loaded = false
    @State private var refreshing = false
    @State private var path: [Route] = []
    @State private var deletingBook: Book? = nil
    @Namespace private var zoom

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
                    CacheBanner()
                    SystemFilterBar(selection: $system, systems: store.systems, includeAll: false)
                        .padding(.bottom, 4)
                    if !loaded {
                        ShelfPlaceholder()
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
                                    .matchedTransitionSource(id: "book-" + book.id, in: zoom)
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button("在文件里查看", systemImage: "folder") {
                                    path.append(.folder(system: book.system, path: book.rel))
                                }
                                Divider()
                                Button(book.kind == "ref" ? "永久删除原著…" : "永久删除作品…", systemImage: "trash", role: .destructive) {
                                    deletingBook = book
                                }
                            }
                            .cardScrollEffect()
                            .transition(AnyTransition.opacity.combined(with: .scale(scale: 0.96)))
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
                .animation(.smooth(duration: 0.35), value: books.map(\.id))
                .animation(.smooth(duration: 0.35), value: store.showingCache)
            }
            .background { AmbientBackground() }
            .navigationTitle("作品")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    SyncBadge(busy: refreshing)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("打开工作区文件夹", systemImage: "folder") {
                            path.append(.folder(system: system, path: ""))
                        }
                        if system == "ohstory" {
                            Button("拆文库（拆解进度、上传原著）", systemImage: "scissors") {
                                path.append(.analysis(book: ""))
                            }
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
            .task(id: "\(system)|\(store.booksVersion[system] ?? 0)") {
                if shownSystem != system {
                    // 换工作区：先摆这边的缓存
                    let cached = store.cachedBooks(system)
                    withAnimation(.smooth(duration: 0.3)) {
                        books = cached ?? []
                        loaded = cached != nil
                    }
                    shownSystem = system
                }
                await reload()
            }
            .navigationDestination(for: Route.self) { RouteView(route: $0, zoom: zoom) }
            .sheet(item: $deletingBook) { book in
                DeleteBookSheet(book: book) { Task { await reload() } }
            }
        }
    }

    private func reload() async {
        refreshing = true
        do {
            let list = try await store.loadBooks(system)
            withAnimation(.smooth(duration: 0.35)) { books = list }
        } catch {
            store.report(error, hasCache: loaded)
        }
        loaded = true
        refreshing = false
    }
}

/// 书架第一次加载时的玻璃骨架。
struct ShelfPlaceholder: View {
    @State private var pulse = false

    var body: some View {
        VStack(spacing: 12) {
            ForEach(0..<3, id: \.self) { _ in
                HStack(spacing: 14) {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.primary.opacity(0.08))
                        .frame(width: 52, height: 72)
                    VStack(alignment: .leading, spacing: 8) {
                        Capsule().fill(Color.primary.opacity(0.08)).frame(width: 150, height: 14)
                        Capsule().fill(Color.primary.opacity(0.06)).frame(width: 90, height: 10)
                        Capsule().fill(Color.primary.opacity(0.06)).frame(width: 120, height: 10)
                    }
                    Spacer()
                }
                .padding(14)
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            }
        }
        .opacity(pulse ? 0.55 : 1)
        .animation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true), value: pulse)
        .onAppear { pulse = true }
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
                            .contentTransition(.numericText(value: Double(book.chapters)))
                        Text(Fmt.words(book.words))
                            .contentTransition(.numericText(value: Double(book.words)))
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

    @State private var tab = ""
    @State private var chapters: [Chapter] = []
    @State private var loaded = false
    @State private var refreshing = false
    @State private var confirmWrite = false
    @State private var showTask = false
    @State private var cachedPaths: Set<String> = []
    @State private var downloading = false
    @State private var downloadDone = 0
    @State private var downloadTotal = 0
    @State private var downloadTask: Task<Void, Never>? = nil
    @State private var confirmDeleteBook = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                hero
                    .visualEffect { content, proxy in
                        // 下拉时头图轻微放大
                        let y = proxy.frame(in: .scrollView).minY
                        return content.scaleEffect(y > 0 ? 1 + y / 900 : 1, anchor: .bottom)
                    }
                if downloading {
                    downloadStrip
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
                if tabs.count > 1 {
                    Picker("内容", selection: Binding(get: { activeTab }, set: { tab = $0 })) {
                        ForEach(tabs, id: \.id) { t in
                            Text(t.label).tag(t.id)
                        }
                    }
                    .pickerStyle(.segmented)
                    .sensoryFeedback(.selection, trigger: activeTab)
                }
                switch activeTab {
                case "chapters":
                    chapterList
                case "versions":
                    VersionsList(system: book.system, book: book.rel)
                case "refs":
                    RefsList(book: book.rel)
                case "analysis":
                    AnalysisContent(book: book.rel)
                default:
                    FolderListContent(system: book.system, path: book.rel)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
            .animation(.smooth(duration: 0.3), value: tab)
            .animation(.smooth(duration: 0.3), value: downloading)
        }
        .background { AmbientBackground() }
        .navigationTitle(book.name)
        .navigationBarTitleDisplayMode(.inline)
        .detailScreen()
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                SyncBadge(busy: refreshing)
            }
            if book.kind != "ref" {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("缓存全部章节（离线可读）", systemImage: "arrow.down.circle") { downloadAll() }
                            .disabled(downloading || chapters.isEmpty)
                        Button("打开作品文件夹", systemImage: "folder") { tab = "files" }
                        Divider()
                        Button("永久删除作品…", systemImage: "trash", role: .destructive) { confirmDeleteBook = true }
                    } label: {
                        Image(systemName: "ellipsis")
                    }
                }
            }
        }
        .task(id: "\(book.id)|\(store.booksVersion[book.system] ?? 0)") { await loadChapters() }
        .refreshable { await loadChapters() }
        .onDisappear { downloadTask?.cancel() }
        .confirmationDialog("写下一章？", isPresented: $confirmWrite, titleVisibility: .visible) {
            Button("用默认设置写 1 章") { quickWrite() }
            Button("调整参数…") { showTask = true }
        } message: {
            Text("会作为固定任务排队执行，进度在「任务」和灵动岛里看。")
        }
        .sheet(isPresented: $confirmDeleteBook) {
            DeleteBookSheet(book: book) {
                // 等删除面板收起再退出作品页
                Task {
                    try? await Task.sleep(for: .milliseconds(450))
                    dismiss()
                }
            }
        }
        .sheet(isPresented: $showTask) {
            NewTaskSheet(initialSystem: book.system, preset: ["book": book.rel, "count": "1"], type: "write")
        }
    }

    /// 同网页版的项目资料分页：章节 · 版本 · 参考原文（原创）· 文件；拆文库的原著是 拆解 · 文件。
    private var tabs: [(id: String, label: String)] {
        if book.kind == "ref" {
            return book.system == "ohstory" ? [("analysis", "拆解"), ("files", "文件")] : [("files", "文件")]
        }
        var list: [(id: String, label: String)] = [("chapters", "章节"), ("versions", "版本")]
        if book.system == "webnovel" { list.append(("refs", "参考原文")) }
        list.append(("files", "文件"))
        return list
    }

    private var activeTab: String { tabs.contains { $0.id == tab } ? tab : tabs[0].id }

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
                        HStack(spacing: 8) {
                            Text("\(book.chapters) 章 · \(Fmt.words(book.words))")
                                .font(.subheadline.monospacedDigit())
                            if !chapters.isEmpty {
                                let readable = chapters.filter(\.readable).count
                                let cached = chapters.filter { cachedPaths.contains($0.path) }.count
                                if readable > 0 && cached == readable {
                                    Label("已离线", systemImage: "checkmark.icloud")
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(.green)
                                        .labelStyle(.titleAndIcon)
                                }
                            }
                        }
                    }
                }
            }
            if book.kind != "ref" {
                GlassEffectContainer(spacing: 10) {
                    VStack(spacing: 10) {
                        Button {
                            confirmWrite = true
                        } label: {
                            Label("写下一章", systemImage: "pencil.and.scribble")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.glassProminent)
                        HStack(spacing: 10) {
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

    private var downloadStrip: some View {
        HStack(spacing: 12) {
            ProgressRing(progress: downloadTotal > 0 ? Double(downloadDone) / Double(downloadTotal) : 0)
                .frame(width: 22, height: 22)
            Text("正在缓存章节 \(downloadDone)/\(downloadTotal)")
                .font(.subheadline.monospacedDigit())
                .contentTransition(.numericText(value: Double(downloadDone)))
            Spacer()
            Button("停止") { downloadTask?.cancel() }
                .buttonStyle(.glass)
                .controlSize(.small)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .glassEffect(.regular.tint(Color.accentColor.opacity(0.12)), in: Capsule())
    }

    @ViewBuilder
    private var chapterList: some View {
        if !loaded {
            ShelfPlaceholder()
        } else if chapters.isEmpty {
            ContentUnavailableView("还没有章节", systemImage: "doc.text", description: Text("正文目录里还没有章节文件。"))
        } else {
            ForEach(Array(chapters.enumerated()), id: \.element.id) { index, chapter in
                HStack(spacing: 8) {
                    if chapter.readable {
                        NavigationLink(value: Route.reader(system: book.system, chapters: chapters, index: index, title: book.name)) {
                            ChapterRow(chapter: chapter, cached: cachedPaths.contains(chapter.path))
                        }
                        .buttonStyle(.plain)
                    } else {
                        ChapterRow(chapter: chapter, cached: false).opacity(0.55)
                    }
                    // 章节资料：写手记录、手工编辑、修改与润色对比
                    NavigationLink(value: Route.chapterInfo(system: book.system, book: book.rel, chapter: chapter)) {
                        Image(systemName: chapter.versionCount > 0 || !chapter.records.isEmpty ? "clock.arrow.circlepath" : "info.circle")
                            .font(.body.weight(.medium))
                            .frame(width: 46, height: 46)
                            .contentShape(Circle())
                            .glassEffect(.regular.interactive(), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("章节资料")
                }
                .cardScrollEffect()
            }
        }
    }

    private func loadChapters() async {
        guard book.kind != "ref" else { loaded = true; return }
        if !loaded, let cached = store.cachedChapters(system: book.system, book: book.rel) {
            chapters = cached
            loaded = true
            refreshCached()
        }
        refreshing = true
        do {
            let list = try await store.loadChapters(system: book.system, book: book.rel)
            withAnimation(.smooth(duration: 0.3)) { chapters = list }
        } catch {
            store.report(error, hasCache: loaded)
        }
        loaded = true
        refreshing = false
        refreshCached()
    }

    private func refreshCached() {
        cachedPaths = Set(chapters.filter { $0.readable && store.isFileCached(system: book.system, path: $0.path) }.map(\.path))
    }

    /// 把整本书的章节拉到本机：路上没网也能读。一次一章；本机已有且是最新版的跳过。
    private func downloadAll() {
        downloadTask = Task {
            let targets = await store.chaptersNeedingDownload(system: book.system, chapters: chapters)
            guard !targets.isEmpty else {
                store.toast = "全部章节都已在本机，而且是最新版"
                return
            }
            downloading = true
            downloadDone = 0
            downloadTotal = targets.count
            var failed = 0
            for chapter in targets {
                if Task.isCancelled { break }
                do {
                    _ = try await store.readFile(system: book.system, path: chapter.path)
                    cachedPaths.insert(chapter.path)
                } catch {
                    failed += 1
                }
                downloadDone += 1
            }
            let stopped = Task.isCancelled
            withAnimation { downloading = false }
            if stopped {
                store.toast = "已停止，缓存了 \(downloadDone - failed) 章"
            } else {
                store.toast = failed == 0 ? "已缓存 \(targets.count) 章，断网也能读" : "缓存完成，\(failed) 章失败"
            }
        }
    }

    private func quickWrite() {
        Task {
            do {
                let result = try await store.createTask(system: book.system, type: "write",
                                                        params: ["book": book.rel, "count": "1", "note": ""],
                                                        selection: store.newSelection(system: book.system))
                store.toast = result.position > 1 ? "已加入队列，排第 \(result.position) 位" : "开始写下一章"
            } catch {
                store.report(error)
            }
        }
    }
}

struct ChapterRow: View {
    let chapter: Chapter
    var cached = false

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
                HStack(spacing: 6) {
                    if chapter.words > 0 { Text("\(chapter.words) 字") }
                    if let w = chapter.writer { Text(w.who.isEmpty ? w.model : w.who).lineLimit(1) }
                    if chapter.versionCount > 0 { Text("\(chapter.versionCount) 个版本") }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            if cached {
                Image(systemName: "checkmark.icloud")
                    .font(.caption)
                    .foregroundStyle(.green.opacity(0.8))
                    .transition(.scale.combined(with: .opacity))
                    .accessibilityLabel("已缓存")
            }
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
        .animation(.bouncy, value: cached)
    }
}

/// 永久删除作品 / 原著：要输入书名才能删（同网页版）。
struct DeleteBookSheet: View {
    @Environment(StudioStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let book: Book
    var onDeleted: () -> Void = {}
    @State private var typed = ""
    @State private var busy = false
    @State private var errorText: String? = nil

    private var isRef: Bool { book.kind == "ref" }
    private var boundChats: Int { store.chats.filter { $0.system == book.system && $0.book == book.rel }.count }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(isRef
                         ? "会删掉服务器上整个文件夹「\(book.rel)」：原文、拆解报告、人物 / 剧情 / 设定分析、文风索引，以及「待拆」里的同名原文；拆它、给它建索引的任务也一起删掉。"
                         : "会删掉服务器上整个文件夹「\(book.rel)」：正文、大纲、设定、追踪记录、写手记录、参考原文等全部文件；绑定在这本书上的 \(boundChats) 个聊天和任务也一起删掉。")
                    Text("删了不能恢复。").fontWeight(.semibold).foregroundStyle(.red)
                    if isRef {
                        Text("如果有作品在「文风参考」里用了这本原著，之后写章会提示找不到它，需要把那一行去掉。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                Section {
                    TextField(book.name, text: $typed)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("确认请输入书名：\(book.name)")
                }
                if let errorText {
                    Section { Text(errorText).foregroundStyle(.red) }
                }
            }
            .navigationTitle(isRef ? "删除原著" : "删除作品")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(role: .destructive) {
                        delete()
                    } label: {
                        if busy { ProgressView() } else { Text("永久删除") }
                    }
                    .tint(.red)
                    .buttonStyle(.glassProminent)
                    .disabled(busy || typed.trimmingCharacters(in: .whitespaces) != book.name)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func delete() {
        busy = true
        errorText = nil
        Task {
            do {
                let removed = try await store.deleteBook(system: book.system, rel: book.rel, confirm: typed.trimmingCharacters(in: .whitespaces))
                store.toast = "已删除「\(book.name)」" + (removed > 0 ? "和 \(removed) 个聊天 / 任务" : "")
                dismiss()
                onDeleted()
            } catch {
                errorText = error.localizedDescription
            }
            busy = false
        }
    }
}
