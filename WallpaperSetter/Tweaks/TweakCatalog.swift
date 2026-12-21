import SwiftUI

/// Help text for the four sections that remain in the "Твики" tab.
enum TweakCatalog {
    static let respringInfo = TweakInfo(
        title: L("Рабочий стол", "Home Screen"),
        summary: L("Перезапуск домашнего экрана через Hotd0g, FBSSystemService, Darwin notify и NeoSpring.",
                   "Restarts the home screen via Hotd0g, FBSSystemService, Darwin notify and NeoSpring."),
        steps: [
            L("Нажми «Перезапустить рабочий стол» и подтверди.", "Tap “Restart Home Screen” and confirm."),
            L("Экран может мигнуть, NIME закроется.", "The screen may flash and NIME closes."),
            L("Если ничего не произошло — перезагрузи iPhone.", "If nothing happens, restart the iPhone.")
        ]
    )

    static let walletInfo = TweakInfo(
        title: L("Кошелёк", "Wallet"),
        summary: L("Карточки Wallet: свои изображения и цвета в стиле Apple Wallet.",
                   "Wallet cards: custom images and colours in the Apple Wallet style."),
        steps: [
            L("Выбери карточку и нажми «Редактировать».", "Pick a card and tap “Edit”."),
            L("Обрежь изображение и сохрани изменения.", "Crop the image and save the changes."),
            L("Используй «Сбросить» в редакторе, чтобы вернуть оригинал.", "Use “Reset” in the editor to restore the original.")
        ]
    )

    static let statusBarInfo = TweakInfo(
        title: L("Статус-бар", "Status Bar"),
        summary: L("Имя оператора, часы, батарея, полоски и скрытие иконок через Hotd0g.",
                   "Carrier name, clock, battery, bars and hidden icons via Hotd0g."),
        steps: [
            L("Открой страницу «Статус-бар» из раздела «Твики».", "Open the Status Bar page from the Tweaks section."),
            L("Задай значения и нажми «Применить».", "Set the values and tap “Apply”."),
            L("Для отката используй «Вернуть оригинал».", "Use “Restore original” to revert.")
        ]
    )

    static let amberInfo = TweakInfo(
        title: "Amber",
        summary: L("Приватное управление белым и янтарным светодиодами вспышки через CMCapture и BWFigCaptureDeviceVendor.",
                   "Private control of the white and amber flashlight LEDs via CMCapture and BWFigCaptureDeviceVendor."),
        steps: [
            L("Открой страницу «Amber» из раздела «Твики».", "Open the Amber page from the Tweaks section."),
            L("Подвинь ползунки яркости и коррекции, затем отпусти.", "Move the brightness and correction sliders, then release."),
            L("Нажми «Диагностика путей», чтобы увидеть, какие шаги доступны на этом iPhone.", "Tap “Path diagnostics” to see which steps work on this iPhone.")
        ]
    )
}
