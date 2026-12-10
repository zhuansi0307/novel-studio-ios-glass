import SwiftUI
import UserNotifications

@main
struct NovelStudioApp: App {
    @State private var store = StudioStore()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        UNUserNotificationCenter.current().delegate = NotificationDelegate.shared
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
        }
        .onChange(of: scenePhase) { _, phase in
            store.scenePhaseChanged(phase)
        }
        .backgroundTask(.appRefresh(StudioStore.refreshTaskID)) { [store] in
            await store.backgroundRefresh()
        }
    }
}

struct RootView: View {
    @Environment(StudioStore.self) private var store
    @AppStorage("pref.theme") private var theme = "auto"

    var body: some View {
        ZStack {
            if store.isLoggedIn {
                MainTabView()
                    .transition(.opacity)
            } else {
                LoginView()
                    .transition(.opacity)
            }
        }
        .animation(.smooth, value: store.isLoggedIn)
        .overlay {
            if store.isLoggedIn, let item = store.reveal {
                GalleryRevealView(item: item)
                    .id(item.id)
                    .transition(.opacity)
            }
        }
        .overlay(alignment: .top) { ToastView() }
        .animation(.spring(duration: 0.35), value: store.toast)
        .task {
            NotificationDelegate.shared.onOpen = { id in store.openChat(id) }
            #if DEBUG
            if StudioStore.isDemoLaunch {
                store.loadDemo()
                return
            }
            #endif
            if store.isLoggedIn { store.prepareLaunchGallery() }
            await store.start()
        }
        .onOpenURL { url in store.handle(url: url) }
        .preferredColorScheme(theme == "light" ? .light : theme == "dark" ? .dark : nil)
    }
}

struct MainTabView: View {
    @Environment(StudioStore.self) private var store

    var body: some View {
        @Bindable var store = store
        TabView(selection: $store.selectedTab) {
            Tab("聊天", systemImage: "bubble.left.and.text.bubble.right", value: AppTab.chats) {
                ChatsTab()
            }
            Tab("任务", systemImage: "list.bullet.clipboard", value: AppTab.tasks) {
                TasksTab()
            }
            .badge(store.activeTaskCount)
            Tab("作品", systemImage: "books.vertical", value: AppTab.library) {
                LibraryTab()
            }
            Tab("设置", systemImage: "gearshape", value: AppTab.settings) {
                SettingsView()
            }
            Tab(value: AppTab.search, role: .search) {
                SearchTab()
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .tabBarMinimizeBehavior(.onScrollDown)
        // 只在列表页、并且有 AI 在跑时显示；进了聊天、阅读器等内页就收起，不占地方
        .modifier(RunningAccessoryHost(enabled: !store.runningChats.isEmpty && store.detailScreens == 0))
        .sheet(isPresented: $store.showNewChat) {
            NewChatSheet(preset: store.newChatPreset)
        }
    }
}

/// 标签栏配件的开关。iOS 26.1 起可以按条件收起；26.0 只能常驻，那时没在跑就显示连接状态。
struct RunningAccessoryHost: ViewModifier {
    let enabled: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26.1, *) {
            content.tabViewBottomAccessory(isEnabled: enabled) { RunningAccessory() }
        } else {
            content.tabViewBottomAccessory { RunningAccessory() }
        }
    }
}

/// 标签栏上方的玻璃配件：有 AI 在跑时显示当前步骤和计时，点开进那个聊天。
struct RunningAccessory: View {
    @Environment(StudioStore.self) private var store
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement

    var body: some View {
        let running = store.runningChats
        let inline = placement == .inline
        if let first = running.first {
            Button {
                store.openChat(first.id)
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "sparkles")
                        .foregroundStyle(SystemStyle.color(first.system))
                        .symbolEffect(.breathe, isActive: true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(running.count > 1 ? "\(first.title) 等 \(running.count) 个" : first.title)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        if !inline {
                            Text(store.stepText(for: first.id))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .contentTransition(.opacity)
                                .animation(.smooth, value: store.stepText(for: first.id))
                        }
                    }
                    Spacer(minLength: 4)
                    if let start = store.runStart(for: first.id) {
                        Text(start, style: .timer)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 14)
                .contentShape(Rectangle())
            }
            .buttonStyle(.pressable)
        } else {
            HStack(spacing: 10) {
                ConnectionDot()
                Text(idleLabel)
                    .font(.subheadline)
                    .lineLimit(1)
                    .contentTransition(.opacity)
                Spacer(minLength: 4)
            }
            .padding(.horizontal, 14)
        }
    }

    private var idleLabel: String {
        switch store.connection {
        case .online: return "写作台空闲"
        case .offline: return "离线 · 正在看本机缓存"
        default: return store.connectionLabel
        }
    }
}
