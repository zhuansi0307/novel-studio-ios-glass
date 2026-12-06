import SwiftUI

struct ChatView: View {
    @Environment(StudioStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let chatId: String

    @State private var draft = ""
    @State private var sending = false
    @State private var applyTarget: ChatMessage? = nil
    @State private var applyNote = ""
    @State private var applying = false
    @State private var showRename = false
    @State private var renameText = ""
    @State private var confirmDelete = false

    private var detail: ChatDetail? { store.details[chatId] }
    private var meta: ChatMeta? { store.chats.first(where: { $0.id == chatId }) ?? detail?.meta }

    var body: some View {
        Group {
            if let detail {
                content(detail)
            } else {
                ProgressView("加载中…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background { AmbientBackground() }
        .navigationTitle(meta?.title ?? "聊天")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { chatMenu }
        }
        .task(id: chatId) { await store.loadChat(chatId) }
        .alert("重命名聊天", isPresented: $showRename) {
            TextField("标题", text: $renameText)
            Button("取消", role: .cancel) {}
            Button("保存") {
                let title = renameText.trimmingCharacters(in: .whitespaces)
                if !title.isEmpty { Task { await store.update(chatId, ["title": title]) } }
            }
        }
        .confirmationDialog("删除这个聊天？", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("删除", role: .destructive) {
                Task {
                    if await store.delete(chatId) { dismiss() }
                }
            }
        } message: {
            Text("会连同运行记录和 AI 那边的对话记录一起删掉，不能恢复。")
        }
        .sheet(item: $applyTarget) { message in
            applySheet(message)
        }
    }

    // MARK: - 内容

    @ViewBuilder
    private func content(_ d: ChatDetail) -> some View {
        let m = meta ?? d.meta
        let latestProposal = latestProposalId(d, meta: m)
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    ChatInfoStrip(meta: m)
                    if d.messages.isEmpty {
                        ContentUnavailableView {
                            Label(m.isDiscussion ? "聊聊剧情" : "开始吧", systemImage: m.isDiscussion ? "bubble.left.and.bubble.right" : "sparkles")
                        } description: {
                            Text(m.isDiscussion ? "讨论模式只读不写，确认后可以一键应用建议。" : "输入要求，或者点下面的快捷命令。")
                        }
                        .padding(.top, 30)
                    }
                    ForEach(d.messages) { message in
                        MessageRow(message: message,
                                   canApply: message.id == latestProposal,
                                   onApply: { applyNote = ""; applyTarget = message })
                            .id(message.id)
                    }
                    Color.clear.frame(height: 1).id("bottom")
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)
                .padding(.bottom, 10)
            }
            .defaultScrollAnchor(.bottom)
            .defaultScrollAnchor(.bottom, for: .sizeChanges)
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: d.messages.last?.id) { _, _ in
                withAnimation(.smooth) { proxy.scrollTo("bottom", anchor: .bottom) }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Composer(
                    text: $draft,
                    running: m.running,
                    queued: m.queued,
                    sending: sending,
                    discussion: m.isDiscussion,
                    commands: m.isDiscussion ? [] : store.commands(for: m.system),
                    onSend: send,
                    onStop: { Task { await store.stop(chatId) } }
                )
            }
        }
    }

    /// 讨论模式下最新一条可应用的建议。
    private func latestProposalId(_ d: ChatDetail, meta m: ChatMeta) -> String? {
        guard m.isDiscussion, !m.book.isEmpty, !m.running else { return nil }
        guard let last = d.messages.last(where: { $0.role == "assistant" || $0.role == "user" }),
              last.role == "assistant", last.status == "done", !last.compact,
              !last.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return last.id
    }

    private func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !sending else { return }
        sending = true
        let saved = draft
        draft = ""
        Task {
            do {
                try await store.send(text: text, to: chatId)
            } catch {
                if draft.isEmpty { draft = saved }
                store.report(error)
            }
            sending = false
        }
    }

    // MARK: - 菜单

    private var chatMenu: some View {
        Menu {
            if let m = meta {
                if !m.isTask {
                    Picker("模式", selection: Binding(get: { m.mode }, set: { mode in Task { await store.setMode(chatId, mode) } })) {
                        Label("工作", systemImage: "hammer").tag("work")
                        Label("聊剧情", systemImage: "bubble.left.and.bubble.right").tag("discussion")
                    }
                    .disabled(m.running)
                }
                Menu {
                    Picker("模型", selection: Binding(get: { m.model }, set: { model in Task { await store.update(chatId, ["model": model]) } })) {
                        ForEach(modelOptions(current: m.model)) { option in
                            Text(option.name).tag(option.id)
                        }
                    }
                } label: {
                    Label("模型：\(store.modelName(m.model))", systemImage: "cpu")
                }
                Menu {
                    Picker("思考强度", selection: Binding(get: { m.effort }, set: { effort in Task { await store.update(chatId, ["effort": effort]) } })) {
                        ForEach(store.efforts) { option in
                            Text(option.name).tag(option.id)
                        }
                    }
                } label: {
                    Label("思考强度：\(m.effort.isEmpty ? "默认" : store.effortName(m.effort))", systemImage: "brain")
                }
                Section {
                    Button(m.pinned ? "取消置顶" : "置顶", systemImage: m.pinned ? "pin.slash" : "pin") {
                        Task { await store.update(chatId, ["pinned": !m.pinned]) }
                    }
                    Button("重命名", systemImage: "pencil") {
                        renameText = m.title
                        showRename = true
                    }
                    Button("开新对话（AI 忘掉前文）", systemImage: "arrow.counterclockwise") {
                        Task { await store.fresh(chatId) }
                    }
                    .disabled(m.running)
                    Button("刷新", systemImage: "arrow.clockwise") {
                        Task { await store.loadChat(chatId) }
                    }
                }
                Section {
                    Button("删除聊天", systemImage: "trash", role: .destructive) {
                        confirmDelete = true
                    }
                }
            }
        } label: {
            Image(systemName: "ellipsis")
        }
    }

    private func modelOptions(current: String) -> [NamedOption] {
        var list = store.models
        if !current.isEmpty && !list.contains(where: { $0.id == current }) {
            list.append(NamedOption(id: current, name: current))
        }
        return list
    }

    // MARK: - 应用剧情建议

    private func applySheet(_ message: ChatMessage) -> some View {
        NavigationStack {
            Form {
                Section {
                    Text(message.text)
                        .font(.callout)
                        .lineLimit(12)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("要应用的建议")
                }
                Section {
                    TextField("比如：只改大纲和人物卡，正文不动", text: $applyNote, axis: .vertical)
                        .lineLimit(2...6)
                } header: {
                    Text("确认的范围（可空）")
                } footer: {
                    Text("会新开一个执行聊天，先核对项目现状，再按范围修改大纲、设定和人物资料。")
                }
            }
            .navigationTitle("按建议修改")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { applyTarget = nil }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        applying = true
                        let note = applyNote
                        Task {
                            do {
                                let id = try await store.applyDiscussion(chatId: chatId, messageId: message.id, note: note)
                                applyTarget = nil
                                if !id.isEmpty { store.openChat(id) }
                            } catch {
                                store.report(error)
                            }
                            applying = false
                        }
                    } label: {
                        if applying { ProgressView() } else { Text("确认修改") }
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(applying)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// 聊天顶部的玻璃信息条：工作区、作品、模型、上下文占用。
struct ChatInfoStrip: View {
    @Environment(StudioStore.self) private var store
    let meta: ChatMeta

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    GlassChip(text: store.systemShort(meta.system), icon: "square.stack.3d.up", tint: SystemStyle.color(meta.system))
                    if !meta.book.isEmpty {
                        GlassChip(text: meta.bookName, icon: "book.closed")
                    }
                    GlassChip(text: store.modelLabel(meta), icon: "cpu")
                    if meta.isDiscussion {
                        GlassChip(text: "聊剧情", icon: "bubble.left.and.bubble.right", tint: .teal)
                    }
                    if let label = meta.taskLabel {
                        GlassChip(text: label, icon: "list.bullet.clipboard", tint: .orange)
                    }
                    if meta.ctx > 0 {
                        GlassChip(text: "上下文 \(min(100, meta.ctx * 100 / max(1, store.longContext)))%",
                                  icon: "gauge.with.dots.needle.50percent")
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .scrollClipDisabled()
    }
}
