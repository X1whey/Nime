import SwiftUI
import AVFoundation

enum NimeSoundEvent: String, CaseIterable, Identifiable {
    case importFinished
    case verifyFailed
    case actionDone

    var id: String { rawValue }
    var defaultsKey: String { "nime.sound.\(rawValue)" }

    var title: String {
        switch self {
        case .importFinished: return L("Импорт завершён", "Import finished")
        case .verifyFailed: return L("Ошибка проверки", "Verification failed")
        case .actionDone: return L("Действие выполнено", "Action done")
        }
    }

    var subtitle: String {
        switch self {
        case .importFinished: return L("Короткий сигнал после успешного импорта в NIME", "Short chime after a successful import in NIME")
        case .verifyFailed: return L("Сигнал, если файл не прошёл проверку", "Alert when a file fails verification")
        case .actionDone: return L("Сигнал после успешной записи", "Chime after a successful write")
        }
    }
}

struct NimeSoundOption: Identifiable, Equatable {
    let id: String
    let title: String
    let resource: String?

    static let none = NimeSoundOption(id: "none", title: L("Без звука", "Silent"), resource: nil)
    static let all: [NimeSoundOption] = [
        .none,
        NimeSoundOption(id: "chime", title: L("Мягкий сигнал", "Soft chime"), resource: "nime-sound-chime"),
        NimeSoundOption(id: "alert", title: L("Предупреждение", "Alert"), resource: "nime-sound-alert"),
        NimeSoundOption(id: "pop", title: L("Короткий щелчок", "Short pop"), resource: "nime-sound-pop")
    ]

    static func option(id: String) -> NimeSoundOption? {
        all.first { $0.id == id }
    }
}

enum NimeSoundError: LocalizedError {
    case resourceMissing(String)
    case playFailed(String)

    var errorDescription: String? {
        switch self {
        case .resourceMissing(let name):
            return L("Звуковой файл «\(name)» не найден в приложении.", "Sound file \(name) was not found in the app.")
        case .playFailed(let detail):
            return L("Не удалось воспроизвести звук: \(detail)", "Could not play the sound: \(detail)")
        }
    }
}

enum NimeSoundCatalog {
    /// Resolves an option identifier to a bundled audio file URL. "none" is not an error.
    static func url(for id: String, bundle: Bundle = .main) -> URL? {
        guard let option = NimeSoundOption.option(id: id), let resource = option.resource else { return nil }
        return bundle.url(forResource: resource, withExtension: "wav")
    }
}

struct NimeSoundStore {
    let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func selectedID(for event: NimeSoundEvent) -> String {
        defaults.string(forKey: event.defaultsKey) ?? NimeSoundOption.none.id
    }

    func save(_ id: String, for event: NimeSoundEvent) {
        defaults.set(id, forKey: event.defaultsKey)
    }

    /// Removes only local event keys. Nothing else in UserDefaults is touched.
    func reset() {
        for event in NimeSoundEvent.allCases {
            defaults.removeObject(forKey: event.defaultsKey)
        }
    }
}

/// AVAudioPlayer wrapper. Uses the ambient category so the silent switch is respected.
final class NimeSoundPlayer {
    static let shared = NimeSoundPlayer()

    private let bundle: Bundle
    private var player: AVAudioPlayer?

    init(bundle: Bundle = .main) {
        self.bundle = bundle
    }

    func stop() {
        player?.stop()
        player = nil
    }

    /// Plays one sound, stopping the previous one first. Throws when the resource is missing.
    func play(id: String) throws {
        stop()
        guard id != NimeSoundOption.none.id else { return }
        guard let option = NimeSoundOption.option(id: id) else {
            throw NimeSoundError.resourceMissing(id)
        }
        guard let resource = option.resource else { return }
        guard let url = bundle.url(forResource: resource, withExtension: "wav") else {
            throw NimeSoundError.resourceMissing("\(resource).wav")
        }
        do {
            let session = AVAudioSession.sharedInstance()
            try? session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
            try? session.setActive(true)
            let audio = try AVAudioPlayer(contentsOf: url)
            audio.prepareToPlay()
            guard audio.play() else {
                throw NimeSoundError.playFailed(option.title)
            }
            player = audio
        } catch let error as NimeSoundError {
            throw error
        } catch {
            throw NimeSoundError.playFailed(error.localizedDescription)
        }
    }

    /// Plays the saved event sound once. Missing resources are ignored for automatic playback.
    @discardableResult
    func play(event: NimeSoundEvent, defaults: UserDefaults = .standard) -> Bool {
        let id = NimeSoundStore(defaults: defaults).selectedID(for: event)
        guard id != NimeSoundOption.none.id else { return false }
        do {
            try play(id: id)
            return true
        } catch {
            TweakOperationLog.shared.append("Звуки: \(event.title) — \(error.localizedDescription)")
            return false
        }
    }
}

final class SoundsViewModel: ObservableObject {
    @Published var drafts: [String: String] = [:]
    @Published var message: String?
    @Published var messageIsError = false
    private var playingID: String?
    private let player = NimeSoundPlayer()
    private let store = NimeSoundStore()

    init() {
        var loaded: [String: String] = [:]
        for event in NimeSoundEvent.allCases {
            loaded[event.rawValue] = store.selectedID(for: event)
        }
        drafts = loaded
    }

    func draft(for event: NimeSoundEvent) -> String {
        drafts[event.rawValue] ?? NimeSoundOption.none.id
    }

    func setDraft(_ id: String, for event: NimeSoundEvent) {
        drafts[event.rawValue] = id
    }

    func preview(_ event: NimeSoundEvent) {
        let id = draft(for: event)
        playingID = id
        do {
            try player.play(id: id)
            if id == NimeSoundOption.none.id {
                message = L("Без звука: выбран вариант «Без звука».", "Silent: the Silent option is selected.")
            } else {
                message = L("Прослушивание черновика: \(NimeSoundOption.option(id: id)?.title ?? id)", "Previewing draft: \(NimeSoundOption.option(id: id)?.title ?? id)")
            }
            messageIsError = false
        } catch {
            message = error.localizedDescription
            messageIsError = true
        }
    }

    func save(_ event: NimeSoundEvent) {
        let id = draft(for: event)
        store.save(id, for: event)
        message = L("Сохранено для «\(event.title)»: \(NimeSoundOption.option(id: id)?.title ?? id).", "Saved for \(event.title): \(NimeSoundOption.option(id: id)?.title ?? id).")
        messageIsError = false
        TweakOperationLog.shared.append("Звуки: \(event.title) — \(id)")
    }

    func reset() {
        store.reset()
        var loaded: [String: String] = [:]
        for event in NimeSoundEvent.allCases {
            loaded[event.rawValue] = NimeSoundOption.none.id
        }
        drafts = loaded
        message = L("Все локальные звуки NIME сброшены.", "All local NIME sounds were reset.")
        messageIsError = false
    }

    func stop() {
        player.stop()
        playingID = nil
    }
}

struct SoundsView: View {
    let onClose: () -> Void

    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var model = SoundsViewModel()

    private var accentColor: Color { themeManager.accentColor }
    private var readableAccentText: Color { NIMEReadableTextColor.foreground(for: colorScheme) }

    var body: some View {
        TweakSheetScaffold(title: L("Звуки NIME", "NIME sounds"),
                           subtitle: L("Сигналы действий внутри приложения", "Action sounds inside the app"),
                           info: TweakCatalog.soundsInfo,
                           identifier: "sounds-editor",
                           onClose: onClose) {
            Text(L("Через публичный iOS отключить сигналы записи звонков нельзя. Уведомление участников записи остаётся без изменений. Здесь можно выбрать звуки действий самого NIME.", "Public iOS APIs cannot disable call recording tones. The participant recording notice stays unchanged. Here you can choose action sounds for NIME itself."))
                .nimeFont(size: 12, weight: .medium, design: .rounded)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            ForEach(NimeSoundEvent.allCases) { event in
                GlassCard {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(event.title.uppercased())
                            .nimeFont(size: 9, weight: .bold, design: .rounded)
                            .foregroundStyle(readableAccentText)
                        Text(event.subtitle)
                            .nimeFont(size: 11, weight: .medium, design: .rounded)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: 8) {
                            Menu {
                                ForEach(NimeSoundOption.all) { option in
                                    Button(option.title) {
                                        model.setDraft(option.id, for: event)
                                    }
                                }
                            } label: {
                                HStack(spacing: 5) {
                                    Text(NimeSoundOption.option(id: model.draft(for: event))?.title ?? L("Выбрать", "Choose"))
                                        .nimeFont(size: 11, weight: .bold, design: .rounded)
                                        .foregroundStyle(readableAccentText)
                                    Image(systemName: "chevron.up.chevron.down")
                                        .nimeFont(size: 9, weight: .bold)
                                        .foregroundStyle(readableAccentText)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(accentColor.opacity(0.14), in: Capsule())
                            }
                            .accessibilityIdentifier("sounds-menu-\(event.rawValue)")

                            TweakCapsuleButton(title: L("Прослушать", "Preview")) {
                                model.preview(event)
                            }
                            .accessibilityIdentifier("sounds-preview-\(event.rawValue)")

                            Spacer(minLength: 0)

                            TweakCapsuleButton(title: L("Сохранить", "Save")) {
                                model.save(event)
                            }
                            .accessibilityIdentifier("sounds-save-\(event.rawValue)")
                        }
                    }
                }
                .accessibilityIdentifier("sounds-card-\(event.rawValue)")
            }

            GlassButton {
                model.reset()
            } label: {
                Label(L("Сбросить звуки NIME", "Reset NIME sounds"), systemImage: "arrow.counterclockwise")
                    .nimeFont(size: 12, weight: .semibold, design: .rounded)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .accessibilityIdentifier("sounds-reset-button")

            if let message = model.message {
                TweakStatusText(message: message, isError: model.messageIsError, identifier: "sounds-status-message")
            }

            Text(L("«Прослушать» использует черновик, «Сохранить» записывает выбор. Беззвучный режим уважается: звук не играет при выключенном переключателе. Телефония и микрофон не используются.", "Preview uses the draft, Save stores the choice. Silent mode is respected. Telephony and the microphone are not used."))
                .nimeFont(size: 10, weight: .medium, design: .rounded)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .onDisappear {
            model.stop()
        }
    }
}
