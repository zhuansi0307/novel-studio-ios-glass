import SwiftUI
import UIKit

struct MessageRow: View, Equatable {
    @Environment(StudioStore.self) private var store
    let message: ChatMessage
    /// 最新一条回复下面显示「写进去」大按钮。
    var canApply = false
    /// 任意一条回复都能长按「把这条写进去」。
    var canApplyAny = false
    var onApply: () -> Void = {}
    var onApplyThis: () -> Void = {}

    @State private var showActivity = false
    @State private var copied = false

    /// AI 输出时只有最后一条在变，其余消息直接跳过重绘。
    static func == (a: MessageRow, b: MessageRow) -> Bool {
        a.canApply == b.canApply && a.canApplyAny == b.canApplyAny && a.message == b.message
    }

    var body: some View {
        switch message.role {
        case "user":
            userBubble
        case "assistant":
            assistantBlock
        default:
            systemNote
        }
    }

    // MARK: - 用户

    private var userBubble: some View {
        HStack {
            Spacer(minLength: 44)
            VStack(alignment: .trailing, spacing: 4) {
                Text(message.text)
                    .font(.body)
                    .textSelection(.enabled)
                    .padding(.horizontal, 15)
                    .padding(.vertical, 10)
                    .cardSurface(21, tint: Color.accentColor.opacity(message.pending ? 0.18 : 0.32))
                    .contextMenu {
                        Button("复制", systemImage: "doc.on.doc") { UIPasteboard.general.string = message.text }
                    }
                HStack(spacing: 6) {
                    if message.compact { Text("压缩上下文") }
                    if message.pending {
                        Image(systemName: "paperplane")
                            .symbolEffect(.pulse, options: .repeating)
                        Text("发送中…")
                    } else {
                        Text(message.date, style: .time)
                    }
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - AI

    private var assistantBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            if !message.activity.isEmpty { activityPanel }
            if let phase = WriterPhase.label(message.writerPhase) {
                Label {
                    Text((message.writerName.map { $0 + "：" } ?? "写手：") + phase)
                        .contentTransition(.opacity)
                } icon: {
                    Image(systemName: "pencil.line")
                        .symbolEffect(.wiggle, options: .repeat(.periodic(delay: 1.2)), isActive: message.isRunning)
                }
                .font(.caption.weight(.medium))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .capsuleSurface(tint: Color.orange.opacity(0.25))
                .animation(.smooth, value: phase)
            }
            if !message.text.isEmpty {
                MarkdownView(text: message.text)
                    .equatable()
                if message.isRunning {
                    TypingDots(color: .accentColor)
                        .padding(.leading, 2)
                        .transition(.opacity)
                }
            } else if message.isRunning {
                HStack(spacing: 10) {
                    TypingDots(color: .accentColor)
                    Text(message.activity.isEmpty ? "思考中…" : "干活中…")
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .capsuleSurface()
                .transition(.scale(scale: 0.8, anchor: .leading).combined(with: .opacity))
            }
            if let error = message.error, !error.isEmpty {
                Label {
                    Text(error).font(.footnote).textSelection(.enabled)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill")
                }
                .foregroundStyle(.red)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            footer
            if canApply {
                Button {
                    onApply()
                } label: {
                    Label("写进去", systemImage: "square.and.pencil")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 6)
                }
                .buttonStyle(.glassProminent)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contextMenu {
            Button("复制回复", systemImage: "doc.on.doc") { UIPasteboard.general.string = message.text }
            if canApplyAny && message.status == "done" && !message.compact && !message.text.isEmpty {
                Button("把这条写进去", systemImage: "square.and.pencil") { onApplyThis() }
            }
            if let error = message.error {
                Button("复制错误", systemImage: "exclamationmark.triangle") { UIPasteboard.general.string = error }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 6) {
            Image(systemName: message.discussion ? "bubble.left.and.bubble.right.fill" : "sparkles")
                .foregroundStyle(.tint)
            Text(message.model.isEmpty ? (message.engine == "antigravity" ? "Antigravity" : "AI")
                 : store.displayModel(message.model, engine: message.engine))
                .font(.caption.weight(.semibold))
            if let account = message.account, !account.isEmpty {
                Text("· " + account).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 6)
            if message.isRunning {
                Text(message.date, style: .timer)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            } else if message.status == "stopped" {
                StatusChip(status: "stopped")
            } else if message.status == "error" {
                StatusChip(status: "error")
            }
        }
    }

    private var activityPanel: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(.smooth) { showActivity.toggle() }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: message.isRunning ? "gearshape.2" : "checklist")
                        .symbolEffect(.rotate, isActive: message.isRunning)
                        .contentTransition(.symbolEffect(.replace))
                    Text(message.isRunning ? LiveActivityManager.cleanStep(message.activity.last ?? "") : "过程 · \(message.activity.count) 步")
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.down")
                        .rotationEffect(.degrees(showActivity ? 180 : 0))
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .contentShape(Rectangle())
            }
            .buttonStyle(.pressable)
            if showActivity {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(message.activity.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
                .textSelection(.enabled)
                .transition(.opacity)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .cardSurface(16)
    }

    @ViewBuilder
    private var footer: some View {
        if !message.isRunning, let end = message.finishedDate {
            HStack(spacing: 10) {
                Text(end, style: .time)
                Text("用时 " + StudioFormat.duration(end.timeIntervalSince(message.date)))
                if let cost = message.cost, cost > 0 {
                    Text(String(format: "$%.2f", cost))
                }
                Spacer(minLength: 6)
                if !message.text.isEmpty {
                    Button {
                        UIPasteboard.general.string = message.text
                        withAnimation(.smooth) { copied = true }
                        Task {
                            try? await Task.sleep(for: .seconds(1.6))
                            withAnimation(.smooth) { copied = false }
                        }
                    } label: {
                        Label(copied ? "已复制" : "复制", systemImage: copied ? "checkmark" : "doc.on.doc")
                            .contentTransition(.symbolEffect(.replace))
                            .foregroundStyle(copied ? AnyShapeStyle(.green) : AnyShapeStyle(.secondary))
                    }
                    .buttonStyle(.pressable)
                    .sensoryFeedback(.success, trigger: copied) { _, now in now }
                }
            }
            .font(.caption2)
            .foregroundStyle(.tertiary)
        }
    }

    // MARK: - 系统

    private var systemNote: some View {
        HStack {
            Spacer()
            Text(message.text)
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .capsuleSurface()
            Spacer()
        }
    }
}
