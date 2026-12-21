import SwiftUI
import UIKit
import Combine

struct CommunityWallpaper: Identifiable, Equatable {
    let jsonID: Int
    let name: String
    let description: String?
    let url: String
    let preview: String?
    let authors: String?
    let contest: String?
    let source: String
    let order: Int

    var id: String { "\(source)#\(jsonID)" }

    var authorLine: String {
        authors?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    var localFileName: String {
        let baseName = URL(string: url)?.lastPathComponent ?? "\(name).tendies"
        return source == "Apple" ? "Apple-\(baseName)" : baseName
    }
}

private struct CommunityWallpaperRaw: Decodable {
    let id: Int
    let name: String
    let description: String?
    let url: String
    let preview: String?
    let authors: String?
    let contest: String?
}

private struct CommunityWallpaperWrapped: Decodable {
    let wallpapers: [CommunityWallpaperRaw]?
    let themes: [CommunityWallpaperRaw]?
}

struct CommunityWallpaperCustomCatalog: Identifiable, Equatable {
    let id: UUID
    let urlString: String
    var url: URL
    var name: String
    var author: String?
    var icon: String?
    var wallpapers: [CommunityWallpaper]
    var isLoading: Bool
    var errorMessage: String?

    static func == (lhs: CommunityWallpaperCustomCatalog, rhs: CommunityWallpaperCustomCatalog) -> Bool {
        lhs.id == rhs.id
    }
}

@MainActor
final class CommunityWallpaperCatalogModel: ObservableObject {
    @Published var wallpapers: [CommunityWallpaper] = []
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var downloadingID: String?
    @Published var customCatalogs: [CommunityWallpaperCustomCatalog] = []
    @Published var isAddingCustomCatalog = false
    @Published var customCatalogError: String?

    private let builtInSources: [URL] = [
        URL(string: "https://raw.githubusercontent.com/SerStars/Nugget-Wallpapers/main/wallpapers-custom.json")!,
        URL(string: "https://raw.githubusercontent.com/SerStars/Nugget-Wallpapers/main/wallpapers-apple.json")!
    ]

    private let customCatalogsKey = "communityWallpaperCatalogURLs"
    private var hasLoaded = false

    init() {
        let saved = UserDefaults.standard.stringArray(forKey: customCatalogsKey) ?? []
        Task { @MainActor in
            await loadCustomCatalogs(saved)
        }
    }

    func loadIfNeeded() {
        guard !hasLoaded else { return }
        load()
    }

    func load() {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        Task {
            var collected: [CommunityWallpaper] = []
            var firstError: Error?
            for source in builtInSources {
                do {
                    let result = try await fetchWallpapers(at: source)
                    collected.append(contentsOf: result.wallpapers)
                } catch {
                    if firstError == nil { firstError = error }
                }
            }
            var seen = Set<String>()
            let deduped = collected.filter { seen.insert($0.id).inserted }
            wallpapers = deduped
            if deduped.isEmpty, let error = firstError {
                errorMessage = L("Не удалось загрузить каталог обоев. Проверь интернет и попробуй ещё раз.", "Could not load the wallpaper catalog. Check your connection and try again.")
                _ = error
            }
            hasLoaded = true
            isLoading = false
        }
    }

    var allWallpapers: [CommunityWallpaper] {
        var result = wallpapers
        for custom in customCatalogs {
            result.append(contentsOf: custom.wallpapers)
        }
        return result
    }

    func absoluteURL(_ path: String?) -> URL? {
        guard let path, !path.isEmpty else { return nil }
        if let direct = URL(string: path), direct.scheme != nil { return direct }
        return nil
    }

    // MARK: Custom catalogs

    func loadCustomCatalogs(_ urls: [String]) async {
        var result: [CommunityWallpaperCustomCatalog] = []
        for raw in urls {
            result.append(await fetchCustomCatalog(raw))
        }
        customCatalogs = result
    }

    func addCustomCatalog(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            customCatalogError = L("Вставь ссылку на каталог обоев.", "Paste a wallpaper catalog link.")
            return
        }
        guard let url = URL(string: trimmed), url.scheme?.lowercased() == "https" else {
            customCatalogError = L("Ссылка должна начинаться с https://", "The link must start with https://")
            return
        }
        if customCatalogs.contains(where: { $0.urlString == trimmed }) || (UserDefaults.standard.stringArray(forKey: customCatalogsKey) ?? []).contains(trimmed) {
            customCatalogError = L("Эта ссылка уже добавлена.", "This link is already added.")
            return
        }
        isAddingCustomCatalog = true
        customCatalogError = nil
        Task { @MainActor in
            let catalog = await fetchCustomCatalog(trimmed)
            isAddingCustomCatalog = false
            if let error = catalog.errorMessage {
                customCatalogError = error
            } else {
                var saved = UserDefaults.standard.stringArray(forKey: customCatalogsKey) ?? []
                saved.append(trimmed)
                UserDefaults.standard.set(saved, forKey: customCatalogsKey)
                customCatalogs.append(catalog)
            }
        }
    }

    func removeCustomCatalog(_ catalog: CommunityWallpaperCustomCatalog) {
        customCatalogs.removeAll { $0.id == catalog.id }
        var saved = UserDefaults.standard.stringArray(forKey: customCatalogsKey) ?? []
        saved.removeAll { $0 == catalog.urlString }
        UserDefaults.standard.set(saved, forKey: customCatalogsKey)
    }

    func refreshCustomCatalogs() {
        let urls = customCatalogs.map(\.urlString)
        Task { @MainActor in
            await loadCustomCatalogs(urls)
        }
    }

    private func fetchCustomCatalog(_ raw: String) async -> CommunityWallpaperCustomCatalog {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), url.scheme?.lowercased() == "https" else {
            return CommunityWallpaperCustomCatalog(id: UUID(), urlString: trimmed, url: URL(string: "https://example.com")!, name: trimmed, author: nil, icon: nil, wallpapers: [], isLoading: false, errorMessage: L("Некорректная ссылка.", "Invalid link."))
        }

        let ext = url.pathExtension.lowercased()
        if ext == "tendies" {
            let name = url.deletingPathExtension().lastPathComponent
            let wallpaper = CommunityWallpaper(jsonID: url.absoluteString.hashValue, name: name.isEmpty ? L("Обои", "Wallpaper") : name, description: nil, url: url.absoluteString, preview: nil, authors: url.host, contest: nil, source: "Custom", order: 0)
            return CommunityWallpaperCustomCatalog(id: UUID(), urlString: trimmed, url: url, name: name.isEmpty ? L("Обои из файла", "Wallpaper from file") : name, author: url.host, icon: nil, wallpapers: [wallpaper], isLoading: false, errorMessage: nil)
        }

        if let repo = githubRepo(from: url) {
            for branch in ["main", "master"] {
                for file in ["wallpapers-custom.json", "wallpapers-apple.json", "wallpapers.json", "community-wallpapers.json"] {
                    let rawURL = URL(string: "https://raw.githubusercontent.com/\(repo.owner)/\(repo.repo)/\(branch)/\(file)")!
                    if let result = try? await fetchWallpapers(at: rawURL) {
                        let wallpapers = result.wallpapers
                        if !wallpapers.isEmpty {
                            return CommunityWallpaperCustomCatalog(id: UUID(), urlString: trimmed, url: url, name: repo.repo, author: repo.owner, icon: nil, wallpapers: wallpapers, isLoading: false, errorMessage: nil)
                        }
                    }
                }
                let contentsURL = URL(string: "https://api.github.com/repos/\(repo.owner)/\(repo.repo)/contents?ref=\(branch)")!
                if let items = await fetchGitHubContents(at: contentsURL) {
                    let wallpapers = items.compactMap { item -> CommunityWallpaper? in
                        guard item.type == "file", item.name.lowercased().hasSuffix(".tendies"), let download = item.download_url else { return nil }
                        let name = (item.name as NSString).deletingPathExtension
                        return CommunityWallpaper(jsonID: download.hashValue, name: name, description: nil, url: download, preview: nil, authors: nil, contest: nil, source: "Custom", order: 0)
                    }
                    if !wallpapers.isEmpty {
                        return CommunityWallpaperCustomCatalog(id: UUID(), urlString: trimmed, url: url, name: repo.repo, author: repo.owner, icon: nil, wallpapers: wallpapers, isLoading: false, errorMessage: nil)
                    }
                }
            }
            return CommunityWallpaperCustomCatalog(id: UUID(), urlString: trimmed, url: url, name: trimmed, author: nil, icon: nil, wallpapers: [], isLoading: false, errorMessage: L("Не удалось найти обои в репозитории GitHub. Проверь ссылку и попробуй ещё раз.", "Could not find wallpapers in the GitHub repository. Check the link and try again."))
        }

        do {
            let result = try await fetchWallpapers(at: url)
            let wallpapers = result.wallpapers
            return CommunityWallpaperCustomCatalog(id: UUID(), urlString: trimmed, url: url, name: url.lastPathComponent, author: nil, icon: nil, wallpapers: wallpapers, isLoading: false, errorMessage: wallpapers.isEmpty ? L("В этом каталоге нет обоев.", "This catalog has no wallpapers.") : nil)
        } catch {
            return CommunityWallpaperCustomCatalog(id: UUID(), urlString: trimmed, url: url, name: trimmed, author: nil, icon: nil, wallpapers: [], isLoading: false, errorMessage: L("Ссылка не подходит: \(error.localizedDescription)", "Link is not supported: \(error.localizedDescription)"))
        }
    }

    private func githubRepo(from url: URL) -> (owner: String, repo: String)? {
        guard let host = url.host?.lowercased(), host == "github.com" || host == "www.github.com" else { return nil }
        let parts = url.path.split(separator: "/").map(String.init)
        guard parts.count >= 2 else { return nil }
        var repo = parts[1]
        if repo.hasSuffix(".git") { repo = String(repo.dropLast(4)) }
        guard !parts[0].isEmpty, !repo.isEmpty else { return nil }
        return (parts[0], repo)
    }

    private struct GitHubContentItem: Decodable {
        let name: String
        let type: String
        let download_url: String?
    }

    private func fetchWallpapers(at url: URL) async throws -> (wallpapers: [CommunityWallpaper], name: String?, author: String?) {
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        let raws: [CommunityWallpaperRaw]
        if let array = try? JSONDecoder().decode([CommunityWallpaperRaw].self, from: data) {
            raws = array
        } else if let wrapped = try? JSONDecoder().decode(CommunityWallpaperWrapped.self, from: data) {
            raws = wrapped.wallpapers ?? wrapped.themes ?? []
        } else {
            throw URLError(.cannotParseResponse)
        }
        let base = url.deletingLastPathComponent()
        let sourceTag = url.lastPathComponent.lowercased().contains("apple") ? "Apple" : "Custom"
        let items = raws.enumerated().map { index, raw in
            CommunityWallpaper(
                jsonID: raw.id,
                name: raw.name,
                description: raw.description,
                url: resolve(raw.url, base: base) ?? raw.url,
                preview: raw.preview.flatMap { resolve($0, base: base) },
                authors: raw.authors,
                contest: raw.contest,
                source: sourceTag,
                order: index
            )
        }
        return (items, nil, nil)
    }

    private func resolve(_ path: String, base: URL) -> String? {
        if let direct = URL(string: path), direct.scheme != nil { return direct.absoluteString }
        return URL(string: path, relativeTo: base)?.absoluteURL.absoluteString
    }

    private func fetchGitHubContents(at url: URL) async -> [GitHubContentItem]? {
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else { return nil }
            return try? JSONDecoder().decode([GitHubContentItem].self, from: data)
        } catch {
            return nil
        }
    }

    // MARK: Download

    private var downloadTask: Task<URL, Error>?
    private var downloadGeneration = 0

    func download(_ wallpaper: CommunityWallpaper) async throws -> URL {
        downloadTask?.cancel()
        downloadGeneration &+= 1
        let generation = downloadGeneration
        downloadingID = wallpaper.id
        let task = Task<URL, Error> { [weak self] in
            guard let self else { throw CancellationError() }
            return try await self.performDownload(wallpaper)
        }
        downloadTask = task
        defer {
            if generation == downloadGeneration {
                downloadingID = nil
                downloadTask = nil
            }
        }
        return try await task.value
    }

    private func performDownload(_ wallpaper: CommunityWallpaper) async throws -> URL {
        guard let remoteURL = URL(string: wallpaper.url), remoteURL.scheme?.lowercased() == "https" else {
            throw NSError(domain: "Nime", code: 0, userInfo: [NSLocalizedDescriptionKey: L("Некорректная ссылка обоев в каталоге.", "The catalog wallpaper has an invalid link.")])
        }
        var request = URLRequest(url: remoteURL)
        request.timeoutInterval = 45
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode), !data.isEmpty else {
            throw URLError(.badServerResponse)
        }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("NimeCommunityWallpapers", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let destination = directory.appendingPathComponent(wallpaper.localFileName)
        try data.write(to: destination, options: .atomic)
        return destination
    }
}

struct CommunityWallpapersView: View {
    @ObservedObject var model: AppModel
    let accentColor: Color
    var onImportFile: () -> Void = {}

    @StateObject private var catalog = CommunityWallpaperCatalogModel()
    @Environment(\.dismiss) private var dismiss

    @State private var query = ""
    @State private var customURLText = ""
    @State private var selectedWallpaper: CommunityWallpaper?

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

    var body: some View {
        if let wallpaper = selectedWallpaper {
            wallpaperPreviewTab(wallpaper)
        } else {
            ZStack {
                ThemeBackground(accent: accentColor)
                    .ignoresSafeArea()
                VStack(spacing: 0) {
                    header
                    ScrollView(showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 14) {
                            repositoryCard
                            customCatalogsSection
                            searchField
                            if let error = catalog.errorMessage {
                                errorCard(error)
                            }
                            if catalog.isLoading && catalog.wallpapers.isEmpty {
                                loadingCard
                            } else {
                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                                    ForEach(filteredBuiltIn) { wallpaper in
                                        wallpaperCard(wallpaper)
                                    }
                                }
                                ForEach(catalog.customCatalogs) { custom in
                                    customCatalogCard(custom)
                                }
                            }
                            removalCard
                        }
                        .padding(.horizontal, 20)
                        .padding(.top, 12)
                        .padding(.bottom, 28)
                    }
                    .nimeTransparentScrollSurface()
                }
            }
            .onAppear { catalog.loadIfNeeded() }
        }
    }

    private func wallpaperPreviewTab(_ wallpaper: CommunityWallpaper) -> some View {
        wallpaperPreviewSheet(wallpaper)
    }

    private var header: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(L("Обои сообщества", "Community Wallpapers"))
                    .nimeFont(size: 18, weight: .bold, design: .rounded)
                    .foregroundStyle(.primary)
                Text(L("Каталог .tendies, предпросмотр и установка", "Catalog of .tendies, preview and install"))
                    .nimeFont(size: 10, weight: .medium, design: .rounded)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                catalog.load()
                catalog.refreshCustomCatalogs()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .nimeFont(size: 14, weight: .semibold)
                    .foregroundStyle(accentColor)
                    .frame(width: 38, height: 38)
                    .background(Color.primary.opacity(0.08), in: Circle())
            }
            .buttonStyle(.plain)
            .disabled(catalog.isLoading)
            .accessibilityLabel(L("Обновить каталог", "Refresh catalog"))
        }
        .padding(.horizontal, 20)
        .padding(.top, 16)
        .padding(.bottom, 4)
    }

    private var repositoryCard: some View {
        GlassCard(surface: .quiet) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(accentColor.opacity(0.16))
                    Image(systemName: "photo.on.rectangle.angled")
                        .foregroundStyle(accentColor)
                }
                .frame(width: 40, height: 40)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                VStack(alignment: .leading, spacing: 2) {
                    Text(L("Встроенные каталоги", "Built-in catalogs"))
                        .nimeFont(size: 13, weight: .semibold, design: .rounded)
                        .foregroundStyle(.primary)
                    Text(L("Обои: \(catalog.wallpapers.count)", "Wallpapers: \(catalog.wallpapers.count)"))
                        .nimeFont(size: 10, weight: .medium, design: .rounded)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                GlassButton {
                    onImportFile()
                } label: {
                    Text(L("Импорт .tendies", "Import .tendies"))
                        .nimeFont(size: 10, weight: .semibold, design: .rounded)
                }
                .accessibilityIdentifier("community-import-file-button")
            }
        }
    }

    private var customCatalogsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            GlassCard(surface: .quiet) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(L("Ссылки на каталоги обоев", "Wallpaper catalog links"))
                        .nimeFont(size: 12, weight: .bold, design: .rounded)
                        .foregroundStyle(.primary)
                    HStack(spacing: 8) {
                        TextField(L("Ссылка на каталог обоев", "Wallpaper catalog link"), text: $customURLText)
                            .nimeFont(size: 12, weight: .medium, design: .rounded)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .padding(.horizontal, 12)
                            .frame(minHeight: 40)
                            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        Button {
                            catalog.addCustomCatalog(customURLText)
                        } label: {
                            HStack(spacing: 4) {
                                if catalog.isAddingCustomCatalog {
                                    ProgressView().scaleEffect(0.75)
                                } else {
                                    Image(systemName: "plus")
                                }
                                Text(L("Добавить", "Add"))
                                    .nimeFont(size: 11, weight: .semibold, design: .rounded)
                            }
                            .foregroundStyle(accentColor)
                            .padding(.horizontal, 12)
                            .frame(minHeight: 40)
                            .background(accentColor.opacity(0.13), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .disabled(catalog.isAddingCustomCatalog || customURLText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("add-wallpaper-catalog-link-button")
                    }
                    if let error = catalog.customCatalogError {
                        Text(error)
                            .nimeFont(size: 10, weight: .medium, design: .rounded)
                            .foregroundStyle(Color(red: 1, green: 0.42, blue: 0.44))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Text(L("Поддерживаются прямые JSON-ссылки, ссылки на GitHub-репозиторий и файлы .tendies.", "Supports direct JSON links, GitHub repository links, and .tendies files."))
                        .nimeFont(size: 9, weight: .medium, design: .rounded)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if catalog.customCatalogs.isEmpty {
                GlassCard(surface: .quiet) {
                    Text(L("Добавленных ссылок пока нет.", "No catalog links added yet."))
                        .nimeFont(size: 11, weight: .medium, design: .rounded)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                ForEach(catalog.customCatalogs) { custom in
                    customCatalogCard(custom)
                }
            }
        }
    }

    private func customCatalogCard(_ custom: CommunityWallpaperCustomCatalog) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            GlassCard(surface: .quiet) {
                HStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(accentColor.opacity(0.16))
                        Image(systemName: "link")
                            .foregroundStyle(accentColor)
                    }
                    .frame(width: 34, height: 34)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(custom.name)
                            .nimeFont(size: 13, weight: .semibold, design: .rounded)
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        if let author = custom.author, !author.isEmpty {
                            Text(author)
                                .nimeFont(size: 10, weight: .medium, design: .rounded)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    Spacer()
                    Button {
                        catalog.refreshCustomCatalogs()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .nimeFont(size: 12, weight: .semibold)
                            .foregroundStyle(accentColor)
                            .frame(width: 30, height: 30)
                            .background(Color.primary.opacity(0.08), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L("Обновить", "Refresh"))
                    Button {
                        catalog.removeCustomCatalog(custom)
                    } label: {
                        Image(systemName: "trash")
                            .nimeFont(size: 12, weight: .semibold)
                            .foregroundStyle(Color(red: 1, green: 0.42, blue: 0.44))
                            .frame(width: 30, height: 30)
                            .background(Color.primary.opacity(0.08), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L("Удалить", "Delete"))
                }
            }
            if let error = custom.errorMessage {
                GlassCard(surface: .quiet) {
                    Text(error)
                        .nimeFont(size: 10, weight: .medium, design: .rounded)
                        .foregroundStyle(Color(red: 1, green: 0.42, blue: 0.44))
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            let themes = filter(custom.wallpapers)
            if themes.isEmpty && custom.errorMessage == nil {
                GlassCard(surface: .quiet) {
                    Text(L("В этом каталоге нет обоев.", "This catalog has no wallpapers."))
                        .nimeFont(size: 11, weight: .medium, design: .rounded)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                    ForEach(themes) { wallpaper in
                        wallpaperCard(wallpaper)
                    }
                }
            }
        }
    }

    private func wallpaperCard(_ wallpaper: CommunityWallpaper) -> some View {
        GlassCard(surface: .quiet) {
            VStack(alignment: .leading, spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.primary.opacity(0.065))
                    if let url = catalog.absoluteURL(wallpaper.preview ?? wallpaper.url) {
                        AsyncImage(url: url) { phase in
                            switch phase {
                            case .success(let image):
                                image.resizable().scaledToFill()
                            case .failure:
                                Image(systemName: "photo")
                                    .foregroundStyle(.secondary)
                            default:
                                ProgressView()
                            }
                        }
                    } else {
                        Image(systemName: "photo")
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(height: 150)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                Text(wallpaper.name)
                    .nimeFont(size: 13, weight: .semibold, design: .rounded)
                    .foregroundStyle(.primary)
                    .lineLimit(2)

                if !wallpaper.authorLine.isEmpty {
                    Text(wallpaper.authorLine)
                        .nimeFont(size: 9, weight: .medium, design: .rounded)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                HStack(spacing: 6) {
                    Text(wallpaper.source)
                        .nimeFont(size: 9, weight: .bold, design: .rounded)
                        .foregroundStyle(accentColor)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(accentColor.opacity(0.12), in: Capsule())
                    if let contest = wallpaper.contest, !contest.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text(contest)
                            .nimeFont(size: 9, weight: .medium, design: .rounded)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                Button {
                    selectedWallpaper = wallpaper
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "eye")
                        Text(L("Просмотр", "Preview"))
                            .nimeFont(size: 11, weight: .semibold, design: .rounded)
                    }
                    .foregroundStyle(accentColor)
                    .padding(.horizontal, 11)
                    .frame(minHeight: 32)
                    .background(accentColor.opacity(0.13), in: Capsule())
                }
                .buttonStyle(.plain)
            }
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

    private func errorCard(_ message: String) -> some View {
        GlassCard(surface: .quiet) {
            VStack(alignment: .leading, spacing: 10) {
                Text(message)
                    .nimeFont(size: 12, weight: .medium, design: .rounded)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                GlassButton {
                    catalog.load()
                } label: {
                    Label(L("Повторить", "Try again"), systemImage: "arrow.clockwise")
                        .nimeFont(size: 12, weight: .semibold)
                        .frame(maxWidth: .infinity, minHeight: 40)
                }
            }
        }
    }

    private var loadingCard: some View {
        GlassCard(surface: .quiet) {
            HStack(spacing: 10) {
                ProgressView()
                Text(L("Загружаю каталог обоев…", "Loading wallpaper catalog…"))
                    .nimeFont(size: 12, weight: .medium, design: .rounded)
                    .foregroundStyle(.secondary)
                Spacer()
            }
        }
    }

    private var removalCard: some View {
        GlassCard(surface: .quiet) {
            VStack(alignment: .leading, spacing: 10) {
                Text(L("Удаление обоев сообщества", "Remove community wallpapers"))
                    .nimeFont(size: 12, weight: .bold, design: .rounded)
                    .foregroundStyle(.primary)
                Text(L("Удаляет дескрипторы, установленные этим приложением, и возвращает стандартные обои. Чужие и системные обои не затрагиваются.", "Removes descriptors installed by this app and restores standard wallpapers. Other apps' and system wallpapers are not touched."))
                    .nimeFont(size: 10, weight: .medium, design: .rounded)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                GlassButton {
                    model.reset(engine: .hotd0g)
                } label: {
                    HStack(spacing: 8) {
                        if model.busy { ProgressView().tint(.white) } else { Image(systemName: "trash") }
                        Text(model.busy ? L("Удаляю…", "Removing…") : L("Удалить установленные обои", "Remove installed wallpapers"))
                            .nimeFont(size: 12, weight: .semibold, design: .rounded)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
                .disabled(model.busy)
                .accessibilityIdentifier("community-remove-wallpapers-button")
                if !model.summary.isEmpty {
                    Text(model.summary)
                        .nimeFont(size: 10, weight: .medium, design: .rounded)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func wallpaperPreviewSheet(_ wallpaper: CommunityWallpaper) -> some View {
        ZStack {
            ThemeBackground(accent: accentColor)
                .ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        Spacer()
                        Button {
                            selectedWallpaper = nil
                        } label: {
                            Image(systemName: "xmark")
                                .nimeFont(size: 12, weight: .bold)
                                .foregroundStyle(.primary)
                                .frame(width: 32, height: 32)
                                .background(Color.primary.opacity(0.08), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(L("Закрыть", "Close"))
                    }

                    ZStack {
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .fill(Color.primary.opacity(0.065))
                        if let url = catalog.absoluteURL(wallpaper.preview ?? wallpaper.url) {
                            AsyncImage(url: url) { phase in
                                switch phase {
                                case .success(let image):
                                    image.resizable().scaledToFit()
                                case .failure:
                                    Image(systemName: "photo")
                                        .foregroundStyle(.secondary)
                                default:
                                    ProgressView()
                                }
                            }
                        } else {
                            Image(systemName: "photo")
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 260)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))

                    Text(wallpaper.name)
                        .nimeFont(size: 22, weight: .bold, design: .rounded)
                        .foregroundStyle(.primary)

                    if let description = wallpaper.description, !description.isEmpty {
                        Text(description)
                            .nimeFont(size: 12, weight: .medium, design: .rounded)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if !wallpaper.authorLine.isEmpty {
                        Text(L("Автор: \(wallpaper.authorLine)", "Author: \(wallpaper.authorLine)"))
                            .nimeFont(size: 11, weight: .medium, design: .rounded)
                            .foregroundStyle(.secondary)
                    }

                    Text(L("Источник: \(wallpaper.source)", "Source: \(wallpaper.source)"))
                        .nimeFont(size: 11, weight: .medium, design: .rounded)
                        .foregroundStyle(.secondary)

                    GlassButton(prominent: true) {
                        Task {
                            do {
                                let url = try await catalog.download(wallpaper)
                                model.install(openPosterBoardAfterward: false, engine: .hotd0g, archive: url)
                                selectedWallpaper = nil
                            } catch is CancellationError {
                            } catch {
                                catalog.customCatalogError = L("Не удалось скачать обои: \(error.localizedDescription)", "Could not download wallpapers: \(error.localizedDescription)")
                            }
                        }
                    } label: {
                        HStack(spacing: 8) {
                            if catalog.downloadingID == wallpaper.id || model.busy {
                                ProgressView().tint(.white)
                            } else {
                                Image(systemName: "arrow.down.circle.fill")
                            }
                            Text(catalog.downloadingID == wallpaper.id ? L("Скачиваю…", "Downloading…") : (model.busy ? L("Устанавливаю…", "Installing…") : L("Установить", "Install")))
                                .nimeFont(size: 14, weight: .semibold, design: .rounded)
                        }
                        .frame(maxWidth: .infinity, minHeight: 50)
                    }
                    .disabled(catalog.downloadingID != nil || model.busy)
                    .accessibilityIdentifier("community-install-wallpaper-button")

                    if !model.summary.isEmpty {
                        Text(model.summary)
                            .nimeFont(size: 11, weight: .medium, design: .rounded)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    GlassButton {
                        selectedWallpaper = nil
                    } label: {
                        Label(L("Отмена", "Cancel"), systemImage: "xmark")
                            .nimeFont(size: 12, weight: .semibold, design: .rounded)
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .accessibilityIdentifier("community-cancel-preview-button")

                    GlassButton {
                        model.reset(engine: .hotd0g)
                    } label: {
                        Label(L("Удалить установленные обои", "Remove installed wallpapers"), systemImage: "trash")
                            .nimeFont(size: 12, weight: .semibold, design: .rounded)
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .disabled(model.busy)
                }
                .padding(20)
                .frame(maxWidth: 720, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .center)
            }
            .nimeTransparentScrollSurface()
        }
    }
}
