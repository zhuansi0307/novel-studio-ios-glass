import SwiftUI

struct NewChatSheet: View {
    @Environment(StudioStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var system: String
    @State private var book: String
    @State private var mode: String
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
        _mode = State(initialValue: preset?.mode ?? "work")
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
                    Picker("模式", selection: $mode) {
                        Text("工作").tag("work")
                        Text("聊剧情").tag("discussion")
                    }
                    .pickerStyle(.segmented)
                } footer: {
                    Text(mode == "discussion" ? "聊剧情只读不写，讨论满意后可以一键「按建议修改」。" : "工作模式下 AI 会直接读写项目文件。")
                }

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

                Section {
                    TextField(mode == "discussion" ? "想聊的剧情问题" : "比如：接着写下一章，节奏快一点", text: $text, axis: .vertical)
                        .lineLimit(3...8)
                    let commands = mode == "discussion" ? [] : store.commands(for: system)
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

                // 主任务引擎默认用工作区设置（原创默认可能是 Antigravity）；正文写手默认沿用工作区
                EngineSections(selection: $selection, system: system, showWriter: mode == "work", showPolish: false)

                if let errorText {
                    Section {
                        Text(errorText).foregroundStyle(.red)
                    }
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
                let id = try await store.createChat(system: system, book: book, mode: mode, text: text, selection: selection)
                dismiss()
                store.openChat(id)
            } catch {
                errorText = error.localizedDescription
            }
            busy = false
        }
    }
}
