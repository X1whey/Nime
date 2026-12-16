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

    static var current: AppLanguage {
        AppLanguage(rawValue: UserDefaults.standard.string(forKey: "appLanguage") ?? "ru") ?? .ru
    }
}

/// Lightweight two-language helper. Every call passes Russian first and English second.
func L(_ ru: String, _ en: String) -> String {
    AppLanguage.current == .en ? en : ru
}
