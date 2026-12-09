import SwiftUI

/// 底部玻璃输入栏：快捷命令胶囊 + 输入框 + 发送/停止。
struct Composer: View {
    @Binding var text: String
    let running: Bool
    let queued: Bool
    let sending: Bool
    let discussion: Bool
    let commands: [StudioCommand]
    let onSend: () -> Void
    let onStop: () -> Void

    @FocusState private var focused: Bool
    @Namespace private var ns

    private var canSend: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !sending && !queued && !running
    }

    var body: some View {
        VStack(spacing: 8) {
            if !commands.isEmpty && text.isEmpty && !running {
                ScrollView(.horizontal, showsIndicators: false) {
                    GlassEffectContainer(spacing: 8) {
                        HStack(spacing: 8) {
                            ForEach(commands) { command in
                                Button {
                                    text = command.text
                                    focused = true
                                } label: {
                                    Text(command.label)
                                        .font(.footnote.weight(.medium))
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 7)
                                }
                                .buttonStyle(.plain)
                                .glassEffect(.regular.interactive(), in: Capsule())
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                }
                .scrollClipDisabled()
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            GlassEffectContainer(spacing: 10) {
                HStack(alignment: .bottom, spacing: 10) {
                    TextField(placeholder, text: $text, axis: .vertical)
                        .lineLimit(1...7)
                        .focused($focused)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .glassEffect(fieldGlass, in: RoundedRectangle(cornerRadius: 23, style: .continuous))
                        .glassEffectID("field", in: ns)
                    if running {
                        Button(action: onStop) {
                            Image(systemName: "stop.fill")
                                .font(.system(size: 17, weight: .bold))
                                .symbolEffect(.pulse, options: .repeating)
                                .frame(width: 46, height: 46)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.white)
                        .glassEffect(Glass.regular.tint(Color.red.opacity(0.85)).interactive(), in: Circle())
                        .glassEffectID("action", in: ns)
                        .accessibilityLabel("停止")
                    } else {
                        Button(action: onSend) {
                            Group {
                                if sending {
                                    ProgressView().tint(.white)
                                } else {
                                    Image(systemName: queued ? "hourglass" : "arrow.up")
                                        .font(.system(size: 18, weight: .bold))
                                        .contentTransition(.symbolEffect(.replace))
                                }
                            }
                            .frame(width: 46, height: 46)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(canSend ? Color.white : Color.secondary)
                        .glassEffect(canSend ? Glass.regular.tint(Color.accentColor).interactive() : Glass.regular, in: Circle())
                        .glassEffectID("action", in: ns)
                        .disabled(!canSend)
                        .accessibilityLabel("发送")
                    }
                }
                .padding(.horizontal, 12)
            }
        }
        .padding(.top, 8)
        .padding(.bottom, 8)
        .animation(.bouncy(duration: 0.4), value: running)
        .animation(.smooth(duration: 0.25), value: text.isEmpty)
        .animation(.smooth(duration: 0.25), value: canSend)
    }

    /// 聊剧情模式输入框带一点青色，AI 在跑时带一点主题色。
    private var fieldGlass: Glass {
        if running { return Glass.regular.tint(Color.accentColor.opacity(0.10)).interactive() }
        if discussion { return Glass.regular.tint(Color.teal.opacity(0.14)).interactive() }
        return Glass.regular.interactive()
    }

    private var placeholder: String {
        if queued { return "任务排队中…" }
        if running { return "AI 正在干活，可以先打草稿" }
        return discussion ? "聊聊剧情，AI 只读不改" : "说点什么，/ 开头是命令"
    }
}
