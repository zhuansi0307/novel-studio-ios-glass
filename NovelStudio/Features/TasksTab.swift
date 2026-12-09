import SwiftUI
import UniformTypeIdentifiers

struct TasksTab: View {
    @Environment(StudioStore.self) private var store
    @State private var filter = ""
    @State private var tasks: [TaskItem] = []
    @State private var loaded = false
    @State private var path: [Route] = []
    @State private var showNew = false
    @State private var shownFilter: String? = nil
    @State private var refreshing = false
    @Namespace private var zoom

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                LazyVStack(spacing: 12) {
                    CacheBanner()
                    SystemFilterBar(selection: $filter, systems: store.systems)
                        .padding(.bottom, 4)
                    if loaded && tasks.isEmpty {
                        ContentUnavailableView {
                            Label("还没有任务", systemImage: "list.bullet.clipboard")
                        } description: {
                            Text("写章节、审查、拆原著这类固定任务会排队依次执行。点右上角 + 发起。")
                        }
                        .padding(.top, 40)
                    } else if !loaded {
                        ShelfPlaceholder()
                    }
                    ForEach(tasks) { task in
                        NavigationLink(value: Route.chat(task.id)) {
                            TaskCard(task: task)
                                .matchedTransitionSource(id: "chat-" + task.id, in: zoom)
                        }
                        .buttonStyle(.plain)
                        .cardScrollEffect()
                        .transition(AnyTransition.opacity.combined(with: .scale(scale: 0.96)))
                        .contextMenu {
                            if task.status == "queued" {
                                Button("取消排队", systemImage: "xmark.circle") {
                                    Task { await store.cancelTask(task.id); await reload() }
                                }
                            }
                            if task.status == "running" {
                                Button("停止", systemImage: "stop.circle", role: .destructive) {
                                    Task { await store.stop(task.id) }
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
                .animation(.smooth(duration: 0.35), value: tasks.map(\.id))
                .animation(.smooth(duration: 0.35), value: store.showingCache)
            }
            .background { AmbientBackground() }
            .navigationTitle("任务")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    SyncBadge(busy: refreshing)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showNew = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("发起任务")
                }
            }
            .refreshable { await reload() }
            .task(id: "\(filter)|\(store.tasksVersion)") {
                if shownFilter != filter {
                    let cached = store.cachedTasks(system: filter.isEmpty ? nil : filter)
                    withAnimation(.smooth(duration: 0.3)) {
                        tasks = cached ?? []
                        loaded = cached != nil
                    }
                    shownFilter = filter
                } else if loaded {
                    try? await Task.sleep(for: .milliseconds(500))
                }
                if Task.isCancelled { return }
                await reload()
            }
            .task {
                // 运行中的任务每 15 秒刷新一次进度
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(15))
                    if tasks.contains(where: { $0.status == "running" }) { await reload() }
                }
            }
            .navigationDestination(for: Route.self) { RouteView(route: $0, zoom: zoom) }
            .sheet(isPresented: $showNew) {
                NewTaskSheet(initialSystem: filter.isEmpty ? "webnovel" : filter, defaultModel: store.defaultModel, defaultEffort: store.defaultEffort)
            }
        }
    }

    private func reload() async {
        refreshing = true
        do {
            let list = try await store.loadTasks(system: filter.isEmpty ? nil : filter)
            withAnimation(.smooth(duration: 0.35)) { tasks = list }
        } catch {
            store.report(error, hasCache: loaded)
        }
        loaded = true
        refreshing = false
    }
}

struct TaskCard: View {
    @Environment(StudioStore.self) private var store
    let task: TaskItem

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .top, spacing: 12) {
                SystemBadge(system: task.meta.system, short: store.systemShort(task.meta.system), size: 36)
                VStack(alignment: .leading, spacing: 3) {
                    Text(task.meta.taskLabel ?? "任务")
                        .font(.headline)
                    Text(task.meta.title)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 6)
                StatusChip(status: task.status)
            }
            if task.status == "running" || !task.step.isEmpty {
                Label(task.status == "running" ? store.stepText(for: task.id) : task.step, systemImage: "arrow.turn.down.right")
                    .font(.caption)
                    .foregroundStyle(task.status == "running" ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                    .lineLimit(2)
            }
            if let p = task.progress {
                progressView(p)
            }
            HStack(spacing: 10) {
                if task.position > 0 {
                    Label("排第 \(task.position) 位", systemImage: "hourglass")
                }
                if task.steps > 0 {
                    Text("\(task.steps) 步")
                }
                Spacer()
                timeView
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
        .padding(14)
        .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .runningGlow(task.status == "running", color: SystemStyle.color(task.meta.system))
    }

    @ViewBuilder
    private func progressView(_ p: TaskProgress) -> some View {
        if p.kind == "chapters", p.total > 0 {
            ProgressView(value: Double(min(p.done, p.total)), total: Double(p.total)) {
                Text("已写 \(p.done) / \(p.total) 章").font(.caption)
            }
            .tint(SystemStyle.color(task.meta.system))
        } else if p.kind == "analysis" {
            if !p.note.isEmpty {
                Text(p.note).font(.caption).foregroundStyle(.secondary)
            } else {
                ProgressView(value: Double(min(p.stagesDone, 5)), total: 5) {
                    Text("拆解 \(p.stagesDone)/5 阶段 · 文风索引\(p.indexed ? "已建" : "未建")").font(.caption)
                }
                .tint(SystemStyle.color(task.meta.system))
            }
        }
    }

    @ViewBuilder
    private var timeView: some View {
        if task.status == "running", task.started > 0 {
            Text(Fmt.date(task.started), style: .timer).monospacedDigit()
        } else if task.finished > 0, task.started > 0, task.finished > task.started {
            Text("用时 " + StudioFormat.duration((task.finished - task.started) / 1000))
        } else {
            Text(task.meta.updatedDate, format: .relative(presentation: .named))
        }
    }
}

struct NewTaskSheet: View {
    @Environment(StudioStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var system: String
    @State private var typeId = ""
    @State private var values: [String: String] = [:]
    @State private var books: [Book] = []
    @State private var uploads: [FileEntry] = []
    @State private var model: String
    @State private var effort: String
    @State private var busy = false
    @State private var uploading = false
    @State private var importing = false
    @State private var errorText: String? = nil
    init(initialSystem: String, defaultModel: String, defaultEffort: String, preset: [String: String] = [:], type: String = "") {
        _system = State(initialValue: initialSystem)
        _model = State(initialValue: defaultModel)
        _effort = State(initialValue: defaultEffort)
        _values = State(initialValue: preset)
        _typeId = State(initialValue: type)
    }

    private var defs: [TaskDef] { store.bootstrap?.tasks[system] ?? [] }
    private var def: TaskDef? { defs.first(where: { $0.id == typeId }) ?? defs.first }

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
                }

                Section {
                    Picker("任务", selection: Binding(get: { def?.id ?? "" }, set: { typeId = $0 })) {
                        ForEach(defs) { d in
                            Text(d.label).tag(d.id)
                        }
                    }
                } footer: {
                    if let def { Text(def.desc) }
                }

                if let def {
                    Section("参数") {
                        ForEach(def.fields) { field in
                            fieldView(field)
                        }
                    }
                }

                Section("模型") {
                    Picker("模型", selection: $model) {
                        ForEach(store.models) { option in
                            Text(option.name).tag(option.id)
                        }
                        if !store.models.contains(where: { $0.id == model }) {
                            Text(model).tag(model)
                        }
                    }
                    Picker("思考强度", selection: $effort) {
                        ForEach(store.efforts) { option in
                            Text(option.name).tag(option.id)
                        }
                    }
                }

                if let errorText {
                    Section {
                        Text(errorText).foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("发起任务")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        submit()
                    } label: {
                        if busy { ProgressView() } else { Text("开始") }
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(busy || def == nil)
                }
            }
            .task(id: system) { await loadOptions() }
            .onChange(of: system) {
                typeId = ""
                values = [:]
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.plainText, .text]) { result in
                if case .success(let url) = result { upload(url) }
            }
        }
        .presentationDetents([.large])
    }

    private func binding(_ key: String) -> Binding<String> {
        Binding(get: { values[key] ?? "" }, set: { values[key] = $0 })
    }

    @ViewBuilder
    private func fieldView(_ f: TaskField) -> some View {
        switch f.type {
        case "book":
            Picker(f.label, selection: binding(f.key)) {
                Text("请选择").tag("")
                ForEach(books.filter { $0.kind != "ref" }) { b in
                    Text(b.name).tag(b.rel)
                }
            }
        case "refbook":
            Picker(f.label, selection: binding(f.key)) {
                Text("请选择").tag("")
                ForEach(books.filter { $0.kind == "ref" }) { b in
                    Text(b.name).tag(b.name)
                }
            }
        case "upload":
            Picker(f.label, selection: binding(f.key)) {
                Text("请选择").tag("")
                ForEach(uploads.filter { !$0.dir }) { file in
                    Text(file.name).tag(file.name)
                }
            }
            Button {
                importing = true
            } label: {
                HStack {
                    Label("从「文件」上传 txt 到 待拆/", systemImage: "square.and.arrow.up")
                    if uploading { Spacer(); ProgressView() }
                }
            }
            .disabled(uploading)
        case "count":
            Stepper(value: Binding(get: { Int(values[f.key] ?? "1") ?? 1 }, set: { values[f.key] = String($0) }), in: 1...3) {
                Text("\(f.label)：\(Int(values[f.key] ?? "1") ?? 1)")
            }
        case "chapter":
            TextField(f.label, text: binding(f.key))
                .keyboardType(.numberPad)
        case "range":
            TextField(f.label, text: binding(f.key))
                .keyboardType(.numbersAndPunctuation)
        default:
            TextField(f.label, text: binding(f.key), axis: .vertical)
                .lineLimit(1...5)
        }
    }

    private func loadOptions() async {
        books = store.cachedBooks(system) ?? []
        if let fresh = try? await store.loadBooks(system) { books = fresh }
        if system == "ohstory" {
            uploads = (try? await store.listFiles(system: "ohstory", path: "待拆")) ?? []
        } else {
            uploads = []
        }
    }

    private func upload(_ url: URL) {
        uploading = true
        Task {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            do {
                let data = try Data(contentsOf: url)
                try await store.upload(system: "ohstory", dir: "待拆", name: url.lastPathComponent, data: data)
                uploads = (try? await store.listFiles(system: "ohstory", path: "待拆")) ?? uploads
                if let field = def?.fields.first(where: { $0.type == "upload" }) {
                    values[field.key] = url.lastPathComponent
                }
            } catch {
                errorText = error.localizedDescription
            }
            uploading = false
        }
    }

    private func submit() {
        guard let def else { return }
        busy = true
        errorText = nil
        var params: [String: String] = [:]
        for f in def.fields {
            params[f.key] = values[f.key] ?? (f.type == "count" ? "1" : "")
        }
        Task {
            do {
                let result = try await store.createTask(system: system, type: def.id, params: params, model: model, effort: effort)
                dismiss()
                store.toast = result.position > 1 ? "已加入队列，排第 \(result.position) 位" : "任务已开始"
            } catch {
                errorText = error.localizedDescription
            }
            busy = false
        }
    }
}
