import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// 目录内容列表（作品详情和文件夹页共用）。
struct FolderListContent: View {
    @Environment(StudioStore.self) private var store
    let system: String
    let path: String
    var showHidden = false
    var version = 0

    @State private var entries: [FileEntry] = []
    @State private var loaded = false
    @State private var errorText: String? = nil
    @State private var shownKey = ""
    var body: some View {
        LazyVStack(spacing: 8) {
            if !loaded {
                TypingDots().padding(.top, 30)
            } else if let errorText, entries.isEmpty {
                ContentUnavailableView("打不开", systemImage: "folder.badge.questionmark", description: Text(errorText))
            } else if entries.isEmpty {
                ContentUnavailableView("空文件夹", systemImage: "folder")
            }
            ForEach(entries) { entry in
                let full = Fmt.joinPath(path, entry.name)
                if entry.dir {
                    NavigationLink(value: Route.folder(system: system, path: full)) {
                        FileRow(entry: entry)
                    }
                    .buttonStyle(.plain)
                } else if entry.text {
                    NavigationLink(value: Route.file(system: system, path: full)) {
                        FileRow(entry: entry)
                    }
                    .buttonStyle(.plain)
                } else {
                    FileRow(entry: entry).opacity(0.5)
                }
            }
        }
        .animation(.smooth(duration: 0.3), value: entries.map(\.name))
        .task(id: "\(system)|\(path)|\(showHidden)|\(version)|\(store.booksVersion[system] ?? 0)") { await load() }
    }

    private func load() async {
        let key = "\(system)|\(path)|\(showHidden)"
        if shownKey != key {
            // 先摆缓存
            if let cached = store.cachedFiles(system: system, path: path, all: showHidden) {
                entries = cached
                loaded = true
            }
            shownKey = key
        }
        do {
            let list = try await store.listFiles(system: system, path: path, all: showHidden)
            withAnimation(.smooth(duration: 0.3)) { entries = list }
            errorText = nil
        } catch {
            errorText = error.localizedDescription
            store.report(error, hasCache: !entries.isEmpty)
        }
        loaded = true
    }
}

struct FileRow: View {
    let entry: FileEntry

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(entry.dir ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.name)
                    .font(.body)
                    .lineLimit(1)
                HStack(spacing: 8) {
                    if !entry.dir { Text(Fmt.bytes(entry.size)) }
                    if entry.mtime > 0 {
                        Text(Fmt.date(entry.mtime), format: .dateTime.month().day().hour().minute())
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            if entry.dir || entry.text {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var icon: String {
        if entry.dir { return "folder.fill" }
        let lower = entry.name.lowercased()
        if lower.hasSuffix(".md") { return "doc.richtext" }
        if lower.hasSuffix(".json") || lower.hasSuffix(".jsonl") { return "curlybraces" }
        if lower.hasSuffix(".txt") { return "doc.plaintext" }
        return entry.text ? "doc.text" : "doc"
    }
}

struct FolderView: View {
    @Environment(StudioStore.self) private var store
    let system: String
    let path: String

    @State private var showHidden = false
    @State private var version = 0
    @State private var importing = false
    @State private var showMkdir = false
    @State private var folderName = ""

    private var title: String {
        path.isEmpty ? store.systemShort(system) + " 工作区" : (path as NSString).lastPathComponent
    }

    var body: some View {
        ScrollView {
            FolderListContent(system: system, path: path, showHidden: showHidden, version: version)
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
        }
        .background { AmbientBackground() }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .detailScreen()
        .refreshable { version += 1 }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("上传文件", systemImage: "square.and.arrow.up") { importing = true }
                    Button("新建文件夹", systemImage: "folder.badge.plus") {
                        folderName = ""
                        showMkdir = true
                    }
                    Toggle("显示隐藏文件", systemImage: "eye", isOn: $showHidden)
                } label: {
                    Image(systemName: "ellipsis")
                }
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { upload(urls) }
        }
        .alert("新建文件夹", isPresented: $showMkdir) {
            TextField("名称", text: $folderName)
            Button("取消", role: .cancel) {}
            Button("创建") {
                let name = folderName.trimmingCharacters(in: .whitespaces)
                guard !name.isEmpty, !name.contains("/") else { return }
                Task {
                    do {
                        try await store.mkdir(system: system, path: Fmt.joinPath(path, name))
                        version += 1
                    } catch {
                        store.report(error)
                    }
                }
            }
        }
    }

    private func upload(_ urls: [URL]) {
        Task {
            var count = 0
            for url in urls {
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                do {
                    let data = try Data(contentsOf: url)
                    try await store.upload(system: system, dir: path, name: url.lastPathComponent, data: data)
                    count += 1
                } catch {
                    store.report(error)
                }
            }
            if count > 0 {
                store.toast = "已上传 \(count) 个文件"
                version += 1
            }
        }
    }
}

/// 文本文件查看 / 编辑。保存时带上打开时的修改时间，防止覆盖 AI 刚写的内容。
struct FileEditorView: View {
    @Environment(StudioStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let system: String
    let path: String
    var inSheet = false
    var onSaved: (() -> Void)?

    @State private var text = ""
    @State private var original = ""
    @State private var mtime: Double = 0
    @State private var loaded = false
    @State private var saving = false
    @State private var errorText: String? = nil
    @State private var conflict = false
    @State private var note = ""
    @State private var previewing = false
    @State private var historyCount = 0

    private var fileName: String { (path as NSString).lastPathComponent }
    private var dirty: Bool { loaded && text != original }
    private var delta: String {
        let d = Fmt.countWords(text) - Fmt.countWords(original)
        return d == 0 ? "字数不变" : "\(d > 0 ? "+" : "")\(d) 字"
    }

    var body: some View {
        Group {
            if loaded && previewing {
                ScrollView {
                    DiffRowsView(result: TextDiff.compare(original, text), onlyChanged: true)
                        .padding(16)
                }
            } else if loaded {
                TextEditor(text: $text)
                    .font(.system(.body, design: path.hasSuffix(".json") || path.hasSuffix(".jsonl") ? .monospaced : .default))
                    .lineSpacing(4)
                    .scrollContentBackground(.hidden)
                    .padding(.horizontal, 12)
            } else if let errorText {
                ContentUnavailableView("打不开", systemImage: "exclamationmark.triangle", description: Text(errorText))
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background { ReaderPaper() }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if dirty {
                // 修改备注 + 预览改动（同网页版编辑栏）
                VStack(spacing: 8) {
                    TextField("修改备注（可选，例如：精简对话、改结尾节奏）", text: $note)
                        .font(.subheadline)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .glassEffect(.regular.interactive(), in: Capsule())
                    HStack {
                        Text(delta).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        Spacer()
                        Toggle(previewing ? "继续编辑" : "预览改动", isOn: $previewing.animation(.smooth))
                            .toggleStyle(.button)
                            .buttonStyle(.glass)
                            .controlSize(.small)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.smooth(duration: 0.25), value: dirty)
        .navigationTitle(fileName)
        .navigationBarTitleDisplayMode(.inline)
        .detailScreen()
        .toolbar {
            if inSheet {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
            if historyCount > 0 && !dirty {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink(value: Route.fileHistory(system: system, path: path)) {
                        Image(systemName: "clock.arrow.circlepath")
                    }
                    .accessibilityLabel("修改记录（\(historyCount)）")
                }
            }
            if !dirty {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        // 引用：把这个文件交给 AI（同网页版「引用」）
                        Button("在新聊天里引用", systemImage: "text.bubble") {
                            let book = path.components(separatedBy: "/正文/").count > 1 ? path.components(separatedBy: "/正文/")[0] : ""
                            store.presentNewChat(NewChatPreset(system: system, book: book, mode: "work",
                                                               text: "看一下 `\(path)`："))
                        }
                        Button("复制路径", systemImage: "doc.on.doc") {
                            UIPasteboard.general.string = path
                            store.toast = "已复制路径"
                        }
                    } label: {
                        Image(systemName: "quote.bubble")
                    }
                    .accessibilityLabel("引用")
                }
            }
            ToolbarItem(placement: .principal) {
                VStack(spacing: 1) {
                    Text(fileName).font(.headline).lineLimit(1)
                    Text((dirty ? "未保存 · " : "") + "\(Fmt.countWords(text)) 字")
                        .font(.caption2)
                        .foregroundStyle(dirty ? Color.orange : Color.secondary)
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button {
                    save()
                } label: {
                    if saving { ProgressView() } else { Text("保存") }
                }
                .buttonStyle(.glassProminent)
                .disabled(!dirty || saving)
            }
        }
        .task { await load() }
        .alert("文件已被改过", isPresented: $conflict) {
            Button("重新载入（放弃我的修改）", role: .destructive) { Task { await reloadDiscarding() } }
            Button("复制我的修改后重新载入") {
                UIPasteboard.general.string = text
                Task { await reloadDiscarding() }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("打开后这个文件被改过了（可能是 AI 刚写过）。")
        }
    }

    private func load() async {
        // 先用缓存显示（保存时仍带着它的修改时间，文件在服务器上被改过会走冲突提示，不会覆盖）
        if !loaded, let cached = store.cachedFile(system: system, path: path) {
            text = cached.text
            original = cached.text
            mtime = cached.mtime
            loaded = true
        }
        do {
            let file = try await store.readFile(system: system, path: path)
            historyCount = file.historyCount
            if text == original {
                // 还没动过：直接换成最新版
                text = file.text
                original = file.text
                mtime = file.mtime
            }
            loaded = true
            errorText = nil
        } catch {
            if !loaded { errorText = error.localizedDescription }
            store.report(error, hasCache: loaded)
        }
    }

    private func reloadDiscarding() async {
        text = original
        await load()
    }

    private func save() {
        saving = true
        let snapshot = text
        Task {
            do {
                mtime = try await store.saveFile(system: system, path: path, text: snapshot, mtime: mtime, note: note)
                original = snapshot
                note = ""
                previewing = false
                historyCount += 1
                store.toast = "已保存，修改记录里能对比和恢复"
                onSaved?()
            } catch let error as APIError where error.status == 409 {
                conflict = true
            } catch {
                store.report(error)
            }
            saving = false
        }
    }
}
