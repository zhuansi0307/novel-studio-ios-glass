import CoreImage
import SwiftUI
import UIKit

/// 服务器图库里的一张插画（Gemini 网页按人物设定画的）。
struct GalleryItem: Identifiable, Hashable {
    let id: String
    let character: String
    let scene: String
    let style: String
    let book: String
    let created: Double
    var seen: Bool
    var favorite: Bool

    init(json j: JSON) {
        id = j["id"].str
        character = j["character"].str
        scene = j["scene"].str
        style = j["style"].str
        book = j["book"].str
        created = j["created"].double ?? 0
        seen = j["seen"].bool
        favorite = j["favorite"].bool
    }

    var title: String { character.isEmpty ? "插画" : character }
    var bookName: String { book.split(separator: "/").last.map(String.init) ?? book }
    var caption: String { [style, scene].filter { !$0.isEmpty }.joined(separator: " · ") }
}

/// 画风：服务器的预设 + 自己写的。
struct GalleryStyle: Identifiable, Hashable {
    let name: String
    var group: String = ""
    let custom: Bool
    var id: String { name }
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

    /// 启动时（不等网络，不挡界面）：本机已有、还没看过的新图 → 直接换成背景；
    /// 背景先清晰（透过玻璃能看清），几秒后慢慢模糊下去。
    func prepareLaunchGallery() {
        if gallery.isEmpty, let j = cache.json("gallery") {
            gallery = j["items"].array.map(GalleryItem.init(json:))
            applyGalleryMeta(j)
        }
        if galleryRevealEnabled, pinnedBackground.isEmpty,
           let next = gallery.first(where: { !$0.seen && $0.id != lastRevealed && hasLocalImage($0.id) }) {
            markRevealed(next)
        }
        backgroundRevealAt = Date()
        Task { await loadBackground() }
    }

    func refreshGallery() async {
        guard !demoMode, isLoggedIn else { return }
        guard let j = try? await api.get("/api/gallery", cacheKey: "gallery") else { return }
        gallery = j["items"].array.map(GalleryItem.init(json:))
        applyGalleryMeta(j)
        // 下一张没看过的新图提前下到本机，下次启动直接换上
        if let next = gallery.first(where: { !$0.seen }), !hasLocalImage(next.id) {
            _ = try? await galleryImage(next.id)
            // 还从来没有过插画背景（第一次用）：下好就直接换上，不用等下次打开
            if galleryRevealEnabled, backgroundCandidate.isEmpty, hasLocalImage(next.id) {
                backgroundRevealAt = Date()
                markRevealed(next)
            }
        }
    }

    private func applyGalleryMeta(_ j: JSON) {
        galleryGenerating = !j["generating"].isNull
        galleryGeneratingStyle = j["generating"]["style"].str
        galleryError = j["error"].str
        if !j["styles"].isNull {
            galleryStyles = j["styles"].array.map { GalleryStyle(name: $0["name"].str, group: $0["group"].str, custom: $0["custom"].bool) }
            gallerySelected = j["selected"].array.map(\.str)
        }
    }

    /// 选中 / 取消一个画风（先在本机改，立刻有反应）。
    func toggleGalleryStyle(_ name: String) {
        if gallerySelected.contains(name) { gallerySelected.removeAll { $0 == name } } else { gallerySelected.append(name) }
        saveGalleryStyles()
    }

    /// 一组画风全选 / 全不选。
    func setGalleryStyles(_ names: [String], selected: Bool) {
        gallerySelected.removeAll { names.contains($0) }
        if selected { gallerySelected += names }
        saveGalleryStyles()
    }

    func addCustomStyle(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !galleryStyles.contains(where: { $0.name == t }) else { return }
        galleryStyles.append(GalleryStyle(name: t, group: "自己写的", custom: true))
        gallerySelected.append(t)
        saveGalleryStyles()
    }

    func removeCustomStyle(_ name: String) {
        galleryStyles.removeAll { $0.name == name && $0.custom }
        gallerySelected.removeAll { $0 == name }
        saveGalleryStyles()
    }

    private func saveGalleryStyles() {
        let selected = gallerySelected
        let custom = galleryStyles.filter(\.custom).map(\.name)
        galleryStyleSave?.cancel()
        galleryStyleSave = Task {
            try? await Task.sleep(for: .milliseconds(500))  // 连点几个画风只发一次
            guard !Task.isCancelled else { return }
            do {
                try await api.call("POST", "/api/gallery/settings", body: ["selected": selected, "custom": custom])
                await refreshGallery()
            } catch { report(error) }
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

    /// 换成背景 = 看过了：告诉服务器（它会去画下一张）。
    func markRevealed(_ item: GalleryItem) {
        if let i = gallery.firstIndex(where: { $0.id == item.id }) { gallery[i].seen = true }
        UserDefaults.standard.set(item.id, forKey: "bg.current")
        UserDefaults.standard.set(item.id, forKey: "gallery.lastRevealed")
        Task {
            await loadBackground()
            guard !demoMode else { return }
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
            withAnimation(.easeInOut(duration: 0.8)) {
                backgroundImage = nil; backgroundSoft = nil; backgroundSharp = nil; backgroundId = ""
            }
            return
        }
        guard id != backgroundId || backgroundImage == nil else { return }
        guard let file = try? await galleryImage(id) else { return }
        let width = await MainActor.run { UIScreen.main.nativeBounds.width }
        let set = await Task.detached(priority: .userInitiated) { Self.backgroundSet(file, screenWidth: width) }.value
        guard let set else { return }
        if id != backgroundId { backgroundRevealAt = Date() }  // 换了新图：从清晰开始再慢慢模糊
        withAnimation(.easeInOut(duration: 0.9)) {
            backgroundSharp = set.sharp
            backgroundSoft = set.soft
            backgroundImage = set.blurred
            backgroundId = id
        }
    }

    /// 背景三张：清晰（按屏幕像素缩好）、半模糊、全模糊。都只算一次，动画时只做淡入淡出，不每帧算模糊。
    nonisolated static func backgroundSet(_ url: URL, screenWidth: CGFloat) -> (sharp: UIImage, soft: UIImage, blurred: UIImage)? {
        guard let source = CIImage(contentsOf: url) else { return nil }
        let context = CIContext()
        func render(width: CGFloat, sigma: Double) -> UIImage? {
            let scale = width / max(source.extent.width, 1)
            let small = source.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            let image = sigma > 0 ? small.clampedToExtent().applyingGaussianBlur(sigma: sigma).cropped(to: small.extent) : small
            guard let cg = context.createCGImage(image, from: small.extent) else { return nil }
            return UIImage(cgImage: cg)
        }
        guard let sharp = render(width: min(max(screenWidth, 800), source.extent.width), sigma: 0),
              let soft = render(width: 640, sigma: 4),
              let blurred = render(width: 480, sigma: 12) else { return nil }
        return (sharp, soft, blurred)
    }

    func useAsBackground(_ id: String) {
        pinnedBackground = id
        backgroundRevealAt = Date()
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

    func generateGalleryNow(style: String = "") async {
        do {
            try await api.call("POST", "/api/gallery/generate", body: ["style": style])
            galleryGenerating = true
            galleryGeneratingStyle = style
            toast = style.isEmpty ? "开始画了，两三分钟后好" : "开始画「\(style)」，两三分钟后好"
        } catch { report(error) }
    }
}
