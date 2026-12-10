import CoreImage
import SwiftUI
import UIKit

/// 服务器图库里的一张插画（Gemini 网页按人物设定画的）。
struct GalleryItem: Identifiable, Hashable {
    let id: String
    let character: String
    let scene: String
    let book: String
    let created: Double
    var seen: Bool
    var favorite: Bool

    init(json j: JSON) {
        id = j["id"].str
        character = j["character"].str
        scene = j["scene"].str
        book = j["book"].str
        created = j["created"].double ?? 0
        seen = j["seen"].bool
        favorite = j["favorite"].bool
    }

    var title: String { character.isEmpty ? "插画" : character }
    var bookName: String { book.split(separator: "/").last.map(String.init) ?? book }
}

/// 图库：图片存在本机 Application Support/StudioGallery，同一张只下一次。
/// 规则：服务器始终备着一张没看过的新图；启动时如果本机已经下好，就先清晰展示，再模糊成背景；看过就告诉服务器画下一张。
extension StudioStore {
    nonisolated static var galleryDirectory: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("StudioGallery", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    nonisolated static func galleryFile(_ id: String) -> URL {
        galleryDirectory.appendingPathComponent(id + ".jpg")
    }

    func hasLocalImage(_ id: String) -> Bool {
        FileManager.default.fileExists(atPath: Self.galleryFile(id).path)
    }

    var pinnedBackground: String {
        get { UserDefaults.standard.string(forKey: "bg.pinned") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "bg.pinned") }
    }

    var galleryRevealEnabled: Bool {
        UserDefaults.standard.object(forKey: "gallery.reveal") as? Bool ?? true
    }

    /// 启动时（不等网络）：本机已有、还没看过的新图 → 先展示它；背景用固定的或上次看过的那张。
    func prepareLaunchGallery() {
        if gallery.isEmpty, let j = cache.json("gallery") {
            gallery = j["items"].array.map(GalleryItem.init(json:))
        }
        if galleryRevealEnabled, reveal == nil,
           let next = gallery.first(where: { !$0.seen && $0.id != lastRevealed && hasLocalImage($0.id) }) {
            reveal = next
        }
        Task { await loadBackground() }
    }

    func refreshGallery() async {
        guard !demoMode, isLoggedIn else { return }
        guard let j = try? await api.get("/api/gallery", cacheKey: "gallery") else { return }
        gallery = j["items"].array.map(GalleryItem.init(json:))
        galleryGenerating = !j["generating"].isNull
        galleryError = j["error"].str
        // 下一张没看过的新图提前下到本机，下次启动直接展示
        if let next = gallery.first(where: { !$0.seen }), !hasLocalImage(next.id) {
            _ = try? await galleryImage(next.id)
        }
    }

    /// 取原图（本机没有就下载）。
    func galleryImage(_ id: String) async throws -> URL {
        let file = Self.galleryFile(id)
        if FileManager.default.fileExists(atPath: file.path) { return file }
        let data = try await api.raw("GET", "/api/gallery/image", query: ["id": id], timeout: 300)
        try data.write(to: file, options: .atomic)
        var url = file
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
        return file
    }

    /// 展示过了：告诉服务器（它会去画下一张），并把它设为当前背景（除非固定了别的）。
    func markRevealed(_ item: GalleryItem) {
        if let i = gallery.firstIndex(where: { $0.id == item.id }) { gallery[i].seen = true }
        UserDefaults.standard.set(item.id, forKey: "bg.current")
        UserDefaults.standard.set(item.id, forKey: "gallery.lastRevealed")
        Task {
            await loadBackground()
            try? await api.call("POST", "/api/gallery/seen", body: ["id": item.id])
            await refreshGallery()
        }
    }

    /// 背景用哪张：固定的 > 最近看过的。
    private var lastRevealed: String { UserDefaults.standard.string(forKey: "gallery.lastRevealed") ?? "" }

    var backgroundCandidate: String {
        let pinned = pinnedBackground
        if !pinned.isEmpty { return pinned }
        return UserDefaults.standard.string(forKey: "bg.current") ?? ""
    }

    func loadBackground() async {
        let id = backgroundCandidate
        guard !id.isEmpty else {
            withAnimation(.easeInOut(duration: 0.8)) { backgroundImage = nil; backgroundId = "" }
            return
        }
        guard id != backgroundId || backgroundImage == nil else { return }
        guard let file = try? await galleryImage(id) else { return }
        let image = await Task.detached(priority: .userInitiated) { Self.blurredBackground(file) }.value
        guard let image else { return }
        withAnimation(.easeInOut(duration: 0.9)) {
            backgroundImage = image
            backgroundId = id
        }
    }

    /// 背景用的模糊版：先缩小再高斯模糊，只算一次，滑动时不用每帧重算模糊。
    nonisolated static func blurredBackground(_ url: URL) -> UIImage? {
        guard let source = CIImage(contentsOf: url) else { return nil }
        let scale = 480 / max(source.extent.width, 1)
        let small = source.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let blurred = small.clampedToExtent().applyingGaussianBlur(sigma: 12).cropped(to: small.extent)
        guard let cg = CIContext().createCGImage(blurred, from: small.extent) else { return nil }
        return UIImage(cgImage: cg)
    }

    func useAsBackground(_ id: String) {
        pinnedBackground = id
        Task {
            await loadBackground()
            try? await api.call("POST", "/api/gallery/favorite", body: ["id": id, "favorite": true])
            if let i = gallery.firstIndex(where: { $0.id == id }) { gallery[i].favorite = true }
        }
    }

    func unpinBackground() {
        pinnedBackground = ""
        Task { await loadBackground() }
    }

    func clearBackground() {
        pinnedBackground = ""
        UserDefaults.standard.set("", forKey: "bg.current")
        Task { await loadBackground() }
    }

    func setFavorite(_ id: String, _ on: Bool) async {
        if let i = gallery.firstIndex(where: { $0.id == id }) { gallery[i].favorite = on }
        do { try await api.call("POST", "/api/gallery/favorite", body: ["id": id, "favorite": on]) } catch { report(error) }
    }

    func deleteGalleryItem(_ id: String) async {
        do {
            try await api.call("POST", "/api/gallery/delete", body: ["id": id])
            gallery.removeAll { $0.id == id }
            try? FileManager.default.removeItem(at: Self.galleryFile(id))
            if pinnedBackground == id { pinnedBackground = "" }
            if UserDefaults.standard.string(forKey: "bg.current") == id { UserDefaults.standard.set("", forKey: "bg.current") }
            await loadBackground()
        } catch { report(error) }
    }

    func generateGalleryNow() async {
        do {
            try await api.call("POST", "/api/gallery/generate", body: [:])
            galleryGenerating = true
            toast = "开始画了，一两分钟后好"
        } catch { report(error) }
    }
}
