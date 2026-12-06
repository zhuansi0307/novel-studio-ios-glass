import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

@main
struct StudioWidgetBundle: WidgetBundle {
    var body: some Widget {
        StudioLiveActivity()
    }
}

struct StudioLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: StudioActivityAttributes.self) { context in
            LockScreenActivityView(context: context)
                .activitySystemActionForegroundColor(context.state.tint)
        } dynamicIsland: { context in
            let state = context.state
            let attrs = context.attributes
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 8) {
                        IslandGlyph(state: state, size: 36)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(attrs.systemShort)
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(state.tint)
                            Text(state.statusLabel)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.leading, 2)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    ElapsedText(state: state)
                        .font(.title3.monospacedDigit().weight(.semibold))
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 96, alignment: .trailing)
                        .padding(.trailing, 2)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(attrs.title)
                        .font(.headline)
                        .lineLimit(1)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(state.step)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        HStack(spacing: 10) {
                            if !state.phase.isEmpty {
                                Label(state.phase, systemImage: "pencil.line")
                                    .lineLimit(1)
                            } else if !attrs.book.isEmpty {
                                Label(attrs.book, systemImage: "book.closed")
                                    .lineLimit(1)
                            }
                            if state.steps > 0 {
                                Text("\(state.steps) 步")
                            }
                            Spacer(minLength: 4)
                            if state.isActive {
                                Button(intent: StopRunIntent(chatId: attrs.chatId)) {
                                    Label("停止", systemImage: "stop.fill")
                                        .font(.caption.weight(.bold))
                                }
                                .tint(.red)
                            }
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 4)
                }
            } compactLeading: {
                Image(systemName: state.symbol)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(state.tint)
            } compactTrailing: {
                ElapsedText(state: state)
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(state.tint)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 46)
            } minimal: {
                Image(systemName: state.symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(state.tint)
            }
            .widgetURL(URL(string: "novelstudio://chat/\(attrs.chatId)"))
            .keylineTint(state.tint)
        }
    }
}

struct ElapsedText: View {
    let state: StudioActivityAttributes.ContentState

    var body: some View {
        if let end = state.endedAt {
            Text(StudioFormat.duration(end.timeIntervalSince(state.startedAt)))
        } else {
            Text(state.startedAt, style: .timer)
        }
    }
}

struct IslandGlyph: View {
    let state: StudioActivityAttributes.ContentState
    var size: CGFloat = 36

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
                .fill(LinearGradient(colors: [Color(red: 0.42, green: 0.40, blue: 0.95), Color(red: 0.20, green: 0.55, blue: 0.86)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
            Text("文")
                .font(.system(size: size * 0.5, weight: .bold, design: .serif))
                .foregroundStyle(.white)
        }
        .frame(width: size, height: size)
        .overlay(alignment: .bottomTrailing) {
            Image(systemName: state.symbol)
                .font(.system(size: size * 0.32, weight: .bold))
                .foregroundStyle(.white, state.tint)
                .background(Circle().fill(Color.black).padding(-2))
                .offset(x: 4, y: 4)
        }
    }
}

struct LockScreenActivityView: View {
    let context: ActivityViewContext<StudioActivityAttributes>

    var body: some View {
        let state = context.state
        let attrs = context.attributes
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                IslandGlyph(state: state, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(attrs.title)
                        .font(.headline)
                        .lineLimit(1)
                    Text([attrs.systemShort, attrs.book].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 6)
                VStack(alignment: .trailing, spacing: 2) {
                    ElapsedText(state: state)
                        .font(.title3.monospacedDigit().weight(.bold))
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 110, alignment: .trailing)
                    Text(state.statusLabel)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(state.tint)
                }
            }
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: state.symbol)
                    .foregroundStyle(state.tint)
                Text(state.step)
                    .font(.subheadline)
                    .lineLimit(2)
            }
            HStack(spacing: 10) {
                if !state.phase.isEmpty {
                    Label(state.phase, systemImage: "pencil.line")
                }
                if state.steps > 0 {
                    Text("已执行 \(state.steps) 步")
                }
                Spacer(minLength: 4)
                if context.isStale && state.isActive {
                    Text("打开写作台查看最新进度")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(16)
    }
}
