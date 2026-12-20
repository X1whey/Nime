import SwiftUI
import Foundation

enum CacheRegion: String, CaseIterable, Identifiable {
    case caches
    case tmp

    var id: String { rawValue }

    var title: String {
        switch self {
        case .caches: return L("Library/Caches", "Library/Caches")
        case .tmp: return L("tmp", "tmp")
        }
    }

    func path(in containerPath: String) -> String {
        switch self {
        case .caches: return (containerPath as NSString).appendingPathComponent("Library/Caches")
        case .tmp: return (containerPath as NSString).appendingPathComponent("tmp")
        }
    }
}

struct CacheContainer: Identifiable, Equatable {
    let id: String
    let bundleID: String
    let path: String
    var cachesBytes: Int64
    var tmpBytes: Int64
    var accessible: Bool
    var hasCaches: Bool
    var hasTmp: Bool

    var displayName: String {
        bundleID.isEmpty ? L("Неизвестное приложение", "Unknown app") : bundleID
    }

    func bytes(for region: CacheRegion) -> Int64 {
        region == .caches ? cachesBytes : tmpBytes
    }

    func exists(_ region: CacheRegion) -> Bool {
        region == .caches ? hasCaches : hasTmp
    }
}

struct CleanReport: Equatable {
    let freedBytes: Int64
    let removedItems: Int
}

struct LargeFileItem: Identifiable, Equatable {
    let id: String
    let path: String
    let bundleID: String
    let region: String
    let bytes: Int64
}

enum CacheCleanerError: LocalizedError {
    case invalidTarget(String)
    case notFound(String)
    case notDirectory(String)
    case accessDenied(String)
    case io(String)

    var errorDescription: String? {
        switch self {
        case .invalidTarget(let path):
            return L("Удалять можно только содержимое Library/Caches и tmp. Путь отклонён: \(path)", "Only contents of Library/Caches and tmp can be removed. Path rejected: \(path)")
        case .notFound(let path):
            return L("Папка не найдена: \(path)", "Folder not found: \(path)")
        case .notDirectory(let path):
            return L("Путь не является папкой: \(path)", "Path is not a directory: \(path)")
        case .accessDenied(let detail):
            return L("Нет доступа Hotd0g к контейнеру: \(detail)", "Hotd0g has no access to the container: \(detail)")
        case .io(let detail):
            return L("Ошибка файловой системы: \(detail)", "File system error: \(detail)")
        }
    }
}

/// Read-only size scan plus explicit, confirmed cleanup of Library/Caches and tmp contents only.
final class CacheCleanerService {
    let fileManager: FileManager
    let usesGrants: Bool

    init(fileManager: FileManager = .default, usesGrants: Bool = true) {
        self.fileManager = fileManager
        self.usesGrants = usesGrants
    }

    // MARK: - Pure helpers

    static func isAllowedCleanTarget(_ path: String) -> Bool {
        guard path.hasPrefix("/") else { return false }
        let components = (path as NSString).pathComponents
        guard !components.contains(".."), !components.contains(".") else { return false }
        if components.last == "tmp" { return true }
        if components.count >= 2, components[components.count - 1] == "Caches", components[components.count - 2] == "Library" {
            return true
        }
        return false
    }

    static func directorySize(atPath path: String, fileManager: FileManager = .default) -> Int64 {
        var isDir: ObjCBool = false
        guard fileManager.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue else { return 0 }
        guard let enumerator = fileManager.enumerator(at: URL(fileURLWithPath: path),
                                                       includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey],
                                                       options: [], errorHandler: { _, _ in true }) else { return 0 }
        var total: Int64 = 0
        for case let url as URL in enumerator {
            guard let values = try? url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey]) else { continue }
            if values.isSymbolicLink == true { continue }
            if values.isRegularFile == true {
                total += Int64(values.fileSize ?? 0)
            }
        }
        return total
    }

    /// Deletes only the children of a validated Caches or tmp directory and reports bytes freed.
    @discardableResult
    func deleteContents(atPath path: String) throws -> CleanReport {
        guard Self.isAllowedCleanTarget(path) else {
            throw CacheCleanerError.invalidTarget(path)
        }
        var isDir: ObjCBool = false
        guard fileManager.fileExists(atPath: path, isDirectory: &isDir) else {
            throw CacheCleanerError.notFound(path)
        }
        guard isDir.boolValue else {
            throw CacheCleanerError.notDirectory(path)
        }
        let before = Self.directorySize(atPath: path, fileManager: fileManager)
        let children: [URL]
        do {
            children = try fileManager.contentsOfDirectory(at: URL(fileURLWithPath: path),
                                                           includingPropertiesForKeys: nil,
                                                           options: [])
        } catch {
            throw CacheCleanerError.io(error.localizedDescription)
        }
        var removed = 0
        for child in children {
            // Guard against a crafted symlink inside the directory: remove the link itself, never follow it.
            do {
                try fileManager.removeItem(at: child)
                removed += 1
            } catch {
                throw CacheCleanerError.io("\(child.lastPathComponent): \(error.localizedDescription)")
            }
        }
        let after = Self.directorySize(atPath: path, fileManager: fileManager)
        return CleanReport(freedBytes: max(0, before - after), removedItems: removed)
    }

    // MARK: - Container scan

    /// Scans local container paths without Hotd0g. Used by tests and by scanContainers after granting access.
    func scanLocalContainers(_ entries: [(uuid: String, bundleID: String, path: String)]) -> [CacheContainer] {
        entries.map { entry in
            let caches = CacheRegion.caches.path(in: entry.path)
            let tmp = CacheRegion.tmp.path(in: entry.path)
            var cachesDir: ObjCBool = false
            var tmpDir: ObjCBool = false
            let hasCaches = fileManager.fileExists(atPath: caches, isDirectory: &cachesDir) && cachesDir.boolValue
            let hasTmp = fileManager.fileExists(atPath: tmp, isDirectory: &tmpDir) && tmpDir.boolValue
            let cachesSize = hasCaches ? Self.directorySize(atPath: caches, fileManager: fileManager) : 0
            let tmpSize = hasTmp ? Self.directorySize(atPath: tmp, fileManager: fileManager) : 0
            let accessible = hasCaches || hasTmp
            return CacheContainer(id: entry.uuid, bundleID: entry.bundleID, path: entry.path,
                                  cachesBytes: cachesSize, tmpBytes: tmpSize,
                                  accessible: accessible, hasCaches: hasCaches, hasTmp: hasTmp)
        }
    }

    func scanContainers(progress: ((Int) -> Void)? = nil) -> [CacheContainer] {
        guard usesGrants else { return [] }
        if !Engine.connected { _ = Engine.connect() }
        let hints = Engine.inodeSweep().compactMap { $0["path"] as? String }
        let identities = Engine.containerIdentities(paths: hints)
        var result: [CacheContainer] = []
        for (index, identity) in identities.enumerated() {
            progress?(index)
            let path = identity.path
            guard !path.isEmpty else { continue }
            let caches = CacheRegion.caches.path(in: path)
            let tmp = CacheRegion.tmp.path(in: path)
            let access = withAccess(path: path) { () -> Bool in
                let cachesExists = fileManager.fileExists(atPath: caches)
                let tmpExists = fileManager.fileExists(atPath: tmp)
                return cachesExists || tmpExists
            }
            let accessible = (try? access.get()) ?? false
            var container = CacheContainer(id: identity.uuid.isEmpty ? (path as NSString).lastPathComponent : identity.uuid,
                                           bundleID: identity.identifier,
                                           path: path,
                                           cachesBytes: 0, tmpBytes: 0,
                                           accessible: accessible,
                                           hasCaches: false, hasTmp: false)
            if accessible {
                let scanned = withAccess(path: path) { () -> CacheContainer in
                    scanLocalContainers([(container.id, container.bundleID, path)]).first ?? container
                }
                if let value = try? scanned.get() {
                    container = value
                    container.accessible = true
                }
            }
            result.append(container)
        }
        result.sort { left, right in
            let leftTotal = left.cachesBytes + left.tmpBytes
            let rightTotal = right.cachesBytes + right.tmpBytes
            if leftTotal != rightTotal { return leftTotal > rightTotal }
            return left.displayName.localizedCaseInsensitiveCompare(right.displayName) == .orderedAscending
        }
        return result
    }

    func rescanSelected(_ containers: [CacheContainer]) -> [CacheContainer] {
        containers.map { container in
            if usesGrants {
                let scanned = withAccess(path: container.path) { () -> CacheContainer in
                    scanLocalContainers([(container.id, container.bundleID, container.path)]).first ?? container
                }
                return (try? scanned.get()) ?? container
            }
            return scanLocalContainers([(container.id, container.bundleID, container.path)]).first ?? container
        }
    }

    /// Removes Caches or tmp contents of one container after the caller confirms.
    func clean(container: CacheContainer, region: CacheRegion) throws -> CleanReport {
        let target = region.path(in: container.path)
        guard Self.isAllowedCleanTarget(target) else {
            throw CacheCleanerError.invalidTarget(target)
        }
        if usesGrants {
            let outcome = try withAccess(path: container.path) { () -> CleanReport in
                try deleteContents(atPath: target)
            }
            return try outcome.get()
        }
        return try deleteContents(atPath: target)
    }

    /// Finds files larger than the threshold inside accessible containers (Caches, tmp, Documents). Read-only.
    func findLargeFiles(containers: [CacheContainer], threshold: Int64, limit: Int = 100) -> [LargeFileItem] {
        var found: [LargeFileItem] = []
        for container in containers {
            let body: () -> Void = { [weak self] in
                guard let self else { return }
                let roots: [(String, String)] = [
                    (CacheRegion.caches.path(in: container.path), "Caches"),
                    (CacheRegion.tmp.path(in: container.path), "tmp"),
                    ((container.path as NSString).appendingPathComponent("Documents"), "Documents")
                ]
                for (root, region) in roots {
                    guard let enumerator = self.fileManager.enumerator(at: URL(fileURLWithPath: root),
                                                                         includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey],
                                                                         options: [], errorHandler: { _, _ in true }) else { continue }
                    for case let url as URL in enumerator {
                        guard let values = try? url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey]) else { continue }
                        guard values.isSymbolicLink != true, values.isRegularFile == true else { continue }
                        let size = Int64(values.fileSize ?? 0)
                        guard size >= threshold else { continue }
                        found.append(LargeFileItem(id: url.path, path: url.path,
                                                   bundleID: container.displayName,
                                                   region: region, bytes: size))
                    }
                }
            }
            if usesGrants {
                _ = withAccess(path: container.path) { body() }
            } else {
                body()
            }
        }
        found.sort { $0.bytes > $1.bytes }
        return Array(found.prefix(limit))
    }

    // MARK: - Hotd0g grants

    private struct Access {
        let handles: [Int64]
        let error: CacheCleanerError?

        func get() throws -> Bool {
            if let error { throw error }
            return true
        }
    }

    private func withAccess<T>(path: String, body: () throws -> T) -> Result<T, Error> {
        var handles: [Int64] = []
        defer {
            for handle in handles where handle >= 0 { Engine.releaseGrant(handle: handle) }
        }
        var granted = false
        var details: [String] = []
        let direct = Engine.grant(path: path)
        if direct.ok {
            if direct.handle >= 0 { handles.append(direct.handle) }
            granted = true
        } else {
            if direct.handle >= 0 { Engine.releaseGrant(handle: direct.handle) }
            details.append("bookmark: \(direct.detail)")
            let byInode = Engine.grantByInode(path: path)
            if byInode.ok {
                if byInode.handle >= 0 { handles.append(byInode.handle) }
                granted = true
            } else {
                if byInode.handle >= 0 { Engine.releaseGrant(handle: byInode.handle) }
                details.append("inode: \(byInode.detail)")
            }
        }
        guard granted else {
            return .failure(CacheCleanerError.accessDenied(details.joined(separator: " | ")))
        }
        do {
            return .success(try body())
        } catch {
            return .failure(error)
        }
    }
}

final class CacheCleanerModel: ObservableObject {
    @Published var containers: [CacheContainer] = []
    @Published var selected: Set<String> = []
    @Published var largeFiles: [LargeFileItem] = []
    @Published var thresholdMB: Int = 100
    @Published var scanning = false
    @Published var busy = false
    @Published var message: String?
    @Published var messageIsError = false
    @Published var showConfirmation = false
    @Published var freedTotal: Int64 = 0
    @Published var hasScanned = false

    let service = CacheCleanerService()

    static func selectionKey(uuid: String, region: CacheRegion) -> String {
        "\(uuid)|\(region.rawValue)"
    }

    func isSelected(_ container: CacheContainer, region: CacheRegion) -> Bool {
        selected.contains(Self.selectionKey(uuid: container.id, region: region))
    }

    func toggle(_ container: CacheContainer, region: CacheRegion) {
        let key = Self.selectionKey(uuid: container.id, region: region)
        if selected.contains(key) { selected.remove(key) } else { selected.insert(key) }
    }

    var selectedPairs: [(container: CacheContainer, region: CacheRegion)] {
        var pairs: [(CacheContainer, CacheRegion)] = []
        for container in containers {
            for region in CacheRegion.allCases where isSelected(container, region: region) && container.exists(region) {
                pairs.append((container, region))
            }
        }
        return pairs
    }

    var selectedBytes: Int64 {
        selectedPairs.reduce(0) { $0 + $1.container.bytes(for: $1.region) }
    }

    func scan() {
        guard !scanning, !busy else { return }
        scanning = true
        message = L("Ищу контейнеры приложений…", "Looking for app containers…")
        messageIsError = false
        DispatchQueue.global(qos: .userInitiated).async {
            let containers = self.service.scanContainers()
            DispatchQueue.main.async {
                self.scanning = false
                self.hasScanned = true
                self.containers = containers
                let validKeys = Set(containers.flatMap { container in
                    CacheRegion.allCases.filter { container.exists($0) }.map { Self.selectionKey(uuid: container.id, region: $0) }
                })
                self.selected = self.selected.intersection(validKeys)
                if containers.isEmpty {
                    self.message = L("Контейнеры не найдены. Проверь подключение Hotd0g и доступ к контейнерам.", "No containers found. Check Hotd0g connection and container access.")
                    self.messageIsError = true
                } else {
                    let count = containers.filter { $0.accessible }.count
                    self.message = L("Найдено контейнеров: \(containers.count), с доступом к Caches/tmp: \(count).", "Containers found: \(containers.count), with Caches/tmp access: \(count).")
                    self.messageIsError = false
                }
            }
        }
    }

    func cleanSelected() {
        guard !busy, !scanning else { return }
        let pairs = selectedPairs
        guard !pairs.isEmpty else {
            message = L("Выбери Caches или tmp хотя бы у одного контейнера.", "Select Caches or tmp for at least one container.")
            messageIsError = true
            return
        }
        busy = true
        message = L("Очищаю выбранные папки…", "Cleaning the selected folders…")
        messageIsError = false
        DispatchQueue.global(qos: .userInitiated).async {
            var freed: Int64 = 0
            var removed = 0
            var errors: [String] = []
            for pair in pairs {
                do {
                    let report = try self.service.clean(container: pair.container, region: pair.region)
                    freed += report.freedBytes
                    removed += report.removedItems
                } catch {
                    errors.append("\(pair.container.displayName) \(pair.region.title): \(error.localizedDescription)")
                }
            }
            let refreshed = self.service.rescanSelected(self.containers)
            DispatchQueue.main.async {
                self.busy = false
                self.containers = refreshed
                self.selected = self.selected.filter { key in
                    refreshed.contains { container in
                        CacheRegion.allCases.contains { region in
                            Self.selectionKey(uuid: container.id, region: region) == key && container.exists(region)
                        }
                    }
                }
                self.freedTotal += freed
                let size = ByteCountFormatter.string(fromByteCount: freed, countStyle: .file)
                if errors.isEmpty {
                    self.message = L("Освобождено \(size), удалено элементов: \(removed). Данные приложений вне Caches и tmp не тронуты.", "Freed \(size), items removed: \(removed). App data outside Caches and tmp was not touched.")
                    self.messageIsError = false
                } else {
                    self.message = L("Освобождено \(size), удалено элементов: \(removed). Ошибки: \(errors.joined(separator: "; "))", "Freed \(size), items removed: \(removed). Errors: \(errors.joined(separator: "; "))")
                    self.messageIsError = true
                }
                TweakOperationLog.shared.append("Чистка кэша: освобождено \(size), элементов \(removed), ошибок \(errors.count)")
            }
        }
    }

    func findLarge() {
        guard !scanning, !busy else { return }
        guard !containers.isEmpty else {
            message = L("Сначала найди контейнеры.", "Find containers first.")
            messageIsError = true
            return
        }
        scanning = true
        let threshold = Int64(thresholdMB) * 1024 * 1024
        let list = containers
        DispatchQueue.global(qos: .userInitiated).async {
            let files = self.service.findLargeFiles(containers: list, threshold: threshold)
            DispatchQueue.main.async {
                self.scanning = false
                self.largeFiles = files
                if files.isEmpty {
                    self.message = L("Файлов больше \(self.thresholdMB) МБ не найдено.", "No files larger than \(self.thresholdMB) MB found.")
                } else {
                    self.message = L("Найдено больших файлов: \(files.count). Список только для просмотра; удаление — через Caches/tmp выше.", "Large files found: \(files.count). The list is read-only; delete through Caches/tmp above.")
                }
                self.messageIsError = false
            }
        }
    }
}

struct CacheCleanerView: View {
    let onClose: () -> Void

    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var model = CacheCleanerModel()

    private var accentColor: Color { themeManager.accentColor }
    private var readableAccentText: Color { NIMEReadableTextColor.foreground(for: colorScheme) }

    var body: some View {
        TweakSheetScaffold(title: L("Чистка кэша", "Cache cleaner"),
                           subtitle: L("Контейнеры приложений, Library/Caches и tmp", "App containers, Library/Caches and tmp"),
                           info: TweakCatalog.cacheCleanerInfo,
                           identifier: "cache-cleaner-editor",
                           onClose: onClose) {
            Text(L("NIME только читает размеры. Удаление идёт только после явного подтверждения и только внутри Library/Caches и tmp. Данные приложений вне этих папок не удаляются.", "NIME only reads sizes. Deletion happens only after explicit confirmation and only inside Library/Caches and tmp. App data outside these folders is never removed."))
                .nimeFont(size: 12, weight: .medium, design: .rounded)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 10) {
                GlassButton(prominent: true) {
                    model.scan()
                } label: {
                    HStack(spacing: 8) {
                        if model.scanning { ProgressView().tint(.white) }
                        else { Image(systemName: "magnifyingglass") }
                        Text(model.scanning ? L("Сканирую…", "Scanning…") : L("Найти контейнеры", "Find containers"))
                            .nimeFont(size: 12, weight: .semibold, design: .rounded)
                    }
                    .frame(maxWidth: .infinity, minHeight: 46)
                }
                .disabled(model.scanning || model.busy)
                .accessibilityIdentifier("cache-scan-button")
            }

            if !model.containers.isEmpty {
                GlassCard {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(L("КОНТЕЙНЕРЫ", "CONTAINERS"))
                                .nimeFont(size: 9, weight: .bold, design: .rounded)
                                .foregroundStyle(readableAccentText)
                            Spacer()
                            Text(L("Выбрано: \(ByteCountFormatter.string(fromByteCount: model.selectedBytes, countStyle: .file))",
                                   "Selected: \(ByteCountFormatter.string(fromByteCount: model.selectedBytes, countStyle: .file))"))
                                .nimeFont(size: 10, weight: .semibold, design: .rounded)
                                .foregroundStyle(.secondary)
                                .accessibilityIdentifier("cache-selected-total")
                        }
                        ForEach(model.containers) { container in
                            containerRow(container)
                            if container != model.containers.last {
                                Rectangle().fill(Color.secondary.opacity(0.16)).frame(height: 1)
                            }
                        }
                    }
                }

                GlassButton(prominent: true) {
                    model.showConfirmation = true
                } label: {
                    Label(L("Очистить выбранное", "Clean selected"), systemImage: "trash")
                        .nimeFont(size: 13, weight: .semibold, design: .rounded)
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
                .disabled(model.selectedPairs.isEmpty || model.busy || model.scanning)
                .accessibilityIdentifier("cache-clean-button")
            }

            GlassCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text(L("БОЛЬШИЕ ФАЙЛЫ", "LARGE FILES"))
                        .nimeFont(size: 9, weight: .bold, design: .rounded)
                        .foregroundStyle(readableAccentText)
                    HStack(spacing: 8) {
                        ForEach([50, 100, 250, 500], id: \.self) { mb in
                            TweakCapsuleButton(title: "\(mb) МБ", destructive: false) {
                                model.thresholdMB = mb
                            }
                            .opacity(model.thresholdMB == mb ? 1 : 0.55)
                            .accessibilityIdentifier("cache-threshold-\(mb)")
                        }
                    }
                    GlassButton {
                        model.findLarge()
                    } label: {
                        Label(L("Найти большие файлы", "Find large files"), systemImage: "doc.text.magnifyingglass")
                            .nimeFont(size: 12, weight: .semibold, design: .rounded)
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .disabled(model.scanning || model.busy)
                    .accessibilityIdentifier("cache-find-large-button")
                    if !model.largeFiles.isEmpty {
                        ForEach(model.largeFiles) { file in
                            VStack(alignment: .leading, spacing: 2) {
                                HStack {
                                    Text(ByteCountFormatter.string(fromByteCount: file.bytes, countStyle: .file))
                                        .nimeFont(size: 11, weight: .bold, design: .rounded)
                                        .foregroundStyle(readableAccentText)
                                    Text("\(file.bundleID) · \(file.region)")
                                        .nimeFont(size: 9, weight: .medium, design: .rounded)
                                        .foregroundStyle(.secondary)
                                }
                                Text(file.path)
                                    .nimeFont(size: 9, weight: .regular, design: .monospaced)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                                    .truncationMode(.middle)
                            }
                            .padding(.vertical, 3)
                        }
                    }
                }
            }

            if model.freedTotal > 0 {
                Text(L("Всего освобождено за сеанс: \(ByteCountFormatter.string(fromByteCount: model.freedTotal, countStyle: .file))", "Total freed this session: \(ByteCountFormatter.string(fromByteCount: model.freedTotal, countStyle: .file))"))
                    .nimeFont(size: 11, weight: .semibold, design: .rounded)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("cache-freed-total")
            }

            if let message = model.message {
                TweakStatusText(message: message, isError: model.messageIsError, identifier: "cache-status-message")
            }
        }
        .confirmationDialog(L("Удалить содержимое выбранных папок?", "Delete contents of the selected folders?"),
                            isPresented: $model.showConfirmation, titleVisibility: .visible) {
            Button(L("Удалить содержимое Caches/tmp", "Delete Caches/tmp contents"), role: .destructive) {
                model.cleanSelected()
            }
            .accessibilityIdentifier("cache-confirm-clean-button")
            Button(L("Отмена", "Cancel"), role: .cancel) { }
            .accessibilityIdentifier("cache-cancel-clean-button")
        } message: {
            Text(L("Будет очищено: \(model.selectedPairs.count) папок, примерно \(ByteCountFormatter.string(fromByteCount: model.selectedBytes, countStyle: .file)). Сами папки и данные вне Caches/tmp останутся.", "Will clean: \(model.selectedPairs.count) folders, about \(ByteCountFormatter.string(fromByteCount: model.selectedBytes, countStyle: .file)). The folders themselves and data outside Caches/tmp stay."))
        }
        .onAppear {
            if !model.hasScanned && !model.scanning { model.scan() }
        }
    }

    private func containerRow(_ container: CacheContainer) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(container.displayName)
                        .nimeFont(size: 12, weight: .semibold, design: .rounded)
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                    Text(String(container.id.prefix(8)))
                        .nimeFont(size: 9, weight: .medium, design: .monospaced)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if !container.accessible {
                    TweakScopePill(text: L("нет доступа", "no access"), active: false)
                }
            }
            HStack(spacing: 8) {
                ForEach(CacheRegion.allCases) { region in
                    if container.exists(region) {
                        let selected = model.isSelected(container, region: region)
                        Button {
                            model.toggle(container, region: region)
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                Text("\(region.title) · \(ByteCountFormatter.string(fromByteCount: container.bytes(for: region), countStyle: .file))")
                                    .lineLimit(1)
                            }
                            .nimeFont(size: 10, weight: .semibold, design: .rounded)
                            .foregroundStyle(selected ? readableAccentText : .secondary)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6)
                            .background((selected ? accentColor : Color.secondary).opacity(0.14), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("cache-select-\(container.id)-\(region.rawValue)")
                    }
                }
            }
        }
        .padding(.vertical, 8)
    }
}
