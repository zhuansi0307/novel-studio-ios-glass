import SwiftUI

/// 两种模式：可编辑（让它改什么就直接改）、只读（聊设定聊剧情，服务器锁住写入）。
enum ChatStyle {
    /// 只读沿用服务器上的旧值 create。
    static let readOnly = "create"
    static let all = ["edit", readOnly]
    static func normalize(_ s: String?) -> String { s == readOnly || s == "optimize" ? readOnly : "edit" }
    static func name(_ s: String) -> String { s == readOnly ? "只读" : "可编辑" }
    static func icon(_ s: String) -> String { s == readOnly ? "book" : "pencil.and.list.clipboard" }
    static func color(_ s: String) -> Color { s == readOnly ? .teal : .accentColor }
    static func tip(_ s: String) -> String { s == readOnly ? "只读：聊设定聊剧情，不动文件" : "可编辑：让它改什么就直接改" }
    static func placeholder(_ s: String) -> String { s == readOnly ? "聊聊设定、剧情、人物" : "要改什么直接说，/ 开头是命令" }
}

/// 底部玻璃输入栏：快捷命令胶囊 + 输入框 + 发送/停止。
struct Composer: View {
    @Binding var text: String
    let running: Bool
    let queued: Bool
    let sending: Bool
    /// 模式：可编辑 / 只读。
    var style = "edit"
    let commands: [StudioCommand]
    var systemName = ""
    var canToggleStyle = false
    var onStyle: (String) -> Void = { _ in }
    let onSend: () -> Void
    let onStop: () -> Void

    @FocusState private var focused: Bool
    @Namespace private var ns

    private var canSend: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !sending && !queued && !running
    }

    /// 输入「/」开头时匹配的命令（只看第一个词；只读模式跑不了命令，不弹）。
    private var slashMatches: [StudioCommand] {
        guard style == "edit", text.hasPrefix("/"), !text.contains("\n") else { return [] }
        let query = text.dropFirst()
        guard !query.contains(" ") else { return [] }
        let q = query.lowercased()
        return commands.filter { c in
            q.isEmpty || c.label.lowercased().contains(q) || c.text.lowercased().dropFirst().contains(q)
        }
    }

    /// 快捷命令都是写章、规划这类要动文件的，只在可编辑模式下出现。
    private var showsCommands: Bool { style == "edit" && !commands.isEmpty && text.isEmpty && !running }

    var body: some View {
        VStack(spacing: 8) {
            if !slashMatches.isEmpty {
                slashMenu
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            if canToggleStyle || showsCommands {
                ScrollView(.horizontal, showsIndicators: false) {
                    GlassEffectContainer(spacing: 8) {
                        HStack(spacing: 8) {
                            if canToggleStyle {
                                styleSwitch
                            }
                            if showsCommands {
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
                // 40 点玻璃圆，和单行输入框等高居中；单独的玻璃（不和输入框融在一起、不可交互），按下缩放，点了立刻有反应
                Group {
                    if running {
                        Button(action: onStop) {
                            Image(systemName: "stop.fill")
                                .font(.system(size: 13, weight: .bold))
                                .symbolEffect(.pulse, options: .repeating)
                                .foregroundStyle(.white)
                                .frame(width: 40, height: 40)
                                .glassEffect(.regular.tint(Color.red.opacity(0.85)), in: Circle())
                                .contentShape(Circle())
                        }
                        .accessibilityIdentifier("stopButton")
                        .accessibilityLabel("停止")
                    } else {
                        Button(action: onSend) {
                            Group {
                                if sending {
                                    ProgressView().tint(.white)
                                } else {
                                    Image(systemName: queued ? "hourglass" : "arrow.up")
                                        .font(.system(size: 16, weight: .bold))
                                        .contentTransition(.symbolEffect(.replace))
                                }
                            }
                            .foregroundStyle(.white)
                            .frame(width: 40, height: 40)
                            .glassEffect(.regular.tint(canSend || sending ? Color.accentColor : Color.gray.opacity(0.25)), in: Circle())
                            .contentShape(Circle())
                        }
                        .disabled(!canSend)
                        .accessibilityIdentifier("sendButton")
                        .accessibilityLabel("发送")
                    }
                }
                .buttonStyle(.pressable)
                .padding(.bottom, 3)
                .transition(AnyTransition.scale.combined(with: .opacity))
            }
            .padding(.horizontal, 12)
        }
        .padding(.top, 8)
        .padding(.bottom, 8)
        .animation(.bouncy(duration: 0.4), value: running)
        .sensoryFeedback(.impact(weight: .light), trigger: style)
        .animation(.smooth(duration: 0.25), value: text.isEmpty)
        .animation(.smooth(duration: 0.25), value: canSend)
        .animation(.smooth(duration: 0.25), value: slashMatches.map(\.id))
    }

    /// 可编辑 / 只读 两段式开关：选中的那段带颜色。
    private var styleSwitch: some View {
        HStack(spacing: 2) {
            ForEach(ChatStyle.all, id: \.self) { key in
                let item = (key, ChatStyle.name(key), ChatStyle.icon(key))
                Button {
                    if style != item.0 { onStyle(item.0) }
                } label: {
                    Label(item.1, systemImage: item.2)
                        .font(.footnote.weight(style == item.0 ? .bold : .medium))
                        .foregroundStyle(style == item.0 ? Color.white : Color.primary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background {
                            if style == item.0 {
                                Capsule().fill(ChatStyle.color(item.0).gradient)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.pressable)
                .accessibilityIdentifier("style-" + item.0)
                .accessibilityAddTraits(style == item.0 ? .isSelected : [])
            }
        }
        .padding(3)
        .glassEffect(.regular, in: Capsule())
        .animation(.snappy(duration: 0.25), value: style)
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

    /// 只读模式输入框带一点对应的颜色，AI 在跑时带一点主题色。（不用 interactive：可交互的玻璃会抢触摸）
    private var fieldGlass: Glass {
        if running { return Glass.regular.tint(Color.accentColor.opacity(0.10)) }
        if style != "edit" { return Glass.regular.tint(ChatStyle.color(style).opacity(0.12)) }
        return Glass.regular
    }

    private var placeholder: String {
        if queued { return "任务排队中…" }
        if running { return "AI 正在干活，可以先打草稿" }
        return ChatStyle.placeholder(style)
    }
}
