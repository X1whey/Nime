import Foundation

/// Help texts for the four sections that remain in the "Твики" tab.
enum TweakCatalog {
    static let respringInfo = TweakInfo(
        id: "section-respring",
        title: L("Рабочий стол", "Home Screen"),
        whatItDoes: L("Перезапускает домашний экран через Hotd0g, FBSSystemService, Darwin notify и NeoSpring.", "Restarts the home screen via Hotd0g, FBSSystemService, Darwin notify and NeoSpring."),
        whatChanges: L("Системные файлы не меняются. Экран может мигнуть, NIME закроется.", "No system files change. The screen may flash and NIME closes."),
        supportedVersions: L("iOS 15.0–27.3 RC при рабочем Hotd0g.", "iOS 15.0 to 27.3 RC with working Hotd0g."),
        risk: .low,
        howToUndo: L("Ничего откатывать не нужно. Если перезапуск не сработал, перезагрузи iPhone.", "Nothing to undo. If the restart did not work, restart the iPhone.")
    )

    static let walletInfo = TweakInfo(
        id: "section-wallet",
        title: L("Кошелёк", "Wallet"),
        whatItDoes: L("Меняет изображения и цвета карточек Wallet внутри NIME.", "Changes Wallet card images and colours inside NIME."),
        whatChanges: L("Только данные NIME. Системное приложение Wallet не затрагивается.", "Only NIME data. The system Wallet app is not touched."),
        supportedVersions: L("Все поддерживаемые iOS.", "All supported iOS versions."),
        risk: .low,
        howToUndo: L("Нажми «Сбросить» в редакторе карточки.", "Tap Reset in the card editor.")
    )

    static let communityWallpapersInfo = TweakInfo(
        id: "section-community-wallpapers",
        title: L("Обои сообщества", "Community Wallpapers"),
        whatItDoes: L("Открывает каталог обоев сообщества .tendies: предпросмотр, скачивание, установка и удаление через PosterBoard.", "Opens the community .tendies wallpaper catalog: preview, download, install and removal via PosterBoard."),
        whatChanges: L("Устанавливает или удаляет дескрипторы обоев в хранилище PosterBoard через рабочий код NIME.", "Installs or removes wallpaper descriptors in PosterBoard storage via NIME's working code."),
        supportedVersions: L("Все поддерживаемые iOS при рабочем Hotd0g.", "All supported iOS versions with working Hotd0g."),
        risk: .low,
        howToUndo: L("Нажми «Удалить установленные обои» на экране обоев сообщества.", "Tap Remove installed wallpapers on the community wallpapers screen.")
    )

    static let statusBarInfo = TweakInfo(
        id: "section-statusbar",
        title: L("Статус-бар", "Status bar"),
        whatItDoes: L("Меняет имя оператора, часы, батарею, полоски сигнала и скрывает иконки через Hotd0g.", "Changes carrier name, clock, battery, signal bars and hides icons via Hotd0g."),
        whatChanges: L("StatusBarOverrides.archive на iOS 27+ или statusBarOverrides на старых iOS, с бэкапом и откатом.", "StatusBarOverrides.archive on iOS 27+ or statusBarOverrides on older iOS, with backup and rollback."),
        supportedVersions: L("iOS 15.0–27.3 RC при рабочем Hotd0g.", "iOS 15.0 to 27.3 RC with working Hotd0g."),
        risk: .low,
        howToUndo: L("Нажми «Вернуть оригинал» на странице статус-бара.", "Tap Restore original on the status bar page.")
    )

}
