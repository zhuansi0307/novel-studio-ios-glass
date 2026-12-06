import Foundation
import Security

/// 服务器地址存 UserDefaults，登录令牌（nst cookie）存钥匙串。
enum StudioCredentials {
    private static let serverKey = "studio.server"
    private static let service = "com.norval.novelstudio"
    private static let tokenAccount = "nst-token"

    static var serverString: String? { UserDefaults.standard.string(forKey: serverKey) }
    static var server: URL? { serverString.flatMap { URL(string: $0) } }
    static var token: String? { readToken() }

    static func save(server: String, token: String) {
        UserDefaults.standard.set(server, forKey: serverKey)
        writeToken(token)
    }

    static func clearToken() {
        SecItemDelete(baseQuery() as CFDictionary)
    }

    private static func baseQuery() -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: tokenAccount,
        ]
    }

    private static func readToken() -> String? {
        var query = baseQuery()
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess,
              let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func writeToken(_ token: String) {
        SecItemDelete(baseQuery() as CFDictionary)
        var query = baseQuery()
        query[kSecValueData as String] = Data(token.utf8)
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(query as CFDictionary, nil)
    }
}

/// 灵动岛按钮用的极简接口（在 App 进程里执行）。
enum QuickStudioAPI {
    static func stop(chatId: String) async throws {
        guard !chatId.isEmpty, chatId.allSatisfy(\.isHexDigit),
              var base = StudioCredentials.serverString,
              let token = StudioCredentials.token else { return }
        while base.hasSuffix("/") { base.removeLast() }
        guard let url = URL(string: base + "/api/chats/\(chatId)/stop") else { return }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.setValue("nst=\(token)", forHTTPHeaderField: "Cookie")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data("{}".utf8)
        _ = try await URLSession.shared.data(for: request)
    }
}
