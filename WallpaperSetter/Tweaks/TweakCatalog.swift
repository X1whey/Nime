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
}
