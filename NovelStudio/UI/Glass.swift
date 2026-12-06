import SwiftUI

enum SystemStyle {
    static func color(_ system: String) -> Color {
        system == "ohstory" ? Color(red: 0.94, green: 0.46, blue: 0.34) : Color(red: 0.36, green: 0.37, blue: 0.88)
    }

    static func gradient(_ system: String, discussion: Bool = false) -> LinearGradient {
        if discussion {
            return LinearGradient(colors: [Color(red: 0.13, green: 0.65, blue: 0.66), Color(red: 0.25, green: 0.48, blue: 0.85)],
                                  startPoint: .topLeading, endPoint: .bottomTrailing)
        }
        if system == "ohstory" {
            return LinearGradient(colors: [Color(red: 0.98, green: 0.58, blue: 0.36), Color(red: 0.88, green: 0.32, blue: 0.48)],
                                  startPoint: .topLeading, endPoint: .bottomTrailing)
        }
        return LinearGradient(colors: [Color(red: 0.42, green: 0.40, blue: 0.95), Color(red: 0.20, green: 0.55, blue: 0.86)],
                              startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

/// 柔和的流动背景，让液态玻璃有东西可折射。
struct AmbientBackground: View {
    var vivid = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        MeshGradient(
            width: 3, height: 3,
            points: [
                SIMD2<Float>(0, 0), SIMD2<Float>(0.5, 0), SIMD2<Float>(1, 0),
                SIMD2<Float>(0, 0.5), SIMD2<Float>(0.62, 0.42), SIMD2<Float>(1, 0.5),
                SIMD2<Float>(0, 1), SIMD2<Float>(0.5, 1), SIMD2<Float>(1, 1),
            ],
            colors: scheme == .dark ? darkColors : lightColors
        )
        .ignoresSafeArea()
    }

    private var lightColors: [Color] {
        let k = vivid ? 1.0 : 0.55
        return [
            Color(red: 0.93, green: 0.93, blue: 1.0), mix(0.80, 0.84, 1.0, k), Color(red: 0.97, green: 0.94, blue: 0.99),
            mix(0.98, 0.86, 0.80, k), Color(red: 0.97, green: 0.97, blue: 0.99), mix(0.78, 0.92, 0.95, k),
            Color(red: 0.96, green: 0.95, blue: 0.99), mix(0.86, 0.82, 0.98, k), Color(red: 0.92, green: 0.96, blue: 0.98),
        ]
    }

    private var darkColors: [Color] {
        let k = vivid ? 1.0 : 0.6
        return [
            Color(red: 0.05, green: 0.05, blue: 0.10), dmix(0.16, 0.14, 0.36, k), Color(red: 0.06, green: 0.06, blue: 0.12),
            dmix(0.30, 0.12, 0.20, k), Color(red: 0.07, green: 0.07, blue: 0.13), dmix(0.06, 0.22, 0.28, k),
            Color(red: 0.04, green: 0.04, blue: 0.09), dmix(0.14, 0.10, 0.30, k), Color(red: 0.05, green: 0.08, blue: 0.12),
        ]
    }

    private func mix(_ r: Double, _ g: Double, _ b: Double, _ k: Double) -> Color {
        Color(red: 0.97 - (0.97 - r) * k, green: 0.97 - (0.97 - g) * k, blue: 0.99 - (0.99 - b) * k)
    }

    private func dmix(_ r: Double, _ g: Double, _ b: Double, _ k: Double) -> Color {
        Color(red: 0.06 + (r - 0.06) * k, green: 0.06 + (g - 0.06) * k, blue: 0.11 + (b - 0.11) * k)
    }
}

/// 玻璃卡片。
struct GlassCard<Content: View>: View {
    var cornerRadius: CGFloat = 24
    var tint: Color?
    var interactive = true
    var padding: CGFloat = 14
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassEffect(glass, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }

    private var glass: Glass {
        var g = Glass.regular
        if let tint { g = g.tint(tint) }
        if interactive { g = g.interactive() }
        return g
    }
}

struct FilterOption: Identifiable, Hashable {
    let id: String
    let label: String
}

/// 原创 / 二创 / 全部：玻璃胶囊，选中态在胶囊之间流动。
struct SystemFilterBar: View {
    @Binding var selection: String
    let systems: [StudioSystem]
    var includeAll = true
    @Namespace private var ns

    private var options: [FilterOption] {
        (includeAll ? [FilterOption(id: "", label: "全部")] : []) + systems.map { FilterOption(id: $0.id, label: $0.short) }
    }

    var body: some View {
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 8) {
                ForEach(options) { option in
                    let on = selection == option.id
                    Button {
                        withAnimation(.smooth(duration: 0.35)) { selection = option.id }
                    } label: {
                        Text(option.label)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(on ? Color.white : Color.primary)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 9)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(on ? Glass.regular.tint(Color.accentColor).interactive() : Glass.regular.interactive(), in: Capsule())
                    .glassEffectID(option.id, in: ns)
                }
                Spacer(minLength: 0)
            }
        }
    }
}

/// 作品 / 聊天的系统徽标。
struct SystemBadge: View {
    let system: String
    let short: String
    var discussion = false
    var size: CGFloat = 40

    var body: some View {
        Text(discussion ? "聊" : String(short.prefix(1)))
            .font(.system(size: size * 0.42, weight: .bold, design: .serif))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(SystemStyle.gradient(system, discussion: discussion),
                        in: RoundedRectangle(cornerRadius: size * 0.32, style: .continuous))
    }
}

struct AppGlyph: View {
    var size: CGFloat = 88

    var body: some View {
        Text("文")
            .font(.system(size: size * 0.5, weight: .bold, design: .serif))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(SystemStyle.gradient("webnovel"), in: RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
            .glassEffect(.clear, in: RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
            .shadow(color: Color.indigo.opacity(0.35), radius: 24, y: 12)
    }
}

/// 小号玻璃胶囊标签。
struct GlassChip: View {
    let text: String
    var icon: String?
    var tint: Color?

    var body: some View {
        Group {
            if let icon {
                Label(text, systemImage: icon)
            } else {
                Text(text)
            }
        }
        .font(.caption.weight(.medium))
        .lineLimit(1)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .glassEffect(tint.map { Glass.regular.tint($0.opacity(0.35)) } ?? Glass.regular, in: Capsule())
    }
}

struct StatusChip: View {
    let status: String

    var body: some View {
        Text(label)
            .font(.caption2.weight(.bold))
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(color.opacity(0.15), in: Capsule())
    }

    private var label: String {
        switch status {
        case "running": return "运行中"
        case "queued": return "排队中"
        case "starting": return "启动中"
        case "error": return "出错"
        case "stopped": return "已停止"
        case "cancelled": return "已取消"
        default: return "完成"
        }
    }

    private var color: Color {
        switch status {
        case "running", "starting": return .accentColor
        case "queued": return .orange
        case "error": return .red
        case "stopped", "cancelled": return .gray
        default: return .green
        }
    }
}

struct ConnectionDot: View {
    @Environment(StudioStore.self) private var store

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 8, height: 8)
            .accessibilityLabel(store.connectionLabel)
    }

    private var color: Color {
        switch store.connection {
        case .online: return .green
        case .connecting, .idle: return .orange
        case .offline: return .red
        }
    }
}

struct ToastView: View {
    @Environment(StudioStore.self) private var store

    var body: some View {
        if let text = store.toast {
            Text(text)
                .font(.subheadline)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 18)
                .padding(.vertical, 11)
                .glassEffect(.regular, in: Capsule())
                .padding(.horizontal, 24)
                .padding(.top, 6)
                .transition(.move(edge: .top).combined(with: .opacity))
                .onTapGesture { store.toast = nil }
                .task(id: text) {
                    try? await Task.sleep(for: .seconds(3.2))
                    if store.toast == text { withAnimation { store.toast = nil } }
                }
        }
    }
}
