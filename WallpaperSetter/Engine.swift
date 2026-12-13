import Foundation

/// Honest capability result. iOS has no public API for opening PosterBoard's
/// private container or installing wallpaper descriptors into it.
enum Engine {
    @discardableResult
    static func connect() -> (ok: Bool, detail: String) {
        (false, "iOS не предоставляет публичный API для подключения к контейнеру PosterBoard. Импорт файла доступен, прямая системная установка — нет.")
    }
}
