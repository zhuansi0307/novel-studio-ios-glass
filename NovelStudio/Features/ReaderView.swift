import SwiftUI

/// 章节阅读：大字排版 + 底部玻璃控制条（上一章 / 字号 / 编辑 / 下一章）。
/// 先显示本机缓存，同时预读前后章；往下读时控制条缩成一颗显示进度的玻璃胶囊，往回滑就展开；记住每章读到哪一段。
struct ReaderView: View {
    @Environment(StudioStore.self) private var store
    let system: String
    let chapters: [Chapter]
    let bookTitle: String

    @State private var index: Int
    @State private var content: FileContent? = nil
    @State private var errorText: String? = nil
    @State private var editing = false
    @State private var topParagraph: Int? = nil
    @State private var progress: Double = 0
    @State private var collapsed = false
    @State private var lastOffset: CGFloat = 0
    @State private var pageTick = 0
    @State private var paragraphs: [String] = []
    @State private var writingRule = false
    @State private var narrator: Narrator? = nil
    @State private var showNarration = false
    @State private var narrationMap: [Int: Int] = [:]
    @AppStorage("reader.fontSize") private var fontSize: Double = 19
    @AppStorage("reader.serif") private var serif = true
    @Namespace private var ns
    @Environment(\.colorScheme) private var scheme

    init(system: String, chapters: [Chapter], index: Int, bookTitle: String) {
        self.system = system
        self.chapters = chapters
        self.bookTitle = bookTitle
        _index = State(initialValue: min(max(0, index), max(0, chapters.count - 1)))
    }

    private var chapter: Chapter? { chapters.indices.contains(index) ? chapters[index] : nil }
    private var prevIndex: Int? { chapters.indices.reversed().first { $0 < index && chapters[$0].readable } }
    private var nextIndex: Int? { chapters.indices.first { $0 > index && chapters[$0].readable } }

    private static func split(_ text: String?) -> [String] {
        guard let text else { return [] }
        var list = text.components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        if list.first?.hasPrefix("#") == true { list.removeFirst() }
        return list
    }

    /// 换正文时顺便切好段落，滚动时不用每帧重算。
    private func show(_ file: FileContent?) {
        content = file
        paragraphs = Self.split(file?.text)
    }

    private var design: Font.Design { serif ? .serif : .default }

    private var positionKey: String { "reader.pos." + system + "|" + (chapter?.path ?? "") }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: fontSize * 0.85) {
                Text(chapter?.displayTitle ?? "")
                    .font(.system(size: fontSize + 7, weight: .bold, design: design))
                    .readerColumn()
                    .id(-1)
                if let content {
                    Text("\(content.words) 字")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .readerColumn()
                        .id(-2)
                    ForEach(Array(paragraphs.enumerated()), id: \.offset) { i, paragraph in
                        Text(paragraph.hasPrefix("　") ? paragraph : "　　" + paragraph)
                            .font(.system(size: fontSize, design: design))
                            .lineSpacing(fontSize * 0.55)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.vertical, highlighted.contains(i) ? 4 : 0)
                            .background(highlighted.contains(i) ? Color.accentColor.opacity(0.13) : Color.clear,
                                        in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .animation(.smooth(duration: 0.3), value: highlighted.contains(i))
                            .readerColumn()
                            .id(i)
                    }
                    chapterEnd
                        .readerColumn()
                        .id(-3)
                } else if let errorText {
                    ContentUnavailableView("打不开这一章", systemImage: "exclamationmark.triangle", description: Text(errorText))
                        .readerColumn()
                } else {
                    VStack(spacing: 14) {
                        TypingDots()
                        Text("正在取这一章…").font(.footnote).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 80)
                }
            }
            // 每一行自己留边距、自己居中，列表本身占满整宽：恢复阅读位置时不会横向偏移
            .scrollTargetLayout()
            .textSelection(.enabled)
            .padding(.vertical, 16)
            .id(index)
            .transition(.opacity)
        }
        .scrollPosition(id: $topParagraph, anchor: .top)
        .onScrollGeometryChange(for: CGFloat.self) { geo in
            geo.contentOffset.y + geo.contentInsets.top
        } action: { old, offset in
            scrolled(from: old, to: offset)
        }
        .onScrollGeometryChange(for: Double.self) { geo in
            // 按 1% 取整：只在百分比变化时刷新界面，不是每一帧
            let total = Double(geo.contentSize.height - geo.containerSize.height)
            guard total > 0 else { return 0 }
            let raw = Double(geo.contentOffset.y + geo.contentInsets.top) / total
            return (min(1, max(0, raw)) * 100).rounded() / 100
        } action: { _, value in
            progress = value
        }
        .onChange(of: topParagraph) { _, value in
            if let value, value >= 0, content != nil { UserDefaults.standard.set(value, forKey: positionKey) }
        }
        .background { ReaderPaper() }
        .navigationTitle(bookTitle)
        .navigationBarTitleDisplayMode(.inline)
        .detailScreen()
        .overlay(alignment: .bottom) {
            // 底部控制条后面的正文渐隐成纸色（一直铺到屏幕最底下），玻璃按钮不和文字叠在一起
            LinearGradient(colors: [ReaderPaper.color(scheme).opacity(0), ReaderPaper.color(scheme).opacity(0.95), ReaderPaper.color(scheme)],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: showNarration ? 300 : 130)
                .ignoresSafeArea(edges: .bottom)
                .allowsHitTesting(false)
                .animation(.smooth, value: showNarration)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 8) {
                if showNarration, let narrator {
                    NarrationPanel(narrator: narrator)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                controls
            }
            .animation(.bouncy(duration: 0.4), value: showNarration)
        }
        .animation(.smooth(duration: 0.3), value: index)
        .sensoryFeedback(.selection, trigger: pageTick)
        .task(id: index) { await load() }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    toggleNarration()
                } label: {
                    Image(systemName: showNarration ? "headphones.circle.fill" : "headphones")
                        .contentTransition(.symbolEffect(.replace))
                }
                .accessibilityLabel("AI 朗读")
            }
        }
        .onChange(of: narrator?.number) {
            // 跟读：读到哪段，滚到哪段
            guard let n = narrator, n.follow, n.playing || n.busy, let first = highlighted.min() else { return }
            withAnimation(.smooth(duration: 0.5)) { topParagraph = max(0, first - 1) }
        }
        .onDisappear { narrator?.teardown() }
        .sheet(isPresented: $writingRule) {
            PolishRuleSheet(system: system)
        }
        .sheet(isPresented: $editing) {
            if let chapter {
                NavigationStack {
                    FileEditorView(system: system, path: chapter.path, inSheet: true) {
                        Task { await load() }
                    }
                    .navigationDestination(for: Route.self) { RouteView(route: $0) }
                }
            }
        }
    }

    private func scrolled(from _: CGFloat, to offset: CGFloat) {
        let delta = offset - lastOffset
        if offset < 60 {
            if collapsed { withAnimation(.bouncy(duration: 0.4)) { collapsed = false } }
            lastOffset = offset
        } else if delta > 24 {
            if !collapsed { withAnimation(.bouncy(duration: 0.4)) { collapsed = true } }
            lastOffset = offset
        } else if delta < -24 {
            if collapsed { withAnimation(.bouncy(duration: 0.4)) { collapsed = false } }
            lastOffset = offset
        }
    }

    private var chapterEnd: some View {
        HStack {
            Spacer()
            if let next = nextIndex {
                Button {
                    go(next)
                } label: {
                    Label("下一章", systemImage: "arrow.down")
                        .padding(.horizontal, 8)
                }
                .buttonStyle(.glass)
                .controlSize(.large)
            } else {
                Text("— 已是最新一章 —")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.vertical, 30)
    }

    private var controls: some View {
        GlassEffectContainer(spacing: 14) {
            HStack(spacing: 12) {
                if collapsed {
                    Button {
                        withAnimation(.bouncy(duration: 0.4)) { collapsed = false }
                    } label: {
                        HStack(spacing: 8) {
                            ProgressRing(progress: progress, lineWidth: 2.5)
                                .frame(width: 16, height: 16)
                            Text("\(Int((progress * 100).rounded()))%")
                                .font(.footnote.weight(.semibold).monospacedDigit())
                                .contentTransition(.numericText(value: progress))
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                    }
                    .buttonStyle(.pressable)
                    .glassEffect(.regular, in: Capsule())
                    .glassEffectID("tools", in: ns)
                } else {
                    Button {
                        if let p = prevIndex { go(p) }
                    } label: {
                        Image(systemName: "chevron.left")
                            .frame(width: 22, height: 22)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .disabled(prevIndex == nil)
                    .glassEffectID("prev", in: ns)

                    HStack(spacing: 2) {
                        Button {
                            fontSize = max(14, fontSize - 1)
                        } label: {
                            Image(systemName: "textformat.size.smaller")
                                .frame(width: 40, height: 36)
                        }
                        Button {
                            fontSize = min(32, fontSize + 1)
                        } label: {
                            Image(systemName: "textformat.size.larger")
                                .frame(width: 40, height: 36)
                        }
                        Button {
                            serif.toggle()
                        } label: {
                            Text(serif ? "宋" : "黑")
                                .font(.system(size: 16, weight: .semibold, design: serif ? .serif : .default))
                                .contentTransition(.opacity)
                                .frame(width: 40, height: 36)
                        }
                        Button {
                            editing = true
                        } label: {
                            Image(systemName: "square.and.pencil")
                                .frame(width: 40, height: 36)
                        }
                        .disabled(chapter == nil || content == nil)
                        Button {
                            writingRule = true
                        } label: {
                            Image(systemName: "wand.and.stars")
                                .frame(width: 40, height: 36)
                        }
                        .accessibilityLabel("写润色规则")
                    }
                    .buttonStyle(.pressable)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .glassEffect(.regular, in: Capsule())
                    .glassEffectID("tools", in: ns)

                    Button {
                        if let n = nextIndex { go(n) }
                    } label: {
                        Image(systemName: "chevron.right")
                            .frame(width: 22, height: 22)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .disabled(nextIndex == nil)
                    .glassEffectID("next", in: ns)
                }
            }
            .controlSize(.large)
            .padding(.horizontal, 16)
            .padding(.bottom, 6)
        }
        .animation(.smooth(duration: 0.25), value: serif)
    }

    /// 正在朗读的段落（换算成本页的段落编号）。
    private var highlighted: Set<Int> {
        guard let range = narrator?.currentRange else { return [] }
        return Set(range.compactMap { narrationMap[$0] })
    }

    /// 书的目录和章节文件名（朗读接口按这两个找章节）。
    private var narrationTarget: (book: String, file: String)? {
        guard let path = chapter?.path, !path.isEmpty else { return nil }
        if let r = path.range(of: "/正文/") {
            return (String(path[..<r.lowerBound]), String(path[r.upperBound...]))
        }
        let ns = path as NSString
        return (ns.deletingLastPathComponent, ns.lastPathComponent)
    }

    private func toggleNarration() {
        if showNarration {
            narrator?.teardown()
            narrator = nil
            showNarration = false
        } else {
            showNarration = true
            startNarrator()
        }
    }

    private func startNarrator() {
        narrator?.teardown()
        guard let target = narrationTarget, let chapter else { narrator = nil; return }
        let n = Narrator(store: store, system: system, book: target.book, file: target.file, title: chapter.displayTitle)
        narrator = n
        Task {
            await n.load()
            buildNarrationMap()
        }
    }

    /// 朗读接口的段落和本页段落对上号（去掉标题符号、加粗、全角缩进后按顺序比对）。
    private func buildNarrationMap() {
        guard let n = narrator else { narrationMap = [:]; return }
        func norm(_ s: String) -> String {
            var t = s.trimmingCharacters(in: .whitespaces)
            while t.hasPrefix("#") { t.removeFirst() }
            t = t.replacingOccurrences(of: "**", with: "")
            while t.hasPrefix("　") || t.hasPrefix(" ") { t.removeFirst() }
            return t
        }
        let local = paragraphs.map(norm)
        var map: [Int: Int] = [:]
        var j = 0
        for (i, p) in n.paragraphs.enumerated() {
            let key = norm(p)
            guard !key.isEmpty, j < local.count else { continue }
            if let k = (j..<min(local.count, j + 4)).first(where: { local[$0] == key }) {
                map[i] = k
                j = k + 1
            }
        }
        narrationMap = map
    }

    private func go(_ i: Int) {
        pageTick += 1
        withAnimation(.smooth(duration: 0.3)) { index = i }
    }

    private func load() async {
        guard let chapter, chapter.readable else { return }
        errorText = nil
        collapsed = false
        lastOffset = 0
        // 先显示缓存（秒开），再去服务器拿最新的
        let cached = store.cachedFile(system: system, path: chapter.path)
        show(cached)
        if cached != nil { restorePosition() } else { topParagraph = -1 }
        do {
            let fresh = try await store.readFile(system: system, path: chapter.path)
            if Task.isCancelled { return }
            if cached == nil || fresh.text != cached?.text || fresh.mtime != cached?.mtime {
                show(fresh)
                if cached == nil { restorePosition() }
            }
        } catch {
            if cached == nil { errorText = error.localizedDescription }
            store.report(error, hasCache: cached != nil)
        }
        if showNarration { startNarrator() } else { buildNarrationMap() }
        // 预读前后章，翻页不用等
        if let n = nextIndex { store.prefetchFile(system: system, path: chapters[n].path) }
        if let p = prevIndex { store.prefetchFile(system: system, path: chapters[p].path) }
    }

    private func restorePosition() {
        let saved = UserDefaults.standard.object(forKey: positionKey) as? Int
        let target = saved.flatMap { $0 > 0 && $0 < paragraphs.count ? $0 : nil } ?? -1
        Task {
            // 等这一帧排好版再跳
            try? await Task.sleep(for: .milliseconds(60))
            topParagraph = target
        }
    }
}

private extension View {
    /// 阅读列：最宽 672，居中，两边至少留 24。
    func readerColumn() -> some View {
        frame(maxWidth: 672, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 24)
    }
}

/// 纸张底色：浅色是暖白，深色是墨灰。
struct ReaderPaper: View {
    @Environment(\.colorScheme) private var scheme

    static func color(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.09, green: 0.09, blue: 0.10) : Color(red: 0.98, green: 0.97, blue: 0.94)
    }

    var body: some View {
        Self.color(scheme).ignoresSafeArea()
    }
}
