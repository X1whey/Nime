import Foundation

enum InstallEngine: String, CaseIterable, Identifiable {
    case automatic
    case class7
    case legacy

    var id: String { rawValue }

    var title: String {
        switch self {
        case .automatic: return "Авто"
        case .class7: return "Class-7 · исторический backend"
        case .legacy: return "Legacy · исторический backend"
        }
    }

    /// No backend is enabled: direct PosterBoard container access is not exposed by public iOS APIs.
    var detail: String {
        switch self {
        case .automatic:
            return "Автовыбор проверен: публично поддерживаемого backend для прямой записи в PosterBoard нет; операция остановится без изменения системных данных."
        case .class7:
            return "Отключён: прежний маршрут использовал непубличный Container Manager и sandbox extensions. App Group не даёт доступ к контейнеру PosterBoard."
        case .legacy:
            return "Отключён: прежний маршрут использовал закрытые системные сервисы. Публичного API для установки/очистки PosterBoard нет."
        }
    }
}

/// Safe boundary for system wallpaper operations.
/// The former backend depended on private frameworks and sandbox-extension APIs.
/// Keep imports and archive validation available, but fail closed for writes/cleanup.
final class Installer {
    enum InstallError: LocalizedError, Equatable {
        case unsupportedSystemAPI

        var errorDescription: String? {
            "iOS не предоставляет публичный API для прямой записи или очистки содержимого PosterBoard. Архив не установлен и системные данные не изменены. Используй поддерживаемый системный интерфейс для применения обоев."
        }
    }

    struct Report {
        var installed: Int = 0
        var providers: [String] = []
        var warnings: [String] = []
        var descriptorsTotal: Int = 0
    }

    private let log: (String) -> Void

    init(log: @escaping (String) -> Void) {
        self.log = log
    }

    func install(archive: URL, engine: InstallEngine = .automatic) throws -> Report {
        log("выбран backend: \(engine.title)")
        log(engine.detail)
        log("установка остановлена: публичный API записи в PosterBoard отсутствует; файл и системное хранилище не изменены")
        throw InstallError.unsupportedSystemAPI
    }

    func reset(engine: InstallEngine = .automatic) throws {
        log("выбран backend очистки: \(engine.title)")
        log(engine.detail)
        log("очистка остановлена: публичный API PosterBoard отсутствует; системные данные не изменены")
        throw InstallError.unsupportedSystemAPI
    }
}
