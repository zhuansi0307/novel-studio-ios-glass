import ActivityKit
import Foundation

/// 把正在运行的聊天/任务同步到灵动岛和锁屏。
@MainActor
final class LiveActivityManager {
    private var lastState: [String: StudioActivityAttributes.ContentState] = [:]
    private var lastPush: [String: Date] = [:]
    private var pending: [String: Task<Void, Never>] = [:]

    private func activity(for chatId: String) -> Activity<StudioActivityAttributes>? {
        Activity<StudioActivityAttributes>.activities.first {
            $0.attributes.chatId == chatId && ($0.activityState == .active || $0.activityState == .stale)
        }
    }

    var trackedChatIds: [String] {
        Activity<StudioActivityAttributes>.activities
            .filter { $0.activityState == .active || $0.activityState == .stale }
            .map(\.attributes.chatId)
    }

    func sync(meta: ChatMeta, last: ChatMessage?, systemShort: String, canStart: Bool) {
        let state = Self.state(meta: meta, last: last)
        if meta.running {
            if let activity = activity(for: meta.id) {
                guard state != lastState[meta.id] else { return }
                lastState[meta.id] = state
                push(activity, chatId: meta.id, state: state)
            } else if canStart, ActivityAuthorizationInfo().areActivitiesEnabled {
                let attributes = StudioActivityAttributes(chatId: meta.id, title: meta.title,
                                                          systemShort: systemShort, book: meta.bookName)
                do {
                    _ = try Activity<StudioActivityAttributes>.request(
                        attributes: attributes,
                        content: ActivityContent(state: state, staleDate: Date().addingTimeInterval(30 * 60)),
                        pushType: nil
                    )
                    lastState[meta.id] = state
                    lastPush[meta.id] = Date()
                } catch {
                    print("Live Activity 启动失败：\(error)")
                }
            }
        } else if let activity = activity(for: meta.id) {
            end(activity, chatId: meta.id, state: state)
        }
    }

    /// 聊天已不存在（被删除）时直接结束。
    func endMissing(keeping ids: Set<String>) {
        for activity in Activity<StudioActivityAttributes>.activities where !ids.contains(activity.attributes.chatId) {
            pending[activity.attributes.chatId]?.cancel()
            Task { await activity.end(nil, dismissalPolicy: .immediate) }
        }
    }

    func endAll() {
        pending.values.forEach { $0.cancel() }
        pending = [:]
        lastState = [:]
        for activity in Activity<StudioActivityAttributes>.activities {
            Task { await activity.end(nil, dismissalPolicy: .immediate) }
        }
    }

    private func end(_ activity: Activity<StudioActivityAttributes>, chatId: String, state: StudioActivityAttributes.ContentState) {
        pending[chatId]?.cancel()
        pending[chatId] = nil
        lastState[chatId] = nil
        Task {
            await activity.end(ActivityContent(state: state, staleDate: nil),
                               dismissalPolicy: .after(Date().addingTimeInterval(15 * 60)))
        }
    }

    /// 最多每秒推一次，最后一次一定送达。
    private func push(_ activity: Activity<StudioActivityAttributes>, chatId: String, state: StudioActivityAttributes.ContentState) {
        pending[chatId]?.cancel()
        let wait = max(0, 1.0 - Date().timeIntervalSince(lastPush[chatId] ?? .distantPast))
        pending[chatId] = Task { [weak self] in
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            if Task.isCancelled { return }
            self?.lastPush[chatId] = Date()
            await activity.update(ActivityContent(state: state, staleDate: Date().addingTimeInterval(30 * 60)))
        }
    }

    static func state(meta: ChatMeta, last: ChatMessage?) -> StudioActivityAttributes.ContentState {
        let started = last.map { Date(timeIntervalSince1970: $0.ts / 1000) } ?? meta.updatedDate
        let phase = WriterPhase.label(last?.writerPhase ?? meta.writerPhase) ?? ""
        let steps = last?.activity.count ?? 0
        if meta.running {
            var step = last?.activity.last.map(cleanStep) ?? ""
            if step.isEmpty { step = (last?.text.isEmpty ?? true) ? "思考中…" : "正在回复…" }
            return .init(status: "running", step: step, phase: phase, steps: steps, startedAt: started, endedAt: nil)
        }
        let status: String
        switch last?.status {
        case "error": status = "error"
        case "stopped": status = "stopped"
        default: status = meta.queued ? "queued" : "done"
        }
        var step: String
        switch status {
        case "error": step = String((last?.error ?? "出错了").split(whereSeparator: \.isNewline).first ?? "出错了")
        case "stopped": step = "已停止"
        default:
            let tail = last?.tailLine ?? ""
            step = tail.isEmpty ? "已完成" : tail
        }
        step = String(step.prefix(90))
        let ended = last?.finishedDate ?? Date()
        return .init(status: status, step: step, phase: phase, steps: steps, startedAt: started, endedAt: ended)
    }

    static func cleanStep(_ s: String) -> String {
        var t = s.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("↳") { t = String(t.dropFirst()).trimmingCharacters(in: .whitespaces) }
        return String(t.prefix(90))
    }
}
