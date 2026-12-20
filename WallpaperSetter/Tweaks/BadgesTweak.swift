import SwiftUI
import UIKit
import UserNotifications

enum BadgeNumber {
    static let allowed = 0...9999

    /// Accepts only whole non-negative numbers in the allowed range. Empty, fractional and negative input is rejected.
    static func parse(_ text: String) -> Int? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard trimmed.unicodeScalars.allSatisfy({ $0.value >= 48 && $0.value <= 57 }) else { return nil }
        guard let value = Int(trimmed), allowed.contains(value) else { return nil }
        return value
    }
}

enum BadgeError: LocalizedError {
    case invalidValue
    case denied
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .invalidValue:
            return L("Введи целое число от 0 до 9999.", "Enter a whole number from 0 to 9999.")
        case .denied:
            return L("Доступ к бейджам запрещён в настройках уведомлений NIME. Открой «Настройки», разреши «Значки» и вернись сюда.", "Badge access is disabled in NIME notification settings. Open Settings, allow Badges and come back.")
        case .failed(let detail):
            return L("Не удалось изменить бейдж NIME: \(detail)", "Could not change the NIME badge: \(detail)")
        }
    }
}

/// Real badge control for the NIME icon via UserNotifications. Never requests sounds or banners.
enum BadgeService {
    static let lastValueKey = "nime.badge.nime.last"
    static let previousValueKey = "nime.badge.nime.previous"

    static func storedLastValue(defaults: UserDefaults = .standard) -> Int? {
        guard defaults.object(forKey: lastValueKey) != nil else { return nil }
        return defaults.integer(forKey: lastValueKey)
    }

    static func storedPreviousValue(defaults: UserDefaults = .standard) -> Int? {
        guard defaults.object(forKey: previousValueKey) != nil else { return nil }
        return defaults.integer(forKey: previousValueKey)
    }

    static func recordSuccess(_ value: Int, defaults: UserDefaults = .standard) {
        if let last = storedLastValue(defaults: defaults), last != value {
            defaults.set(last, forKey: previousValueKey)
        }
        defaults.set(value, forKey: lastValueKey)
    }

    /// Applies the badge. Requested permission is badge-only and only when the status is not determined.
    static func setBadge(_ value: Int, defaults: UserDefaults = .standard,
                         completion: @escaping (Result<Int, Error>) -> Void) {
        guard BadgeNumber.allowed.contains(value) else {
            completion(.failure(BadgeError.invalidValue))
            return
        }
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            switch settings.authorizationStatus {
            case .notDetermined:
                center.requestAuthorization(options: [.badge]) { granted, error in
                    if let error {
                        DispatchQueue.main.async { completion(.failure(BadgeError.failed(error.localizedDescription))) }
                        return
                    }
                    guard granted else {
                        DispatchQueue.main.async { completion(.failure(BadgeError.denied)) }
                        return
                    }
                    center.getNotificationSettings { refreshed in
                        guard refreshed.badgeSetting != .disabled else {
                            DispatchQueue.main.async { completion(.failure(BadgeError.denied)) }
                            return
                        }
                        apply(value, center: center, defaults: defaults, completion: completion)
                    }
                }
            case .denied:
                DispatchQueue.main.async { completion(.failure(BadgeError.denied)) }
            default:
                guard settings.badgeSetting != .disabled else {
                    DispatchQueue.main.async { completion(.failure(BadgeError.denied)) }
                    return
                }
                apply(value, center: center, defaults: defaults, completion: completion)
            }
        }
    }

    private static func apply(_ value: Int, center: UNUserNotificationCenter, defaults: UserDefaults,
                              completion: @escaping (Result<Int, Error>) -> Void) {
        if #available(iOS 16.0, *) {
            center.setBadgeCount(value) { error in
                DispatchQueue.main.async {
                    if let error {
                        completion(.failure(BadgeError.failed(error.localizedDescription)))
                    } else {
                        recordSuccess(value, defaults: defaults)
                        completion(.success(value))
                    }
                }
            }
        } else {
            DispatchQueue.main.async {
                UIApplication.shared.applicationIconBadgeNumber = value
                recordSuccess(value, defaults: defaults)
                completion(.success(value))
            }
        }
    }
}

/// Local mock badges shown only inside NIME. Clearing or restoring the mock never calls BadgeService.
struct LayoutBadgeStore {
    static let draftsKey = "nime.badge.layout.drafts"
    static let previousKey = "nime.badge.layout.previous"

    let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func loadDrafts() -> [String: String] {
        (defaults.dictionary(forKey: Self.draftsKey) as? [String: String]) ?? [:]
    }

    func saveDrafts(_ drafts: [String: String]) {
        let sanitized = drafts.reduce(into: [String: String]()) { result, pair in
            let text = Self.sanitize(pair.value)
            if !text.isEmpty { result[pair.key] = text }
        }
        defaults.set(sanitized, forKey: Self.draftsKey)
    }

    /// Saves the current drafts as the predecessor so they can be restored.
    func clearMock() {
        let current = loadDrafts()
        defaults.set(current, forKey: Self.previousKey)
        defaults.removeObject(forKey: Self.draftsKey)
    }

    func hasPreviousMock() -> Bool {
        defaults.dictionary(forKey: Self.previousKey) != nil
    }

    func restoreMock() {
        guard let previous = defaults.dictionary(forKey: Self.previousKey) as? [String: String] else { return }
        defaults.set(previous, forKey: Self.draftsKey)
        defaults.removeObject(forKey: Self.previousKey)
    }

    /// Mock badge text is limited to 4 characters and a single line.
    static func sanitize(_ text: String) -> String {
        let singleLine = text.replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\r", with: " ")
        let trimmed = singleLine.trimmingCharacters(in: .whitespacesAndNewlines)
        return String(trimmed.prefix(4))
    }
}

struct BadgeEditorView: View {
    let onClose: () -> Void

    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.openURL) private var openURL

    @State private var mode: Mode = .nime
    @State private var numberText = ""
    @State private var busy = false
    @State private var message: String?
    @State private var messageIsError = false
    @State private var showSettingsButton = false
    @State private var layoutDrafts: [String: String] = [:]
    @State private var previousDrafts: [String: String]?
    @State private var layoutMessage: String?
    @State private var layoutMessageIsError = false

    private let store = LayoutBadgeStore()
    private let mockApps: [(id: String, name: String, symbol: String, color: Color)] = [
        ("mail", L("Почта", "Mail"), "envelope.fill", .blue),
        ("messages", L("Сообщения", "Messages"), "message.fill", .green),
        ("photos", L("Фото", "Photos"), "photo.fill", .orange),
        ("calendar", L("Календарь", "Calendar"), "calendar", .red),
        ("notes", L("Заметки", "Notes"), "note.text", .yellow),
        ("maps", L("Карты", "Maps"), "map.fill", .teal),
        ("clock", L("Часы", "Clock"), "clock.fill", .black),
        ("settings", L("Настройки", "Settings"), "gearshape.fill", .gray)
    ]

    private enum Mode: String, CaseIterable, Identifiable {
        case nime
        case mock
        var id: String { rawValue }
        var title: String {
            switch self {
            case .nime: return L("Бейдж NIME", "NIME badge")
            case .mock: return L("Макет значков", "Icon mock")
            }
        }
    }

    private var accentColor: Color { themeManager.accentColor }

    var body: some View {
        TweakSheetScaffold(title: L("Бейджи на иконках", "Icon badges"),
                           subtitle: L("Число на значке NIME и локальный макет с текстовыми бейджами", "A number on the NIME icon and a local mock with text badges"),
                           info: TweakCatalog.badgesInfo,
                           identifier: "badges-editor",
                           onClose: onClose) {
            Text(L("Через UserNotifications NIME меняет только число на своём значке. Текстовые бейджи и массовая очистка показаны в локальном макете и не трогают чужие приложения.", "UserNotifications only lets NIME change the number on its own icon. Text badges and bulk clearing live in a local mock and do not touch other apps."))
                .nimeFont(size: 12, weight: .medium, design: .rounded)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Picker("", selection: $mode) {
                ForEach(Mode.allCases) { item in
                    Text(item.title).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("badges-mode-picker")

            if mode == .nime {
                nimeSection
            } else {
                mockSection
            }
        }
    }

    private var nimeSection: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 12) {
                Text(L("ЧИСЛО НА ЗНАЧКЕ NIME", "NUMBER ON THE NIME ICON"))
                    .nimeFont(size: 9, weight: .bold, design: .rounded)
                    .foregroundStyle(NIMEReadableTextColor.foreground(for: colorScheme))

                if let last = BadgeService.storedLastValue() {
                    Text(L("Последнее успешное значение: \(last). Предшественник: \(BadgeService.storedPreviousValue().map(String.init) ?? "неизвестен"). Это история NIME, а не копия системного состояния.", "Last successful value: \(last). Predecessor: \(BadgeService.storedPreviousValue().map(String.init) ?? "unknown"). This is NIME history, not a copy of the system state."))
                        .nimeFont(size: 12, weight: .medium, design: .rounded)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text(L("Исходное значение значка неизвестно, поэтому доступен только сброс в 0.", "The original badge value is unknown, so only a reset to 0 is available."))
                        .nimeFont(size: 10, weight: .medium, design: .rounded)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                TextField(L("Число 0…9999", "Number 0 to 9999"), text: $numberText)
                    .keyboardType(.numberPad)
                    .textInputAutocapitalization(.never)
                    .nimeFont(size: 13, weight: .medium, design: .rounded)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 42)
                    .background(Color.secondary.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .disabled(busy)
                    .accessibilityIdentifier("badges-number-field")

                HStack(spacing: 10) {
                    GlassButton(prominent: true) {
                        applyNumber(numberText)
                    } label: {
                        Text(busy ? L("Применяю…", "Applying…") : L("Применить число", "Apply number"))
                            .nimeFont(size: 12, weight: .semibold, design: .rounded)
                            .frame(maxWidth: .infinity, minHeight: 46)
                    }
                    .disabled(busy || numberText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("badges-apply-button")

                    GlassButton {
                        numberText = "0"
                        applyNumber("0")
                    } label: {
                        Text(L("Сброс 0", "Reset to 0"))
                            .nimeFont(size: 12, weight: .semibold, design: .rounded)
                            .padding(.horizontal, 4)
                            .frame(minHeight: 46)
                    }
                    .disabled(busy)
                    .accessibilityIdentifier("badges-reset-button")
                }

                if let message {
                    TweakStatusText(message: message, isError: messageIsError, identifier: "badges-status-message")
                }
                if showSettingsButton {
                    GlassButton {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            openURL(url)
                        }
                    } label: {
                        Label(L("Открыть настройки NIME", "Open NIME settings"), systemImage: "gearshape.fill")
                            .nimeFont(size: 12, weight: .semibold, design: .rounded)
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .accessibilityIdentifier("badges-open-settings-button")
                }

                Text(L("9999 — максимум поля. 0 очищает значок. Дробные и отрицательные числа отклоняются.", "9999 is the field maximum. 0 clears the icon. Fractions and negative numbers are rejected."))
                    .nimeFont(size: 10, weight: .medium, design: .rounded)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func applyNumber(_ text: String) {
        guard !busy else { return }
        guard let value = BadgeNumber.parse(text) else {
            message = BadgeError.invalidValue.localizedDescription
            messageIsError = true
            showSettingsButton = false
            return
        }
        busy = true
        message = nil
        showSettingsButton = false
        BadgeService.setBadge(value) { result in
            busy = false
            switch result {
            case .success(let applied):
                numberText = String(applied)
                message = applied == 0
                    ? L("Бейдж NIME очищен.", "NIME badge cleared.")
                    : L("Бейдж NIME установлен: \(applied).", "NIME badge set: \(applied).")
                messageIsError = false
                TweakOperationLog.shared.append("Бейджи: значение NIME — \(applied)")
            case .failure(let error):
                message = error.localizedDescription
                messageIsError = true
                if let badgeError = error as? BadgeError, case .denied = badgeError {
                    showSettingsButton = true
                } else {
                    showSettingsButton = false
                }
                TweakOperationLog.shared.append("Бейджи: ошибка — \(error.localizedDescription)")
            }
        }
    }

    private var mockSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            TweakWarningBlock(text: L("Это локальный макет внутри NIME. Текст на чужих значках не появляется на рабочем столе и не меняет уведомления.", "This is a local mock inside NIME. Text on other icons does not appear on the home screen and does not change notifications."))

            GlassCard {
                VStack(alignment: .leading, spacing: 12) {
                    Text(L("ПРЕДПРОСМОТР МАКЕТА", "MOCK PREVIEW"))
                        .nimeFont(size: 9, weight: .bold, design: .rounded)
                        .foregroundStyle(NIMEReadableTextColor.foreground(for: colorScheme))
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 64), spacing: 12)], spacing: 14) {
                        ForEach(mockApps, id: \.id) { app in
                            mockIcon(app)
                        }
                    }
                }
            }

            GlassCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text(L("ТЕКСТ БЕЙДЖЕЙ В МАКЕТЕ", "MOCK BADGE TEXT"))
                        .nimeFont(size: 9, weight: .bold, design: .rounded)
                        .foregroundStyle(NIMEReadableTextColor.foreground(for: colorScheme))
                    ForEach(mockApps, id: \.id) { app in
                        HStack(spacing: 10) {
                            Text(app.name)
                                .nimeFont(size: 12, weight: .semibold, design: .rounded)
                                .frame(width: 104, alignment: .leading)
                            TextField(L("До 4 символов", "Up to 4 chars"), text: draftBinding(app.id))
                                .nimeFont(size: 12, weight: .medium, design: .rounded)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .padding(.horizontal, 10)
                                .frame(minHeight: 36)
                                .background(Color.secondary.opacity(0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .accessibilityIdentifier("badges-mock-field-\(app.id)")
                        }
                    }
                }
            }

            HStack(spacing: 10) {
                GlassButton(prominent: true) {
                    store.saveDrafts(layoutDrafts)
                    previousDrafts = nil
                    layoutMessage = L("Черновик макета сохранён на этом устройстве.", "Mock draft saved on this device.")
                    layoutMessageIsError = false
                } label: {
                    Label(L("Сохранить черновик", "Save draft"), systemImage: "checkmark")
                        .nimeFont(size: 12, weight: .semibold, design: .rounded)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .accessibilityIdentifier("badges-save-draft-button")

                GlassButton {
                    layoutDrafts = [:]
                    store.clearMock()
                    previousDrafts = nil
                    layoutMessage = L("Макет очищен. Предыдущий словарь сохранён для восстановления.", "Mock cleared. The previous dictionary was saved for restore.")
                    layoutMessageIsError = false
                } label: {
                    Label(L("Очистить макет", "Clear mock"), systemImage: "trash")
                        .nimeFont(size: 12, weight: .semibold, design: .rounded)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .accessibilityIdentifier("badges-clear-mock-button")
            }

            if store.hasPreviousMock() || previousDrafts != nil {
                GlassButton {
                    store.restoreMock()
                    layoutDrafts = store.loadDrafts()
                    previousDrafts = nil
                    layoutMessage = L("Предыдущий макет восстановлен.", "Previous mock restored.")
                    layoutMessageIsError = false
                } label: {
                    Label(L("Вернуть прошлый макет", "Restore previous mock"), systemImage: "arrow.uturn.backward")
                        .nimeFont(size: 12, weight: .semibold, design: .rounded)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .accessibilityIdentifier("badges-restore-mock-button")
            }

            if let layoutMessage {
                TweakStatusText(message: layoutMessage, isError: layoutMessageIsError, identifier: "badges-layout-status-message")
            }
        }
        .onAppear {
            if layoutDrafts.isEmpty { layoutDrafts = store.loadDrafts() }
        }
    }

    private func mockIcon(_ app: (id: String, name: String, symbol: String, color: Color)) -> some View {
        let badge = layoutDrafts[app.id] ?? ""
        return VStack(spacing: 5) {
            ZStack(alignment: .topTrailing) {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(app.color.opacity(0.85))
                    .frame(width: 54, height: 54)
                    .overlay {
                        Image(systemName: app.symbol)
                            .foregroundStyle(.white)
                            .font(.system(size: 22, weight: .semibold))
                    }
                if !badge.isEmpty {
                    Text(badge)
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .frame(minWidth: 18)
                        .background(Color.red, in: Capsule())
                        .offset(x: 6, y: -6)
                        .accessibilityLabel(L("Бейдж макета: \(badge)", "Mock badge: \(badge)"))
                }
            }
            Text(app.name)
                .nimeFont(size: 9, weight: .medium, design: .rounded)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("badges-mock-icon-\(app.id)")
    }

    private func draftBinding(_ id: String) -> Binding<String> {
        Binding(
            get: { layoutDrafts[id] ?? "" },
            set: { newValue in
                let sanitized = LayoutBadgeStore.sanitize(newValue)
                if sanitized.isEmpty { layoutDrafts.removeValue(forKey: id) } else { layoutDrafts[id] = sanitized }
            }
        )
    }
}
