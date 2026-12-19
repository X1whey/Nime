import Foundation

/// Пути PosterBoard и его расширений.
///
/// Раскладка на устройстве:
///   /var/mobile/Library/Application Support/PRBPosterExtensionDataStore/<N>/
///       Extensions/<provider-id>/descriptors/<UUID>/...
/// Номер структуры сначала определяется по реально существующему каталогу; fallback-значение зависит от версии системы.
enum Posterboard {

    static let appSupport = "/private/var/mobile/Library/Application Support"
    static let storeRoot  = "/private/var/mobile/Library/Application Support/PRBPosterExtensionDataStore"
    // On current iOS releases PosterBoard owns a separate app container. Hotd0g
    // locates the live store rather than assuming the legacy global Library path.
    private(set) static var activeStoreRoot = storeRoot
    private(set) static var activeContainerAccessRoot: String?
    static let library    = "/private/var/mobile/Library"

    static func selectStoreRoot(_ path: String, containerAccessRoot: String? = nil) {
        activeStoreRoot = path
        activeContainerAccessRoot = containerAccessRoot
    }

    struct Provider {
        let title: String
        let id: String
    }

    static let providers: [Provider] = [
        Provider(title: "Коллекции (WallpaperKit)", id: "com.apple.WallpaperKit.CollectionsPoster"),
        Provider(title: "Mercury", id: "com.apple.MercuryPoster"),
        Provider(title: "Фото и видео", id: "com.apple.PhotosUIPrivate.PhotosPosterProvider"),
        Provider(title: "Коллекции (Posters)", id: "com.apple.Posters.CollectionsPosterApp"),
        Provider(title: "Mercury (Posters)", id: "com.apple.Posters.MercuryPosterApp")
    ]

    /// Modern iOS 18+ extension container paired with the legacy provider.
    static func modernProvider(for provider: String) -> String? {
        switch provider {
        case "com.apple.WallpaperKit.CollectionsPoster":
            return "com.apple.Posters.CollectionsPosterApp"
        case "com.apple.MercuryPoster":
            return "com.apple.Posters.MercuryPosterApp"
        default:
            return nil
        }
    }

    /// Запасные варианты номера структуры, если каталог ещё не читается.
    static let fallbackVersions = ["61", "59", "58", "57"]

    /// Определяет номер структуры по реально существующим каталогам. Требует уже выданного доступа.
    static func detectVersion() -> String {
        let fm = FileManager.default
        if let items = try? fm.contentsOfDirectory(atPath: activeStoreRoot) {
            let numeric = items.filter { !$0.isEmpty && $0.allSatisfy(\.isNumber) }
            if let maxVersion = numeric.max(by: { (Int($0) ?? 0) < (Int($1) ?? 0) }) {
                return maxVersion
            }
        }
        let os = ProcessInfo.processInfo.operatingSystemVersion
        return os.majorVersion >= 17 ? "61" : "59"
    }

    static func versionRoot(_ version: String) -> String {
        "\(activeStoreRoot)/\(version)"
    }

    static func extensionsRoot(_ version: String) -> String {
        "\(versionRoot(version))/Extensions"
    }

    static func descriptorsRoot(version: String, provider: String) -> String {
        "\(extensionsRoot(version))/\(provider)/descriptors"
    }

    /// Все каталоги, доступ к которым имеет смысл просить (от узкого к широкому).
    static func accessCandidates(version: String) -> [String] {
        var list: [String] = []
        for provider in providers {
            list.append("\(extensionsRoot(version))/\(provider.id)")
        }
        list.append(versionRoot(version))
        list.append(activeStoreRoot)
        list.append(appSupport)
        list.append(library)
        return list
    }

    static func descriptorCount(version: String) -> Int {
        var total = 0
        for provider in providers {
            let path = descriptorsRoot(version: version, provider: provider.id)
            if let items = try? FileManager.default.contentsOfDirectory(atPath: path) {
                total += items.filter { !$0.hasPrefix(".") }.count
            }
        }
        return total
    }

    /// Свободное место под новые обои: PosterBoard стабильно держит до 10 дескрипторов.
    static let softLimit = 10
}
