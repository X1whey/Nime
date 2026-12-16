import Foundation

enum AppLanguage: String, CaseIterable, Identifiable {
    case ru
    case en

    var id: String { rawValue }

    var title: String {
        switch self {
        case .ru: return "Русский"
        case .en: return "English"
        }
    }

    /// Follow the device language automatically. Russian when the system prefers Russian, otherwise English.
    static var system: AppLanguage {
        let preferred = Locale.preferredLanguages.first ?? Locale.current.identifier
        return preferred.lowercased().hasPrefix("ru") ? .ru : .en
    }

    static var current: AppLanguage { system }
}

/// Lightweight two-language helper. Every call passes Russian first and English second.
func L(_ ru: String, _ en: String) -> String {
    AppLanguage.current == .en ? en : ru
}
