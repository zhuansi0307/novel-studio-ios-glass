import CryptoKit
import Foundation

/// 本地缓存：接口回应存到 Library/Application Support/StudioCache（不进 iCloud 备份）。
/// 打开页面先摆出缓存，后台再向服务器要新的；跨境网络一个来回几百毫秒，有了缓存，列表、聊天记录、章节都是秒开，断网也能看。
/// 不设大小上限，只在手动「清除缓存」或退出登录时删除。放在 Application Support 而不是 Caches：系统空间紧张时不会被 iOS 偷偷清掉。
final class ResponseCache: @unchecked Sendable {
    static let shared = ResponseCache()

    let directory: URL
    private let memory = NSCache<NSString, NSData>()
    private let io = DispatchQueue(label: "com.norval.novelstudio.cache", qos: .utility)
    private let lock = NSLock()
    private var scope = "default"

    init() {
        let fm = FileManager.default
        let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        directory = support.appendingPathComponent("StudioCache", isDirectory: true)
        // 1.1 早期版本放在 Caches 里：搬过来，已经缓存的内容不丢
        let old = fm.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("StudioCache", isDirectory: true)
        if !fm.fileExists(atPath: directory.path), fm.fileExists(atPath: old.path) {
            try? fm.createDirectory(at: support, withIntermediateDirectories: true)
            try? fm.moveItem(at: old, to: directory)
        }
        try? fm.createDirectory(at: directory, withIntermediateDirectories: true)
        var dir = directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? dir.setResourceValues(values)
        // 内存里多留一些，系统内存紧张时 NSCache 会自己让出
        memory.totalCostLimit = 160 * 1024 * 1024
    }

    /// 每个服务器一套缓存，换服务器不会串内容。
    func setScope(_ server: String?) {
        let s = (server ?? "").lowercased()
        lock.withLock { scope = s.isEmpty ? "default" : s }
        memory.removeAllObjects()
    }

    private func fullKey(_ key: String) -> String {
        lock.withLock { scope } + "|" + key
    }

    private func fileURL(_ full: String) -> URL {
        let digest = SHA256.hash(data: Data(full.utf8))
        return directory.appendingPathComponent(digest.map { String(format: "%02x", $0) }.joined())
    }

    func data(_ key: String) -> Data? {
        let full = fullKey(key)
        if let hit = memory.object(forKey: full as NSString) { return hit as Data }
        guard let data = try? Data(contentsOf: fileURL(full)), !data.isEmpty else { return nil }
        memory.setObject(data as NSData, forKey: full as NSString, cost: data.count)
        return data
    }

    func json(_ key: String) -> JSON? {
        guard let data = data(key) else { return nil }
        return try? JSON.parse(data)
    }

    func store(_ key: String, _ data: Data) {
        guard !data.isEmpty else { return }
        let full = fullKey(key)
        memory.setObject(data as NSData, forKey: full as NSString, cost: data.count)
        let url = fileURL(full)
        io.async { try? data.write(to: url, options: .atomic) }
    }

    func store(_ key: String, json: JSON) {
        if let data = json.data() { store(key, data) }
    }

    func remove(_ key: String) {
        let full = fullKey(key)
        memory.removeObject(forKey: full as NSString)
        let url = fileURL(full)
        io.async { try? FileManager.default.removeItem(at: url) }
    }

    func contains(_ key: String) -> Bool {
        let full = fullKey(key)
        if memory.object(forKey: full as NSString) != nil { return true }
        return FileManager.default.fileExists(atPath: fileURL(full).path)
    }

    /// 缓存写入时间（文件修改时间）。
    func updatedAt(_ key: String) -> Date? {
        let url = fileURL(fullKey(key))
        return (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
    }

    func clearAll() async {
        memory.removeAllObjects()
        let dir = directory
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            io.async {
                let fm = FileManager.default
                for url in (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [] {
                    try? fm.removeItem(at: url)
                }
                cont.resume()
            }
        }
    }

    func diskUsage() async -> Int {
        let dir = directory
        return await withCheckedContinuation { (cont: CheckedContinuation<Int, Never>) in
            io.async {
                let files = Self.files(in: dir)
                cont.resume(returning: files.reduce(0) { $0 + $1.size })
            }
        }
    }

    private static func files(in dir: URL) -> [(url: URL, size: Int, date: Date)] {
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey]
        let urls = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: keys)) ?? []
        return urls.map { url in
            let v = try? url.resourceValues(forKeys: Set(keys))
            return (url, v?.fileSize ?? 0, v?.contentModificationDate ?? .distantPast)
        }
    }
}

/// 缓存键。
enum CacheKey {
    static let bootstrap = "bootstrap"
    static func chat(_ id: String) -> String { "chat/" + id }
    static func books(_ system: String) -> String { "books/" + system }
    static func chapters(_ system: String, _ book: String) -> String { "chapters/\(system)/\(book)" }
    static func files(_ system: String, _ path: String, all: Bool) -> String { "files/\(system)/\(all ? 1 : 0)/\(path)" }
    static func file(_ system: String, _ path: String) -> String { "file/\(system)/\(path)" }
    static func tasks(_ system: String?) -> String { "tasks/" + (system ?? "") }
}
