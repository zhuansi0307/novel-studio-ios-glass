import SwiftUI

/// 底部玻璃输入栏：快捷命令胶囊 + 输入框 + 发送/停止。
struct Composer: View {
    @Binding var text: String
    let running: Bool
    let queued: Bool
    let sending: Bool
    let discussion: Bool
    let commands: [StudioCommand]
    var systemName = ""
    var canToggleMode = false
    var onToggleMode: () -> Void = {}
    let onSend: () -> Void
    let onStop: () -> Void

    @FocusState private var focused: Bool
    @Namespace private var ns

    private var canSend: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !sending && !queued && !running
    }

    /// 输入「/」开头时匹配的命令（同网页版：只看第一个词，聊剧情模式不弹）。
    private var slashMatches: [StudioCommand] {
        guard text.hasPrefix("/"), !discussion, !text.contains("\n") else { return [] }
        let query = text.dropFirst()
        guard !query.contains(" ") else { return [] }
        let q = query.lowercased()
        return commands.filter { c in
            q.isEmpty || c.label.lowercased().contains(q) || c.text.lowercased().dropFirst().contains(q)
        }
    }

    var body: some View {
        VStack(spacing: 8) {
            if !slashMatches.isEmpty {
                slashMenu
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            if (!commands.isEmpty || canToggleMode) && text.isEmpty && !running {
                ScrollView(.horizontal, showsIndicators: false) {
                    GlassEffectContainer(spacing: 8) {
                        HStack(spacing: 8) {
                            if canToggleMode {
                                Button(action: onToggleMode) {
                                    Label(discussion ? "回到工作" : "聊剧情",
                                          systemImage: discussion ? "hammer" : "bubble.left.and.bubble.right")
                                        .font(.footnote.weight(.semibold))
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 7)
                                }
                                .buttonStyle(.pressable)
                                .glassEffect(.regular.tint(Color.teal.opacity(discussion ? 0.0 : 0.25)), in: Capsule())
                            }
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
                                .buttonStyle(.pressable)
                                .glassEffect(.regular, in: Capsule())
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                }
                .scrollClipDisabled()
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            // 输入框和按钮不放进同一个玻璃容器：靠得近的玻璃会融成一块，点按钮会被输入框的玻璃接走（发不出消息的原因）
            HStack(alignment: .bottom, spacing: 10) {
                TextField(placeholder, text: $text, axis: .vertical)
                    .lineLimit(1...7)
                    .focused($focused)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .glassEffect(fieldGlass, in: RoundedRectangle(cornerRadius: 23, style: .continuous))
                    .accessibilityIdentifier("composerField")
                Group {
                    if running {
                        Button(action: onStop) {
                            Image(systemName: "stop.fill")
                                .font(.system(size: 16, weight: .bold))
                                .symbolEffect(.pulse, options: .repeating)
                                .frame(width: 30, height: 30)
                        }
                        .tint(.red)
                        .accessibilityIdentifier("stopButton")
                        .accessibilityLabel("停止")
                    } else {
                        Button(action: onSend) {
                            Group {
                                if sending {
                                    ProgressView()
                                } else {
                                    Image(systemName: queued ? "hourglass" : "arrow.up")
                                        .font(.system(size: 17, weight: .bold))
                                        .contentTransition(.symbolEffect(.replace))
                                }
                            }
                            .frame(width: 30, height: 30)
                        }
                        .tint(.accentColor)
                        .disabled(!canSend)
                        .accessibilityIdentifier("sendButton")
                        .accessibilityLabel("发送")
                    }
                }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.circle)
                .controlSize(.large)
                .transition(AnyTransition.scale.combined(with: .opacity))
            }
            .padding(.horizontal, 12)
        }
        .padding(.top, 8)
        .padding(.bottom, 8)
        .toolbar {
            // 键盘上方：收起键盘 / 发送（打字时不用先收键盘）
            ToolbarItemGroup(placement: .keyboard) {
                Button {
                    focused = false
                } label: {
                    Image(systemName: "keyboard.chevron.compact.down")
                }
                .accessibilityIdentifier("hideKeyboardButton")
                .accessibilityLabel("收起键盘")
                Spacer()
                if !running {
                    Button(action: onSend) {
                        Label("发送", systemImage: "paperplane.fill")
                    }
                    .disabled(!canSend)
                    .accessibilityIdentifier("keyboardSendButton")
                }
            }
        }
        .animation(.bouncy(duration: 0.4), value: running)
        .sensoryFeedback(.impact(weight: .light), trigger: discussion)
        .animation(.smooth(duration: 0.25), value: text.isEmpty)
        .animation(.smooth(duration: 0.25), value: canSend)
        .animation(.smooth(duration: 0.25), value: slashMatches.map(\.id))
    }

    private var slashMenu: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(systemName.isEmpty ? "命令" : systemName + "命令")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 4)
            ForEach(Array(slashMatches.prefix(8))) { command in
                Button {
                    text = command.text
                    focused = true
                } label: {
                    HStack(spacing: 10) {
                        Text(command.label)
                            .font(.subheadline.weight(.semibold))
                        Spacer(minLength: 8)
                        Text(command.text.trimmingCharacters(in: .whitespaces))
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.pressable)
            }
        }
        .padding(.bottom, 6)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .padding(.horizontal, 12)
    }

    /// 聊剧情模式输入框带一点青色，AI 在跑时带一点主题色。（不用 interactive：可交互的玻璃会抢触摸）
    private var fieldGlass: Glass {
        if running { return Glass.regular.tint(Color.accentColor.opacity(0.10)) }
        if discussion { return Glass.regular.tint(Color.teal.opacity(0.14)) }
        return Glass.regular
    }

    private var placeholder: String {
        if queued { return "任务排队中…" }
        if running { return "AI 正在干活，可以先打草稿" }
        return discussion ? "聊聊剧情，AI 只读不改" : "说点什么，/ 开头是命令"
    }
}
