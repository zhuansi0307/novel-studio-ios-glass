import SwiftUI

struct NewChatSheet: View {
    @Environment(StudioStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var system: String
    @State private var book: String
    @State private var style: String
    @State private var selection = EngineSelection()
    @State private var initialized = false
    @State private var text = ""
    @State private var books: [Book] = []
    @State private var loadingBooks = false
    @State private var busy = false
    @State private var errorText: String? = nil
    init(preset: NewChatPreset?) {
        _system = State(initialValue: preset?.system ?? "webnovel")
        _book = State(initialValue: preset?.book ?? "")
        _style = State(initialValue: preset?.style ?? (UserDefaults.standard.string(forKey: "pref.chatStyle") == "create" ? "create" : "edit"))
        _text = State(initialValue: preset?.text ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("工作区", selection: $system) {
                        ForEach(store.systems) { s in
                            Text(s.short).tag(s.id)
                        }
                    }
                    .pickerStyle(.segmented)
                    Picker("聊法", selection: $style) {
                        Text("修改").tag("edit")
                        Text("创新").tag("create")
                    }
                    .pickerStyle(.segmented)
                } footer: {
                    Text(style == "create" ? "创新模式：放开想，给你几个不同方向的方案，会标出和现有设定冲突的地方。" : "修改模式：以现有设定为准，先核对再给建议。聊定了点「写进去」就写进设定集和大纲。")
                }
                .glassRows()

                Section("作品") {
                    Picker("作品", selection: $book) {
                        Text("不指定").tag("")
                        ForEach(books.filter { $0.kind != "ref" }) { b in
                            Text(b.name).tag(b.rel)
                        }
                        if !book.isEmpty && !books.contains(where: { $0.rel == book }) {
                            Text((book as NSString).lastPathComponent).tag(book)
                        }
                    }
                    if loadingBooks {
                        ProgressView()
                    }
                }
                .glassRows()

                Section {
                    TextField(style == "create" ? "想到什么新点子？" : "聊剧情、改设定，或者：写第 3 章", text: $text, axis: .vertical)
                        .lineLimit(3...8)
                    let commands = store.commands(for: system)
                    if !commands.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            GlassEffectContainer(spacing: 8) {
                                HStack(spacing: 8) {
                                    ForEach(commands) { command in
                                        Button(command.label) { text = command.text }
                                            .buttonStyle(.glass)
                                            .controlSize(.small)
                                    }
                                }
                                .padding(.vertical, 4)
                            }
                        }
                        .scrollClipDisabled()
                    }
                } header: {
                    Text("第一句话（可空）")
                }
                .glassRows()

                // 模型与写手只有一份统一设置（聊天里点模型标签或在设置里改），这里只显示
                Section {
                    Label(store.modelLabel(for: selection) + " · 正文 " + store.writerDescription(WriterConfig(), system: system),
                          systemImage: selection.main.engine == "antigravity" ? "atom" : "cpu")
                        .font(.footnote)
                } header: {
                    Text("模型与写手（统一设置）")
                }
                .glassRows()

                if let errorText {
                    Section {
                        Text(errorText).foregroundStyle(.red)
                    }
                    .glassRows()
                }
            }
            .navigationTitle("新聊天")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        create()
                    } label: {
                        if busy { ProgressView() } else { Text("开始") }
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(busy)
                }
            }
            .task(id: system) { await loadBooks() }
            .onAppear {
                guard !initialized else { return }
                selection = store.newSelection(system: system)
                initialized = true
            }
            .onChange(of: system) {
                // 换工作区：主任务引擎换成那边的默认，写手回到「沿用工作区默认」
                selection.main = store.workspaceMain(system)
                selection.writer = WriterConfig()
            }
        }
        .presentationDetents([.large])
    }

    private func loadBooks() async {
        // 书单先用缓存，选项马上可点
        let cached = store.cachedBooks(system)
        books = cached ?? []
        loadingBooks = cached == nil
        do {
            books = try await store.loadBooks(system)
        } catch {
            if cached == nil { books = [] }
        }
        loadingBooks = false
        if !book.isEmpty && !books.contains(where: { $0.rel == book }) && !books.isEmpty {
            book = ""
        }
    }

    private func create() {
        busy = true
        errorText = nil
        Task {
            do {
                let id = try await store.createChat(system: system, book: book, style: style, text: text, selection: selection)
                dismiss()
                store.openChat(id)
            } catch {
                errorText = error.localizedDescription
            }
            busy = false
        }
    }
}
