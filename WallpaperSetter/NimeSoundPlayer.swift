import Foundation
import AVFoundation

/// Short in-app event sounds that other tabs use after wallpaper and passcode actions.
enum NimeSoundEvent: String, CaseIterable, Identifiable {
    case importFinished
    case verifyFailed
    case actionDone

    var id: String { rawValue }

    var resource: String {
        switch self {
        case .importFinished: return "nime-sound-chime"
        case .verifyFailed: return "nime-sound-alert"
        case .actionDone: return "nime-sound-pop"
        }
    }

    var title: String {
        switch self {
        case .importFinished: return L("Импорт завершён", "Import finished")
        case .verifyFailed: return L("Ошибка проверки", "Verification failed")
        case .actionDone: return L("Действие выполнено", "Action done")
        }
    }
}

/// AVAudioPlayer wrapper. Uses the ambient category so the silent switch is respected.
/// Missing resources are ignored for automatic playback.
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

    @discardableResult
    func play(event: NimeSoundEvent) -> Bool {
        stop()
        guard let url = bundle.url(forResource: event.resource, withExtension: "wav") else {
            TweakOperationLog.shared.append("Звуки: \(event.title) — файл \(event.resource).wav не найден")
            return false
        }
        do {
            let session = AVAudioSession.sharedInstance()
            try? session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
            try? session.setActive(true)
            let audio = try AVAudioPlayer(contentsOf: url)
            audio.prepareToPlay()
            guard audio.play() else {
                TweakOperationLog.shared.append("Звуки: \(event.title) — не удалось воспроизвести")
                return false
            }
            player = audio
            return true
        } catch {
            TweakOperationLog.shared.append("Звуки: \(event.title) — \(error.localizedDescription)")
            return false
        }
    }
}
