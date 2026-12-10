import SwiftUI
import UIKit

// 写作台服务器上的设置（和网页版「写作台设置」共用同一份配置，改了两边都生效）。

// MARK: - 连接与账号

/// 可编辑的服务商账号（订阅账号是内置的，只能测试）。
private struct AccountDraft: Identifiable, Equatable {
    var id: String
    var isNew: Bool
    var name: String
    var baseUrl: String
    var token: String
    var opus: String
    var sonnet: String
    var haiku: String
    var subagentModel: String

    init(json j: JSON) {
        id = j["id"].str
        isNew = false
        name = j["name"].str
        baseUrl = j["baseUrl"].str
        token = j["token"].str
        opus = j["models"]["opus"].str
        sonnet = j["models"]["sonnet"].str
        haiku = j["models"]["haiku"].str
        subagentModel = j["subagentModel"].str
    }

    init(preset: String?) {
        id = "new_" + String(Int(Date().timeIntervalSince1970 * 1000))
        isNew = true
        switch preset {
        case "coding":
            name = "火山 Coding Plan"; baseUrl = "https://ark.cn-beijing.volces.com/api/coding"
        case "agent":
            name = "火山 Agent Plan"; baseUrl = "https://ark.cn-beijing.volces.com/api/plan"
        default:
            name = "新账号"; baseUrl = ""
        }
        token = ""
        let model = preset == nil ? "" : "ark-code-latest"
        opus = model; sonnet = model; haiku = model; subagentModel = model
    }

    var payload: [String: Any] {
        ["id": isNew ? "" : id, "name": name, "baseUrl": baseUrl, "token": token, "subagentModel": subagentModel,
         "models": ["opus": opus, "sonnet": sonnet, "haiku": haiku]]
    }
}

struct AccountsView: View {
    @Environment(StudioStore.self) private var store
    @State private var accounts: [AccountDraft] = []
    @State private var subscriptionName = "Claude 订阅"
    @State private var defaultId = "subscription"
    @State private var loaded = false
    @State private var saving = false
    @State private var dirty = false
    @State private var testResults: [String: (ok: Bool, message: String)] = [:]
    @State private var testing: Set<String> = []
    @State private var errorText: String? = nil

    var body: some View {
        Form {
            Section {
                Picker("默认账号", selection: $defaultId) {
                    Text(subscriptionName).tag("subscription")
                    ForEach(accounts.filter { !$0.isNew }) { a in
                        Text(a.name).tag(a.id)
                    }
                }
                HStack {
                    Text(subscriptionName)
                    Text("已连接的订阅").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    testButton("subscription")
                }
                testResult("subscription")
            } header: {
                Text("Claude 账号")
            } footer: {
                Text("可以保存多个账号。聊天和任务在「模型与写手」里选账号。")
            }
            .glassRows()

            ForEach($accounts) { $a in
                Section {
                    TextField("名字", text: $a.name)
                    TextField("接口地址 https://…", text: $a.baseUrl)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    SecureField("密钥（套餐专属 API Key）", text: $a.token)
                    TextField("Opus 对应模型", text: $a.opus).textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField("Sonnet 对应模型", text: $a.sonnet).textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField("Haiku 对应模型", text: $a.haiku).textInputAutocapitalization(.never).autocorrectionDisabled()
                    HStack {
                        if a.isNew {
                            Text("先保存账号再测试").font(.caption).foregroundStyle(.secondary)
                        } else {
                            testButton(a.id)
                        }
                        Spacer()
                        Button("删除", role: .destructive) {
                            withAnimation { accounts.removeAll { $0.id == a.id } }
                            if defaultId == a.id { defaultId = "subscription" }
                        }
                    }
                    testResult(a.id)
                } header: {
                    Text(a.name.isEmpty ? "服务商账号" : a.name)
                }
                .glassRows()
            }

            Section {
                Button("＋ 火山 Coding Plan") { add("coding") }
                Button("＋ 火山 Agent Plan") { add("agent") }
                Button("＋ 其他兼容接口") { add(nil) }
            } footer: {
                Text("火山方舟两种套餐的地址和密钥不能混用：Coding Plan 用 https://ark.cn-beijing.volces.com/api/coding；Agent Plan 用 …/api/plan，模型可填 ark-code-latest。")
            }
            .glassRows()

            if let errorText {
                Section { Text(errorText).foregroundStyle(.red) }
                .glassRows()
            }
        }
        .scrollContentBackground(.hidden)
        .ambientBackground()
        .navigationTitle("连接与账号")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button {
                    save()
                } label: {
                    if saving { ProgressView() } else { Text("保存账号") }
                }
                .buttonStyle(.glassProminent)
                .disabled(saving || !dirty)
            }
        }
        .onChange(of: accounts) { if loaded { dirty = true } }
        .onChange(of: defaultId) { if loaded { dirty = true } }
        .task { await load() }
    }

    private func testButton(_ id: String) -> some View {
        Button {
            test(id)
        } label: {
            if testing.contains(id) { ProgressView() } else { Text("测试") }
        }
        .buttonStyle(.glass)
        .controlSize(.small)
        .disabled(testing.contains(id))
    }

    @ViewBuilder
    private func testResult(_ id: String) -> some View {
        if let r = testResults[id] {
            Label(r.message, systemImage: r.ok ? "checkmark.circle.fill" : "xmark.octagon.fill")
                .font(.footnote)
                .foregroundStyle(r.ok ? Color.green : Color.red)
        } else if testing.contains(id) {
            Text("测试中…（最多两分钟）").font(.footnote).foregroundStyle(.secondary)
        }
    }

    private func add(_ preset: String?) {
        withAnimation { accounts.append(AccountDraft(preset: preset)) }
    }

    private func load() async {
        do {
            let j = try await store.loadAccountsList()
            let all = j["accounts"].array
            subscriptionName = all.first { $0["type"].str == "subscription" }?["name"].string ?? "Claude 订阅"
            accounts = all.filter { $0["type"].str != "subscription" }.map(AccountDraft.init(json:))
            defaultId = j["default"].string ?? "subscription"
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
        loaded = true
        dirty = false
    }

    private func save() {
        saving = true
        errorText = nil
        Task {
            do {
                try await store.saveAccounts(list: accounts.map(\.payload), defaultId: defaultId)
                store.toast = "账号已保存"
                await load()
            } catch {
                errorText = error.localizedDescription
            }
            saving = false
        }
    }

    private func test(_ id: String) {
        testing.insert(id)
        testResults[id] = nil
        Task {
            do {
                let r = try await store.testAccount(id: id)
                testResults[id] = r
            } catch {
                testResults[id] = (false, error.localizedDescription)
            }
            testing.remove(id)
        }
    }
}

// MARK: - 写手服务（AI Studio 网页、Antigravity CLI）

struct WriterServicesView: View {
    @Environment(StudioStore.self) private var store
    @State private var checking = false
    @State private var checkResult: (ok: Bool, message: String)? = nil
    @State private var refreshing = false
    @State private var schemas: JSON? = nil
    @State private var schemaMode = "draft"
    @State private var loadingSchemas = false
    @State private var timeout = ""
    @State private var timeoutLoaded = false

    var body: some View {
        Form {
            Section {
                Button {
                    check()
                } label: {
                    HStack {
                        Label("检查 AI Studio 网页", systemImage: "stethoscope")
                        if checking { Spacer(); ProgressView() }
                    }
                }
                .disabled(checking)
                if let r = checkResult {
                    Label(r.message, systemImage: r.ok ? "checkmark.circle.fill" : "xmark.octagon.fill")
                        .font(.footnote)
                        .foregroundStyle(r.ok ? Color.green : Color.red)
                }
                if timeoutLoaded {
                    HStack {
                        Text("二创网页等待上限（秒）")
                        TextField("600", text: $timeout)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                    }
                    Button("保存等待上限") { saveTimeout() }
                }
            } header: {
                Text("Google AI Studio 网页")
            } footer: {
                Text("原创和二创共用服务器上的 AI Studio 网页登录，使用网页额度。")
            }
            .glassRows()

            Section {
                DisclosureGroup("输入模板与输出格式") {
                    Text("AI Studio 收到的是分段文本。有参考原文时，会附在三段式起草材料末尾。实际发出的完整提示词可在「作品 → 章节资料 → 写手记录」查看。")
                        .font(.caption).foregroundStyle(.secondary)
                    Picker("输出格式", selection: $schemaMode) {
                        Text("起草").tag("draft")
                        Text("定点修改").tag("fix")
                        Text("完整润色").tag("full")
                        Text("独立润色／二创正文").tag("basic")
                    }
                    if loadingSchemas {
                        ProgressView()
                    } else if let schemas {
                        ScrollView(.horizontal) {
                            Text(prettyJSON(schemas[schemaMode]))
                                .font(.caption.monospaced())
                                .textSelection(.enabled)
                        }
                    } else {
                        Button("读取输出格式") { loadSchemas() }
                    }
                    Link("打开 AI Studio Playground ↗", destination: URL(string: "https://aistudio.google.com/prompts/new_chat")!)
                }
            }
            .glassRows()

            Section {
                LabeledContent("可选模型", value: "\(store.agyModels.count) 个")
                Button {
                    refresh()
                } label: {
                    HStack {
                        Label("刷新模型列表", systemImage: "arrow.clockwise")
                        if refreshing { Spacer(); ProgressView() }
                    }
                }
                .disabled(refreshing)
            } header: {
                Text("Antigravity CLI")
            } footer: {
                Text("正文和润色可以各自选择 Antigravity 模型。")
            }
            .glassRows()
        }
        .scrollContentBackground(.hidden)
        .ambientBackground()
        .navigationTitle("写手服务")
        .navigationBarTitleDisplayMode(.inline)
        .task { await loadTimeout() }
    }

    private func prettyJSON(_ j: JSON) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: j.any, options: [.prettyPrinted, .fragmentsAllowed, .withoutEscapingSlashes]),
              let s = String(data: data, encoding: .utf8) else { return "（没有内容）" }
        return s
    }

    private func check() {
        checking = true
        checkResult = nil
        Task {
            do { checkResult = try await store.checkAIStudio() } catch { checkResult = (false, error.localizedDescription) }
            checking = false
        }
    }

    private func refresh() {
        refreshing = true
        Task {
            do {
                let n = try await store.refreshAgyModels()
                store.toast = "已更新 \(n) 个模型"
            } catch {
                store.report(error)
            }
            refreshing = false
        }
    }

    private func loadSchemas() {
        loadingSchemas = true
        Task {
            do { schemas = try await store.aiStudioSchemas() } catch { store.report(error) }
            loadingSchemas = false
        }
    }

    private func loadTimeout() async {
        guard let j = try? await store.loadServerSettings() else { return }
        if let row = j["env"]["ohstory"].array.first(where: { $0["key"].str == "GEMINI_TIMEOUT" }) {
            timeout = row["value"].str
            timeoutLoaded = true
        }
    }

    private func saveTimeout() {
        Task {
            do {
                try await store.saveEnv(system: "ohstory", rows: [("GEMINI_TIMEOUT", timeout)])
                store.toast = "已保存"
            } catch {
                store.report(error)
            }
        }
    }
}

// MARK: - 参考资料检索（向量服务）

struct RetrievalSettingsView: View {
    @Environment(StudioStore.self) private var store
    let system: String

    private static let names: [String: String] = [
        "EMBED_BASE_URL": "检索服务地址", "EMBED_MODEL": "检索模型", "EMBED_API_KEY": "检索密钥",
        "EMBED_BATCH_SIZE": "每批检索数量", "EMBED_MAX_CHARS": "取样字数上限",
        "RERANK_BASE_URL": "重排服务地址", "RERANK_MODEL": "重排模型", "RERANK_API_KEY": "重排密钥",
    ]
    private static let placeholders: [String: String] = [
        "EMBED_BASE_URL": "如 https://api.siliconflow.cn/v1", "EMBED_MODEL": "如 BAAI/bge-m3",
        "EMBED_BATCH_SIZE": "每批几章，默认 8", "EMBED_MAX_CHARS": "每章取前多少字，默认 6000",
        "RERANK_BASE_URL": "如 https://api.jina.ai/v1", "RERANK_MODEL": "如 jina-reranker-v2-base-multilingual",
    ]
    private static let advanced: Set<String> = ["EMBED_BATCH_SIZE", "EMBED_MAX_CHARS", "RERANK_BASE_URL", "RERANK_MODEL", "RERANK_API_KEY"]

    private struct Row: Identifiable, Equatable {
        var id: String { key }
        let key: String
        var value: String
        let secret: Bool
    }

    @State private var rows: [Row] = []
    @State private var loaded = false
    @State private var saving = false
    @State private var errorText: String? = nil

    var body: some View {
        Form {
            if !loaded {
                ProgressView()
            } else {
                Section(system == "webnovel" ? "原创参考资料检索" : "二创参考资料检索") {
                    ForEach($rows) { $row in
                        if !Self.advanced.contains(row.key) { field($row) }
                    }
                }
                .glassRows()
                if rows.contains(where: { Self.advanced.contains($0.key) }) {
                    Section("高级设置") {
                        ForEach($rows) { $row in
                            if Self.advanced.contains(row.key) { field($row) }
                        }
                    }
                    .glassRows()
                }
                if let errorText {
                    Section { Text(errorText).foregroundStyle(.red) }
                    .glassRows()
                }
            }
        }
        .scrollContentBackground(.hidden)
        .ambientBackground()
        .navigationTitle(system == "webnovel" ? "原创检索" : "二创检索")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button {
                    save()
                } label: {
                    if saving { ProgressView() } else { Text("保存") }
                }
                .buttonStyle(.glassProminent)
                .disabled(saving || !loaded)
            }
        }
        .task { await load() }
    }

    @ViewBuilder
    private func field(_ row: Binding<Row>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(Self.names[row.wrappedValue.key] ?? row.wrappedValue.key).font(.caption).foregroundStyle(.secondary)
            if row.wrappedValue.secret {
                SecureField("未设置", text: row.value)
            } else {
                TextField(Self.placeholders[row.wrappedValue.key] ?? "", text: row.value)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
        }
    }

    private func load() async {
        do {
            let j = try await store.loadServerSettings()
            rows = j["env"][system].array
                .filter { Self.names[$0["key"].str] != nil }
                .map { Row(key: $0["key"].str, value: $0["value"].str, secret: $0["secret"].bool) }
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
        loaded = true
    }

    private func save() {
        saving = true
        errorText = nil
        Task {
            do {
                try await store.saveEnv(system: system, rows: rows.map { ($0.key, $0.value) })
                store.toast = "已保存"
                await load()
            } catch {
                errorText = error.localizedDescription
            }
            saving = false
        }
    }
}

// MARK: - 写手提示词

struct PromptDocsView: View {
    @Environment(StudioStore.self) private var store
    @State private var docs: [JSON] = []
    @State private var loaded = false
    @State private var errorText: String? = nil

    var body: some View {
        List {
            Section {
                ForEach(["webnovel", "ohstory"], id: \.self) { system in
                    NavigationLink {
                        PolishPromptView(system: system)
                    } label: {
                        Label((system == "webnovel" ? "原创" : "二创") + " · 润色提示词", systemImage: "wand.and.stars")
                    }
                }
            } footer: {
                Text("主动发起润色（/polish 章号）时使用。在阅读器里「写润色规则」写下的规则会追加到「## 选段提炼」。")
            }
            .glassRows()
            Section {
                if !loaded { ProgressView() }
                ForEach(docs, id: \.self) { d in
                    NavigationLink {
                        PromptDocEditor(doc: d) { Task { await load() } }
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(d["name"].str)
                                if d["custom"].bool {
                                    Text("自定义").font(.caption2.weight(.bold)).foregroundStyle(.orange)
                                }
                            }
                            Text(d["desc"].str).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        }
                    }
                }
                if let errorText { Text(errorText).foregroundStyle(.red) }
            } header: {
                Text("写手固定说明")
            } footer: {
                Text("每次实际发出的完整内容可以在「作品 → 章节资料 → 写手记录」查看。")
            }
            .glassRows()
        }
        .scrollContentBackground(.hidden)
        .ambientBackground()
        .navigationTitle("提示词")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        do {
            docs = try await store.loadPromptDocs()
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
        loaded = true
    }
}

struct PromptDocEditor: View {
    @Environment(StudioStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let doc: JSON
    let onChange: () -> Void
    @State private var text: String
    @State private var saving = false
    @State private var confirmReset = false
    @State private var errorText: String? = nil

    init(doc: JSON, onChange: @escaping () -> Void) {
        self.doc = doc
        self.onChange = onChange
        _text = State(initialValue: doc["text"].str)
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text(doc["desc"].str).font(.caption).foregroundStyle(.secondary)
                let required = doc["required"].array.compactMap(\.string)
                if !required.isEmpty {
                    Text("必须保留的小节：" + required.joined(separator: " ")).font(.caption2).foregroundStyle(.orange)
                }
                if let errorText { Text(errorText).font(.caption).foregroundStyle(.red) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            TextEditor(text: $text)
                .font(.callout.monospaced())
                .scrollContentBackground(.hidden)
                .padding(.horizontal, 10)
        }
        .background { ReaderPaper() }
        .navigationTitle(doc["name"].str)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if doc["custom"].bool {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("恢复默认") { confirmReset = true }
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button {
                    save()
                } label: {
                    if saving { ProgressView() } else { Text("保存") }
                }
                .buttonStyle(.glassProminent)
                .disabled(saving || text == doc["text"].str)
            }
        }
        .confirmationDialog("恢复成默认提示词？", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("恢复默认", role: .destructive) { reset() }
        }
    }

    private func save() {
        saving = true
        errorText = nil
        Task {
            do {
                try await store.savePromptDoc(id: doc["id"].str, text: text)
                store.toast = "已保存，下一章起生效"
                onChange()
                dismiss()
            } catch {
                errorText = error.localizedDescription
            }
            saving = false
        }
    }

    private func reset() {
        Task {
            do {
                try await store.resetPromptDoc(id: doc["id"].str)
                store.toast = "已恢复默认"
                onChange()
                dismiss()
            } catch {
                store.report(error)
            }
        }
    }
}

// MARK: - 润色提示词

struct PolishPromptView: View {
    @Environment(StudioStore.self) private var store
    let system: String
    @State private var text = ""
    @State private var baseline = ""
    @State private var revision = ""
    @State private var loaded = false
    @State private var saving = false
    @State private var latest: String? = nil
    @State private var errorText: String? = nil

    var body: some View {
        VStack(spacing: 0) {
            if let errorText {
                Text(errorText).font(.caption).foregroundStyle(.red).padding(.horizontal, 16).padding(.top, 6)
            }
            if let latest {
                VStack(alignment: .leading, spacing: 6) {
                    Text("提示词已有新版本。你的编辑内容还在，可以对照后合并。").font(.caption).foregroundStyle(.orange)
                    DisclosureGroup("对照服务器上的最新版") {
                        ScrollView { Text(latest).font(.caption.monospaced()).textSelection(.enabled) }
                            .frame(maxHeight: 220)
                        Button("以最新版继续") {
                            text = latest
                            baseline = latest
                            self.latest = nil
                        }
                        .buttonStyle(.glass)
                    }
                }
                .padding(12)
                .glassEffect(.regular.tint(Color.orange.opacity(0.12)), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .padding(.horizontal, 12)
            }
            if loaded {
                TextEditor(text: $text)
                    .font(.callout.monospaced())
                    .scrollContentBackground(.hidden)
                    .padding(.horizontal, 10)
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background { ReaderPaper() }
        .navigationTitle((system == "webnovel" ? "原创" : "二创") + " · 润色提示词")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button {
                    save()
                } label: {
                    if saving { ProgressView() } else { Text("保存") }
                }
                .buttonStyle(.glassProminent)
                .disabled(saving || !loaded || text == baseline)
            }
        }
        .task { await load() }
    }

    private func load() async {
        do {
            let r = try await store.loadPolishPrompt(system: system)
            text = r.text
            baseline = r.text
            revision = r.revision
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
        loaded = true
    }

    private func save() {
        saving = true
        errorText = nil
        Task {
            do {
                revision = try await store.savePolishPrompt(system: system, text: text, revision: revision)
                baseline = text
                latest = nil
                store.toast = "润色提示词已保存"
            } catch let e as APIError where e.status == 409 {
                // 别处刚改过：把最新版给他对照
                if let r = try? await store.loadPolishPrompt(system: system) {
                    latest = r.text
                    revision = r.revision
                }
                errorText = e.message
            } catch {
                errorText = error.localizedDescription
            }
            saving = false
        }
    }
}

/// 读正文时针对一段写润色规则，追加到润色提示词（同网页版「为这段写润色提示词」）。
struct PolishRuleSheet: View {
    @Environment(StudioStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let system: String
    @State private var excerpt: String
    @State private var rules = ""
    @State private var withQuote = true
    @State private var saving = false
    @State private var errorText: String? = nil

    init(system: String, excerpt: String = "") {
        self.system = system
        _excerpt = State(initialValue: excerpt)
    }

    private var quote: String {
        let flat = excerpt.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return flat.count > 80 ? String(flat.prefix(80)) + "…" : flat
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("把要针对的原句粘贴在这里（在正文里长按选中 → 拷贝）", text: $excerpt, axis: .vertical)
                        .lineLimit(2...6)
                    if UIPasteboard.general.hasStrings && excerpt.isEmpty {
                        Button("粘贴剪贴板里的文字", systemImage: "doc.on.clipboard") {
                            excerpt = UIPasteboard.general.string ?? ""
                        }
                    }
                } header: {
                    Text("选段")
                }
                .glassRows()
                Section {
                    TextField("例如：遇到连续三个以上的比喻时，只保留最贴切的一个。每行一条。", text: $rules, axis: .vertical)
                        .lineLimit(3...8)
                    Toggle("附上这段原句作例子", isOn: $withQuote)
                        .disabled(excerpt.isEmpty)
                } header: {
                    Text("润色规则")
                } footer: {
                    Text("规则会追加到\(system == "webnovel" ? "原创" : "二创")润色提示词的「## 选段提炼」小节，已有的同一条不会重复写。")
                }
                .glassRows()
                if let errorText {
                    Section { Text(errorText).foregroundStyle(.red) }
                    .glassRows()
                }
            }
            .navigationTitle("写润色规则")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        save()
                    } label: {
                        if saving { ProgressView() } else { Text("加入提示词") }
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(saving || rules.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func save() {
        var list = rules.components(separatedBy: .newlines)
            .map { line -> String in
                var l = line.trimmingCharacters(in: .whitespaces)
                if l.hasPrefix("- ") || l.hasPrefix("* ") { l.removeFirst(2) }
                return l.trimmingCharacters(in: .whitespaces)
            }
            .filter { !$0.isEmpty }
        guard !list.isEmpty else { return }
        if withQuote && !excerpt.isEmpty { list[0] += "（例：「\(quote)」）" }
        saving = true
        errorText = nil
        Task {
            do {
                let added = try await store.appendPolishRules(system: system, rules: list)
                store.toast = added > 0 ? "已加入 \(added) 条规则" : "提示词里已有这条规则"
                dismiss()
            } catch {
                errorText = error.localizedDescription
            }
            saving = false
        }
    }
}
