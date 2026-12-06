import ActivityKit
import Foundation
import SwiftUI

/// 灵动岛 / 锁屏实时活动：一个正在运行的 AI 聊天或任务。
struct StudioActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        /// running / queued / done / error / stopped
        var status: String
        /// 最近一步（工具调用描述或回复片段）
        var step: String
        /// 写手阶段（中文），可空
        var phase: String
        /// 已执行的步骤数
        var steps: Int
        var startedAt: Date
        var endedAt: Date?

        var isActive: Bool { status == "running" || status == "queued" }

        var statusLabel: String {
            switch status {
            case "running": return "运行中"
            case "queued": return "排队中"
            case "error": return "出错了"
            case "stopped": return "已停止"
            default: return "已完成"
            }
        }

        var symbol: String {
            switch status {
            case "running": return "pencil.and.scribble"
            case "queued": return "hourglass"
            case "error": return "exclamationmark.triangle.fill"
            case "stopped": return "stop.circle.fill"
            default: return "checkmark.circle.fill"
            }
        }

        var tint: Color {
            switch status {
            case "running": return Color(red: 0.56, green: 0.57, blue: 1.0)
            case "queued": return .orange
            case "error": return .red
            case "stopped": return .gray
            default: return .green
            }
        }
    }

    var chatId: String
    var title: String
    var systemShort: String
    var book: String
}

enum StudioFormat {
    static func duration(_ seconds: TimeInterval) -> String {
        let s = Int(max(0, seconds))
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
    }
}
