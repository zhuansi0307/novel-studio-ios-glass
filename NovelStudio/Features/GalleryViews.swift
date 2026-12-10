import SwiftUI
import UIKit

// MARK: - 启动展示：新插画先清晰地铺满屏幕，几秒后模糊、放大、淡出，变成背景

struct GalleryRevealView: View {
    @Environment(StudioStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let item: GalleryItem

    @State private var image: UIImage? = nil
    @State private var dissolving = false
    @State private var drift = false
    @State private var holding = false
    @State private var saved = false

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black.opacity(dissolving ? 0 : 1).ignoresSafeArea()
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
                    .scaleEffect(dissolving ? 1.14 : (drift ? 1.05 : 1.0))
                    .blur(radius: dissolving ? 36 : 0)
                    .opacity(dissolving ? 0 : 1)
                    .ignoresSafeArea()
                    .transition(.opacity)
            }
            if !dissolving && image != nil {
                panel
                    .padding(.horizontal, 16)
                    .padding(.bottom, 24)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { dissolve() }
        .task {
            let file = StudioStore.galleryFile(item.id)
            image = await Task.detached(priority: .userInitiated) { UIImage(contentsOfFile: file.path) }.value
            guard image != nil else { store.reveal = nil; return }
            store.markRevealed(item)
            if !reduceMotion { withAnimation(.easeOut(duration: 4)) { drift = true } }
            try? await Task.sleep(for: .seconds(3.4))
            if !holding { dissolve() }
        }
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "sparkles").foregroundStyle(.yellow)
                Text(item.title).font(.headline)
                if !item.bookName.isEmpty {
                    Text("· " + item.bookName).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            if !item.caption.isEmpty {
                Text(item.caption).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    Button {
                        holding = true
                        store.useAsBackground(item.id)
                        store.toast = "已设为背景"
                        dissolve()
                    } label: {
                        Label("用作背景", systemImage: "heart.fill").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(.pink)
                    Button {
                        holding = true
                        if let image {
                            UIImageWriteToSavedPhotosAlbum(image, nil, nil, nil)
                            withAnimation { saved = true }
                        }
                    } label: {
                        Label(saved ? "已保存" : "存到相册", systemImage: saved ? "checkmark" : "square.and.arrow.down")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glass)
                    Button {
                        dissolve()
                    } label: {
                        Image(systemName: "chevron.down")
                    }
                    .buttonStyle(.glass)
                    .accessibilityLabel("进入写作台")
                }
                .controlSize(.large)
            }
        }
        .padding(14)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    private func dissolve() {
        guard !dissolving else { return }
        withAnimation(.easeInOut(duration: reduceMotion ? 0.3 : 1.1)) { dissolving = true }
        Task {
            try? await Task.sleep(for: .seconds(reduceMotion ? 0.35 : 1.15))
            store.reveal = nil
        }
    }
}

// MARK: - 背景：模糊的插画缓慢推拉平移，上面压一层柔光，文字始终清楚

struct GalleryBackground: View {
    let image: UIImage
    var animate: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        TimelineView(.animation(minimumInterval: nil, paused: !animate)) { context in
            let t = animate ? context.date.timeIntervalSinceReferenceDate : 0
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .scaleEffect(1.12 + 0.05 * sin(t * 0.045))
                .offset(x: 14 * sin(t * 0.031), y: 12 * cos(t * 0.037))
                .ignoresSafeArea()
        }
        .overlay {
            LinearGradient(colors: scheme == .dark
                           ? [Color.black.opacity(0.35), Color.black.opacity(0.55)]
                           : [Color.white.opacity(0.22), Color.white.opacity(0.42)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
        }
        .clipped()
        .ignoresSafeArea()
    }
}

// MARK: - 图库

struct GalleryView: View {
    @Environment(StudioStore.self) private var store
    private let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                status
                GalleryStylePicker()
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(store.gallery) { item in
                        NavigationLink {
                            GalleryDetailView(item: item)
                        } label: {
                            GalleryThumb(item: item, pinned: store.pinnedBackground == item.id)
                        }
                        .buttonStyle(.pressable)
                    }
                }
                if store.gallery.isEmpty {
                    ContentUnavailableView("还没有插画", systemImage: "photo.on.rectangle.angled",
                                           description: Text("点右上角「再画一张」，Gemini 会按人物设定画一张。"))
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background { AmbientBackground() }
        .navigationTitle("插画图库")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("按选中的画风随机", systemImage: "shuffle") {
                        Task { await store.generateGalleryNow() }
                    }
                    Section("指定画风") {
                        ForEach(store.galleryStyles) { style in
                            Button(style.name) { Task { await store.generateGalleryNow(style: style.name) } }
                        }
                    }
                } label: {
                    Label("再画一张", systemImage: "paintbrush.pointed")
                }
                .disabled(store.galleryGenerating)
            }
        }
        .task { await store.refreshGallery() }
        .refreshable { await store.refreshGallery() }
    }

    @ViewBuilder
    private var status: some View {
        if store.galleryGenerating {
            Label(store.galleryGeneratingStyle.isEmpty ? "Gemini 正在画下一张…" : "Gemini 正在画「\(store.galleryGeneratingStyle)」…", systemImage: "paintbrush.pointed")
                .symbolEffect(.pulse, options: .repeating)
                .font(.footnote)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .capsuleSurface(tint: Color.accentColor.opacity(0.15))
        } else if !store.galleryError.isEmpty {
            Label("上次没画成：" + store.galleryError, systemImage: "exclamationmark.triangle")
                .font(.footnote)
                .foregroundStyle(.orange)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .capsuleSurface(tint: Color.orange.opacity(0.12))
        }
    }
}

struct GalleryThumb: View {
    @Environment(StudioStore.self) private var store
    let item: GalleryItem
    var pinned = false
    @State private var thumb: UIImage? = nil

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Rectangle().fill(Color.primary.opacity(0.08))
            if let thumb {
                Image(uiImage: thumb).resizable().scaledToFill().transition(.opacity)
            } else {
                ProgressView()
            }
            HStack(spacing: 4) {
                if pinned { Image(systemName: "pin.fill") }
                if item.favorite { Image(systemName: "heart.fill").foregroundStyle(.pink) }
                if !item.seen { Text("新").font(.caption2.bold()) }
            }
            .font(.caption2)
            .foregroundStyle(.white)
            .shadow(radius: 2)
            .padding(6)
        }
        .aspectRatio(9 / 16, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .task(id: item.id) {
            guard let file = try? await store.galleryImage(item.id) else { return }
            let image = await Task.detached(priority: .utility) { () -> UIImage? in
                guard let full = UIImage(contentsOfFile: file.path) else { return nil }
                return full.preparingThumbnail(of: CGSize(width: 240, height: 427))
            }.value
            withAnimation(.smooth) { thumb = image }
        }
    }
}

struct GalleryDetailView: View {
    @Environment(StudioStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let item: GalleryItem
    @State private var image: UIImage? = nil
    @State private var confirmDelete = false
    @State private var saved = false

    private var isPinned: Bool { store.pinnedBackground == item.id }
    private var favorite: Bool { store.gallery.first { $0.id == item.id }?.favorite ?? item.favorite }

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black.ignoresSafeArea()
            if let image {
                Image(uiImage: image).resizable().scaledToFit().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ProgressView().tint(.white)
            }
            VStack(alignment: .leading, spacing: 10) {
                Text(item.title + (item.bookName.isEmpty ? "" : " · " + item.bookName)).font(.headline)
                if !item.caption.isEmpty { Text(item.caption).font(.caption).foregroundStyle(.secondary) }
                GlassEffectContainer(spacing: 8) {
                    HStack(spacing: 8) {
                        Button {
                            if isPinned { store.unpinBackground() } else { store.useAsBackground(item.id) }
                        } label: {
                            Label(isPinned ? "取消固定" : "用作背景", systemImage: isPinned ? "pin.slash" : "pin")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.glassProminent)
                        Button {
                            Task { await store.setFavorite(item.id, !favorite) }
                        } label: {
                            Image(systemName: favorite ? "heart.fill" : "heart")
                                .foregroundStyle(favorite ? Color.pink : Color.primary)
                                .contentTransition(.symbolEffect(.replace))
                        }
                        .buttonStyle(.glass)
                        Button {
                            if let image {
                                UIImageWriteToSavedPhotosAlbum(image, nil, nil, nil)
                                saved = true
                                store.toast = "已保存到相册"
                            }
                        } label: {
                            Image(systemName: saved ? "checkmark" : "square.and.arrow.down")
                        }
                        .buttonStyle(.glass)
                        Button(role: .destructive) {
                            confirmDelete = true
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.glass)
                    }
                    .controlSize(.large)
                }
            }
            .padding(14)
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
        }
        .detailScreen()
        .navigationBarTitleDisplayMode(.inline)
        .task {
            guard let file = try? await store.galleryImage(item.id) else { return }
            image = await Task.detached(priority: .userInitiated) { UIImage(contentsOfFile: file.path) }.value
        }
        .confirmationDialog("删除这张插画？", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("删除", role: .destructive) {
                Task {
                    await store.deleteGalleryItem(item.id)
                    dismiss()
                }
            }
        }
    }
}

// MARK: - 画风选择：点一下选中 / 取消，可以多选，之后每张从选中的里随机挑一个

struct GalleryStylePicker: View {
    @Environment(StudioStore.self) private var store
    @State private var adding = false
    @State private var draft = ""
    @AppStorage("gallery.stylesExpanded") private var expanded = false
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(.smooth) { expanded.toggle() }
            } label: {
                HStack {
                    Label("画风", systemImage: "paintpalette").font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(store.gallerySelected.isEmpty ? "没选：全部随机" : "已选 \(store.gallerySelected.count) 种")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.semibold))
                        .rotationEffect(.degrees(expanded ? 180 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.pressable)
            if !expanded {
                Text(store.gallerySelected.isEmpty ? "每张从全部预设画风里随机挑一种。点开可以选。" : store.gallerySelected.joined(separator: "、"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            if expanded {
            ForEach(groups, id: \.name) { group in
                if groups.count > 1 {
                    HStack {
                        Text(group.name).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        Spacer()
                        let names = group.styles.map(\.name)
                        let all = names.allSatisfy { store.gallerySelected.contains($0) }
                        Button(all ? "全不选" : "全选") {
                            withAnimation(.snappy) { store.setGalleryStyles(names, selected: !all) }
                        }
                        .font(.caption)
                        .buttonStyle(.pressable)
                    }
                    .padding(.top, 2)
                }
                FlowLayout(spacing: 8) {
                    ForEach(group.styles) { style in
                        chip(style)
                    }
                }
            }
            FlowLayout(spacing: 8) {
                Button {
                    withAnimation(.snappy) { adding = true }
                    focused = true
                } label: {
                    Label("自己写", systemImage: "plus").font(.footnote)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background { Capsule().strokeBorder(Color.primary.opacity(0.2), style: StrokeStyle(lineWidth: 1, dash: [4, 3])) }
                }
                .buttonStyle(.pressable)
            }
            if adding {
                HStack(spacing: 8) {
                    TextField("比如：厚涂二次元，暗黑哥特，莫奈印象派", text: $draft)
                        .focused($focused)
                        .submitLabel(.done)
                        .onSubmit(add)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background { Capsule().fill(Color.primary.opacity(0.06)) }
                    Button("添加", action: add)
                        .buttonStyle(.glassProminent)
                        .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                .transition(.move(edge: .top).combined(with: .opacity))
            }
            Text("可以多选，每张从选中的里随机挑一种。长按画风可以直接用它画一张；自己写的长按可删除。换了画风后，备好的那张如果不是新画风，会收进图库并按新画风重画。")
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .cardSurface(22)
    }

    @ViewBuilder
    private func chip(_ style: GalleryStyle) -> some View {
        let on = store.gallerySelected.contains(style.name)
        Button {
            withAnimation(.snappy) { store.toggleGalleryStyle(style.name) }
        } label: {
            HStack(spacing: 4) {
                if on { Image(systemName: "checkmark").font(.caption2.bold()) }
                Text(style.name).lineLimit(1)
            }
            .font(.footnote)
            .foregroundStyle(on ? Color.white : Color.primary)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background {
                Capsule().fill(on ? Color.accentColor : Color.primary.opacity(0.07))
            }
        }
        .buttonStyle(.pressable)
        .contextMenu {
            Button("用这个画风画一张", systemImage: "paintbrush.pointed") {
                Task { await store.generateGalleryNow(style: style.name) }
            }
            if style.custom {
                Button("删除这个画风", systemImage: "trash", role: .destructive) {
                    withAnimation(.snappy) { store.removeCustomStyle(style.name) }
                }
            }
        }
    }

    private struct StyleGroup { let name: String; let styles: [GalleryStyle] }

    /// 按服务器给的顺序分组；老服务器没给分组就是一组
    private var groups: [StyleGroup] {
        var order: [String] = []
        var map: [String: [GalleryStyle]] = [:]
        for style in store.galleryStyles {
            let g = style.group.isEmpty ? "画风" : style.group
            if map[g] == nil { order.append(g) }
            map[g, default: []].append(style)
        }
        return order.map { StyleGroup(name: $0, styles: map[$0] ?? []) }
    }

    private func add() {
        let t = draft
        withAnimation(.snappy) {
            store.addCustomStyle(t)
            draft = ""
            adding = false
        }
        focused = false
    }
}

/// 自动换行的横排布局（画风标签用）。
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.items {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row { var items: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = [Row()]
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let needed = rows[rows.count - 1].items.isEmpty ? size.width : rows[rows.count - 1].width + spacing + size.width
            if needed > width, !rows[rows.count - 1].items.isEmpty {
                rows.append(Row())
            }
            var row = rows[rows.count - 1]
            row.width = row.items.isEmpty ? size.width : row.width + spacing + size.width
            row.height = max(row.height, size.height)
            row.items.append(index)
            rows[rows.count - 1] = row
        }
        return rows.filter { !$0.items.isEmpty }
    }
}
