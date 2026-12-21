import SwiftUI

/// Minimal model kept for the Tweaks backup flow (ContentViewOverview / ContentView).
/// The status bar editor itself is `FacetStatusBarModel` in FacetStatusBarView.swift.
@MainActor
final class StatusBarTweaksModel: ObservableObject {
    @Published var busy = false
    @Published var message: String?
    @Published var messageIsError = false

    let store: StatusBarStore

    init(store: StatusBarStore = StatusBarStore()) {
        self.store = store
    }

    func revertAll() {
        guard !busy else { return }
        busy = true
        message = nil
        let store = self.store
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try store.revertAll() }
            DispatchQueue.main.async {
                self.busy = false
                switch result {
                case .success(let restored):
                    self.messageIsError = false
                    if restored > 0 {
                        self.message = L("Оригинал статус-бара возвращён и проверен чтением. Перезапуск рабочего стола на iOS 27 не гарантирован — перезагрузи iPhone, чтобы применить.", "Status bar original restored and verified by reading. Home screen restart is not guaranteed on iOS 27 — restart the iPhone to apply.")
                    } else {
                        self.message = L("Сохранённых изменений статус-бара не было.", "There were no saved status bar changes.")
                    }
                    TweakOperationLog.shared.append("Статус-бар: возвращён оригинал (файлов \(restored))")
                case .failure(let error):
                    self.message = error.localizedDescription
                    self.messageIsError = true
                    TweakOperationLog.shared.append("Статус-бар: ошибка возврата — \(error.localizedDescription)")
                }
            }
        }
    }
}
