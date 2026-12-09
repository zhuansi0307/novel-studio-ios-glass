import Foundation

struct APIError: LocalizedError {
    let status: Int
    let message: String

    var errorDescription: String? { message }
    var isUnauthorized: Bool { status == 401 }
}

/// 写作台服务器接口（server.js）。登录得到 nst 令牌后，每个请求手动带 Cookie。
/// GET 请求：同一地址同时只发一个（后来的直接等前一个的结果），成功的回应顺手写进本地缓存。
final class APIClient: @unchecked Sendable {
    var baseURL: URL?
    var token: String?
    let cache = ResponseCache.shared
    private let session: URLSession
    private let lock = NSLock()
    private var inflight: [String: Task<Data, Error>] = [:]

    init() {
        let config = URLSessionConfiguration.default
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        config.httpCookieStorage = nil
        // 缓存由 ResponseCache 自己管；系统 URLCache 不认 no-store，留着只会占空间
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 60
        config.timeoutIntervalForResource = 900
        config.waitsForConnectivity = false
        // 长轮询占一条连接，其余请求并发走别的连接；连接保持复用，省掉跨境 TLS 握手
        config.httpMaximumConnectionsPerHost = 8
        config.httpShouldUsePipelining = false
        config.networkServiceType = .responsiveData
        session = URLSession(configuration: config)
    }

    func makeURL(_ path: String, query: [String: String] = [:]) throws -> URL {
        guard let base = baseURL else { throw APIError(status: 0, message: "还没有设置服务器地址") }
        var s = base.absoluteString
        while s.hasSuffix("/") { s.removeLast() }
        guard var comps = URLComponents(string: s + path) else { throw APIError(status: 0, message: "服务器地址不对") }
        if !query.isEmpty {
            comps.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
            // URLSearchParams 会把 + 当成空格
            comps.percentEncodedQuery = comps.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        }
        guard let url = comps.url else { throw APIError(status: 0, message: "服务器地址不对") }
        return url
    }

    /// 发请求，返回原始字节；非 2xx 抛 APIError。
    func raw(_ method: String, _ path: String, query: [String: String] = [:],
             body: [String: Any]? = nil, timeout: TimeInterval = 45) async throws -> Data {
        var request = URLRequest(url: try makeURL(path, query: query))
        request.httpMethod = method
        request.timeoutInterval = timeout
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token { request.setValue("nst=\(token)", forHTTPHeaderField: "Cookie") }
        if let body {
            request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            let json = (try? JSON.parse(data)) ?? .null
            var message = json["error"].string
            if message == nil, let text = String(data: data, encoding: .utf8), !text.isEmpty, text.count < 300, !text.contains("<") {
                message = text
            }
            throw APIError(status: status, message: message ?? "请求失败（HTTP \(status)）")
        }
        return data
    }

    @discardableResult
    func call(_ method: String, _ path: String, query: [String: String] = [:],
              body: [String: Any]? = nil, timeout: TimeInterval = 45) async throws -> JSON {
        let data = try await raw(method, path, query: query, body: body, timeout: timeout)
        return (try? JSON.parse(data)) ?? .null
    }

    /// GET：合并同时发出的相同请求；给了 cacheKey 就把成功的回应存进缓存。
    func get(_ path: String, query: [String: String] = [:], cacheKey: String? = nil,
             timeout: TimeInterval = 45) async throws -> JSON {
        let key = try makeURL(path, query: query).absoluteString
        let task: Task<Data, Error> = lock.withLock {
            if let existing = inflight[key] { return existing }
            let created = Task<Data, Error> {
                try await self.raw("GET", path, query: query, timeout: timeout)
            }
            inflight[key] = created
            return created
        }
        let data: Data
        do {
            data = try await task.value
        } catch {
            lock.withLock { if inflight[key] == task { inflight[key] = nil } }
            throw error
        }
        lock.withLock { if inflight[key] == task { inflight[key] = nil } }
        if let cacheKey { cache.store(cacheKey, data) }
        return (try? JSON.parse(data)) ?? .null
    }

    /// 返回 nst 令牌。
    func login(password: String) async throws -> String {
        var request = URLRequest(url: try makeURL("/api/login"))
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["password": password])
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw APIError(status: 0, message: "服务器没有回应") }
        guard http.statusCode == 200 else {
            let json = (try? JSON.parse(data)) ?? .null
            throw APIError(status: http.statusCode, message: json["error"].string ?? "登录失败（HTTP \(http.statusCode)）")
        }
        let cookie = http.value(forHTTPHeaderField: "Set-Cookie") ?? ""
        guard let range = cookie.range(of: "nst=[0-9a-f]{64}", options: .regularExpression) else {
            throw APIError(status: 0, message: "登录成功但没有拿到令牌，请检查反向代理是否转发了 Set-Cookie")
        }
        return String(cookie[range].dropFirst(4))
    }
}
