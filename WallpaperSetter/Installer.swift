import Foundation

enum InstallEngine: String, CaseIterable, Identifiable {
    case automatic

    var id: String { rawValue }
    var title: String { "Недоступно через публичный API" }
    var detail: String {
        "iOS не разрешает сторонним приложениям записывать файлы в контейнер PosterBoard. Импорт и проверка архива доступны; применить обои нужно системным интерфейсом."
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
        log("установка остановлена: публичный API записи в PosterBoard отсутствует; файл и системное хранилище не изменены")
        throw InstallError.unsupportedSystemAPI
    }

    func reset(engine: InstallEngine = .automatic) throws {
        log("очистка остановлена: публичный API PosterBoard отсутствует; системные данные не изменены")
        throw InstallError.unsupportedSystemAPI
    }
}
