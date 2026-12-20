import Foundation

/// Russian help texts for the L("Твики", "Tweaks") tab. Later tweaks add their own entries here.
enum TweakCatalog {
    static let mainSectionInfo = TweakInfo(
        id: "section-main",
        title: L("Основное", "Main"),
        whatItDoes: L("Ссылки на уже готовые возможности NIME: обои PosterBoard и темы экрана код-пароля. Они остаются на своих вкладках и работают как раньше.", "Links to NIME features that are already available: PosterBoard wallpapers and passcode screen themes. They stay on their tabs and work as before."),
        whatChanges: L("Различные твики.", "Various tweaks."),
        supportedVersions: L("iOS 15.0–27.3 RC при рабочем Hotd0g.", "iOS 15.0 to 27.3 RC with working Hotd0g."),
        risk: .low,
        howToUndo: L("Отключить твик.", "Disable the tweak.")
    )

    static let wallpapersInfo = TweakInfo(
        id: "section-wallpapers",
        title: L("Обои", "Wallpapers"),
        whatItDoes: L("Ссылка на вкладку обоев PosterBoard.", "Link to the PosterBoard wallpapers tab."),
        whatChanges: L("Различные твики.", "Various tweaks."),
        supportedVersions: L("iOS 15.0–27.3 RC при рабочем Hotd0g.", "iOS 15.0 to 27.3 RC with working Hotd0g."),
        risk: .low,
        howToUndo: L("Отключить твик.", "Disable the tweak.")
    )

    static let passcodeInfo = TweakInfo(
        id: "section-passcode",
        title: L("Экран код-пароля", "Passcode screen"),
        whatItDoes: L("Ссылка на вкладку тем экрана код-пароля.", "Link to the passcode screen themes tab."),
        whatChanges: L("Различные твики.", "Various tweaks."),
        supportedVersions: L("iOS 15.0–27.3 RC при рабочем Hotd0g.", "iOS 15.0 to 27.3 RC with working Hotd0g."),
        risk: .low,
        howToUndo: L("Отключить твик.", "Disable the tweak.")
    )

    static let walletInfo = TweakInfo(
        id: "section-wallet",
        title: L("Wallet", "Wallet"),
        whatItDoes: L("Твики Wallet.", "Wallet tweaks."),
        whatChanges: L("Различные твики.", "Various tweaks."),
        supportedVersions: L("iOS 15.0–27.3 RC при рабочем Hotd0g.", "iOS 15.0 to 27.3 RC with working Hotd0g."),
        risk: .low,
        howToUndo: L("Отключить твик.", "Disable the tweak.")
    )

    static let statusBarInfo = TweakInfo(
        id: "section-statusbar",
        title: L("Статус-бар", "Status bar"),
        whatItDoes: L("Твики статус-бара.", "Status bar tweaks."),
        whatChanges: L("Различные твики.", "Various tweaks."),
        supportedVersions: L("iOS 15.0–27.3 RC при рабочем Hotd0g.", "iOS 15.0 to 27.3 RC with working Hotd0g."),
        risk: .low,
        howToUndo: L("Отключить твик.", "Disable the tweak.")
    )

    static let iconsInfo = TweakInfo(
        id: "section-icons",
        title: L("Иконки", "Icons"),
        whatItDoes: L("Твики иконок.", "Icon tweaks."),
        whatChanges: L("Различные твики.", "Various tweaks."),
        supportedVersions: L("iOS 15.0–27.3 RC при рабочем Hotd0g.", "iOS 15.0 to 27.3 RC with working Hotd0g."),
        risk: .low,
        howToUndo: L("Отключить твик.", "Disable the tweak.")
    )

    static let badgesInfo = TweakInfo(
        id: "section-badges",
        title: L("Бейджи", "Badges"),
        whatItDoes: L("Твики бейджей.", "Badge tweaks."),
        whatChanges: L("Различные твики.", "Various tweaks."),
        supportedVersions: L("iOS 15.0–27.3 RC при рабочем Hotd0g.", "iOS 15.0 to 27.3 RC with working Hotd0g."),
        risk: .low,
        howToUndo: L("Отключить твик.", "Disable the tweak.")
    )

    static let respringInfo = TweakInfo(
        id: "section-respring",
        title: L("Respring", "Respring"),
        whatItDoes: L("Твики respring.", "Respring tweaks."),
        whatChanges: L("Различные твики.", "Various tweaks."),
        supportedVersions: L("iOS 15.0–27.3 RC при рабочем Hotd0g.", "iOS 15.0 to 27.3 RC with working Hotd0g."),
        risk: .low,
        howToUndo: L("Отключить твик.", "Disable the tweak.")
    )

    static let springBoardInfo = TweakInfo(
        id: "section-springboard",
        title: L("SpringBoard", "SpringBoard"),
        whatItDoes: L("Твики SpringBoard.", "SpringBoard tweaks."),
        whatChanges: L("Различные твики.", "Various tweaks."),
        supportedVersions: L("iOS 15.0–27.3 RC при рабочем Hotd0g.", "iOS 15.0 to 27.3 RC with working Hotd0g."),
        risk: .low,
        howToUndo: L("Отключить твик.", "Disable the tweak.")
    )

    static let soundsInfo = TweakInfo(
        id: "section-sounds",
        title: L("Звуки NIME", "NIME sounds"),
        whatItDoes: L("Твики звуков.", "Sound tweaks."),
        whatChanges: L("Различные твики.", "Various tweaks."),
        supportedVersions: L("iOS 15.0–27.3 RC при рабочем Hotd0g.", "iOS 15.0 to 27.3 RC with working Hotd0g."),
        risk: .low,
        howToUndo: L("Отключить твик.", "Disable the tweak.")
    )

    static let carPlayInfo = TweakInfo(
        id: "section-carplay",
        title: L("CarPlay", "CarPlay"),
        whatItDoes: L("Твики CarPlay.", "CarPlay tweaks."),
        whatChanges: L("Различные твики.", "Various tweaks."),
        supportedVersions: L("iOS 15.0–27.3 RC при рабочем Hotd0g.", "iOS 15.0 to 27.3 RC with working Hotd0g."),
        risk: .low,
        howToUndo: L("Отключить твик.", "Disable the tweak.")
    )

    static let experimentalInfo = TweakInfo(
        id: "section-experimental",
        title: L("Экспериментальные", "Experimental"),
        whatItDoes: L("Экспериментальные твики.", "Experimental tweaks."),
        whatChanges: L("Различные твики.", "Various tweaks."),
        supportedVersions: L("iOS 15.0–27.3 RC при рабочем Hotd0g.", "iOS 15.0 to 27.3 RC with working Hotd0g."),
        risk: .low,
        howToUndo: L("Отключить твик.", "Disable the tweak.")
    )

    static let fontsInfo = TweakInfo(
        id: "section-fonts",
        title: L("Шрифты", "Fonts"),
        whatItDoes: L("Твики шрифтов.", "Font tweaks."),
        whatChanges: L("Различные твики.", "Various tweaks."),
        supportedVersions: L("iOS 15.0–27.3 RC при рабочем Hotd0g.", "iOS 15.0 to 27.3 RC with working Hotd0g."),
        risk: .low,
        howToUndo: L("Отключить твик.", "Disable the tweak.")
    )

    static let videoWallpapersInfo = TweakInfo(
        id: "section-video-wallpapers",
        title: L("Видео-обои", "Video wallpapers"),
        whatItDoes: L("Твики видео-обоев.", "Video wallpaper tweaks."),
        whatChanges: L("Различные твики.", "Various tweaks."),
        supportedVersions: L("iOS 15.0–27.3 RC при рабочем Hotd0g.", "iOS 15.0 to 27.3 RC with working Hotd0g."),
        risk: .low,
        howToUndo: L("Отключить твик.", "Disable the tweak.")
    )

    static let cacheCleanerInfo = TweakInfo(
        id: "section-cache-cleaner",
        title: L("Очистка кэша", "Cache cleaner"),
        whatItDoes: L("Твики очистки кэша.", "Cache cleaner tweaks."),
        whatChanges: L("Различные твики.", "Various tweaks."),
        supportedVersions: L("iOS 15.0–27.3 RC при рабочем Hotd0g.", "iOS 15.0 to 27.3 RC with working Hotd0g."),
        risk: .low,
        howToUndo: L("Отключить твик.", "Disable the tweak.")
    )

    static let resolutionInfo = TweakInfo(
        id: "section-resolution",
        title: L("Разрешение", "Resolution"),
        whatItDoes: L("Твики разрешения.", "Resolution tweaks."),
        whatChanges: L("Различные твики.", "Various tweaks."),
        supportedVersions: L("iOS 15.0–27.3 RC при рабочем Hotd0g.", "iOS 15.0 to 27.3 RC with working Hotd0g."),
        risk: .low,
        howToUndo: L("Отключить твик.", "Disable the tweak.")
    )

    static let mobileGestaltInfo = TweakInfo(
        id: "section-mobile-gestalt",
        title: L("MobileGestalt", "MobileGestalt"),
        whatItDoes: L("Твики MobileGestalt.", "MobileGestalt tweaks."),
        whatChanges: L("Различные твики.", "Various tweaks."),
        supportedVersions: L("iOS 15.0–27.3 RC при рабочем Hotd0g.", "iOS 15.0 to 27.3 RC with working Hotd0g."),
        risk: .low,
        howToUndo: L("Отключить твик.", "Disable the tweak.")
    )

    static let carrierBundleInfo = TweakInfo(
        id: "section-carrier-bundle",
        title: L("Имя оператора (Carrier Bundle)", "Carrier name (Carrier Bundle)"),
        whatItDoes: L("Меняет имя оператора через /var/mobile/Library/Carrier Bundles.", "Changes the carrier name via /var/mobile/Library/Carrier Bundles."),
        whatChanges: L("Только папка Carrier Bundles. /System и SIM не затрагиваются.", "Only the Carrier Bundles folder. /System and SIM untouched."),
        supportedVersions: L("iOS 15.0–27.3 RC при рабочем Hotd0g.", "iOS 15.0 to 27.3 RC with working Hotd0g."),
        risk: .medium,
        howToUndo: L("Нажми «Вернуть»: оригинал запишется обратно.", "Tap Restore: the original is written back.")
    )

    static let lockScreenColorInfo = TweakInfo(
        id: "section-lockscreen-color",
        title: L("Цвет локскрина", "Lock screen color"),
        whatItDoes: L("Меняет цвет фона локскрина через LockScreenColorConfigurations.plist.", "Changes the lock screen background color via LockScreenColorConfigurations.plist."),
        whatChanges: L("Только plist. Рабочие обои PosterBoard не затрагиваются.", "Only the plist. PosterBoard wallpapers untouched."),
        supportedVersions: L("iOS 15.0–27.3 RC при рабочем Hotd0g.", "iOS 15.0 to 27.3 RC with working Hotd0g."),
        risk: .medium,
        howToUndo: L("Нажми «Вернуть»: оригинал запишется обратно.", "Tap Restore: the original is written back.")
    )

    static let lockScreenClockInfo = TweakInfo(
        id: "section-lockscreen-clock",
        title: L("Часы локскрина (безопасная часть)", "Lock screen clock (safe part)"),
        whatItDoes: L("Меняет только цвет часов локскрина. Стиль/шрифт/размер не подтверждены.", "Changes only the lock screen clock color. Style/font/size not confirmed."),
        whatChanges: L("Только цвет через LockScreenColorConfigurations.plist. Рабочие обои PosterBoard не затрагиваются.", "Only color via LockScreenColorConfigurations.plist. PosterBoard wallpapers untouched."),
        supportedVersions: L("iOS 15.0–27.3 RC при рабочем Hotd0g.", "iOS 15.0 to 27.3 RC with working Hotd0g."),
        risk: .medium,
        howToUndo: L("Нажми «Вернуть»: оригинал запишется обратно.", "Tap Restore: the original is written back.")
    )

    static func statusBarFeatureInfo(_ feature: StatusBarFeature, iosMajor: Int) -> TweakInfo {
        return TweakInfo(
            id: "status-feature",
            title: L("Статус-бар", "Status bar"),
            whatItDoes: L("Твики статус-бара.", "Status bar tweaks."),
            whatChanges: L("Различные твики.", "Various tweaks."),
            supportedVersions: L("iOS 15.0–27.3 RC при рабочем Hotd0g.", "iOS 15.0 to 27.3 RC with working Hotd0g."),
            risk: .low,
            howToUndo: L("Отключить твик.", "Disable the tweak.")
        )
    }
}
