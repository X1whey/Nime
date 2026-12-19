import SwiftUI
import UIKit
import Combine

struct PasscodeCatalogTheme: Identifiable, Decodable {
    let name: String
    let description: String?
    let url: String
    let preview: String?
    let version: String?
    let contact: [String: String]?
    let authors: String?

    var id: String { url }

    var authorLine: String {
        if let contact, !contact.isEmpty {
            return contact
                .sorted { $0.key < $1.key }
                .map { "\($0.key): \($0.value)" }
                .joined(separator: " · ")
        }
        return authors?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }
}

struct PasscodeCatalogRepository: Decodable {
    let repo_name: String?
    let repo_author: String?
    let repo_icon: String?
    let themes: [PasscodeCatalogTheme]
}

@MainActor
final class PasscodeCatalogModel: ObservableObject {
    @Published var repositoryName: String = "Cowabunga"
    @Published var repositoryAuthor: String = "leminlimez"
    @Published var repositoryIcon: String?
    @Published var themes: [PasscodeCatalogTheme] = []
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var downloadingID: String?

    private struct CatalogSource {
        let url: URL
        let fallbackName: String
        let fallbackAuthor: String
    }

    private let sources: [CatalogSource] = [
        CatalogSource(
            url: URL(string: "https://raw.githubusercontent.com/neonmodder123/theme-repo/refs/heads/main/passcode-themes.json")!,
            fallbackName: "Cowabunga",
            fallbackAuthor: "leminlimez"
        ),
        CatalogSource(
            url: URL(string: "https://raw.githubusercontent.com/sourcelocation/Cowabunga-theme-repo/main/passcode-themes.json")!,
            fallbackName: "Cowabunga theme repo",
            fallbackAuthor: "sourcelocation"
        ),
        CatalogSource(
            url: URL(string: "https://raw.githubusercontent.com/leminlimez/Cowabunga-explore-repo/main/passcode-themes.json")!,
            fallbackName: "Cowabunga explore repo",
            fallbackAuthor: "leminlimez"
        ),
        CatalogSource(
            url: URL(string: "https://raw.githubusercontent.com/SerStars/Nugget-Wallpapers/main/wallpapers-passthemes.json")!,
            fallbackName: "Nugget Wallpapers",
            fallbackAuthor: "SerStars"
        )
    ]
    private var activeBaseURL = URL(string: "https://raw.githubusercontent.com/neonmodder123/theme-repo/refs/heads/main/")!
    private var hasLoaded = false

    var baseURL: URL { activeBaseURL }

    func absoluteURL(_ path: String?) -> URL? {
        guard let path, !path.isEmpty else { return nil }
        let candidate: URL?
        if let direct = URL(string: path), direct.scheme != nil {
            candidate = direct
        } else {
            candidate = URL(string: path, relativeTo: activeBaseURL)?.absoluteURL
        }
        guard let url = candidate, url.scheme?.lowercased() == "https" else { return nil }
        return url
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
            for source in sources {
                do {
                    var request = URLRequest(url: source.url)
                    request.timeoutInterval = 20
                    request.cachePolicy = .reloadIgnoringLocalCacheData
                    let (data, response) = try await URLSession.shared.data(for: request)
                    guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                        throw URLError(.badServerResponse)
                    }
                    let decoded = try Self.decode(data, source: source)
                    repositoryName = decoded.repoName ?? source.fallbackName
                    repositoryAuthor = decoded.repoAuthor ?? source.fallbackAuthor
                    repositoryIcon = decoded.repoIcon
                    activeBaseURL = source.url.deletingLastPathComponent()
                    themes = decoded.themes
                    hasLoaded = true
                    errorMessage = nil
                    isLoading = false
                    return
                } catch {
                    continue
                }
            }
            errorMessage = L("Не удалось загрузить каталог тем. Проверь интернет и попробуй ещё раз.", "Could not load the theme catalog. Check your connection and try again.")
            isLoading = false
        }
    }

    private static func decode(_ data: Data, source: CatalogSource) throws -> (repoName: String?, repoAuthor: String?, repoIcon: String?, themes: [PasscodeCatalogTheme]) {
        if let repository = try? JSONDecoder().decode(PasscodeCatalogRepository.self, from: data) {
            return (repository.repo_name, repository.repo_author, repository.repo_icon, repository.themes)
        }
        let themes = try JSONDecoder().decode([PasscodeCatalogTheme].self, from: data)
        return (source.fallbackName, source.fallbackAuthor, nil, themes)
    }

    private var downloadTask: Task<URL, Error>?
    private var downloadGeneration = 0

    func download(_ theme: PasscodeCatalogTheme) async throws -> URL {
        downloadTask?.cancel()
        downloadGeneration &+= 1
        let generation = downloadGeneration
        downloadingID = theme.id
        let task = Task<URL, Error> { [weak self] in
            guard let self else { throw CancellationError() }
            return try await self.performDownload(theme)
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

    private func performDownload(_ theme: PasscodeCatalogTheme) async throws -> URL {
        guard let remoteURL = absoluteURL(theme.url) else {
            throw PasscodeThemeEditorError(message: L("Некорректная ссылка темы в каталоге.", "The catalog theme has an invalid link."))
        }
        var request = URLRequest(url: remoteURL)
        request.timeoutInterval = 45
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode), !data.isEmpty else {
            throw URLError(.badServerResponse)
        }
        let cleanedName = theme.name
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: "\\", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .components(separatedBy: .controlCharacters).joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let safeName = (cleanedName == "." || cleanedName == "..") ? "" : cleanedName
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("NimePasscodeCatalog", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let destination = directory.appendingPathComponent((safeName.isEmpty ? "CatalogTheme" : safeName) + ".passthm")
        try data.write(to: destination, options: .atomic)
        return destination
    }
}

struct PasscodeCatalogView: View {
    @StateObject private var catalog = PasscodeCatalogModel()
    @Environment(\.dismiss) private var dismiss
    let accentColor: Color
    let onPickArchive: (URL) -> Void

    @State private var query = ""

    private var filteredThemes: [PasscodeCatalogTheme] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return catalog.themes }
        return catalog.themes.filter { theme in
            theme.name.lowercased().contains(needle)
                || (theme.description ?? "").lowercased().contains(needle)
                || theme.authorLine.lowercased().contains(needle)
        }
    }

    var body: some View {
        ZStack {
            ThemeBackground(accent: accentColor)
                .ignoresSafeArea()
            VStack(spacing: 0) {
                header
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 14) {
                        repositoryCard
                        searchField
                        if let error = catalog.errorMessage {
                            errorCard(error)
                        }
                        if catalog.isLoading && catalog.themes.isEmpty {
                            loadingCard
                        } else if filteredThemes.isEmpty {
                            emptyCard
                        } else {
                            LazyVStack(spacing: 12) {
                                ForEach(filteredThemes) { theme in
                                    themeCard(theme)
                                }
                            }
                        }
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

    private var header: some View {
        HStack(spacing: 12) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.down")
                    .nimeFont(size: 14, weight: .bold)
                    .foregroundStyle(.primary)
                    .frame(width: 38, height: 38)
                    .background(Color.primary.opacity(0.08), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L("Закрыть", "Close"))
            VStack(alignment: .leading, spacing: 1) {
                Text(L("Каталог тем пароля", "Passcode theme catalog"))
                    .nimeFont(size: 18, weight: .bold, design: .rounded)
                    .foregroundStyle(.primary)
                Text(L("Выбери тему и она откроется для предпросмотра", "Pick a theme and it opens for preview"))
                    .nimeFont(size: 10, weight: .medium, design: .rounded)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                catalog.load()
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
                    if let iconURL = catalog.absoluteURL(catalog.repositoryIcon) {
                        AsyncImage(url: iconURL) { image in
                            image.resizable().scaledToFill()
                        } placeholder: {
                            Image(systemName: "square.grid.2x2.fill")
                                .foregroundStyle(accentColor)
                        }
                    } else {
                        Image(systemName: "square.grid.2x2.fill")
                            .foregroundStyle(accentColor)
                    }
                }
                .frame(width: 40, height: 40)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                VStack(alignment: .leading, spacing: 2) {
                    Text(catalog.repositoryName)
                        .nimeFont(size: 13, weight: .semibold, design: .rounded)
                        .foregroundStyle(.primary)
                    Text(L("Репозиторий тем · \(catalog.themes.count) тем", "Theme repository · \(catalog.themes.count) themes"))
                        .nimeFont(size: 10, weight: .medium, design: .rounded)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
        }
    }

    private var searchField: some View {
        HStack(spacing: 9) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .font(.footnote)
            TextField(L("Поиск темы или автора", "Search theme or author"), text: $query)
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
                Text(L("Загружаю каталог тем…", "Loading theme catalog…"))
                    .nimeFont(size: 12, weight: .medium, design: .rounded)
                    .foregroundStyle(.secondary)
                Spacer()
            }
        }
    }

    private var emptyCard: some View {
        GlassCard(surface: .quiet) {
            VStack(alignment: .leading, spacing: 5) {
                Text(query.isEmpty ? L("Каталог пуст", "The catalog is empty") : L("Ничего не найдено", "Nothing found"))
                    .nimeFont(size: 13, weight: .semibold, design: .rounded)
                    .foregroundStyle(.primary)
                Text(query.isEmpty ? L("Попробуй обновить каталог позже.", "Try refreshing the catalog later.") : L("Измени запрос поиска.", "Change your search."))
                    .nimeFont(size: 11, weight: .medium, design: .rounded)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func themeCard(_ theme: PasscodeCatalogTheme) -> some View {
        GlassCard(surface: .quiet) {
            HStack(alignment: .top, spacing: 12) {
                previewImage(theme)
                VStack(alignment: .leading, spacing: 4) {
                    Text(theme.name)
                        .nimeFont(size: 14, weight: .semibold, design: .rounded)
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                    if let description = theme.description, !description.isEmpty {
                        Text(description)
                            .nimeFont(size: 10, weight: .medium, design: .rounded)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if !theme.authorLine.isEmpty {
                        Text(theme.authorLine)
                            .nimeFont(size: 9, weight: .medium, design: .rounded)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Button {
                        Task {
                            do {
                                let url = try await catalog.download(theme)
                                onPickArchive(url)
                                dismiss()
                            } catch is CancellationError {
                                // A newer download request replaced this one.
                            } catch {
                                catalog.errorMessage = L("Не удалось скачать тему: \(error.localizedDescription)", "Could not download the theme: \(error.localizedDescription)")
                            }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            if catalog.downloadingID == theme.id {
                                ProgressView()
                                    .scaleEffect(0.75)
                            } else {
                                Image(systemName: "arrow.down.circle.fill")
                            }
                            Text(catalog.downloadingID == theme.id ? L("Скачиваю…", "Downloading…") : L("Скачать .passthm", "Download .passthm"))
                                .nimeFont(size: 11, weight: .semibold, design: .rounded)
                        }
                        .foregroundStyle(accentColor)
                        .padding(.horizontal, 11)
                        .frame(minHeight: 32)
                        .background(accentColor.opacity(0.13), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(catalog.downloadingID != nil)
                    .padding(.top, 3)
                }
                Spacer(minLength: 0)
            }
        }
    }

    private func previewImage(_ theme: PasscodeCatalogTheme) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.primary.opacity(0.065))
            if let url = catalog.absoluteURL(theme.preview) {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                    case .failure:
                        Image(systemName: "key.fill")
                            .foregroundStyle(.secondary)
                    default:
                        ProgressView()
                    }
                }
            } else {
                Image(systemName: "key.fill")
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 58, height: 78)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.white.opacity(0.12), lineWidth: 1)
        )
    }
}
