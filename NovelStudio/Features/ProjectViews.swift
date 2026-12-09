import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - 章节详情（写手记录、修改记录）

/// 一章的资料：阅读 / 手工编辑 / 修改与润色对比，以及每次写手运行留下的文件（同网页版章节面板展开后的内容）。
struct ChapterInfoView: View {
    @Environment(StudioStore.self) private var store
    let system: String
    let book: String
    let chapter: Chapter

    @State private var confirmClear = false
    @State private var clearing = false
    @State private var records: [ChapterRecord]

    init(system: String, book: String, chapter: Chapter) {
        self.system = system
        self.book = book
        self.chapter = chapter
        _records = State(initialValue: chapter.records)
    }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text(chapter.displayTitle).font(.title3.bold())
                    HStack(spacing: 8) {
                        if chapter.words > 0 { Text(Fmt.words(chapter.words)) }
                        if let w = chapter.writer { Text("写手：" + w.text) }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
                if chapter.readable {
                    NavigationLink(value: Route.file(system: system, path: chapter.path)) {
                        Label("手工编辑正文", systemImage: "square.and.pencil")
                    }
                    if chapter.versionCount > 0 {
                        NavigationLink(value: Route.fileHistory(system: system, path: chapter.path)) {
                            Label("修改 / 润色对比（\(chapter.versionCount)）", systemImage: "arrow.left.arrow.right")
                        }
                    }
                }
            }

            if records.isEmpty {
                Section("写手记录") {
                    Text("无写手记录").foregroundStyle(.secondary)
                }
            } else {
                Section {
                    ForEach(records) { record in
                        DisclosureGroup {
                            if let w = record.writer {
                                Text(w.text).font(.caption).foregroundStyle(.secondary)
                            }
                            let files = record.labeledFiles
                            if files.isEmpty {
                                Text("没有可看的文件").font(.caption).foregroundStyle(.secondary)
                            }
                            ForEach(files, id: \.file.path) { item in
                                NavigationLink(value: Route.file(system: system, path: item.file.path)) {
                                    HStack {
                                        Text(item.label).font(.subheadline)
                                        Spacer()
                                        Text(Fmt.bytes(item.file.size)).font(.caption2).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        } label: {
                            HStack {
                                Text(record.label)
                                Spacer()
                                if !record.statusLabel.isEmpty {
                                    StatusText(text: record.statusLabel, bad: ["调用失败", "已暂停", "未发出"].contains(record.statusLabel))
                                }
                            }
                        }
                    }
                } header: {
                    Text("写手记录（\(records.count) 次）")
                } footer: {
                    if chapter.n != nil {
                        Button(role: .destructive) {
                            confirmClear = true
                        } label: {
                            Label(clearing ? "正在清空…" : "清空本章写手记录", systemImage: "trash")
                        }
                        .disabled(clearing)
                        .padding(.top, 6)
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background { AmbientBackground() }
        .navigationTitle("章节资料")
        .navigationBarTitleDisplayMode(.inline)
        .detailScreen()
        .toolbar {
            if chapter.readable {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink(value: Route.file(system: system, path: chapter.path)) {
                        Image(systemName: "square.and.pencil")
                    }
                }
            }
        }
        .confirmationDialog("清空第 \(chapter.n ?? 0) 章写手记录？", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("清空记录", role: .destructive) { clear() }
        } message: {
            Text("本章的写手记录（发稿提示词、材料、原始输出、回执）都会清空。正文和书稿版本会保留。")
        }
    }

    private func clear() {
        guard let n = chapter.n else { return }
        clearing = true
        Task {
            do {
                try await store.clearWriterHistory(system: system, book: book, chapter: n)
                withAnimation(.smooth) { records = [] }
                store.toast = "已清空本章写手记录"
            } catch {
                store.report(error)
            }
            clearing = false
        }
    }
}

struct StatusText: View {
    let text: String
    var bad = false

    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(bad ? Color.red : Color.green)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background((bad ? Color.red : Color.green).opacity(0.13), in: Capsule())
    }
}

// MARK: - 书稿版本列表

/// 版本与修改记录：润色稿、手工修改，按类型和章节筛选（同网页版「版本」面板）。
struct VersionsList: View {
    @Environment(StudioStore.self) private var store
    let system: String
    let book: String

    @State private var versions: [VersionSummary] = []
    @State private var loaded = false
    @State private var kind = "all"
    @State private var chapter = ""
    @State private var deleting: VersionSummary? = nil

    private var chapters: [String] {
        var seen = Set<String>()
        return versions.map(\.chapter).filter { seen.insert($0).inserted }
    }

    private var visible: [VersionSummary] {
        versions.filter { v in
            if kind == "polish" && v.isManual { return false }
            if kind == "manual" && !v.isManual { return false }
            if !chapter.isEmpty && v.chapter != chapter { return false }
            return true
        }
    }

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 10) {
            if !loaded {
                ShelfPlaceholder()
            } else if versions.isEmpty {
                ContentUnavailableView("还没有修改记录", systemImage: "clock.arrow.circlepath",
                                       description: Text("润色或手工修改正文后，会在这里自动保存修改记录，支持逐段对比和左右对照。"))
            } else {
                filters
                ForEach(visible) { v in
                    NavigationLink(value: Route.version(system: system, book: book, id: v.id)) {
                        VersionRow(version: v)
                    }
                    .buttonStyle(.plain)
                    .cardScrollEffect()
                    .contextMenu {
                        Button("删除这份记录", systemImage: "trash", role: .destructive) { deleting = v }
                    }
                }
                if visible.isEmpty {
                    Text("当前筛选条件下没有记录。").font(.footnote).foregroundStyle(.secondary).padding()
                }
            }
        }
        .animation(.smooth(duration: 0.3), value: visible.map(\.id))
        .task(id: "\(system)|\(book)|\(store.booksVersion[system] ?? 0)") { await load() }
        .confirmationDialog("删除修改记录「\(deleting?.chapterTitle ?? "")」？", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
            Button("删除", role: .destructive) {
                if let v = deleting { remove(v) }
                deleting = nil
            }
        } message: {
            Text("会把这份记录移到书稿版本目录下的「.已删除」文件夹，列表里不再显示。当前正文不受影响。")
        }
    }

    private var filters: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    filterChip("all", "全部 (\(versions.count))")
                    filterChip("polish", "润色 (\(versions.filter { !$0.isManual }.count))")
                    filterChip("manual", "手工修改 (\(versions.filter(\.isManual).count))")
                    if chapters.count > 1 {
                        Menu {
                            Picker("章节", selection: $chapter) {
                                Text("全部章节").tag("")
                                ForEach(chapters, id: \.self) { c in
                                    Text(Chapter.stripExt(c)).tag(c)
                                }
                            }
                        } label: {
                            Label(chapter.isEmpty ? "全部章节" : Chapter.stripExt(chapter), systemImage: "line.3.horizontal.decrease")
                                .font(.footnote.weight(.semibold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                        }
                        .glassEffect(.regular.interactive(), in: Capsule())
                    }
                }
            }
        }
        .scrollClipDisabled()
    }

    private func filterChip(_ id: String, _ label: String) -> some View {
        Button {
            withAnimation(.bouncy(duration: 0.35)) { kind = id }
        } label: {
            Text(label)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(kind == id ? Color.white : Color.primary)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
        }
        .buttonStyle(.plain)
        .glassEffect(kind == id ? Glass.regular.tint(.accentColor).interactive() : Glass.regular.interactive(), in: Capsule())
    }

    private func load() async {
        if !loaded, let cached = store.cachedVersions(system: system, book: book) {
            versions = cached
            loaded = true
        }
        do {
            let list = try await store.loadVersions(system: system, book: book)
            withAnimation(.smooth) { versions = list }
        } catch {
            store.report(error, hasCache: loaded)
        }
        loaded = true
    }

    private func remove(_ v: VersionSummary) {
        Task {
            do {
                try await store.deleteVersion(system: system, book: book, id: v.id)
                withAnimation(.smooth) { versions.removeAll { $0.id == v.id } }
                store.toast = "已删除记录"
            } catch {
                store.report(error)
            }
        }
    }
}

/// 独立的版本页（从文件修改记录跳过来时用）。
struct VersionsView: View {
    let system: String
    let book: String

    var body: some View {
        ScrollView {
            VersionsList(system: system, book: book)
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
        }
        .background { AmbientBackground() }
        .navigationTitle("版本与修改记录")
        .navigationBarTitleDisplayMode(.inline)
        .detailScreen()
    }
}

struct VersionRow: View {
    let version: VersionSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                KindBadge(manual: version.isManual)
                Text(version.chapterTitle).font(.subheadline.weight(.semibold)).lineLimit(1)
                if !version.isManual && version.referenceIncluded == true {
                    Text("含参考").font(.caption2).foregroundStyle(.green)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            }
            Text(version.stateLabel)
                .font(.caption.weight(.medium))
                .foregroundStyle(version.decision.isEmpty && !version.isManual ? Color.orange : Color.secondary)
            Text(version.meta)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

struct KindBadge: View {
    let manual: Bool

    var body: some View {
        Text(manual ? "手工" : "润色")
            .font(.caption2.weight(.bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(manual ? Color.teal : Color.indigo, in: Capsule())
    }
}

// MARK: - 书稿版本详情

/// 一份修改记录：逐段对比、左右对照、各稿全文；采用某稿、基于某稿编辑、下载整本、删除（同网页版）。
struct VersionDetailView: View {
    @Environment(StudioStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let system: String
    let book: String
    let id: String

    @State private var detail: VersionDetail? = nil
    @State private var errorText: String? = nil
    @State private var siblings: [VersionSummary] = []
    @State private var mode = "diff"
    @State private var target = "self"
    @State private var peer: VersionDetail? = nil
    @State private var onlyChanged = false
    @State private var busy = false
    @State private var editing = false
    @State private var shareURL: URL? = nil
    @State private var confirmDelete = false
    @State private var choiceTick = 0

    var body: some View {
        Group {
            if let detail {
                content(detail)
            } else if let errorText {
                ContentUnavailableView("打不开这份记录", systemImage: "exclamationmark.triangle", description: Text(errorText))
            } else {
                VStack(spacing: 12) {
                    TypingDots()
                    Text("读取修改记录…").font(.footnote).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background { ReaderPaper() }
        .navigationTitle(detail?.summary.chapterTitle ?? "修改记录")
        .navigationBarTitleDisplayMode(.inline)
        .detailScreen()
        .toolbar {
            if let detail {
                ToolbarItem(placement: .topBarTrailing) { moreMenu(detail) }
            }
        }
        .task { await load() }
        .sensoryFeedback(.success, trigger: choiceTick)
        .sheet(isPresented: $editing) {
            if let detail {
                VersionEditSheet(detail: detail, sourceVariant: editSource) { text, note in
                    try await saveEdit(source: editSource, text: text, note: note)
                }
            }
        }
        .sheet(item: Binding(get: { shareURL.map { ShareItem(url: $0) } }, set: { if $0 == nil { shareURL = nil } })) { item in
            ShareSheet(url: item.url)
        }
        .confirmationDialog("删除这份修改记录？", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("删除", role: .destructive) { remove() }
        } message: {
            Text("会把这份记录移到书稿版本目录下的「.已删除」文件夹，列表里不再显示。当前正文不受影响。")
        }
    }

    private var editSource: String { ["diff", "split"].contains(mode) ? "after" : mode }

    @ViewBuilder
    private func content(_ d: VersionDetail) -> some View {
        let s = d.summary
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                header(s)
                modePicker(s, d)
                if ["diff", "split"].contains(mode) {
                    comparePicker(s, d)
                    let pair = pairTexts(d)
                    let result = TextDiff.compare(pair.left, pair.right)
                    DiffStatsBar(result: result, leftLabel: pair.leftLabel, rightLabel: pair.rightLabel, onlyChanged: $onlyChanged)
                    if mode == "diff" {
                        DiffRowsView(result: result, onlyChanged: onlyChanged)
                    } else {
                        SplitRowsView(result: result, onlyChanged: onlyChanged, leftLabel: pair.leftLabel, rightLabel: pair.rightLabel)
                    }
                } else {
                    let text = d.text(mode)
                    Text("\(Fmt.countWords(text)) 字").font(.caption).foregroundStyle(.secondary)
                    ForEach(Array(TextDiff.paragraphs(text).enumerated()), id: \.offset) { _, p in
                        Text(p.hasPrefix("　") ? p : "　　" + p)
                            .font(.system(size: 17, design: .serif))
                            .lineSpacing(8)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .textSelection(.enabled)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { actionBar(s) }
    }

    private func header(_ s: VersionSummary) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                KindBadge(manual: s.isManual)
                Text(s.isManual ? "手工修改" : "润色记录").font(.subheadline.weight(.semibold))
                Spacer()
                Text(s.stateLabel).font(.caption.weight(.medium)).foregroundStyle(.secondary)
            }
            if !s.isManual {
                Text([s.model.isEmpty ? "" : "模型：" + s.model,
                      s.referenceIncluded == true ? "已附带参考原文" + (s.referenceChars > 0 ? "（\(Fmt.words(s.referenceChars))）" : "") : "无参考原文"]
                        .filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
            }
            if !s.note.isEmpty { Text("备注：" + s.note).font(.caption) }
            if !s.request.isEmpty { Text("本次要求：" + s.request).font(.caption) }
            Text(s.createdDate.formatted(date: .abbreviated, time: .shortened)).font(.caption2).foregroundStyle(.secondary)
            if !s.deepAvailable && !s.deepStatus.isEmpty && s.deepStatus != "completed" && !s.deepMessage.isEmpty {
                Text(s.deepMessage).font(.caption).foregroundStyle(.orange)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func modePicker(_ s: VersionSummary, _ d: VersionDetail) -> some View {
        let items: [(String, String)] = [("diff", "逐段对比"), ("split", "左右对照")] + s.variants.map { ($0.key, $0.label) }
        return ScrollView(.horizontal, showsIndicators: false) {
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    ForEach(items, id: \.0) { item in
                        Button {
                            withAnimation(.bouncy(duration: 0.35)) { mode = item.0 }
                        } label: {
                            Text(item.1)
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(mode == item.0 ? Color.white : Color.primary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                        }
                        .buttonStyle(.plain)
                        .glassEffect(mode == item.0 ? Glass.regular.tint(.accentColor).interactive() : Glass.regular.interactive(), in: Capsule())
                    }
                }
            }
        }
        .scrollClipDisabled()
        .sensoryFeedback(.selection, trigger: mode)
    }

    private func comparePicker(_ s: VersionSummary, _ d: VersionDetail) -> some View {
        Menu {
            Picker("对比", selection: $target) {
                Text("本记录：\(s.variantLabel("before")) → \(s.variantLabel("after"))").tag("self")
                if d.deep != nil {
                    Text("本记录：\(s.variantLabel("before")) → \(s.variantLabel("deep"))").tag("deep")
                }
                if d.current != nil {
                    Text("\(s.variantLabel("before")) → 当前最新正文").tag("before-current")
                    Text("\(s.variantLabel("after")) → 当前最新正文").tag("after-current")
                }
                ForEach(siblings.filter { $0.id != id }.prefix(15)) { sib in
                    Text("对比 \(sib.isManual ? "手工" : "润色")（\(sib.createdDate.formatted(date: .numeric, time: .shortened))\(sib.note.isEmpty ? "" : " · " + String(sib.note.prefix(12)))）→ 本记录")
                        .tag("peer:" + sib.id)
                }
            }
        } label: {
            Label("对比：" + pairTexts(d).leftLabel + " → " + pairTexts(d).rightLabel, systemImage: "arrow.left.arrow.right")
                .font(.footnote)
                .lineLimit(1)
        }
        .onChange(of: target) { _, value in
            peer = nil
            guard value.hasPrefix("peer:") else { return }
            let peerId = String(value.dropFirst(5))
            Task {
                if let p = try? await store.loadVersion(system: system, book: book, id: peerId), target == value { peer = p }
            }
        }
    }

    private func pairTexts(_ d: VersionDetail) -> (left: String, right: String, leftLabel: String, rightLabel: String) {
        let s = d.summary
        switch target {
        case "deep" where d.deep != nil:
            return (d.before, d.deep ?? "", s.variantLabel("before"), s.variantLabel("deep"))
        case "before-current" where d.current != nil:
            return (d.before, d.current ?? "", s.variantLabel("before"), "当前最新正文")
        case "after-current" where d.current != nil:
            return (d.after, d.current ?? "", s.variantLabel("after"), "当前最新正文")
        default:
            if target.hasPrefix("peer:"), let peer {
                let label = "\(peer.summary.isManual ? "手工修改" : "润色")（\(peer.summary.createdDate.formatted(date: .numeric, time: .shortened))）· 后"
                return (peer.after, d.after, label, "本记录 · " + s.variantLabel("after"))
            }
            return (d.before, d.after, s.variantLabel("before"), s.variantLabel("after"))
        }
    }

    private func actionBar(_ s: VersionSummary) -> some View {
        let variant = editSource
        let chosen = s.decision == variant
        let label: String = chosen ? "当前已选用"
            : variant == "before" ? (s.isManual ? "恢复修改前" : "恢复原稿")
            : (s.isManual ? "恢复此修改稿" : "采用" + s.variantLabel(variant))
        return GlassEffectContainer(spacing: 10) {
            HStack(spacing: 10) {
                Button {
                    choose(variant)
                } label: {
                    HStack(spacing: 6) {
                        if busy { ProgressView().tint(.white) } else { Image(systemName: chosen ? "checkmark.seal.fill" : "checkmark.seal") }
                        Text(label).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .disabled(chosen || busy)
                Button {
                    editing = true
                } label: {
                    Label("编辑", systemImage: "square.and.pencil")
                }
                .buttonStyle(.glass)
                .disabled(busy)
            }
            .controlSize(.large)
            .padding(.horizontal, 16)
            .padding(.bottom, 6)
        }
    }

    private func moreMenu(_ d: VersionDetail) -> some View {
        Menu {
            Section("下载整本（txt）") {
                ForEach(d.summary.variants, id: \.key) { v in
                    Button(v.label, systemImage: "square.and.arrow.down") { download(v.key, label: v.label) }
                }
            }
            Section {
                Button("删除这份记录", systemImage: "trash", role: .destructive) { confirmDelete = true }
            }
        } label: {
            Image(systemName: "ellipsis")
        }
    }

    private func load() async {
        if detail == nil, let cached = store.cachedVersion(system: system, book: book, id: id) { detail = cached }
        do {
            let fresh = try await store.loadVersion(system: system, book: book, id: id)
            detail = fresh
            errorText = nil
            siblings = (try? await store.loadVersions(system: system, book: book, chapter: fresh.summary.chapter)) ?? []
        } catch {
            if detail == nil { errorText = error.localizedDescription }
            store.report(error, hasCache: detail != nil)
        }
    }

    private func choose(_ variant: String) {
        busy = true
        Task {
            do {
                try await store.chooseVersion(system: system, book: book, id: id, choice: variant)
                choiceTick += 1
                store.toast = "已写回正文"
                await load()
            } catch {
                store.report(error)
            }
            busy = false
        }
    }

    private func saveEdit(source: String, text: String, note: String) async throws {
        let changed = try await store.saveVersionEdit(system: system, book: book, id: id, sourceVariant: source, text: text, note: note)
        store.toast = changed ? "已保存为新的手工修改，并写回正文" : "内容没有变化"
        await load()
    }

    private func download(_ variant: String, label: String) {
        Task {
            do {
                shareURL = try await store.downloadVersion(system: system, book: book, id: id, variant: variant, label: label)
            } catch {
                store.report(error)
            }
        }
    }

    private func remove() {
        Task {
            do {
                try await store.deleteVersion(system: system, book: book, id: id)
                store.toast = "已删除记录"
                dismiss()
            } catch {
                store.report(error)
            }
        }
    }
}

/// 基于某一稿手工修改。
struct VersionEditSheet: View {
    @Environment(\.dismiss) private var dismiss
    let detail: VersionDetail
    let sourceVariant: String
    let onSave: (String, String) async throws -> Void

    @State private var text: String
    @State private var note = ""
    @State private var preview = false
    @State private var saving = false
    @State private var errorText: String? = nil

    init(detail: VersionDetail, sourceVariant: String, onSave: @escaping (String, String) async throws -> Void) {
        self.detail = detail
        self.sourceVariant = sourceVariant
        self.onSave = onSave
        _text = State(initialValue: detail.text(sourceVariant))
    }

    private var original: String { detail.text(sourceVariant) }
    private var delta: String {
        let old = Fmt.countWords(original), now = Fmt.countWords(text), d = now - old
        return d == 0 ? "\(now) 字（未改动）" : "\(now) 字（\(d > 0 ? "+" : "")\(d)）"
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if preview {
                    ScrollView {
                        DiffRowsView(result: TextDiff.compare(original, text), onlyChanged: true)
                            .padding(16)
                    }
                } else {
                    TextEditor(text: $text)
                        .font(.system(size: 17, design: .serif))
                        .lineSpacing(6)
                        .scrollContentBackground(.hidden)
                        .padding(.horizontal, 12)
                }
                VStack(spacing: 8) {
                    if let errorText { Text(errorText).font(.footnote).foregroundStyle(.red) }
                    TextField("修改备注（可选，例如：精简对话、改结尾节奏）", text: $note)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .glassEffect(.regular.interactive(), in: Capsule())
                    HStack {
                        Text(delta).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        Spacer()
                        Toggle("预览改动", isOn: $preview.animation(.smooth)).toggleStyle(.button).buttonStyle(.glass).controlSize(.small)
                    }
                }
                .padding(12)
            }
            .background { ReaderPaper() }
            .navigationTitle("基于「\(detail.summary.variantLabel(sourceVariant))」修改")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        saving = true
                        errorText = nil
                        Task {
                            do {
                                try await onSave(text, note)
                                dismiss()
                            } catch {
                                errorText = error.localizedDescription
                            }
                            saving = false
                        }
                    } label: {
                        if saving { ProgressView() } else { Text("保存并写回正文") }
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(saving)
                }
            }
        }
    }
}

// MARK: - 对比视图

struct DiffStatsBar: View {
    let result: DiffResult
    let leftLabel: String
    let rightLabel: String
    @Binding var onlyChanged: Bool

    var body: some View {
        HStack(spacing: 10) {
            Label("\(result.changedCount) 处改动", systemImage: "text.badge.checkmark").font(.caption.weight(.semibold))
            Text("+\(result.added)").font(.caption.monospacedDigit()).foregroundStyle(.green)
            Text("−\(result.removed)").font(.caption.monospacedDigit()).foregroundStyle(.red)
            Spacer()
            Toggle("只看改动", isOn: $onlyChanged.animation(.smooth)).toggleStyle(.button).controlSize(.mini).buttonStyle(.glass)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .glassEffect(.regular, in: Capsule())
    }
}

/// 逐段对比：没改的段落照常显示，改过的段落逐字标出增删。
struct DiffRowsView: View {
    let result: DiffResult
    var onlyChanged = false

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 10) {
            let rows = onlyChanged ? result.rows.filter { $0.kind != .same } : result.rows
            if rows.isEmpty {
                Text("两稿完全一样。").font(.footnote).foregroundStyle(.secondary)
            }
            ForEach(rows) { row in
                rowView(row)
            }
        }
    }

    @ViewBuilder
    private func rowView(_ row: DiffRow) -> some View {
        switch row.kind {
        case .same:
            Text(row.right).font(.system(size: 16, design: .serif)).lineSpacing(6)
                .fixedSize(horizontal: false, vertical: true)
        case .added:
            Text(row.right).font(.system(size: 16, design: .serif)).lineSpacing(6)
                .foregroundStyle(Color(red: 0.1, green: 0.5, blue: 0.25))
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.green.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        case .removed:
            Text(row.left).font(.system(size: 16, design: .serif)).lineSpacing(6)
                .strikethrough()
                .foregroundStyle(.red)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        case .changed:
            Text(row.inline ?? AttributedString(row.right)).font(.system(size: 16, design: .serif)).lineSpacing(6)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.yellow.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }
}

/// 左右对照：两稿并排，改过的段落标色。
struct SplitRowsView: View {
    let result: DiffResult
    var onlyChanged = false
    let leftLabel: String
    let rightLabel: String

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                Text(leftLabel).font(.caption.weight(.semibold)).frame(maxWidth: .infinity, alignment: .leading)
                Text(rightLabel).font(.caption.weight(.semibold)).frame(maxWidth: .infinity, alignment: .leading)
            }
            .foregroundStyle(.secondary)
            ForEach(onlyChanged ? result.rows.filter { $0.kind != .same } : result.rows) { row in
                HStack(alignment: .top, spacing: 8) {
                    cell(row.left, color: row.kind == .same ? nil : Color.red)
                    cell(row.right, color: row.kind == .same ? nil : Color.green)
                }
            }
        }
    }

    private func cell(_ text: String, color: Color?) -> some View {
        Text(text)
            .font(.system(size: 14, design: .serif))
            .lineSpacing(4)
            .fixedSize(horizontal: false, vertical: true)
            .padding(6)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .background((color ?? .clear).opacity(text.isEmpty ? 0 : 0.1), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

// MARK: - 分享（下载的 txt）

struct ShareItem: Identifiable {
    let url: URL
    var id: String { url.path }
}

struct ShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

// MARK: - 文件修改记录

/// 一个文件的修改与润色记录。正文章节的记录就是书稿版本；其他文件是每次手工保存时自动记下的前后两版。
struct FileHistoryView: View {
    @Environment(StudioStore.self) private var store
    let system: String
    let path: String

    @State private var records: [JSON] = []
    @State private var isChapter = false
    @State private var book = ""
    @State private var loaded = false
    @State private var errorText: String? = nil
    @State private var filter = "all"

    private var fileName: String { Chapter.stripExt((path as NSString).lastPathComponent) }

    private var visible: [JSON] {
        records.filter { r in
            filter == "all" || (filter == "manual" ? r["kind"].str == "manual" : r["kind"].str != "manual")
        }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                if !loaded {
                    ShelfPlaceholder()
                } else if let errorText {
                    ContentUnavailableView("读不到记录", systemImage: "exclamationmark.triangle", description: Text(errorText))
                } else if records.isEmpty {
                    ContentUnavailableView("还没有修改记录", systemImage: "clock.arrow.circlepath",
                                           description: Text("直接编辑并保存后，就会自动记录每次变动。"))
                } else {
                    if isChapter {
                        Picker("类型", selection: $filter) {
                            Text("全部 (\(records.count))").tag("all")
                            Text("润色 (\(records.filter { $0["kind"].str != "manual" }.count))").tag("polish")
                            Text("手工修改 (\(records.filter { $0["kind"].str == "manual" }.count))").tag("manual")
                        }
                        .pickerStyle(.segmented)
                    }
                    ForEach(visible, id: \.self) { r in
                        NavigationLink(value: isChapter ? Route.version(system: system, book: book, id: r["id"].str)
                                                        : Route.fileRecord(system: system, path: path, id: r["id"].str)) {
                            row(r)
                        }
                        .buttonStyle(.plain)
                        .cardScrollEffect()
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background { AmbientBackground() }
        .navigationTitle(fileName + " · 修改记录")
        .navigationBarTitleDisplayMode(.inline)
        .detailScreen()
        .task { await load() }
        .refreshable { await load() }
    }

    private func row(_ r: JSON) -> some View {
        let v = VersionSummary(json: r)
        let title = v.isManual ? (v.note.isEmpty ? "手工编辑保存" : v.note) : (v.request.isEmpty ? "章节润色" : v.request)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                KindBadge(manual: v.isManual)
                Text(title).font(.subheadline.weight(.semibold)).lineLimit(2)
                Spacer(minLength: 4)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            }
            Text(isChapter ? v.stateLabel : "点按对比 / 恢复").font(.caption).foregroundStyle(.secondary)
            Text(v.meta).font(.caption2).foregroundStyle(.secondary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func load() async {
        do {
            let j = try await store.fileHistory(system: system, path: path)
            records = j["records"].array
            isChapter = j["isChapter"].bool
            book = j["book"].str
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
        loaded = true
    }
}

/// 普通文件的一条修改记录：对比修改前 / 修改后 / 当前，并可恢复。
struct FileRecordView: View {
    @Environment(StudioStore.self) private var store
    let system: String
    let path: String
    let id: String

    @State private var entry: JSON? = nil
    @State private var errorText: String? = nil
    @State private var target = "before-after"
    @State private var onlyChanged = false
    @State private var confirmRestore: String? = nil
    @State private var busy = false

    var body: some View {
        Group {
            if let entry {
                content(entry)
            } else if let errorText {
                ContentUnavailableView("读不到这条记录", systemImage: "exclamationmark.triangle", description: Text(errorText))
            } else {
                TypingDots().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background { ReaderPaper() }
        .navigationTitle("修改记录")
        .navigationBarTitleDisplayMode(.inline)
        .detailScreen()
        .task { await load() }
        .confirmationDialog(confirmRestore == "before" ? "恢复成修改前的版本？" : "恢复成修改后的版本？",
                            isPresented: Binding(get: { confirmRestore != nil }, set: { if !$0 { confirmRestore = nil } }),
                            titleVisibility: .visible) {
            Button("恢复", role: .destructive) {
                if let v = confirmRestore { restore(v) }
                confirmRestore = nil
            }
        } message: {
            Text("当前内容会先另存一条修改记录，可以随时再恢复回来。")
        }
    }

    private func content(_ e: JSON) -> some View {
        let before = e["before"].str, after = e["after"].str, current = e["current"].string
        let pair: (String, String, String, String) = {
            switch target {
            case "after-current": return (after, current ?? "", "修改后", "当前")
            case "before-current": return (before, current ?? "", "修改前", "当前")
            default: return (before, after, "修改前", "修改后")
            }
        }()
        let result = TextDiff.compare(pair.0, pair.1)
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(e["note"].string ?? "手工编辑保存").font(.headline)
                    Text(Fmt.date(e["created"].double ?? 0).formatted(date: .abbreviated, time: .shortened))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Picker("对比", selection: $target) {
                    Text("修改前 → 修改后").tag("before-after")
                    if current != nil {
                        Text("修改后 → 当前").tag("after-current")
                        Text("修改前 → 当前").tag("before-current")
                    }
                }
                .pickerStyle(.segmented)
                DiffStatsBar(result: result, leftLabel: pair.2, rightLabel: pair.3, onlyChanged: $onlyChanged)
                DiffRowsView(result: result, onlyChanged: onlyChanged)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .textSelection(.enabled)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    Button { confirmRestore = "before" } label: {
                        Label("恢复修改前", systemImage: "arrow.uturn.backward").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glass)
                    Button { confirmRestore = "after" } label: {
                        Label("恢复修改后", systemImage: "arrow.uturn.forward").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent)
                }
                .controlSize(.large)
                .disabled(busy)
                .padding(.horizontal, 16)
                .padding(.bottom, 6)
            }
        }
    }

    private func load() async {
        do {
            entry = try await store.fileRecord(system: system, path: path, id: id)
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
    }

    private func restore(_ variant: String) {
        busy = true
        Task {
            do {
                try await store.restoreFile(system: system, path: path, id: id, variant: variant)
                store.toast = "已恢复"
                await load()
            } catch {
                store.report(error)
            }
            busy = false
        }
    }
}

// MARK: - 参考原文

/// 作品的参考原文：写章与润色时随机取一段给写手参考文风。可上传、删除、调注入上限（同网页版）。
struct RefsList: View {
    @Environment(StudioStore.self) private var store
    let book: String

    @State private var info: RefsInfo? = nil
    @State private var tokens: Double = 50_000
    @State private var savedTokens: Int? = nil
    @State private var saving = false
    @State private var importing = false
    @State private var uploading = false
    @State private var deleting: RefFile? = nil

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 10) {
            Button {
                importing = true
            } label: {
                Label(uploading ? "正在上传…" : "上传参考原文（txt / md）", systemImage: "square.and.arrow.up")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
            .disabled(uploading)
            Text("每次从一份参考原文中随机取一段连续内容，用于参考文风。上传的文件完整保留。")
                .font(.caption).foregroundStyle(.secondary)
            if let info {
                budget(info)
                Text(info.files.isEmpty ? "还没有参考原文。" : "共 \(info.files.count) 份，约 \(Fmt.words(info.files.reduce(0) { $0 + $1.chars }))")
                    .font(.footnote).foregroundStyle(.secondary)
                ForEach(info.files) { file in
                    NavigationLink(value: Route.file(system: "webnovel", path: file.path)) {
                        HStack(spacing: 12) {
                            Image(systemName: "doc.text").foregroundStyle(.tint)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(file.name).lineLimit(1)
                                Text(Fmt.words(file.chars)).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button {
                                deleting = file
                            } label: {
                                Image(systemName: "trash").foregroundStyle(.red)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(14)
                        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            } else {
                ShelfPlaceholder()
            }
        }
        .task(id: book) { await load() }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.plainText, .text, UTType(filenameExtension: "md") ?? .text],
                      allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { upload(urls) }
        }
        .confirmationDialog("删除参考原文「\(deleting?.name ?? "")」？", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
            Button("删除", role: .destructive) {
                if let f = deleting { remove(f) }
                deleting = nil
            }
        } message: {
            Text("删除后这个文件会从本作品的参考原文目录里移除。")
        }
    }

    private func budget(_ info: RefsInfo) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("参考原文注入上限").font(.subheadline.weight(.semibold))
                Spacer()
                Text(tokenLabel(Int(tokens))).font(.subheadline.monospacedDigit())
                    .contentTransition(.numericText(value: tokens))
            }
            Slider(value: $tokens, in: Double(info.minTokens)...Double(max(info.minTokens + 10_000, info.maxTokens)), step: 10_000,
                   onEditingChanged: { editing in
                       if !editing { saveBudget() }
                   })
            HStack {
                Text(tokenLabel(info.minTokens))
                Spacer()
                Text(saving ? "保存中…" : savedTokens.map { "已保存 " + tokenLabel($0) } ?? "当前上限 \(info.limit / 10_000) 万字符")
                Spacer()
                Text(tokenLabel(info.maxTokens))
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            Text("由本地估算，只算参考原文。模型还有自己的上下文限制。").font(.caption2).foregroundStyle(.secondary)
        }
        .padding(14)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func tokenLabel(_ n: Int) -> String {
        let w = Double(n) / 10_000
        return (w == w.rounded() ? String(Int(w)) : String(format: "%.1f", w)) + " 万 token"
    }

    private func load() async {
        if info == nil, let cached = store.cachedRefs(book: book) { apply(cached) }
        do {
            apply(try await store.loadRefs(book: book))
        } catch {
            store.report(error, hasCache: info != nil)
        }
    }

    private func apply(_ r: RefsInfo) {
        info = r
        savedTokens = r.tokens
        tokens = Double(((r.tokens ?? 50_000) + 5_000) / 10_000 * 10_000)
    }

    private func saveBudget() {
        let value = Int(tokens)
        saving = true
        Task {
            do {
                try await store.saveRefBudget(book: book, tokens: value)
                savedTokens = value
            } catch {
                store.report(error)
            }
            saving = false
        }
    }

    private func upload(_ urls: [URL]) {
        uploading = true
        Task {
            var count = 0
            for url in urls {
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                do {
                    let data = try Data(contentsOf: url)
                    if data.count > 30_000_000 { store.toast = "\(url.lastPathComponent) 太大了"; continue }
                    try await store.upload(system: "webnovel", dir: book + "/参考原文", name: url.lastPathComponent, data: data)
                    count += 1
                } catch {
                    store.report(error)
                }
            }
            if count > 0 { store.toast = "已上传 \(count) 份参考原文" }
            uploading = false
            await load()
        }
    }

    private func remove(_ f: RefFile) {
        Task {
            do {
                try await store.deleteRef(book: book, name: f.name)
                store.toast = "已删除"
                await load()
            } catch {
                store.report(error)
            }
        }
    }
}

// MARK: - 二创拆解

/// 拆文库：一本原著的拆解进度和产物；book 为空时列出全部原著，并可上传要拆的书（同网页版「拆解」面板）。
struct AnalysisView: View {
    @Environment(StudioStore.self) private var store
    let book: String

    var body: some View {
        ScrollView {
            AnalysisContent(book: book)
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
        }
        .background { AmbientBackground() }
        .navigationTitle(book.isEmpty ? "拆文库" : "拆解")
        .navigationBarTitleDisplayMode(.inline)
        .detailScreen()
    }
}

struct AnalysisContent: View {
    @Environment(StudioStore.self) private var store
    let book: String

    @State private var data: JSON? = nil
    @State private var errorText: String? = nil
    @State private var importing = false
    @State private var uploading = false

    private static let statusNames: [String: String] = [
        "completed": "完成", "completed_with_errors": "完成（有错）", "running": "进行中", "in_progress": "进行中",
        "failed": "失败", "pending": "未开始",
    ]

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 10) {
            if let data {
                if book.isEmpty { list(data) } else { detail(data) }
            } else if let errorText {
                ContentUnavailableView("读不到拆解进度", systemImage: "exclamationmark.triangle", description: Text(errorText))
            } else {
                ShelfPlaceholder()
            }
        }
        .task(id: "\(book)|\(store.booksVersion["ohstory"] ?? 0)") { await load() }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.plainText, .text]) { result in
            if case .success(let url) = result { upload(url) }
        }
    }

    private func status(_ s: String) -> String { Self.statusNames[s] ?? (s.isEmpty ? "未开始" : s) }

    @ViewBuilder
    private func detail(_ d: JSON) -> some View {
        let p = d["progress"]
        let done = p["final"].str == "completed"
        let batches = p["batches"]
        VStack(alignment: .leading, spacing: 8) {
            Text(d["name"].str).font(.title3.bold())
            Text([d["chapters"].int.map { "\($0) 章" } ?? "还没建章节索引", done ? "拆解完成" : "拆解中 / 未完成",
                  d["indexed"].bool ? "文风索引已建" : "未建文风索引"].joined(separator: " · "))
                .font(.caption).foregroundStyle(.secondary)
            if let total = batches["total"].int, total > 0 {
                let finished = batches["done"].int ?? 0
                ProgressView(value: Double(finished), total: Double(total)) {
                    Text("分批分析：\(finished)/\(total) 批完成" + ((batches["failed"].int ?? 0) > 0 ? "，\(batches["failed"].int ?? 0) 批失败" : ""))
                        .font(.caption)
                }
                .tint(SystemStyle.color("ohstory"))
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 20, style: .continuous))

        let names = d["stageNames"].object
        ForEach(names.keys.sorted(), id: \.self) { key in
            let stage = p["stages"].array.first { $0["stage"].str == key }
            HStack {
                Text(key.replacingOccurrences(of: "stage", with: "阶段 ") + " · " + (names[key]?.str ?? ""))
                    .font(.subheadline)
                Spacer()
                StatusText(text: status(stage?["status"].str ?? ""), bad: ["failed", "completed_with_errors"].contains(stage?["status"].str ?? ""))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }

        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 10) {
                Button {
                    store.presentNewChat(NewChatPreset(system: "ohstory", book: "", mode: "work",
                                                       text: "/story-long-analyze 继续拆《\(d["name"].str)》（拆文库/\(d["name"].str)）"))
                } label: {
                    Label(done ? "补充 / 增强拆解" : "开始 / 继续拆解", systemImage: "scissors").frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                Button {
                    let force = d["indexed"].bool ? " --force" : ""
                    store.presentNewChat(NewChatPreset(system: "ohstory", book: "", mode: "work",
                                                       text: "给参考原著《\(d["name"].str)》建文风索引：node .claude/skills/story-long-write/scripts/style_refs.js index --source 拆文库/\(d["name"].str)\(force)"))
                } label: {
                    Label(d["indexed"].bool ? "重建文风索引" : "建文风索引", systemImage: "text.magnifyingglass").frame(maxWidth: .infinity)
                }
                .buttonStyle(.glass)
            }
            .controlSize(.large)
        }

        Text("拆解产物").font(.headline).padding(.top, 6)
        let files = d["files"].array
        if files.isEmpty {
            Text("还没有产物。").font(.footnote).foregroundStyle(.secondary)
        }
        ForEach(files, id: \.self) { f in
            let path = f["path"].str
            NavigationLink(value: Route.file(system: "ohstory", path: path)) {
                HStack {
                    Image(systemName: "doc.richtext").foregroundStyle(.tint)
                    Text(path.split(separator: "/").dropFirst(2).joined(separator: "/")).lineLimit(2)
                    Spacer()
                    Text(Fmt.bytes(f["size"].int ?? 0)).font(.caption2).foregroundStyle(.secondary)
                }
                .padding(12)
                .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private func list(_ d: JSON) -> some View {
        Button {
            importing = true
        } label: {
            Label(uploading ? "正在上传…" : "上传要拆的书（txt）", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
        }
        .buttonStyle(.glassProminent)
        .controlSize(.large)
        .disabled(uploading)
        Text("上传后会打开新聊天，填好拆解命令，点发送就开始拆。").font(.caption).foregroundStyle(.secondary)
        let books = d["books"].array
        if books.isEmpty {
            ContentUnavailableView("拆文库还是空的", systemImage: "books.vertical")
        }
        ForEach(books, id: \.self) { b in
            NavigationLink(value: Route.analysis(book: b["rel"].str)) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(b["name"].str).font(.headline)
                    let p = b["progress"]
                    let stagesDone = p["stages"].array.filter { $0["status"].str.contains("completed") }.count
                    Text([b["chapters"].int.map { "\($0) 章" } ?? "未建章节索引",
                          p["final"].str == "completed" ? "拆解完成" : (p.isNull ? "未开始" : "拆解中 \(stagesDone)/5 阶段"),
                          b["indexed"].bool ? "文风索引已建" : ""].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.caption).foregroundStyle(.secondary)
                    if let total = p["batches"]["total"].int, total > 0 {
                        ProgressView(value: Double(p["batches"]["done"].int ?? 0), total: Double(total))
                            .tint(SystemStyle.color("ohstory"))
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
            .buttonStyle(.plain)
            .cardScrollEffect()
        }
    }

    private func load() async {
        if data == nil, let cached = store.cachedAnalysis(book: book) { data = cached }
        do {
            data = try await store.loadAnalysis(book: book)
            errorText = nil
        } catch {
            if data == nil { errorText = error.localizedDescription }
            store.report(error, hasCache: data != nil)
        }
    }

    private func upload(_ url: URL) {
        uploading = true
        Task {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            do {
                let bytes = try Data(contentsOf: url)
                try await store.upload(system: "ohstory", dir: "待拆", name: url.lastPathComponent, data: bytes)
                store.toast = "\(url.lastPathComponent) 已上传"
                store.presentNewChat(NewChatPreset(system: "ohstory", book: "", mode: "work",
                                                   text: "/story-long-analyze 拆这本书：待拆/\(url.lastPathComponent)"))
            } catch {
                store.report(error)
            }
            uploading = false
        }
    }
}
