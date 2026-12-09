import SwiftUI

struct LoginView: View {
    @Environment(StudioStore.self) private var store
    @State private var server = ""
    @State private var password = ""
    @State private var busy = false
    @State private var errorText: String? = nil
    @FocusState private var focus: Field?

    private enum Field { case server, password }

    var body: some View {
        ZStack {
            AmbientBackground(vivid: true)
            ScrollView {
                VStack(spacing: 28) {
                    Spacer(minLength: 70)
                    AppGlyph(size: 96)
                        .phaseAnimator([false, true]) { glyph, up in
                            glyph
                                .offset(y: up ? -6 : 4)
                                .rotationEffect(.degrees(up ? 2 : -2))
                        } animation: { _ in .easeInOut(duration: 2.6) }
                    VStack(spacing: 6) {
                        Text("写作台")
                            .font(.largeTitle.bold())
                        Text("原创与二创 · 长篇创作工作室")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    GlassEffectContainer(spacing: 14) {
                        VStack(spacing: 14) {
                            inputRow(icon: "server.rack") {
                                TextField("服务器地址，如 https://studio.example.com", text: $server)
                                    .keyboardType(.URL)
                                    .textContentType(.URL)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .focused($focus, equals: .server)
                                    .submitLabel(.next)
                                    .onSubmit { focus = .password }
                            }
                            inputRow(icon: "key.fill") {
                                SecureField("登录密码（与 AI 管理台相同）", text: $password)
                                    .textContentType(.password)
                                    .focused($focus, equals: .password)
                                    .submitLabel(.go)
                                    .onSubmit(login)
                            }
                            Button(action: login) {
                                HStack(spacing: 8) {
                                    if busy { ProgressView().tint(.white) }
                                    Text(busy ? "正在连接…" : "进入写作台")
                                        .font(.headline)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                            }
                            .buttonStyle(.glassProminent)
                            .disabled(busy || server.trimmingCharacters(in: .whitespaces).isEmpty || password.isEmpty)
                        }
                    }
                    if let errorText {
                        Label(errorText, systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .multilineTextAlignment(.center)
                            .padding(12)
                            .glassEffect(.regular.tint(Color.red.opacity(0.12)), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    Text("令牌保存在本机钥匙串。HTTP 地址也可以直接连接。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(24)
                .frame(maxWidth: 480)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .onAppear {
            if server.isEmpty { server = store.serverText }
        }
    }

    private func inputRow<Content: View>(icon: String, @ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(.secondary)
                .frame(width: 22)
            content()
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 15)
        .glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func login() {
        guard !busy, !password.isEmpty else { return }
        busy = true
        errorText = nil
        Task {
            do {
                try await store.login(server: server, password: password)
            } catch {
                errorText = error.localizedDescription
            }
            busy = false
        }
    }
}
