import SwiftUI

/// 「模型与写手」表单（放在 Form 里）：主任务引擎（Claude Code / Antigravity CLI）、Claude 账号 / 模型 / 思考强度、
/// 正文写手、手动润色写手。和网页版设置里的「模型与写手」是同一套选项。
struct EngineSections: View {
    @Environment(StudioStore.self) private var store
    @Binding var selection: EngineSelection
    let system: String
    var showWriter = true
    var showPolish = true
    /// 编辑工作区默认：正文写手必须选一个具体的（没有「沿用工作区默认」），并且多一个「每章使用新会话」。
    var workspace = false

    var body: some View {
        mainSection
        if showWriter { writerSection }
        if showPolish { polishSection }
    }

    // MARK: 主任务引擎

    private var mainSection: some View {
        Section {
            Picker("主任务引擎", selection: $selection.main.engine) {
                Text("Claude Code").tag("claude")
                Text("Antigravity CLI").tag("antigravity")
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
            if selection.main.isAntigravity {
                agyPicker("Antigravity 模型", selection: $selection.main.model)
            } else {
                if store.accounts.count > 1 {
                    Picker("Claude 账号", selection: $selection.account) {
                        Text("默认（\(store.accountName(""))）").tag("")
                        ForEach(store.accounts) { account in
                            Text(account.name).tag(account.id)
                        }
                    }
                }
                Picker("Claude 模型", selection: $selection.model) {
                    ForEach(store.models) { option in
                        Text(option.name).tag(option.id)
                    }
                    if !store.models.contains(where: { $0.id == selection.model }) {
                        Text(selection.model).tag(selection.model)
                    }
                }
                Picker("思考强度", selection: $selection.effort) {
                    ForEach(store.efforts) { option in
                        Text(option.name).tag(option.id)
                    }
                }
            }
        } header: {
            Text("主任务引擎")
        } footer: {
            Text(selection.main.isAntigravity
                 ? "规划、审查、提交由 Antigravity CLI 执行。换引擎后 AI 那边会开新对话，并带上最近几条聊天。"
                 : "规划、审查、提交由 Claude Code 执行。套餐账号只认 Opus / Sonnet / Haiku 三档。")
        }
        .glassRows()
        .animation(.smooth(duration: 0.25), value: selection.main.engine)
    }

    // MARK: 正文写手

    /// 两个 Google 标识只显示本工作区用的那个。
    private var browserId: String { system == "webnovel" ? "gemini_browser" : "gemini_web" }

    private var writerOptions: [NamedOption] {
        store.writers.filter { w in
            if workspace && w.id.isEmpty { return false }
            if WriterConfig.isBrowser(w.id) { return w.id == browserId }
            return true
        }
    }

    private var writerBackend: Binding<String> {
        Binding(
            get: { WriterConfig.isBrowser(selection.writer.backend) ? browserId : selection.writer.backend },
            set: { selection.writer.backend = $0 }
        )
    }

    private var writerSection: some View {
        Section {
            Picker("正文写手", selection: writerBackend) {
                ForEach(writerOptions) { option in
                    Text(option.name).tag(option.id)
                }
                if !writerOptions.contains(where: { $0.id == writerBackend.wrappedValue }) {
                    Text(writerBackend.wrappedValue.isEmpty ? "沿用工作区默认" : writerBackend.wrappedValue)
                        .tag(writerBackend.wrappedValue)
                }
            }
            if WriterConfig.isBrowser(selection.writer.backend) {
                optionPicker("Gemini 模型", store.geminiModels, selection: $selection.writer.gmodel)
                optionPicker("思考等级", store.geminiThinking, selection: $selection.writer.gthinking)
            } else if selection.writer.backend == "antigravity" {
                agyPicker("正文模型", selection: $selection.writer.amodel)
            } else if selection.writer.backend == "claude" {
                Picker("正文模型", selection: $selection.writer.cmodel) {
                    Text("跟随主模型").tag("")
                    ForEach(store.models) { option in
                        Text(option.name).tag(option.id)
                    }
                    if !selection.writer.cmodel.isEmpty && !store.models.contains(where: { $0.id == selection.writer.cmodel }) {
                        Text(selection.writer.cmodel).tag(selection.writer.cmodel)
                    }
                }
            }
            if workspace {
                Toggle("每章使用新会话", isOn: $selection.writer.freshChapter)
            }
        } header: {
            Text("正文写手")
        } footer: {
            Text("正文生效写手：" + store.writerDescription(selection.writer, system: system))
        }
        .glassRows()
        .animation(.smooth(duration: 0.25), value: selection.writer.backend)
    }

    // MARK: 润色写手

    private var polishOptions: [NamedOption] {
        [NamedOption(id: "", name: "沿用工作区默认"), NamedOption(id: "claude", name: "Claude Code"),
         NamedOption(id: "antigravity", name: "Antigravity CLI"), NamedOption(id: "gemini_browser", name: "Google AI Studio 网页")]
    }

    private var polishModels: [NamedOption] {
        let tiers = store.models.filter { ["opus", "sonnet", "haiku"].contains($0.id) }
        return tiers.isEmpty ? [NamedOption(id: "opus", name: "Opus"), NamedOption(id: "sonnet", name: "Sonnet"),
                                NamedOption(id: "haiku", name: "Haiku")] : tiers
    }

    private var polishSection: some View {
        Section {
            Picker("润色写手", selection: $selection.writer.polish.backend) {
                ForEach(polishOptions) { option in
                    Text(option.name).tag(option.id)
                }
            }
            switch selection.writer.polish.backend {
            case "claude":
                optionPicker("润色模型", polishModels, selection: $selection.writer.polish.model)
            case "gemini_browser":
                optionPicker("润色模型", store.geminiModels, selection: $selection.writer.polish.gmodel)
                optionPicker("思考等级", store.geminiThinking, selection: $selection.writer.polish.gthinking)
            case "antigravity":
                agyPicker("润色模型", selection: $selection.writer.polish.amodel)
            default:
                EmptyView()
            }
        } header: {
            Text("手动润色写手")
        } footer: {
            Text("用 /polish 主动发起润色时使用。")
        }
        .glassRows()
        .animation(.smooth(duration: 0.25), value: selection.writer.polish.backend)
    }

    // MARK: 通用

    private func agyPicker(_ title: String, selection value: Binding<String>) -> some View {
        Picker(title, selection: value) {
            Text("账户默认").tag("")
            ForEach(store.agyModels) { option in
                Text(option.name).tag(option.id)
            }
            if !value.wrappedValue.isEmpty && !store.agyModels.contains(where: { $0.id == value.wrappedValue }) {
                Text(value.wrappedValue).tag(value.wrappedValue)
            }
        }
    }

    private func optionPicker(_ title: String, _ options: [NamedOption], selection value: Binding<String>) -> some View {
        Picker(title, selection: value) {
            ForEach(options) { option in
                Text(option.name).tag(option.id)
            }
            if !options.contains(where: { $0.id == value.wrappedValue }) {
                Text(value.wrappedValue).tag(value.wrappedValue)
            }
        }
    }
}

/// 聊天的「模型与写手」面板。
struct ChatEngineSheet: View {
    @Environment(StudioStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let meta: ChatMeta
    let original: EngineSelection
    @State private var selection: EngineSelection
    @State private var saving = false
    @State private var errorText: String? = nil

    init(meta: ChatMeta, initial: EngineSelection) {
        self.meta = meta
        original = initial
        _selection = State(initialValue: initial)
    }

    var body: some View {
        NavigationStack {
            Form {
                if meta.queued {
                    Section {
                        Label("排队中的任务已保存发起时的设置，要改的话先取消排队再重新发起。", systemImage: "hourglass")
                            .font(.footnote)
                            .foregroundStyle(.orange)
                    }
                    .glassRows()
                }
                if !meta.isTask {
                    Section {
                        Label("这里设一次就全部生效：当前聊天、其他聊天和以后的新聊天都用这套模型与写手，网页版也同步。", systemImage: "checkmark.circle")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .glassRows()
                }
                EngineSections(selection: $selection, system: meta.system, workspace: !meta.isTask)
                    .disabled(meta.queued)
                if let errorText {
                    Section {
                        Text(errorText).foregroundStyle(.red)
                    }
                    .glassRows()
                }
            }
            .navigationTitle("模型与写手")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        save()
                    } label: {
                        if saving { ProgressView() } else { Text("保存") }
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(saving || selection == original || meta.queued)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func save() {
        saving = true
        errorText = nil
        Task {
            do {
                if meta.isTask {
                    try await store.applySelection(meta.id, selection)
                } else {
                    // 存成统一设置，再让当前聊天跟上（写手清空 = 跟随统一设置）
                    try await store.saveWorkspaceDefaults(system: meta.system, selection: selection)
                    var current = selection
                    current.writer = WriterConfig()
                    try await store.applySelection(meta.id, current)
                }
                dismiss()
            } catch {
                errorText = error.localizedDescription
            }
            saving = false
        }
    }
}

/// 设置页：某个工作区的默认主任务引擎和写手（新聊天、新任务用；和网页版共用，改了两边都生效）。
struct WorkspaceDefaultsView: View {
    @Environment(StudioStore.self) private var store
    let system: String
    @State private var selection = EngineSelection()
    @State private var original = EngineSelection()
    @State private var loaded = false
    @State private var saving = false
    @State private var errorText: String? = nil

    var body: some View {
        Form {
            EngineSections(selection: $selection, system: system, workspace: true)
            if let errorText {
                Section {
                    Text(errorText).foregroundStyle(.red)
                }
                .glassRows()
            }
        }
        .scrollContentBackground(.hidden)
        .ambientBackground()
        .navigationTitle(store.systemShort(system) + "工作区默认")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button {
                    save()
                } label: {
                    if saving { ProgressView() } else { Text("保存") }
                }
                .buttonStyle(.glassProminent)
                .disabled(saving || selection == original)
            }
        }
        .onAppear {
            guard !loaded else { return }
            selection = store.workspaceSelection(system: system)
            original = selection
            loaded = true
        }
    }

    private func save() {
        saving = true
        errorText = nil
        Task {
            do {
                try await store.saveWorkspaceDefaults(system: system, selection: selection)
                original = selection
                store.toast = "已保存，网页版同步生效"
            } catch {
                errorText = error.localizedDescription
            }
            saving = false
        }
    }
}
