import SwiftUI
import UIKit
import Combine

/// Cached loader for community previews (animated GIFs and still images).
/// The image is decoded once and reused, so cards show their preview at once.
final class CommunityPreviewCache {
    static let shared = CommunityPreviewCache()
    private let cache = NSCache<NSString, UIImage>()
    private let session: URLSession

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.requestCachePolicy = .returnCacheDataElseLoad
        session = URLSession(configuration: config)
        cache.countLimit = 120
    }

    func cached(_ url: URL) -> UIImage? {
        cache.object(forKey: url.absoluteString as NSString)
    }

    func load(_ url: URL) async -> UIImage? {
        if let hit = cached(url) { return hit }
        var request = URLRequest(url: url)
        request.cachePolicy = .returnCacheDataElseLoad
        request.timeoutInterval = 15
        guard let (data, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let image = UIImage(data: data) else { return nil }
        cache.setObject(image, forKey: url.absoluteString as NSString)
        return image
    }

    func prefetch(_ url: URL) {
        guard cached(url) == nil else { return }
        Task.detached(priority: .utility) { [weak self] in
            _ = await self?.load(url)
        }
    }
}

/// Image view that accepts the size proposed by SwiftUI. The plain UIImageView
/// reports the full pixel size of the wallpaper as its intrinsic size, which
/// made cards huge on the phone.
final class CommunityFittedImageView: UIImageView {
    override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.noIntrinsicMetric, height: UIView.noIntrinsicMetric)
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        if size.width > 0 && size.height > 0 { return size }
        return super.sizeThatFits(size)
    }
}

/// UIImageView wrapper: plays animated GIFs and shows still images.
struct CommunityWallpaperImage: UIViewRepresentable {
    let image: UIImage

    func makeUIView(context: Context) -> UIImageView {
        let view = CommunityFittedImageView()
        view.contentMode = .scaleAspectFill
        view.clipsToBounds = true
        view.backgroundColor = .clear
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        view.setContentHuggingPriority(.defaultLow, for: .vertical)
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        view.image = image
        view.startAnimating()
        return view
    }

    func updateUIView(_ view: UIImageView, context: Context) {
        view.image = image
        view.startAnimating()
    }
}

/// A card preview that loads its image as soon as the card appears.
struct CommunityPreviewView: View {
    let url: URL?
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Color.primary.opacity(0.06)
            if let image {
                CommunityWallpaperImage(image: image)
            } else {
                ProgressView()
            }
        }
        .onAppear { loadIfNeeded() }
        .task(id: url) {
            guard let url else { return }
            if let hit = CommunityPreviewCache.shared.cached(url) {
                image = hit
                return
            }
            let loaded = await CommunityPreviewCache.shared.load(url)
            if let loaded { image = loaded }
        }
    }

    private func loadIfNeeded() {
        guard image == nil, let url else { return }
        image = CommunityPreviewCache.shared.cached(url)
    }
}

/// Community wallpapers shown right inside «Обои»: simple cards, a preview
/// plays as soon as the card is on screen, a tap installs the wallpaper and
/// opens PosterBoard.
struct CommunityWallpapersSection: View {
    @ObservedObject var model: AppModel
    let accentColor: Color
    var onImportFile: () -> Void = {}

    @StateObject private var catalog = CommunityWallpaperCatalogModel()
    @State private var query = ""
    @State private var customURLText = ""
    @State private var installingID: String?
    @State private var actionError: String?
    @State private var showCatalogs = false
    @State private var showRemoveConfirm = false
    @State private var previewWallpaper: CommunityWallpaper?
    @State private var previewTask: Task<Void, Never>?
    @State private var suppressTap = false
    @State private var sectionFrame: CGRect = .zero

    private var filteredBuiltIn: [CommunityWallpaper] {
        filter(catalog.wallpapers)
    }

    private func filter(_ items: [CommunityWallpaper]) -> [CommunityWallpaper] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return items }
        return items.filter { wallpaper in
            wallpaper.name.lowercased().contains(needle)
                || (wallpaper.description ?? "").lowercased().contains(needle)
                || wallpaper.authorLine.lowercased().contains(needle)
                || wallpaper.source.lowercased().contains(needle)
        }
    }

    private let columns = [GridItem(.adaptive(minimum: 104), spacing: 10)]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 8) {
                Text(L("Обои сообщества", "Community wallpapers"))
                    .nimeFont(size: 22, weight: .bold, design: .rounded)
                    .foregroundStyle(.primary)
                Spacer()
                Button {
                    catalog.load()
                    catalog.refreshCustomCatalogs()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .nimeFont(size: 13, weight: .semibold)
                        .foregroundStyle(accentColor)
                        .frame(width: 34, height: 34)
                        .background(Color.primary.opacity(0.08), in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(catalog.isLoading)
                .accessibilityLabel(L("Обновить каталог", "Refresh catalog"))
            }

            searchField

            if let error = catalog.errorMessage {
                GlassCard(surface: .quiet) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(error)
                            .nimeFont(size: 11, weight: .medium, design: .rounded)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Button {
                            catalog.load()
                        } label: {
                            Text(L("Повторить", "Try again"))
                                .nimeFont(size: 11, weight: .semibold, design: .rounded)
                                .foregroundStyle(accentColor)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if catalog.isLoading && catalog.wallpapers.isEmpty {
                GlassCard(surface: .quiet) {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text(L("Загружаю каталог обоев…", "Loading wallpaper catalog…"))
                            .nimeFont(size: 11, weight: .medium, design: .rounded)
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                }
            } else {
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(filteredBuiltIn) { wallpaper in
                        card(wallpaper)
                    }
                }
            }

            ForEach(catalog.customCatalogs) { custom in
                if let error = custom.errorMessage {
                    GlassCard(surface: .quiet) {
                        Text(error)
                            .nimeFont(size: 10, weight: .medium, design: .rounded)
                            .foregroundStyle(Color(red: 1, green: 0.42, blue: 0.44))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } else if !filter(custom.wallpapers).isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 6) {
                            Text(custom.name)
                                .nimeFont(size: 13, weight: .semibold, design: .rounded)
                                .foregroundStyle(.primary)
                            Spacer()
                            Button {
                                catalog.removeCustomCatalog(custom)
                            } label: {
                                Image(systemName: "trash")
                                    .nimeFont(size: 11, weight: .semibold)
                                    .foregroundStyle(Color(red: 1, green: 0.42, blue: 0.44))
                                    .frame(width: 28, height: 28)
                                    .background(Color.primary.opacity(0.08), in: Circle())
                            }
                            .buttonStyle(.plain)
                        }
                        LazyVGrid(columns: columns, spacing: 10) {
                            ForEach(filter(custom.wallpapers)) { wallpaper in
                                card(wallpaper)
                            }
                        }
                    }
                }
            }

            if let actionError {
                Text(actionError)
                    .nimeFont(size: 11, weight: .medium, design: .rounded)
                    .foregroundStyle(Color(red: 1, green: 0.42, blue: 0.44))
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !model.summary.isEmpty {
                Text(model.summary)
                    .nimeFont(size: 11, weight: .medium, design: .rounded)
                    .foregroundStyle(model.statusIsError ? Color(red: 1, green: 0.42, blue: 0.44) : .secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            GlassCard(surface: .quiet) {
                VStack(alignment: .leading, spacing: 10) {
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) { showCatalogs.toggle() }
                    } label: {
                        HStack {
                            Image(systemName: "link")
                                .foregroundStyle(accentColor)
                            Text(L("Ссылки на каталоги", "Catalog links"))
                                .nimeFont(size: 12, weight: .semibold, design: .rounded)
                                .foregroundStyle(.primary)
                            Spacer()
                            Image(systemName: showCatalogs ? "chevron.up" : "chevron.down")
                                .nimeFont(size: 11, weight: .semibold)
                                .foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if showCatalogs {
                        HStack(spacing: 8) {
                            TextField(L("Ссылка на каталог обоев", "Wallpaper catalog link"), text: $customURLText)
                                .nimeFont(size: 12, weight: .medium, design: .rounded)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .padding(.horizontal, 10)
                                .frame(minHeight: 38)
                                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                            Button {
                                catalog.addCustomCatalog(customURLText)
                            } label: {
                                Text(L("Добавить", "Add"))
                                    .nimeFont(size: 11, weight: .semibold, design: .rounded)
                                    .foregroundStyle(accentColor)
                                    .padding(.horizontal, 10)
                                    .frame(minHeight: 38)
                                    .background(accentColor.opacity(0.13), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .disabled(catalog.isAddingCustomCatalog || customURLText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                        if let error = catalog.customCatalogError {
                            Text(error)
                                .nimeFont(size: 10, weight: .medium, design: .rounded)
                                .foregroundStyle(Color(red: 1, green: 0.42, blue: 0.44))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }

            GlassButton(action: { showRemoveConfirm = true }) {
                HStack(spacing: 8) {
                    if model.busy { ProgressView().tint(.white) } else { Image(systemName: "trash") }
                    Text(model.busy ? L("Удаляю…", "Removing…") : L("Удалить установленные обои", "Remove installed wallpapers"))
                        .nimeFont(size: 12, weight: .semibold, design: .rounded)
                }
                .frame(maxWidth: .infinity, minHeight: 44)
            }
            .disabled(model.busy)
            .accessibilityIdentifier("community-remove-wallpapers-button")
        }
        .background(
            GeometryReader { geo in
                Color.clear
                    .onAppear { sectionFrame = geo.frame(in: .global) }
                    .onChange(of: geo.frame(in: .global)) { newFrame in sectionFrame = newFrame }
            }
        )
        .overlay(alignment: .topLeading) {
            if let previewWallpaper {
                let url = catalog.absoluteURL(previewWallpaper.preview ?? previewWallpaper.url)
                let screen = UIScreen.main.bounds
                let cardWidth = min(screen.width * 0.72, 300)
                let cardHeight = cardWidth * 16.0 / 9.0
                ZStack {
                    Color.black.opacity(0.6)
                    VStack(spacing: 10) {
                        CommunityPreviewView(url: url)
                            .frame(width: cardWidth, height: cardHeight)
                            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Color.white.opacity(0.25), lineWidth: 1))
                            .shadow(color: .black.opacity(0.45), radius: 24, y: 10)
                        Text(previewWallpaper.name)
                            .nimeFont(size: 14, weight: .semibold, design: .rounded)
                            .foregroundStyle(.white)
                            .lineLimit(2)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 24)
                    }
                }
                .frame(width: screen.width, height: screen.height)
                .position(x: screen.midX - sectionFrame.minX, y: screen.midY - sectionFrame.minY)
                .allowsHitTesting(false)
                .transition(.opacity)
                .zIndex(10)
            }
        }
        .onDisappear { previewTask?.cancel(); previewWallpaper = nil }
        .onAppear { catalog.loadIfNeeded() }
        .confirmationDialog(L("Удалить обои, установленные приложением?", "Delete wallpapers installed by this app?"), isPresented: $showRemoveConfirm, titleVisibility: .visible) {
            Button(L("Удалить", "Delete"), role: .destructive) {
                model.reset(engine: .hotd0g)
            }
            Button(L("Отмена", "Cancel"), role: .cancel) { }
        }
    }

    private var searchField: some View {
        HStack(spacing: 9) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .font(.footnote)
            TextField(L("Поиск обоев или автора", "Search wallpaper or author"), text: $query)
                .nimeFont(size: 13, weight: .medium, design: .rounded)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 13)
        .frame(minHeight: 42)
        .background(Color.primary.opacity(0.065), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
    }

    private func card(_ wallpaper: CommunityWallpaper) -> some View {
        let previewURL = catalog.absoluteURL(wallpaper.preview ?? wallpaper.url)
        let installing = installingID == wallpaper.id
        return VStack(alignment: .leading, spacing: 6) {
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.primary.opacity(0.06))
                CommunityPreviewView(url: previewURL)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                if installing {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color.black.opacity(0.35))
                    ProgressView()
                        .tint(.white)
                }
            }
            .aspectRatio(9.0 / 16.0, contentMode: .fit)
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

            Text(wallpaper.name)
                .nimeFont(size: 11, weight: .semibold, design: .rounded)
                .foregroundStyle(.primary)
                .lineLimit(1)
        }
        .contentShape(Rectangle())
        .scaleEffect(previewWallpaper?.id == wallpaper.id ? 0.96 : 1.0)
        .animation(.easeOut(duration: 0.15), value: previewWallpaper?.id)
        .onTapGesture {
            guard !suppressTap, previewWallpaper == nil else { return }
            install(wallpaper)
        }
        .onLongPressGesture(minimumDuration: 0.4, maximumDistance: 40, pressing: { pressing in
            handlePress(pressing, wallpaper: wallpaper)
        }, perform: {})
        .disabled(installingID != nil || model.busy)
        .onAppear {
            if let previewURL { CommunityPreviewCache.shared.prefetch(previewURL) }
        }
        .accessibilityIdentifier("community-card-\(wallpaper.id)")
    }

    private func handlePress(_ pressing: Bool, wallpaper: CommunityWallpaper) {
        previewTask?.cancel()
        if pressing {
            haptic(.light)
            previewTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 250_000_000)
                guard !Task.isCancelled else { return }
                suppressTap = true
                withAnimation(.easeOut(duration: 0.15)) {
                    previewWallpaper = wallpaper
                }
            }
        } else {
            previewTask = nil
            if previewWallpaper?.id == wallpaper.id {
                withAnimation(.easeOut(duration: 0.15)) {
                    previewWallpaper = nil
                }
            }
            if suppressTap {
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 450_000_000)
                    suppressTap = false
                }
            }
        }
    }

    private func install(_ wallpaper: CommunityWallpaper) {
        guard installingID == nil, !model.busy else { return }
        actionError = nil
        installingID = wallpaper.id
        Task {
            do {
                let url = try await catalog.download(wallpaper)
                await MainActor.run {
                    installingID = nil
                    model.install(openPosterBoardAfterward: true, engine: .hotd0g, archive: url)
                }
            } catch is CancellationError {
                await MainActor.run { installingID = nil }
            } catch {
                await MainActor.run {
                    installingID = nil
                    actionError = L("Не удалось скачать обои: \(error.localizedDescription)", "Could not download wallpapers: \(error.localizedDescription)")
                }
            }
        }
    }
}
