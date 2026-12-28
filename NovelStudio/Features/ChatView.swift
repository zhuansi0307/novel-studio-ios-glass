import SwiftUI
import UIKit

struct ChatView: View {
    @Environment(StudioStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let chatId: String

    @State private var draft = ""
    @State private var sending = false
    @State private var applying = false
    @State private var showRename = false
    @State private var showEngine = false
    @State private var renameText = ""
    @State private var confirmDelete = false
    @State private var nearBottom = true
    @State private var unseen = 0
    @State private var loadingOlder = false
    /// 只画最近这么多条，更早的点按钮展开。不用懒加载：懒加载的高度是估的，和「停在底部」一起用会滚过头，整屏空白。
    @State private var shown = 20
    @State private var finishedTick = 0
    @State private var sendTick = 0
    @State private var showCompact = false
    /// 用户自己滑过了（之后不再自动滚到底打扰他）。
    @State private var userScrolled = false
    @State private var showBindBook = false
    @State private var opened: OpenedPath? = nil

    private var detail: ChatDetail? { store.details[chatId] }
    private var meta: ChatMeta? { store.chats.first(where: { $0.id == chatId }) ?? detail?.meta }

    var body: some View {
        Group {
            if let detail {
                content(detail)
                    .transition(.opacity)
            } else {
                VStack(spacing: 14) {
                    TypingDots()
                    Text("正在载入聊天…").font(.footnote).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .animation(.smooth(duration: 0.25), value: detail == nil)
        .ambientBackground()
        .navigationTitle(meta?.title ?? "聊天")
        .navigationBarTitleDisplayMode(.inline)
        .detailScreen()
        .toolbar {
            // 直接开新聊天：沿用这个聊天的工作区和作品
            ToolbarItem(placement: .topBarTrailing) {
                NewChatButton { store.quickNewChat(system: meta?.system, book: meta?.book) }
            }
            ToolbarSpacer(.fixed, placement: .topBarTrailing)
            ToolbarItem(placement: .topBarTrailing) { chatMenu }
        }
        .task(id: chatId) { await store.loadChat(chatId) }
        .onAppear { store.chatAppeared(chatId) }
        .onDisappear { store.chatDisappeared(chatId) }
        .onChange(of: meta?.running ?? false) { was, now in
            if was && !now { finishedTick += 1 }
        }
        .sensoryFeedback(.success, trigger: finishedTick)
        .sensoryFeedback(.impact(weight: .medium), trigger: sendTick)
        .alert("重命名聊天", isPresented: $showRename) {
            TextField("标题", text: $renameText)
            Button("取消", role: .cancel) {}
            Button("保存") {
                let title = renameText.trimmingCharacters(in: .whitespaces)
                if !title.isEmpty { Task { await store.update(chatId, ["title": title]) } }
            }
        }
        .confirmationDialog("永久删除「\(meta?.title ?? "聊天")」？", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("永久删除", role: .destructive) {
                Task {
                    if await store.delete(chatId) { dismiss() }
                }
            }
        } message: {
            Text("会删掉这个\(meta?.isTask == true ? "任务" : "聊天")的全部记录：消息、每次运行的输入输出，以及服务器上 AI 的对话记录。删了不能恢复。书里已经写好的文件不受影响。\(meta?.running == true ? "它还在运行，会先停下来。" : "")")
        }
        .alert("压缩上下文？", isPresented: $showCompact) {
            Button("取消", role: .cancel) {}
            Button("压缩") { Task { await store.compact(chatId) } }
        } message: {
            Text("当前约 \((meta?.ctx ?? 0) / 1000)k tokens。AI 会把前面的对话整理成摘要再继续，聊天记录都保留；之后 AI 只记得摘要里的要点。")
        }
        .sheet(isPresented: $showBindBook) {
            if let m = meta {
                BindBookSheet(meta: m)
            }
        }
        .sheet(item: $opened) { item in
            NavigationStack {
                Group {
                    if item.isDir {
                        FolderView(system: item.system, path: item.path)
                    } else {
                        FileEditorView(system: item.system, path: item.path, inSheet: true)
                    }
                }
                .navigationDestination(for: Route.self) { RouteView(route: $0) }
            }
        }
        .environment(\.openURL, OpenURLAction { url in
            // AI 回复里的文件路径：在聊天里直接打开
            guard let raw = FileLinks.path(from: url) else { return .systemAction }
            if let m = meta, let target = store.resolveChatPath(raw, chat: m) {
                opened = OpenedPath(system: m.system, path: target.path, isDir: target.isDir)
            } else {
                store.toast = "这条引用定位不到工作区里的文件"
            }
            return .handled
        })
        .sheet(isPresented: $showEngine) {
            if let m = meta {
                // 普通聊天的模型与写手只有一份统一设置；固定任务保留发起时的选择
                ChatEngineSheet(meta: m, initial: m.isTask ? store.selection(for: m) : store.workspaceSelection(system: m.system))
            }
        }
    }

    // MARK: - 内容

    @ViewBuilder
    private func content(_ d: ChatDetail) -> some View {
        let m = meta ?? d.meta
        let latestProposal = latestProposalId(d, meta: m)
        let canApplyAny = !m.book.isEmpty && !m.isTask && !m.running
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ChatInfoStrip(meta: m, onModel: { showEngine = true }, onContext: { askCompact(m) })
                    if d.olderCount > 0 || d.messages.count > shown {
                        olderButton(d, proxy: proxy)
                    }
                    if d.messages.isEmpty {
                        ContentUnavailableView {
                            Label("开始吧", systemImage: "sparkles")
                        } description: {
                            Text("聊剧情、改设定都在这里。聊定了点「写进去」，AI 就把它写进设定集和大纲。")
                        }
                        .padding(.top, 30)
                    }
                    ForEach(d.messages.suffix(shown), id: \.stableId) { message in
                        MessageRow(message: message,
                                   canApply: message.id == latestProposal,
                                   canApplyAny: canApplyAny && message.role == "assistant",
                                   onApply: { applyReply(nil) },
                                   onApplyThis: { applyReply(message.id == latestProposal ? nil : message.id) })
                            .equatable()
                            .id(message.stableId)
                            .transition(.bubble)
                    }
                    Color.clear.frame(height: 1).id("bottom")
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)
                .padding(.bottom, 10)
                // 最底下 160 点只要露出一点就算「在底部」。不按滚动坐标算：输入栏占的高度会让坐标差一截，到底了箭头还亮着
                .overlay(alignment: .bottom) {
                    Color.clear.frame(height: 160)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                        .onScrollVisibilityChange(threshold: 0.01) { near in
                            nearBottom = near
                            if near { unseen = 0 }
                        }
                }
                .animation(.smooth(duration: 0.35), value: d.messages.count)
                // 切模式只动输入栏，消息列表不跟着做动画
                .transaction(value: m.style) { $0.animation = nil }
            }
            .defaultScrollAnchor(.bottom)
            .scrollDismissesKeyboard(.interactively)
            // 点聊天空白处收起键盘（不在键盘上方放按钮，免得挡住输入框）
            .simultaneousGesture(TapGesture().onEnded {
                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            })
            .accessibilityIdentifier("messageList")
            .onScrollPhaseChange { _, phase in
                if phase == .interacting { userScrolled = true }
            }
            .onAppear {
                // 打开聊天时保证停在最新消息：从列表点进来有放大过渡，过渡中滚动会被忽略；
                // 长聊天又是懒加载的，默认锚点偶尔停不到底。过渡中和过渡后各滚一次，用户自己一滑就不再管。
                Task {
                    for delay in [60, 380, 850] {
                        try? await Task.sleep(for: .milliseconds(delay))
                        if userScrolled { return }
                        proxy.scrollTo("bottom", anchor: .bottom)
                    }
                }
            }
            .onChange(of: d.messages.last?.stableId) { old, new in
                // 末尾来了新消息（载入更早的消息只改开头，不算）
                guard let new, new != old else { return }
                if old != nil { shown += 1 }   // 往上翻着看时，来新消息不把最上面那条挤掉
                let mine = d.messages.last?.role == "user"
                if nearBottom || mine {
                    withAnimation(.smooth(duration: 0.35)) { proxy.scrollTo("bottom", anchor: .bottom) }
                } else if old != nil {
                    unseen += 1
                }
            }
            .onChange(of: m.style) {
                // 切模式会带动画重排输入栏，懒加载的长消息偶尔整屏变空白：原来在底部就重新贴一次底
                guard nearBottom else { return }
                Task {
                    for delay in [30, 320] {
                        try? await Task.sleep(for: .milliseconds(delay))
                        proxy.scrollTo("bottom", anchor: .bottom)
                    }
                }
            }
            .onChange(of: d.messages.last?.text.count ?? 0) {
                // AI 正在输出：贴着底部时跟着往下滚；往上翻着看时不打扰
                if nearBottom { proxy.scrollTo("bottom", anchor: .bottom) }
            }
            .overlay(alignment: .bottomTrailing) {
                if !nearBottom {
                    jumpButton(proxy)
                        .padding(.trailing, 16)
                        .padding(.bottom, 8)
                        .transition(.scale(scale: 0.6).combined(with: .opacity))
                }
            }
            .animation(.bouncy(duration: 0.35), value: nearBottom)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Composer(
                    text: $draft,
                    running: m.running,
                    queued: m.queued,
                    sending: sending,
                    style: m.style,
                    commands: store.commands(for: m.system),
                    systemName: store.systemShort(m.system),
                    canToggleStyle: !m.isTask,
                    onStyle: { style in
                        Task { await store.setStyle(chatId, style) }
                        store.toast = ChatStyle.tip(style)
                    },
                    onSend: send,
                    onStop: { Task { await store.stop(chatId) } }
                )
            }
        }
    }

    /// 回到最新：玻璃圆钮，有新消息时带数字。
    private func jumpButton(_ proxy: ScrollViewProxy) -> some View {
        Button {
            // 长聊天是懒加载的：带动画跳很远常常停在半路。直接跳到底，等这一帧排好版再校正一次
            unseen = 0
            proxy.scrollTo("bottom", anchor: .bottom)
            Task {
                try? await Task.sleep(for: .milliseconds(120))
                proxy.scrollTo("bottom", anchor: .bottom)
                try? await Task.sleep(for: .milliseconds(250))
                proxy.scrollTo("bottom", anchor: .bottom)
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "arrow.down")
                    .font(.system(size: 15, weight: .bold))
                    .symbolEffect(.bounce, value: unseen)
                if unseen > 0 {
                    Text("\(unseen)")
                        .font(.footnote.weight(.bold).monospacedDigit())
                        .contentTransition(.numericText(value: Double(unseen)))
                }
            }
            .padding(.horizontal, unseen > 0 ? 14 : 0)
            .frame(minWidth: 44, minHeight: 44)
        }
        .buttonStyle(.pressable)
        .glassEffect(.regular, in: Capsule())
        .contentShape(Capsule())
        .animation(.bouncy, value: unseen)
        .accessibilityIdentifier("jumpToLatest")
        .accessibilityLabel(unseen > 0 ? "回到最新，\(unseen) 条新消息" : "回到最新")
    }

    /// 增量加载只拿了最后几十条：顶部给个按钮拉全部。
    private func olderButton(_ d: ChatDetail, proxy: ScrollViewProxy) -> some View {
        Button {
            guard !loadingOlder else { return }
            loadingOlder = true
            let anchor = d.messages.suffix(shown).first?.stableId
            let local = d.messages.count > shown
            Task {
                // 本机还有没画出来的就先展开，没有了再向服务器要全部
                if !local { await store.loadChat(chatId, full: true) }
                shown += 30
                loadingOlder = false
                try? await Task.sleep(for: .milliseconds(30))
                if let anchor { proxy.scrollTo(anchor, anchor: .top) }
            }
        } label: {
            HStack(spacing: 8) {
                if loadingOlder {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: "clock.arrow.circlepath")
                }
                Text(loadingOlder ? "正在载入…" : "载入更早的 \(d.olderCount + max(0, d.messages.count - shown)) 条消息")
            }
            .font(.footnote.weight(.medium))
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
        }
        .buttonStyle(.pressable)
        .capsuleSurface()
        .frame(maxWidth: .infinity)
        .disabled(loadingOlder)
    }

    /// 最新一条可以「写进去」的回复（绑定了作品的普通聊天）。
    private func latestProposalId(_ d: ChatDetail, meta m: ChatMeta) -> String? {
        guard !m.isTask, !m.book.isEmpty, !m.running, !applying else { return nil }
        guard let last = d.messages.last(where: { $0.role == "assistant" || $0.role == "user" }),
              last.role == "assistant", last.status == "done", !last.compact,
              !last.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return last.id
    }

    /// 「写进去」：就在当前聊天里写，不开新窗口。messageId 为空 = 以最新一条为准。
    private func applyReply(_ messageId: String?) {
        guard !applying, !sending, meta?.running != true else {
            store.toast = "等它说完再写进去"
            return
        }
        applying = true
        sendTick += 1
        Task {
            do {
                try await store.applyReply(chatId: chatId, messageId: messageId)
            } catch {
                store.report(error)
            }
            applying = false
        }
    }

    private func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !sending else { return }
        sending = true
        sendTick += 1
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
                    Picker("模式", selection: Binding(get: { m.style }, set: { style in Task { await store.setStyle(chatId, style) } })) {
                        ForEach(ChatStyle.all, id: \.self) { key in
                            Label(ChatStyle.name(key) + "模式", systemImage: ChatStyle.icon(key)).tag(key)
                        }
                    }
                }
                Button {
                    showEngine = true
                } label: {
                    Label("模型与写手：\(store.modelLabel(m))", systemImage: m.engine == "antigravity" ? "atom" : "cpu")
                }
                if !m.isTask {
                    Button {
                        showBindBook = true
                    } label: {
                        Label(m.book.isEmpty ? "绑定作品…" : "绑定作品：\(m.bookName)", systemImage: "book.closed")
                    }
                }
                Section {
                    Button(m.pinned ? "取消置顶" : "置顶", systemImage: m.pinned ? "pin.slash" : "pin") {
                        Task { await store.update(chatId, ["pinned": !m.pinned]) }
                    }
                    Button("重命名", systemImage: "pencil") {
                        renameText = m.title
                        showRename = true
                    }
                    Button("压缩上下文…", systemImage: "rectangle.compress.vertical") {
                        askCompact(m)
                    }
                    .disabled(m.running || m.queued)
                    Button("开新对话（AI 从头开始）", systemImage: "arrow.counterclockwise") {
                        Task {
                            await store.fresh(chatId)
                            store.toast = "已开新对话：AI 只记得最近几条聊天"
                        }
                    }
                    .disabled(m.running)
                    Button("刷新", systemImage: "arrow.clockwise") {
                        Task { await store.loadChat(chatId) }
                    }
                }
                .glassRows()
                Section {
                    Button("永久删除…", systemImage: "trash", role: .destructive) {
                        confirmDelete = true
                    }
                }
                .glassRows()
            }
        } label: {
            Image(systemName: "ellipsis")
        }
    }

    private func askCompact(_ m: ChatMeta) {
        if m.running || m.queued || sending {
            store.toast = "这轮还在运行，结束后再压缩"
            return
        }
        showCompact = true
    }

}

/// 右上角「新聊天」：点一下就进新聊天，等服务器时转圈。
struct NewChatButton: View {
    @Environment(StudioStore.self) private var store
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            if store.openingChat {
                ProgressView().controlSize(.small)
            } else {
                Image(systemName: "square.and.pencil")
            }
        }
        .disabled(store.openingChat)
        .accessibilityIdentifier("newChatButton")
        .accessibilityLabel("新聊天")
    }
}

/// 聊天顶部的玻璃信息条：工作区、作品、模型、上下文占用。
struct ChatInfoStrip: View {
    @Environment(StudioStore.self) private var store
    let meta: ChatMeta
    var onModel: () -> Void = {}
    var onContext: () -> Void = {}

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    GlassChip(text: store.systemShort(meta.system), icon: "square.stack.3d.up", tint: SystemStyle.color(meta.system))
                    if !meta.book.isEmpty {
                        GlassChip(text: meta.bookName, icon: "book.closed")
                    }
                    Button(action: onModel) {
                        GlassChip(text: store.modelLabel(meta), icon: meta.engine == "antigravity" ? "atom" : "cpu",
                                  tint: meta.engine == "antigravity" ? Color.purple : nil)
                    }
                    .buttonStyle(.pressable)
                    .accessibilityHint("点开修改模型与写手")
                    GlassChip(text: "正文 " + store.writerDescription(meta.writer, system: meta.system), icon: "pencil.line")
                    if !meta.isTask {
                        GlassChip(text: ChatStyle.name(meta.style) + "模式", icon: ChatStyle.icon(meta.style),
                                  tint: meta.style == "edit" ? nil : ChatStyle.color(meta.style))
                    }
                    if let label = meta.taskLabel {
                        GlassChip(text: label, icon: "list.bullet.clipboard", tint: .orange)
                    }
                    if meta.ctx > 0 {
                        let percent = min(100, meta.ctx * 100 / max(1, store.longContext))
                        Button(action: onContext) {
                            GlassChip(text: "上下文 \(percent)% · 点按压缩",
                                      icon: "gauge.with.dots.needle.50percent",
                                      tint: percent >= 80 ? Color.orange : nil)
                        }
                        .buttonStyle(.pressable)
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .scrollClipDisabled()
    }
}

/// 聊天里点开的文件或文件夹。
struct OpenedPath: Identifiable {
    let id = UUID()
    let system: String
    let path: String
    let isDir: Bool
}

/// 绑定作品：发消息时会自动告诉 AI 作品目录在哪。
struct BindBookSheet: View {
    @Environment(StudioStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let meta: ChatMeta
    @State private var books: [Book] = []

    var body: some View {
        NavigationStack {
            List {
                Section {
                    row(rel: "", name: "不指定")
                    ForEach(books.filter { $0.kind != "ref" || meta.system == "ohstory" }) { book in
                        row(rel: book.rel, name: book.name)
                    }
                } footer: {
                    Text("绑定作品后，发消息时会自动告诉 AI 作品目录在哪。")
                }
                .glassRows()
            }
            .navigationTitle("绑定作品")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
            .task {
                books = store.cachedBooks(meta.system) ?? []
                if let fresh = try? await store.loadBooks(meta.system) { books = fresh }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func row(rel: String, name: String) -> some View {
        Button {
            Task {
                await store.update(meta.id, ["book": rel])
                dismiss()
            }
        } label: {
            HStack {
                Text(name).foregroundStyle(.primary)
                Spacer()
                if meta.book == rel {
                    Image(systemName: "checkmark").foregroundStyle(.tint)
                }
            }
        }
    }
}
