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

/// 柔和的流动背景，让液态玻璃有东西可折射。网格中间的控制点缓慢漂移（24 帧，设置里可关；系统「减弱动态效果」时静止）。
struct AmbientBackground: View {
    var vivid = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("pref.liveBackground") private var live = true
    @AppStorage("pref.backdrop") private var backdrop = "color"
    @Environment(StudioStore.self) private var store

    var body: some View {
        let animate = live && !reduceMotion
        ZStack {
            if backdrop == "ink" {
                InkBackground(animate: animate)
                    .transition(.opacity)
            } else if !vivid, let image = store.backgroundImage {
                GalleryBackground(sharp: store.backgroundSharp, soft: store.backgroundSoft, blurred: image,
                                  revealAt: store.backgroundRevealAt, animate: animate)
                    .id(store.backgroundId)
                    .transition(.opacity)
            } else {
                mesh(animate)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.9), value: store.backgroundId)
        .animation(.easeInOut(duration: 0.9), value: backdrop)
        .ignoresSafeArea()
    }

    private func mesh(_ animate: Bool) -> some View {
        TimelineView(.animation(minimumInterval: nil, paused: !animate)) { context in
            MeshGradient(
                width: 3, height: 3,
                points: Self.points(animate ? context.date.timeIntervalSinceReferenceDate : 0),
                colors: scheme == .dark ? darkColors : lightColors
            )
        }
        .ignoresSafeArea()
    }

    private static func points(_ t: Double) -> [SIMD2<Float>] {
        let a = Float(sin(t * 0.31))
        let b = Float(cos(t * 0.23))
        let c = Float(sin(t * 0.19 + 1.7))
        let d = Float(cos(t * 0.27 + 0.6))
        let top = SIMD2<Float>(0.5 + 0.14 * a, 0)
        let left = SIMD2<Float>(0, 0.5 + 0.12 * b)
        let center = SIMD2<Float>(0.6 + 0.13 * c, 0.42 + 0.12 * d)
        let right = SIMD2<Float>(1, 0.5 + 0.12 * c)
        let bottom = SIMD2<Float>(0.5 + 0.14 * d, 1)
        return [
            SIMD2<Float>(0, 0), top, SIMD2<Float>(1, 0),
            left, center, right,
            SIMD2<Float>(0, 1), bottom, SIMD2<Float>(1, 1),
        ]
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

/// 黑白墨水：墨在水里慢慢晕开（Ink.metal）。浅色是白纸黑墨，深色是黑底白墨。流得很慢，30 帧就顺，省电。
struct InkBackground: View {
    var animate: Bool
    @Environment(\.colorScheme) private var scheme
    private static let start = Date()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !animate)) { context in
            let t = 100 + (animate ? context.date.timeIntervalSince(Self.start) : 0)
            GeometryReader { geo in
                Rectangle()
                    .fill(scheme == .dark ? Color.black : Color.white)
                    .colorEffect(ShaderLibrary.inkWash(.float2(geo.size), .float(t), .float(scheme == .dark ? 1 : 0)))
            }
        }
        .ignoresSafeArea()
    }
}

/// 玻璃卡片。
struct GlassCard<Content: View>: View {
    var cornerRadius: CGFloat = 24
    var tint: Color?
    var interactive = false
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
                        withAnimation(.bouncy(duration: 0.4)) { selection = option.id }
                    } label: {
                        Text(option.label)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(on ? Color.white : Color.primary)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 9)
                    }
                    .buttonStyle(.pressable)
                    .glassEffect(on ? Glass.regular.tint(Color.accentColor) : Glass.regular, in: Capsule())
                    .glassEffectID(option.id, in: ns)
                }
                Spacer(minLength: 0)
            }
        }
        .sensoryFeedback(.selection, trigger: selection)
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
        .capsuleSurface(tint: tint?.opacity(0.35))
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
            Label {
                Text(text)
            } icon: {
                Image(systemName: Self.icon(for: text))
                    .symbolEffect(.bounce, value: text)
            }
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

    private static func icon(for text: String) -> String {
        let bad = ["失败", "错", "不对", "不行", "连不上", "过期", "没有"]
        if bad.contains(where: { text.contains($0) }) { return "exclamationmark.circle" }
        if text.contains("队列") || text.contains("排") { return "hourglass" }
        return "checkmark.circle"
    }
}

// MARK: - 1.1 新增：动效组件

/// AI 正在输出：三个跳动的点。
struct TypingDots: View {
    var color: Color = .secondary

    var body: some View {
        TimelineView(.animation) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(spacing: 5) {
                ForEach(0..<3, id: \.self) { i in
                    let wave = max(0, sin(t * 5.2 - Double(i) * 0.85))
                    Circle()
                        .fill(color)
                        .frame(width: 7, height: 7)
                        .scaleEffect(0.75 + 0.35 * wave)
                        .opacity(0.4 + 0.6 * wave)
                        .offset(y: -3.5 * wave)
                }
            }
        }
        .accessibilityLabel("正在输出")
    }
}

/// 导航栏里的同步状态：转圈 = 正在向服务器要新内容；云朵 = 离线看缓存。
struct SyncBadge: View {
    @Environment(StudioStore.self) private var store
    var busy = false

    var body: some View {
        Group {
            if case .offline = store.connection {
                Image(systemName: "icloud.slash")
                    .foregroundStyle(.orange)
                    .symbolEffect(.pulse, options: .repeating)
            } else if busy || store.connection == .connecting {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .foregroundStyle(.secondary)
                    .symbolEffect(.rotate, isActive: true)
            } else {
                ConnectionDot()
            }
        }
        .transition(.blurReplace)
        .animation(.smooth, value: busy)
        .animation(.smooth, value: store.connection)
    }
}

/// 显示缓存时的玻璃提示条。
struct CacheBanner: View {
    @Environment(StudioStore.self) private var store

    var body: some View {
        if store.showingCache {
            HStack(spacing: 8) {
                if case .offline = store.connection {
                    Image(systemName: "icloud.slash")
                    Text("离线，显示的是本机缓存")
                } else {
                    ProgressView().controlSize(.mini)
                    Text("正在同步，先显示上次的内容")
                }
                if let last = store.lastSync {
                    Text("· \(last, format: .relative(presentation: .named))")
                }
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .glassEffect(.regular.tint(Color.orange.opacity(0.12)), in: Capsule())
            .frame(maxWidth: .infinity)
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }
}

extension View {
    /// 卡片滚到屏幕边缘时轻微缩小变淡，滚回来复原。
    /// 卡片滚到屏幕边缘时轻微缩小变淡，滚回来复原（跟随屏幕刷新率）。
    func cardScrollEffect() -> some View {
        scrollTransition(.interactive, axis: .vertical) { content, phase in
            content
                .scaleEffect(phase.isIdentity ? 1 : 0.93, anchor: phase.value < 0 ? .bottom : .top)
                .opacity(phase.isIdentity ? 1 : 0.65)
        }
    }
}

extension AnyTransition {
    /// 新消息冒出来：从下方轻轻弹起。
    static var bubble: AnyTransition {
        .asymmetric(
            insertion: .scale(scale: 0.94, anchor: .bottom).combined(with: .opacity).combined(with: .offset(y: 16)),
            removal: .opacity
        )
    }
}

/// 流光描边：运行中的卡片边缘有一道光在转。
struct RunningGlow: ViewModifier {
    var active: Bool
    var cornerRadius: CGFloat = 24
    var color: Color = .accentColor
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.overlay {
            if active {
                TimelineView(.animation(minimumInterval: nil, paused: reduceMotion)) { context in
                    let angle = Angle.degrees(context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3) * 120)
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(
                            AngularGradient(colors: [color.opacity(0), color.opacity(0.9), color.opacity(0)], center: .center, angle: angle),
                            lineWidth: 1.6
                        )
                }
                .allowsHitTesting(false)
                .transition(.opacity)
            }
        }
    }
}

extension View {
    func runningGlow(_ active: Bool, cornerRadius: CGFloat = 24, color: Color = .accentColor) -> some View {
        modifier(RunningGlow(active: active, cornerRadius: cornerRadius, color: color))
    }
}

/// 导航缩放过渡：从卡片放大成详情页，返回时缩回卡片。
struct ZoomDestination: ViewModifier {
    let id: String?
    let namespace: Namespace.ID?

    @ViewBuilder
    func body(content: Content) -> some View {
        if let id, let namespace {
            content.navigationTransition(.zoom(sourceID: id, in: namespace))
        } else {
            content
        }
    }
}

/// 进度环（离线下载整本书用）。
struct ProgressRing: View {
    var progress: Double
    var lineWidth: CGFloat = 3

    var body: some View {
        ZStack {
            Circle().stroke(Color.primary.opacity(0.12), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0.02, min(1, progress)))
                .stroke(Color.accentColor, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .animation(.smooth, value: progress)
    }
}

/// 内页：隐藏标签栏，同时通知收起标签栏配件（不在聊天框下面占地方）。
struct DetailScreen: ViewModifier {
    @Environment(StudioStore.self) private var store

    func body(content: Content) -> some View {
        content
            .toolbar(.hidden, for: .tabBar)
            .onAppear { store.detailScreens += 1 }
            .onDisappear { store.detailScreens = max(0, store.detailScreens - 1) }
    }
}

extension View {
    func detailScreen() -> some View { modifier(DetailScreen()) }
}

/// 按下立刻有反应：轻微缩小、变淡，松手弹回。替代会抢触摸、反应慢的「可交互玻璃」。
struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .opacity(configuration.isPressed ? 0.82 : 1)
            .animation(.snappy(duration: 0.14), value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == PressableStyle {
    static var pressable: PressableStyle { PressableStyle() }
}

/// 卡片、气泡、标签的液态玻璃底（不可交互：可交互的玻璃会抢按钮的触摸）。
struct CardSurface<S: InsettableShape>: ViewModifier {
    let shape: S
    var tint: Color? = nil

    func body(content: Content) -> some View {
        content.glassEffect(tint.map { Glass.regular.tint($0) } ?? Glass.regular, in: shape)
    }
}

extension View {
    func cardSurface(_ radius: CGFloat, tint: Color? = nil) -> some View {
        modifier(CardSurface(shape: RoundedRectangle(cornerRadius: radius, style: .continuous), tint: tint))
    }

    func capsuleSurface(tint: Color? = nil) -> some View {
        modifier(CardSurface(shape: Capsule(), tint: tint))
    }

    func circleSurface(tint: Color? = nil) -> some View {
        modifier(CardSurface(shape: Circle(), tint: tint))
    }
}

extension View {
    /// 页面背景：挂在导航容器上，铺满整屏（包括标签栏、输入框后面），不会被 safeAreaInset 截断露出白底
    func ambientBackground() -> some View {
        containerBackground(for: .navigation) { AmbientBackground() }
    }

    /// 列表 / 表单的行背景换成半透明磨砂玻璃，透出背后的插画
    func glassRows() -> some View {
        listRowBackground(GlassRowBackground())
    }
}

struct GlassRowBackground: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        Rectangle()
            .fill(.ultraThinMaterial)
            .overlay(Color.white.opacity(scheme == .dark ? 0.03 : 0.12))
    }
}
