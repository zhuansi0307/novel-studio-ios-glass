import SwiftUI

/// 章节阅读：大字排版 + 底部玻璃控制条（上一章 / 字号 / 编辑 / 下一章）。
struct ReaderView: View {
    @Environment(StudioStore.self) private var store
    let system: String
    let chapters: [Chapter]
    let bookTitle: String

    @State private var index: Int
    @State private var content: FileContent? = nil
    @State private var errorText: String? = nil
    @State private var editing = false
    @AppStorage("reader.fontSize") private var fontSize: Double = 19
    @AppStorage("reader.serif") private var serif = true

    init(system: String, chapters: [Chapter], index: Int, bookTitle: String) {
        self.system = system
        self.chapters = chapters
        self.bookTitle = bookTitle
        _index = State(initialValue: min(max(0, index), max(0, chapters.count - 1)))
    }

    private var chapter: Chapter? { chapters.indices.contains(index) ? chapters[index] : nil }
    private var prevIndex: Int? { chapters.indices.reversed().first { $0 < index && chapters[$0].readable } }
    private var nextIndex: Int? { chapters.indices.first { $0 > index && chapters[$0].readable } }

    private var paragraphs: [String] {
        guard let text = content?.text else { return [] }
        return text.components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    private var design: Font.Design { serif ? .serif : .default }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: fontSize * 0.85) {
                    Color.clear.frame(height: 0).id("top")
                    Text(chapter?.displayTitle ?? "")
                        .font(.system(size: fontSize + 7, weight: .bold, design: design))
                    if let content {
                        Text("\(content.words) 字")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        ForEach(Array(paragraphs.enumerated()), id: \.offset) { i, paragraph in
                            if i == 0 && paragraph.hasPrefix("#") {
                                EmptyView()
                            } else {
                                Text(paragraph.hasPrefix("　") ? paragraph : "　　" + paragraph)
                                    .font(.system(size: fontSize, design: design))
                                    .lineSpacing(fontSize * 0.55)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        chapterEnd
                    } else if let errorText {
                        ContentUnavailableView("打不开这一章", systemImage: "exclamationmark.triangle", description: Text(errorText))
                    } else {
                        ProgressView().frame(maxWidth: .infinity).padding(.top, 80)
                    }
                }
                .textSelection(.enabled)
                .padding(.horizontal, 24)
                .padding(.vertical, 16)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
            .onChange(of: index) {
                proxy.scrollTo("top", anchor: .top)
            }
        }
        .background { ReaderPaper() }
        .navigationTitle(bookTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .safeAreaInset(edge: .bottom, spacing: 0) { controls }
        .task(id: index) { await load() }
        .sheet(isPresented: $editing) {
            if let chapter {
                NavigationStack {
                    FileEditorView(system: system, path: chapter.path, inSheet: true) {
                        Task { await load() }
                    }
                }
            }
        }
    }

    private var chapterEnd: some View {
        HStack {
            Spacer()
            if let next = nextIndex {
                Button {
                    index = next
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
                Button {
                    if let p = prevIndex { index = p }
                } label: {
                    Image(systemName: "chevron.left")
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .disabled(prevIndex == nil)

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
                            .frame(width: 40, height: 36)
                    }
                    Button {
                        editing = true
                    } label: {
                        Image(systemName: "square.and.pencil")
                            .frame(width: 40, height: 36)
                    }
                    .disabled(chapter == nil || content == nil)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .glassEffect(.regular.interactive(), in: Capsule())

                Button {
                    if let n = nextIndex { index = n }
                } label: {
                    Image(systemName: "chevron.right")
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .disabled(nextIndex == nil)
            }
            .controlSize(.large)
            .padding(.horizontal, 16)
            .padding(.bottom, 6)
        }
    }

    private func load() async {
        guard let chapter, chapter.readable else { return }
        content = nil
        errorText = nil
        do {
            content = try await store.readFile(system: system, path: chapter.path)
        } catch {
            errorText = error.localizedDescription
        }
    }
}

/// 纸张底色：浅色是暖白，深色是墨灰。
struct ReaderPaper: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        (scheme == .dark ? Color(red: 0.09, green: 0.09, blue: 0.10) : Color(red: 0.98, green: 0.97, blue: 0.94))
            .ignoresSafeArea()
    }
}
