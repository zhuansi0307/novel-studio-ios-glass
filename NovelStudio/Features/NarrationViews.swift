import AVFoundation
import MediaPlayer
import SwiftUI

// AI 朗读（同网页版阅读页）：按段生成语音、自动接着读下一段、预生成下一段；整章音频；角色与音色；锁屏后继续播放。
// 音频下载到本机缓存，同一段只下一次。

/// AVAudioPlayer 的播放结束回调（delegate 必须是 NSObject）。
final class AudioFinishDelegate: NSObject, AVAudioPlayerDelegate {
    var onFinish: (@MainActor () -> Void)?

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let callback = onFinish
        DispatchQueue.main.async {
            MainActor.assumeIsolated { callback?() }
        }
    }
}

struct NarrationClip: Hashable {
    let from: Int
    let to: Int
    let id: String
}

@Observable
@MainActor
final class Narrator {
    let system: String
    let book: String
    let file: String
    let title: String
    @ObservationIgnored private let store: StudioStore

    // 本章朗读资料
    var revision = ""
    var paragraphs: [String] = []
    var clips: [NarrationClip] = []
    var chapterAudioId: String? = nil
    var segments: [JSON] = []
    var roles: [String: String] = [:]
    var assignments: [String: String] = [:]
    var loaded = false
    var loadError: String? = nil

    // 播放状态
    var number = 0
    var playing = false
    var busy = false
    var failed = false
    var status = ""
    var whole = false
    var wholeStatus = "missing"
    var wholeDone = 0
    var wholeTotal = 0
    var wholeMessage = ""
    var speed: Float {
        didSet {
            UserDefaults.standard.set(speed, forKey: "reader.speed")
            player?.rate = speed
        }
    }
    var follow: Bool {
        didSet { UserDefaults.standard.set(follow, forKey: "reader.follow") }
    }

    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private let finish = AudioFinishDelegate()
    @ObservationIgnored private var token = 0
    @ObservationIgnored private var wholeToken = 0
    @ObservationIgnored private var prefetching: Set<String> = []

    init(store: StudioStore, system: String, book: String, file: String, title: String) {
        self.store = store
        self.system = system
        self.book = book
        self.file = file
        self.title = title
        let d = UserDefaults.standard
        speed = (d.object(forKey: "reader.speed") as? Float) ?? 1
        follow = (d.object(forKey: "reader.follow") as? Bool) ?? true
        finish.onFinish = { [weak self] in self?.clipFinished() }
    }

    /// 当前在读的段落范围（服务器的段落编号）。
    var currentRange: ClosedRange<Int>? {
        guard (playing || busy) && !whole, clips.indices.contains(number) else { return nil }
        let c = clips[number]
        return c.from...max(c.from, c.to)
    }

    var playLabel: String {
        if busy { return "准备中" }
        if playing { return "暂停" }
        if failed { return "重试" }
        return player != nil || number > 0 ? "继续朗读" : "开始朗读"
    }

    func load() async {
        do {
            let j = try await store.readerChapter(system: system, book: book, file: file)
            revision = j["revision"].str
            paragraphs = j["paragraphs"].array.map(\.str)
            clips = j["clips"].array.map { NarrationClip(from: $0["from"].int ?? 0, to: $0["to"].int ?? 0, id: $0["id"].str) }
            chapterAudioId = j["chapterAudio"].string
            segments = j["segments"].array
            roles = j["roles"].object.mapValues(\.str)
            assignments = j["assignments"].object.mapValues(\.str)
            loaded = true
            loadError = nil
            number = min(number, max(0, clips.count - 1))
            if !busy && !playing { status = clips.isEmpty ? "这一章没有可朗读的内容" : "共 \(clips.count) 段" }
            await refreshWhole()
        } catch {
            loadError = error.localizedDescription
            loaded = true
        }
    }

    // MARK: 分段朗读

    func toggle() {
        if busy { stop(); status = "已停止准备"; return }
        if playing { pause(); return }
        if let player, !failed {
            activateSession()
            player.play()
            playing = true
            updateNowPlaying()
            return
        }
        playClip(number, retry: failed)
    }

    func pause() {
        player?.pause()
        playing = false
        updateNowPlaying()
    }

    func stop() {
        token += 1
        player?.stop()
        player = nil
        playing = false
        busy = false
    }

    func step(_ delta: Int) {
        let next = number + delta
        guard clips.indices.contains(next) else { return }
        playClip(next)
    }

    func playClip(_ index: Int, retry: Bool = false) {
        guard clips.indices.contains(index) else { return }
        stop()
        whole = false
        failed = false
        let t = token
        number = index
        busy = true
        status = "准备第 \(index + 1) 段…"
        let clip = clips[index]
        Task {
            do {
                var r = try await store.audioState(clip.id)
                guard t == token else { return }
                if r["status"].str == "missing" || (r["status"].str == "failed" && retry) {
                    r = try await store.synthesize(system: system, book: book, file: file, revision: revision, index: index, retry: retry)
                }
                guard t == token else { return }
                if r["status"].str != "failed" { prefetch(index + 1) }
                let deadline = Date().addingTimeInterval(120)
                while t == token, ["queued", "generating"].contains(r["status"].str), Date() < deadline {
                    status = r["status"].str == "queued" ? "正在排队" : "正在生成第 \(index + 1) 段"
                    try await Task.sleep(for: .seconds(1.5))
                    r = try await store.audioState(clip.id)
                }
                guard t == token else { return }
                guard r["status"].str == "ready" else {
                    throw APIError(status: 0, message: r["message"].string ?? "这一段还没生成好，请稍后重试。")
                }
                status = "下载第 \(index + 1) 段…"
                let url = try await store.audioFile(clip.id)
                guard t == token else { return }
                try start(url)
                busy = false
                status = "第 \(index + 1) / \(clips.count) 段"
            } catch {
                guard t == token else { return }
                busy = false
                playing = false
                failed = true
                status = error.localizedDescription
            }
        }
    }

    /// 预生成并下载下一段，读到时直接播。
    private func prefetch(_ index: Int) {
        guard clips.indices.contains(index) else { return }
        let clip = clips[index]
        guard !prefetching.contains(clip.id) else { return }
        prefetching.insert(clip.id)
        Task {
            defer { prefetching.remove(clip.id) }
            guard var r = try? await store.audioState(clip.id) else { return }
            if r["status"].str == "missing" {
                guard let s = try? await store.synthesize(system: system, book: book, file: file, revision: revision, index: index, retry: false) else { return }
                r = s
            }
            let deadline = Date().addingTimeInterval(150)
            while ["queued", "generating"].contains(r["status"].str), Date() < deadline {
                try? await Task.sleep(for: .seconds(2))
                guard let next = try? await store.audioState(clip.id) else { return }
                r = next
            }
            if r["status"].str == "ready" { _ = try? await store.audioFile(clip.id) }
        }
    }

    private func clipFinished() {
        if whole {
            playing = false
            status = "整章播放完了"
            updateNowPlaying()
            return
        }
        if number + 1 < clips.count {
            playClip(number + 1)
        } else {
            playing = false
            player = nil
            status = "本章读完了"
            updateNowPlaying()
        }
    }

    private func start(_ url: URL) throws {
        activateSession()
        let p = try AVAudioPlayer(contentsOf: url)
        p.enableRate = true
        p.rate = speed
        p.delegate = finish
        p.prepareToPlay()
        p.play()
        player = p
        playing = true
        setupRemoteCommands()
        updateNowPlaying()
    }

    // MARK: 整章音频

    var wholeButtonLabel: String {
        switch wholeStatus {
        case "ready": return whole && playing ? "暂停整章" : "播放整章"
        case "failed": return "重试生成整章"
        case "queued", "generating": return "生成中 \(wholeDone)/\(max(wholeTotal, clips.count))"
        default: return "生成整章音频"
        }
    }

    func refreshWhole() async {
        guard let id = chapterAudioId else { return }
        wholeToken += 1
        let t = wholeToken
        var r = (try? await store.audioState(id)) ?? .null
        while t == wholeToken {
            applyWhole(r)
            guard ["queued", "generating"].contains(wholeStatus) else { return }
            try? await Task.sleep(for: .seconds(2.6))
            guard t == wholeToken else { return }
            r = (try? await store.audioState(id)) ?? r
        }
    }

    private func applyWhole(_ r: JSON) {
        wholeStatus = r["status"].string ?? "missing"
        wholeDone = r["done"].int ?? 0
        wholeTotal = r["total"].int ?? clips.count
        wholeMessage = r["message"].str
    }

    func wholeAction() {
        guard let id = chapterAudioId else { return }
        if wholeStatus == "ready" {
            if whole, let player {
                if playing { pause() } else { activateSession(); player.play(); playing = true; updateNowPlaying() }
                return
            }
            stop()
            whole = true
            busy = true
            let t = token
            status = "下载整章音频…"
            Task {
                do {
                    let url = try await store.audioFile(id)
                    guard t == token else { return }
                    try start(url)
                    busy = false
                    status = "整章播放"
                } catch {
                    guard t == token else { return }
                    busy = false
                    status = error.localizedDescription
                }
            }
            return
        }
        guard !["queued", "generating"].contains(wholeStatus) else { return }
        let retry = wholeStatus == "failed"
        wholeStatus = "queued"
        Task {
            do {
                let r = try await store.chapterAudio(system: system, book: book, file: file, revision: revision, retry: retry)
                applyWhole(r)
                await refreshWhole()
            } catch {
                wholeStatus = "failed"
                wholeMessage = error.localizedDescription
            }
        }
    }

    // MARK: 系统音频与锁屏

    private func activateSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio)
        try? session.setActive(true)
    }

    private func setupRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.removeTarget(nil)
        center.pauseCommand.removeTarget(nil)
        center.togglePlayPauseCommand.removeTarget(nil)
        center.nextTrackCommand.removeTarget(nil)
        center.previousTrackCommand.removeTarget(nil)
        center.playCommand.addTarget { [weak self] _ in
            MainActor.assumeIsolated { if self?.playing == false { self?.toggle() } }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            MainActor.assumeIsolated { self?.pause() }
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            MainActor.assumeIsolated { self?.toggle() }
            return .success
        }
        center.nextTrackCommand.addTarget { [weak self] _ in
            MainActor.assumeIsolated { self?.step(1) }
            return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in
            MainActor.assumeIsolated { self?.step(-1) }
            return .success
        }
    }

    private func updateNowPlaying() {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: title,
            MPMediaItemPropertyArtist: (book.split(separator: "/").last.map(String.init) ?? book),
            MPNowPlayingInfoPropertyPlaybackRate: playing ? Double(speed) : 0,
        ]
        if let player {
            info[MPMediaItemPropertyPlaybackDuration] = player.duration
            info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = player.currentTime
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    /// 离开阅读器时收尾。
    func teardown() {
        stop()
        wholeToken += 1
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        let center = MPRemoteCommandCenter.shared()
        for command in [center.playCommand, center.pauseCommand, center.togglePlayPauseCommand, center.nextTrackCommand, center.previousTrackCommand] {
            command.removeTarget(nil)
        }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

// MARK: - 朗读面板

struct NarrationPanel: View {
    @Environment(StudioStore.self) private var store
    @Bindable var narrator: Narrator
    @State private var showCast = false
    @State private var showKey = false
    @Namespace private var ns

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "waveform")
                    .symbolEffect(.variableColor.iterative, isActive: narrator.playing)
                    .foregroundStyle(.tint)
                Text("AI 朗读").font(.subheadline.weight(.semibold))
                Text(narrator.status)
                    .font(.caption)
                    .foregroundStyle(narrator.failed ? Color.red : Color.secondary)
                    .lineLimit(1)
                    .contentTransition(.opacity)
                Spacer(minLength: 4)
                Toggle("跟读", isOn: $narrator.follow)
                    .toggleStyle(.button)
                    .buttonStyle(.glass)
                    .controlSize(.mini)
            }
            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    Button { narrator.step(-1) } label: {
                        Image(systemName: "backward.fill").frame(width: 22, height: 22)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .disabled(narrator.number <= 0 || narrator.whole)
                    Button { narrator.toggle() } label: {
                        HStack(spacing: 6) {
                            if narrator.busy {
                                ProgressView().tint(.white)
                            } else {
                                Image(systemName: narrator.playing ? "pause.fill" : "play.fill")
                                    .contentTransition(.symbolEffect(.replace))
                            }
                            Text(narrator.playLabel)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(narrator.clips.isEmpty && !narrator.whole)
                    Button { narrator.step(1) } label: {
                        Image(systemName: "forward.fill").frame(width: 22, height: 22)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .disabled(narrator.number >= narrator.clips.count - 1 || narrator.whole)
                    Menu {
                        Picker("语速", selection: $narrator.speed) {
                            ForEach([Float(0.75), 1, 1.25, 1.5, 2], id: \.self) { s in
                                Text(String(format: s == s.rounded() ? "%.0f×" : "%.2g×", s)).tag(s)
                            }
                        }
                    } label: {
                        Text(String(format: "%.2g×", narrator.speed))
                            .font(.footnote.monospacedDigit().weight(.semibold))
                            .frame(minWidth: 40, minHeight: 34)
                    }
                    .glassEffect(.regular, in: Capsule())
                }
                .controlSize(.regular)
            }
            HStack(spacing: 10) {
                if narrator.chapterAudioId != nil {
                    Button { narrator.wholeAction() } label: {
                        Label(narrator.wholeButtonLabel, systemImage: narrator.wholeStatus == "ready" ? "play.circle" : "waveform.badge.plus")
                            .font(.footnote.weight(.semibold))
                    }
                    .buttonStyle(.glass)
                    .controlSize(.small)
                    .disabled(["queued", "generating"].contains(narrator.wholeStatus))
                }
                Spacer(minLength: 0)
                Button { showCast = true } label: {
                    Label("角色与音色", systemImage: "person.2.wave.2").font(.footnote)
                }
                .buttonStyle(.glass)
                .controlSize(.small)
                .disabled(narrator.segments.isEmpty)
                Button { showKey = true } label: {
                    Image(systemName: "key").font(.footnote)
                }
                .buttonStyle(.glass)
                .controlSize(.small)
                .accessibilityLabel("朗读设置")
            }
            if !narrator.wholeMessage.isEmpty && narrator.wholeStatus == "failed" {
                Text(narrator.wholeMessage).font(.caption2).foregroundStyle(.red)
            }
        }
        .padding(14)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .padding(.horizontal, 12)
        .sheet(isPresented: $showCast) {
            CastSheet(narrator: narrator)
        }
        .sheet(isPresented: $showKey) {
            NarrationKeySheet()
        }
    }
}

// MARK: - 角色与音色

struct CastSheet: View {
    @Environment(StudioStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let narrator: Narrator

    @State private var voices: [(id: String, desc: String)] = []
    @State private var roles: [String: String] = [:]
    @State private var current: [String: String] = [:]
    @State private var manual: [String: String] = [:]
    @State private var newRole = ""
    @State private var busy = false
    @State private var message = ""

    private var dialogue: [JSON] { narrator.segments.filter { $0["dialogue"].bool } }
    private var roleNames: [String] { roles.keys.sorted { a, b in
        let order = ["旁白", "未确认对白"]
        let ia = order.firstIndex(of: a) ?? 99, ib = order.firstIndex(of: b) ?? 99
        return ia != ib ? ia < ib : a < b
    } }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    let missing = dialogue.filter { current[$0["index"].str] == "未确认对白" }.count
                    Text(missing > 0 ? "有 \(missing) 段对白还没确认角色，可以逐段校正。" : "音色按作品保存，对白分配按章保存。")
                        .font(.footnote).foregroundStyle(.secondary)
                    Button {
                        infer()
                    } label: {
                        HStack {
                            Label("AI 识别本章角色", systemImage: "sparkles")
                            if busy { Spacer(); ProgressView() }
                        }
                    }
                    .disabled(busy || dialogue.isEmpty)
                    if !message.isEmpty { Text(message).font(.footnote).foregroundStyle(.orange) }
                }
                .glassRows()
                Section("角色音色") {
                    ForEach(roleNames, id: \.self) { name in
                        Picker(name, selection: Binding(get: { roles[name] ?? "Kore" }, set: { roles[name] = $0 })) {
                            ForEach(voices, id: \.id) { v in
                                Text("\(v.id) · \(v.desc)").tag(v.id)
                            }
                        }
                    }
                    HStack {
                        TextField("新角色名", text: $newRole)
                        Button("添加角色") { addRole() }
                            .disabled(newRole.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
                .glassRows()
                Section("对白分配") {
                    if dialogue.isEmpty {
                        Text("这一章没找到带引号的对白。").foregroundStyle(.secondary)
                    }
                    ForEach(dialogue, id: \.self) { seg in
                        let index = seg["index"].str
                        VStack(alignment: .leading, spacing: 6) {
                            Text(seg["text"].str).font(.footnote).lineLimit(3)
                            Picker("角色", selection: Binding(get: { current[index] ?? "未确认对白" }, set: {
                                current[index] = $0
                                manual[index] = $0
                                message = "有修改待保存。"
                            })) {
                                ForEach(roleNames, id: \.self) { name in Text(name).tag(name) }
                            }
                            .pickerStyle(.menu)
                        }
                    }
                }
                .glassRows()
            }
            .navigationTitle("角色与音色")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存配音") { save() }
                        .buttonStyle(.glassProminent)
                        .disabled(busy)
                }
            }
            .task { await prepare() }
        }
    }

    private func prepare() async {
        roles = narrator.roles
        current = Dictionary(uniqueKeysWithValues: dialogue.map { ($0["index"].str, $0["role"].str) })
        manual = narrator.assignments
        if let s = try? await store.readerSettings() {
            voices = s["voices"].object.map { (id: $0.key, desc: $0.value.str) }.sorted { $0.id < $1.id }
        }
        if voices.isEmpty { voices = [(id: "Kore", desc: "坚定"), (id: "Charon", desc: "沉稳")] }
    }

    private func addRole() {
        let name = newRole.trimmingCharacters(in: .whitespaces)
        guard name.count <= 24, !name.isEmpty else { message = "请输入有效的角色名。"; return }
        guard roles[name] == nil else { message = "这个角色已经在配音表里。"; return }
        let used = Set(roles.values)
        roles[name] = voices.first { !used.contains($0.id) }?.id ?? "Kore"
        newRole = ""
        message = ""
    }

    private func save() {
        busy = true
        Task {
            do {
                try await store.saveCast(system: narrator.system, book: narrator.book, file: narrator.file,
                                         revision: narrator.revision, roles: roles, assignments: manual)
                await narrator.load()
                store.toast = "配音已保存"
                dismiss()
            } catch {
                message = error.localizedDescription
            }
            busy = false
        }
    }

    private func infer() {
        busy = true
        message = "正在核对对白与上下文…"
        Task {
            do {
                try await store.inferCast(system: narrator.system, book: narrator.book, file: narrator.file, revision: narrator.revision)
                await narrator.load()
                await prepare()
                message = "角色已更新，可以校正对白或调整音色。"
            } catch {
                message = error.localizedDescription
            }
            busy = false
        }
    }
}

// MARK: - 朗读设置（Google AI Studio API Key，存在服务器上）

struct NarrationKeySheet: View {
    @Environment(StudioStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var configured: Bool? = nil
    @State private var model = ""
    @State private var key = ""
    @State private var saving = false
    @State private var errorText: String? = nil

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if let configured {
                        Label(configured ? "已配置朗读密钥" : "还没有朗读密钥", systemImage: configured ? "checkmark.circle.fill" : "exclamationmark.triangle")
                            .foregroundStyle(configured ? Color.green : Color.orange)
                    } else {
                        ProgressView()
                    }
                    if !model.isEmpty { LabeledContent("朗读模型", value: model) }
                }
                .glassRows()
                Section {
                    SecureField("Google AI Studio API Key", text: $key)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } footer: {
                    Text("密钥保存在 VPS，用于 Google 角色识别和朗读。")
                }
                .glassRows()
                if let errorText {
                    Section { Text(errorText).foregroundStyle(.red) }
                    .glassRows()
                }
            }
            .navigationTitle("朗读设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        save()
                    } label: {
                        if saving { ProgressView() } else { Text("保存密钥") }
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(saving || key.trimmingCharacters(in: .whitespaces).count < 20)
                }
            }
            .task {
                if let s = try? await store.readerSettings() {
                    configured = s["configured"].bool
                    model = s["model"].str
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func save() {
        saving = true
        errorText = nil
        Task {
            do {
                try await store.saveReaderKey(key)
                configured = true
                store.toast = "朗读密钥已保存"
                dismiss()
            } catch {
                errorText = error.localizedDescription
            }
            saving = false
        }
    }
}
