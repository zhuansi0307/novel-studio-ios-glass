import ActivityKit
import AppIntents
import Foundation

/// 灵动岛展开后的「停止」按钮。LiveActivityIntent 在 App 进程中执行。
struct StopRunIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "停止 AI 运行"

    @Parameter(title: "聊天 ID")
    var chatId: String

    init() {}

    init(chatId: String) {
        self.chatId = chatId
    }

    func perform() async throws -> some IntentResult {
        try await QuickStudioAPI.stop(chatId: chatId)
        for activity in Activity<StudioActivityAttributes>.activities where activity.attributes.chatId == chatId {
            var state = activity.content.state
            state.status = "stopped"
            state.step = "已停止"
            state.endedAt = Date()
            await activity.end(ActivityContent(state: state, staleDate: nil),
                               dismissalPolicy: .after(Date().addingTimeInterval(5 * 60)))
        }
        return .result()
    }
}
