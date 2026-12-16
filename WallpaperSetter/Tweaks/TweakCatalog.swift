import Foundation

/// Russian help texts for the L("Твики", "Tweaks") tab. Later tweaks add their own entries here.
enum TweakCatalog {
    static let mainSectionInfo = TweakInfo(
        id: "section-main",
        title: L("Основное", "Main"),
        whatItDoes: L("Ссылки на уже готовые возможности NIME: обои PosterBoard и темы экрана код-пароля. Они остаются на своих вкладках и работают как раньше.", "Links to NIME features that are already available: PosterBoard wallpapers and passcode screen themes. They stay on their own tabs and work as before."),
        whatChanges: L("Ничего не меняется само по себе. Кнопки в этом разделе только открывают нужную вкладку приложения.", "Nothing changes by itself. Buttons in this section only open the right app tab."),
        supportedVersions: L("Зависит от выбранной функции: обои — iOS 16+, темы код-пароля — iOS 15.0–27.3 RC при рабочем Hotd0g.", "Depends on the feature: wallpapers need iOS 16+, passcode themes need iOS 15.0 to 27.3 RC with working Hotd0g."),
        risk: .low,
        howToUndo: L("Ничего отменять не нужно: раздел только открывает существующие экраны.", "Nothing to undo: this section only opens existing screens.")
    )

    static let wallpapersInfo = TweakInfo(
        id: "wallpapers-link",
        title: L("Обои PosterBoard (.tendies)", "PosterBoard wallpapers (.tendies)"),
        whatItDoes: L("Открывает вкладку «Обои»: там можно выбрать архив .tendies и применить обои через PosterBoard.", "Opens the Wallpapers tab, where you can pick a .tendies archive and apply wallpapers through PosterBoard."),
        whatChanges: L("NIME добавляет новые дескрипторы обоев в хранилище PosterBoard. Системные и чужие обои не удаляются.", "NIME adds new wallpaper descriptors to PosterBoard storage. System and third-party wallpapers are not removed."),
        supportedVersions: L("iOS 16 и новее. Нужен рабочий доступ Hotd0g на конкретном устройстве.", "iOS 16 or later. Working Hotd0g access is required on this device."),
        risk: .low,
        howToUndo: L("На вкладке «Обои» нажми «Очистить»: удалятся только дескрипторы, установленные NIME. Системные обои останутся.", "On the Wallpapers tab, tap Clear. Only descriptors installed by NIME are removed. System wallpapers stay.")
    )

    static let passcodeInfo = TweakInfo(
        id: "passcode-link",
        title: L("Темы экрана пароля (.passthm)", "Passcode screen themes (.passthm)"),
        whatItDoes: L("Открывает вкладку «Пароли»: там можно установить тему .passthm на клавиатуру экрана ввода код-пароля.", "Opens the Passwords tab, where you can apply a .passthm theme to the passcode keypad."),
        whatChanges: L("Заменяет PNG-файлы клавиш в кэше TelephonyUI-8, -9 или -10 и сохраняет оригиналы в NIME.", "Replaces PNG key files in the TelephonyUI-8, -9 or -10 cache and saves the originals in NIME."),
        supportedVersions: L("iOS 15.0–27.3 RC при рабочем Hotd0g. Сначала открой экран код-пароля, чтобы iOS создала кэш.", "iOS 15.0 to 27.3 RC with working Hotd0g. Open the passcode screen first so iOS creates the cache."),
        risk: .medium,
        howToUndo: L("На вкладке «Пароли» нажми «Вернуть тему Apple» или восстанови сохранённые оригиналы клавиш.", "On the Passwords tab, tap Restore Apple theme or restore the saved key originals.")
    )

    static let walletInfo = TweakInfo(
        id: "section-wallet",
        title: L("Карточки Apple Wallet", "Apple Wallet cards"),
        whatItDoes: L("Заменяет обложку выбранной карты Apple Wallet на твою картинку. Ты сам выбираешь кадр: двигаешь фото пальцем и меняешь масштаб щипком.", "Replaces the cover of the selected Apple Wallet card with your image. You choose the frame: drag the photo with your finger and pinch to zoom."),
        whatChanges: L("В папке карты /var/mobile/Library/Passes/Cards/<карта>.pkpass заменяются только существующие файлы обложки (cardBackgroundCombined, background, strip, diffuse) с сохранением их размера: 1536×969 (@3x), 1024×646 (@2x), 512×323 (1x) или PDF. Рядом помечается кэш .cache/.pkcache, чтобы Wallet перерисовал карту. Баланс, номер карты и платёжные данные не меняются.", "In the card folder /var/mobile/Library/Passes/Cards/<card>.pkpass only the existing cover files are replaced (cardBackgroundCombined, background, strip, diffuse) and their size is kept: 1536x969 (@3x), 1024x646 (@2x), 512x323 (1x) or PDF. The .cache/.pkcache cache is marked so Wallet redraws the card. Balance, card number and payment data are untouched."),
        supportedVersions: L("iOS 16.0–27.3 RC при рабочем Hotd0g. Используется тот же путь и формат, что в Facet, HotSkins и HotCards. У Apple Card и Apple Cash нет статичной обложки — для них замена не сработает.", "iOS 16.0 to 27.3 RC with working Hotd0g. Uses the same path and format as Facet, HotSkins and HotCards. Apple Card and Apple Cash have no static cover, so replacement will not work for them."),
        risk: .medium,
        howToUndo: L("Перед первой записью NIME сохраняет оригиналы в свою папку. Нажми «Вернуть как было» у карты или «Вернуть все карты» — оригиналы запишутся обратно байт в байт. После этого открой Wallet заново или закрой его из переключателя приложений.", "Before the first write, NIME saves the originals in its folder. Tap Restore original on a card or Restore all cards to write the originals back byte for byte. Then reopen Wallet or close it from the app switcher.")
    )

    static let statusBarInfo = TweakInfo(
        id: "section-statusbar",
        title: L("Статус-бар", "Status bar"),
        whatItDoes: L("Меняет отдельные части статус-бара без инъекций: текст оператора, тип сети (4G/LTE/5G), числовой уровень сотового сигнала и скрытие некоторых значков. Для каждого пункта есть свой выключатель и возврат.", "Changes parts of the status bar without injection: carrier text, network type (4G/LTE/5G), numeric cellular signal and hiding some icons. Every item has its own switch and restore."),
        whatChanges: L("NIME пишет файл переопределений SpringBoard: на iOS 16–26 это /var/mobile/Library/SpringBoard/statusBarOverrides (бинарная структура), на iOS 27+ — StatusBarOverrides.archive (бинарный plist). Файлы /System, Keychain, TCC, Health, MobileGestalt и Dynamic Island не затрагиваются. Перед первой записью оригинал сохраняется в хранилище NIME.", "NIME writes a SpringBoard override file: on iOS 16 to 26 it is /var/mobile/Library/SpringBoard/statusBarOverrides (binary structure), on iOS 27+ it is StatusBarOverrides.archive (binary plist). /System, Keychain, TCC, Health, MobileGestalt and Dynamic Island are not touched. Before the first write the original is saved in NIME storage."),
        supportedVersions: L("iOS 16–26 — основной классический формат; iOS 27+ — архивный plist с ограниченным набором пунктов. Нужен рабочий Hotd0g. На iOS 15 раздел недоступен.", "iOS 16 to 26 uses the classic format; iOS 27+ uses an archive plist with a limited set of items. Working Hotd0g is required. Unavailable on iOS 15."),
        risk: .medium,
        howToUndo: L("Выключи отдельный переключатель или нажми «Вернуть» у пункта — он перестанет действовать, остальные останутся. Кнопка «Вернуть всё» запишет сохранённый оригинал файла байт в байт (или удалит файл, если его не было). После возврата нужен respring.", "Turn off a switch or tap Restore on an item to disable it while keeping the others. Restore all writes the saved original file back byte for byte or removes the file if it did not exist. Respring is needed after restoring.")
    )

    static func statusBarFeatureInfo(_ feature: StatusBarFeature, iosMajor: Int) -> TweakInfo {
        let supported = StatusBarAvailability.isSupported(feature, iosMajor: iosMajor)
        let reason = StatusBarAvailability.unsupportedReason(feature, iosMajor: iosMajor)
        switch feature {
        case .carrier:
            return TweakInfo(
                id: "status-carrier",
                title: L("Своё имя оператора", "Custom carrier name"),
                whatItDoes: L("Показывает твой текст вместо названия сотового оператора в статус-баре.", "Shows your text instead of the carrier name in the status bar."),
                whatChanges: L("В файле переопределений заполняются строки serviceString и serviceCrossfadeString. Название оператора в настройках SIM и тариф не меняются.", "Fills serviceString and serviceCrossfadeString in the override file. The carrier name in SIM settings and your plan are untouched."),
                supportedVersions: supported ? L("iOS 16–27+ при рабочем Hotd0g: классическая структура на iOS 16–26 и архив iOS 27+.", "iOS 16 to 27+ with working Hotd0g: classic structure on iOS 16 to 26 and archive on iOS 27+.") : reason,
                risk: .low,
                howToUndo: L("Нажми «Вернуть» у пункта или очисти текст и примени: переопределение имени оператора снимется, остальные пункты останутся.", "Tap Restore on the item or clear the text and apply: the carrier name override is removed and other items stay.")
            )
        case .networkType:
            return TweakInfo(
                id: "status-network-type",
                title: L("Тип сети (4G / LTE / 5G)", "Network type (4G / LTE / 5G)"),
                whatItDoes: L("Меняет подпись типа мобильной сети в статус-баре, например показывает 4G вместо LTE, если сеть это поддерживает.", "Changes the cellular network label in the status bar, for example shows 4G instead of LTE when the network supports it."),
                whatChanges: L("В переопределении задаётся dataNetworkType (5 — 4G, 6 — LTE, 10 — 5G). Скорость интернета и реальный тип соединения не меняются, меняется только подпись.", "Sets dataNetworkType in the override (5 for 4G, 6 for LTE, 10 for 5G). Internet speed and the real connection type are untouched; only the label changes."),
                supportedVersions: supported ? L("iOS 16–27+ при рабочем Hotd0g. На iOS 27+ подпись задаётся в архивном plist.", "iOS 16 to 27+ with working Hotd0g. On iOS 27+ the label is set in the archive plist.") : reason,
                risk: .low,
                howToUndo: L("Выбери «Вернуть» в меню типа сети: подпись снова будет определять система.", "Choose Restore in the network type menu: the system will set the label again.")
            )
        case .numericSignal:
            return TweakInfo(
                id: "status-numeric-signal",
                title: L("Уровень сигнала цифрами", "Numeric signal level"),
                whatItDoes: L("Просит SpringBoard показывать числовое (сырое) значение сотового сигнала вместо обычной шкалы из палочек или вместе с ней, если система это поддерживает.", "Asks SpringBoard to show the raw numeric cellular signal instead of or next to the usual bar scale, when the system supports it."),
                whatChanges: L("В переопределении включается displayRawGSMSignal и overrideDisplayRawGSMSignal. Это не точный dBm-график: iOS показывает своё сырое значение сигнала, и оно обновляется системой.", "Enables displayRawGSMSignal and overrideDisplayRawGSMSignal in the override. This is not an exact dBm graph: iOS shows its own raw signal value and updates it."),
                supportedVersions: supported ? L("iOS 16–26 при рабочем Hotd0g. На iOS 27+ не поддерживается без инъекции.", "iOS 16 to 26 with working Hotd0g. Not supported on iOS 27+ without injection.") : reason,
                risk: .low,
                howToUndo: L("Выключи переключатель или нажми «Вернуть»: снова показывается обычная шкала сигнала.", "Turn off the switch or tap Restore: the usual signal scale comes back.")
            )
        case .wifiSpeed:
            return TweakInfo(
                id: "status-wifi-speed",
                title: L("Скорость Wi-Fi в реальном времени", "Live Wi-Fi speed"),
                whatItDoes: L("Показывал бы текущую скорость Wi-Fi (Мбит/с) в статус-баре.", "Would show current Wi-Fi speed (Mbps) in the status bar."),
                whatChanges: L("Пункт отключён и ничего не меняет: без инъекции в SpringBoard нельзя обновлять скорость каждую секунду через файл переопределений.", "Disabled and changes nothing: without injection into SpringBoard, speed cannot update every second through an override file."),
                supportedVersions: reason,
                risk: .low,
                howToUndo: L("Ничего возвращать не нужно: пункт не изменяет файлы.", "Nothing to restore: this item does not change files.")
            )
        case .hideWiFi:
            return TweakInfo(
                id: "status-hide-wifi",
                title: L("Скрыть значок Wi-Fi", "Hide Wi-Fi icon"),
                whatItDoes: L("Убирает значок Wi-Fi из статус-бара. Wi-Fi при этом продолжает работать.", "Removes the Wi-Fi icon from the status bar. Wi-Fi keeps working."),
                whatChanges: L("В классическом переопределении отключается элемент статус-бара с индексом 9 (индикатор сети Wi-Fi). Сам Wi-Fi не выключается.", "In the classic override, status bar item index 9 (Wi-Fi indicator) is disabled. Wi-Fi itself is not turned off."),
                supportedVersions: supported ? L("iOS 16–26 при рабочем Hotd0g. На iOS 27+ не поддерживается через архив.", "iOS 16 to 26 with working Hotd0g. Not supported on iOS 27+ through the archive.") : reason,
                risk: .low,
                howToUndo: L("Выключи переключатель или нажми «Вернуть»: значок Wi-Fi снова появится.", "Turn off the switch or tap Restore: the Wi-Fi icon comes back.")
            )
        case .batteryPercent:
            return TweakInfo(
                id: "status-battery-percent",
                title: L("Процент заряда рядом с батареей", "Battery percentage next to the icon"),
                whatItDoes: L("Показывал бы живой процент заряда рядом со значком батареи.", "Would show a live battery percentage next to the battery icon."),
                whatChanges: L("Пункт отключён и ничего не меняет: файл переопределений умеет задать только фиксированное число или строку, а не живой заряд. В настройках iOS «Аккумулятор → Процент заряда» процент уже показывается внутри значка.", "Disabled and changes nothing: the override file can only set a fixed number or string, not a live charge. In iOS Settings under Battery, Battery Percentage already shows the percent inside the icon."),
                supportedVersions: reason,
                risk: .low,
                howToUndo: L("Ничего возвращать не нужно: пункт не изменяет файлы.", "Nothing to restore: this item does not change files.")
            )
        case .clockSeconds:
            return TweakInfo(
                id: "status-clock-seconds",
                title: L("Секунды в часах", "Seconds in the clock"),
                whatItDoes: L("Показывал бы секунды в часах статус-бара.", "Would show seconds in the status bar clock."),
                whatChanges: L("Пункт отключён и ничего не меняет: переопределение статус-бара может подставить только статичную строку времени, которая не будет тикать. Настоящие секунды требуют инъекции в SpringBoard.", "Disabled and changes nothing: the status bar override can only insert a static time string that does not tick. Real seconds require injection into SpringBoard."),
                supportedVersions: reason,
                risk: .low,
                howToUndo: L("Ничего возвращать не нужно: пункт не изменяет файлы.", "Nothing to restore: this item does not change files.")
            )
        case .hideBattery:
            return TweakInfo(
                id: "status-hide-battery",
                title: L("Скрыть значок батареи", "Hide battery icon"),
                whatItDoes: L("Убирает значок батареи из статус-бара. Заряд и работа телефона не меняются.", "Removes the battery icon from the status bar. Charge and phone operation are untouched."),
                whatChanges: L("В классическом переопределении отключается элемент статус-бара с индексом 12 (основная батарея).", "In the classic override, status bar item index 12 (main battery) is disabled."),
                supportedVersions: supported ? L("iOS 16–26 при рабочем Hotd0g. На iOS 27+ не поддерживается через архив.", "iOS 16 to 26 with working Hotd0g. Not supported on iOS 27+ through the archive.") : reason,
                risk: .low,
                howToUndo: L("Выключи переключатель или нажми «Вернуть»: значок батареи вернётся.", "Turn off the switch or tap Restore: the battery icon comes back.")
            )
        case .hideBluetooth:
            return TweakInfo(
                id: "status-hide-bluetooth",
                title: L("Скрыть значок Bluetooth", "Hide Bluetooth icon"),
                whatItDoes: L("Убирает значок Bluetooth из статус-бара. Bluetooth продолжает работать.", "Removes the Bluetooth icon from the status bar. Bluetooth keeps working."),
                whatChanges: L("На iOS 16–26 отключается элемент статус-бара с индексом 16. На iOS 27+ в архив записывается отключённая запись bluetoothEntry.", "On iOS 16 to 26, status bar item index 16 is disabled. On iOS 27+ the disabled bluetoothEntry record is written to the archive."),
                supportedVersions: supported ? L("iOS 16–27+ при рабочем Hotd0g.", "iOS 16 to 27+ with working Hotd0g.") : reason,
                risk: .low,
                howToUndo: L("Выключи переключатель или нажми «Вернуть»: значок Bluetooth снова появится, когда он включён.", "Turn off the switch or tap Restore: the Bluetooth icon comes back when Bluetooth is on.")
            )
        case .hideSignal:
            return TweakInfo(
                id: "status-hide-signal",
                title: L("Скрыть индикатор сигнала", "Hide signal indicator"),
                whatItDoes: L("Убирает шкалу сотового сигнала из статус-бара. Связь и звонки работают как обычно.", "Removes the cellular signal bars from the status bar. Calls and connection keep working."),
                whatChanges: L("В классическом переопределении отключается элемент статус-бара с индексом 4 (шкала сотового сигнала). Имя оператора остаётся.", "In the classic override, status bar item index 4 (cellular signal bars) is disabled. The carrier name stays."),
                supportedVersions: supported ? L("iOS 16–26 при рабочем Hotd0g. На iOS 27+ не поддерживается через архив.", "iOS 16 to 26 with working Hotd0g. Not supported on iOS 27+ through the archive.") : reason,
                risk: .low,
                howToUndo: L("Выключи переключатель или нажми «Вернуть»: шкала сигнала вернётся.", "Turn off the switch or tap Restore: the signal bars come back.")
            )
        case .hideFocus:
            return TweakInfo(
                id: "status-hide-focus",
                title: L("Скрыть значок оповещений (Focus)", "Hide Focus indicator"),
                whatItDoes: L("Убирает из статус-бара значок режима фокусировки / «Не беспокоить». На iPhone это и есть значок оповещений в статус-баре; отдельного общего значка уведомлений там нет.", "Removes the Focus / Do Not Disturb icon from the status bar. On iPhone this is the status bar notification-style icon; there is no separate general notification icon there."),
                whatChanges: L("На iOS 16–26 отключается элемент статус-бара с индексом 2 (Quiet Mode / Focus). На iOS 27+ в архив записывается отключённая запись quietModeEntry.", "On iOS 16 to 26, status bar item index 2 (Quiet Mode / Focus) is disabled. On iOS 27+ the disabled quietModeEntry record is written to the archive."),
                supportedVersions: supported ? L("iOS 16–27+ при рабочем Hotd0g.", "iOS 16 to 27+ with working Hotd0g.") : reason,
                risk: .low,
                howToUndo: L("Выключи переключатель или нажми «Вернуть»: значок Focus снова появится.", "Turn off the switch or tap Restore: the Focus icon comes back.")
            )
        }
    }

    static let iconsInfo = TweakInfo(
        id: "section-icons",
        title: L("Иконки приложений", "App icons"),
        whatItDoes: L("Позволит выбрать установленное приложение, выбрать картинку, обрезать её в квадрат и заменить иконку на домашнем экране.", "Will let you pick an installed app, choose an image, crop it to a square and replace the icon on the home screen."),
        whatChanges: L("Планируется создание локальной иконки-обёртки и замена значка на домашнем экране. Данные самого приложения не меняются.", "Planned: create a local icon wrapper and replace the icon on the home screen. App data is untouched."),
        supportedVersions: L("Планируется для iOS 15.0–27.3 RC при рабочем Hotd0g; поведение зависит от версии SpringBoard.", "Planned for iOS 15.0 to 27.3 RC with working Hotd0g; behavior depends on the SpringBoard version."),
        risk: .medium,
        howToUndo: L("Функция пока не добавлена. Позже можно будет вернуть исходную иконку для одного приложения или для всех сразу.", "Not added yet. Later you will be able to restore the original icon for one app or for all at once.")
    )

    static let badgesInfo = TweakInfo(
        id: "section-badges",
        title: L("Бейджи на иконках", "Icon badges"),
        whatItDoes: L("Позволит задать свой красный бейдж с числом или текстом на иконке любого приложения и очистить все бейджи.", "Will let you set a custom red badge with a number or text on any app icon and clear all badges."),
        whatChanges: L("Планируется запись значения бейджа в базу состояния SpringBoard. Уведомления и данные приложений не затрагиваются.", "Planned: write the badge value to the SpringBoard state database. Notifications and app data are untouched."),
        supportedVersions: L("Планируется для iOS 15.0–27.3 RC при рабочем Hotd0g; на части сборок может понадобиться респринг.", "Planned for iOS 15.0 to 27.3 RC with working Hotd0g; some builds may need a respring."),
        risk: .low,
        howToUndo: L("Функция пока не добавлена. Позже NIME сохранит исходные бейджи и сможет вернуть их одной кнопкой.", "Not added yet. Later NIME will save original badges and restore them with one button.")
    )

    static let respringInfo = TweakInfo(
        id: "section-respring",
        title: L("Перезапустить рабочий стол", "Restart home screen"),
        whatItDoes: L("Перезапускает рабочий стол (SpringBoard). NIME по очереди пробует послать SIGKILL процессу SpringBoard, выполнить launchctl kickstart -k system/com.apple.SpringBoard и отправить системное уведомление.", "Restarts the home screen (SpringBoard). NIME tries to send SIGKILL to SpringBoard, run launchctl kickstart -k system/com.apple.SpringBoard and send a system notification, in that order."),
        whatChanges: L("Файлы и настройки не меняются. Экран мигнёт, приложение NIME закроется, рабочий стол загрузится заново. Несохранённые данные в других приложениях могут прерваться.", "Files and settings are untouched. The screen flashes, NIME closes and the home screen loads again. Unsaved data in other apps may be lost."),
        supportedVersions: L("Зависит от прав на конкретной iOS. NIME пробует три способа по порядку и показывает в журнале, какой из них ответил успехом. На части сборок ни один способ может не сработать.", "Depends on permissions on your iOS. NIME tries three methods in order and shows in the log which one succeeded. On some builds none may work."),
        risk: .medium,
        howToUndo: L("Перезапуск ничего не меняет в файлах, отменять его не нужно. Если рабочий стол не вернулся, подожди несколько секунд или перезагрузи телефон.", "Restart changes no files, so nothing needs undoing. If the home screen does not return, wait a few seconds or restart the phone.")
    )

    static let springBoardInfo = TweakInfo(
        id: "section-springboard",
        title: "SpringBoard",
        whatItDoes: L("Позволит включать мелкие переключатели SpringBoard: скрыть предупреждение о низком заряде, скрыть подсказку «вернуться в приложение», не выключать экран на зарядке, показывать номер сборки, заморозить секундную стрелку часов, включить Metal HUD и всегда сохранять Dynamic Island на скриншоте.", "Will let you toggle small SpringBoard switches: hide the low battery warning, hide the return-to-app hint, keep the screen on while charging, show the build number, freeze the clock second hand, enable Metal HUD and always keep Dynamic Island in screenshots."),
        whatChanges: L("Планируется правка пользовательских настроек SpringBoard. На iOS 27 часть ключей может не применяться без перезагрузки.", "Planned: edit SpringBoard user settings. On iOS 27 some keys may need a reboot to apply."),
        supportedVersions: L("Планируется для iOS 15.0–27.3 RC при рабочем Hotd0g; набор доступных переключателей зависит от версии iOS.", "Planned for iOS 15.0 to 27.3 RC with working Hotd0g; available switches depend on the iOS version."),
        risk: .medium,
        howToUndo: L("Функция пока не добавлена. Позже каждый переключатель получит сохранение исходного значения и откат.", "Not added yet. Later each switch will save its original value and support rollback.")
    )

    static let soundsInfo = TweakInfo(
        id: "section-sounds",
        title: L("Звуки", "Sounds"),
        whatItDoes: L("Позволит выключить тон начала и конца записи звонка, заменив файлы на тишину. Свои рингтоны и звуки сообщений сюда не входят: их и так можно выбрать в настройках.", "Will let you silence the call recording start and end tone by replacing files with silence. Custom ringtones and message sounds are not included: you can already pick them in Settings."),
        whatChanges: L("Планируется замена двух файлов в /var/mobile/Library/CallServices/Greetings/default на тишину той же длины и блокировка файлов от изменений.", "Planned: replace two files in /var/mobile/Library/CallServices/Greetings/default with silence of the same length and lock the files from changes."),
        supportedVersions: L("Планируется для iOS 15.0–27.3 RC при рабочем Hotd0g; доступность зависит от версии iOS.", "Planned for iOS 15.0 to 27.3 RC with working Hotd0g; availability depends on the iOS version."),
        risk: .medium,
        howToUndo: L("Функция пока не добавлена. Позже оригиналы будут сохраняться до первой замены, а файлы можно будет разблокировать и вернуть.", "Not added yet. Later originals will be saved before the first replacement, and files can be unlocked and restored.")
    )

    static let carPlayInfo = TweakInfo(
        id: "section-carplay",
        title: "CarPlay",
        whatItDoes: L("Позволит поставить свою картинку на фон CarPlay с обрезкой и откатом.", "Will let you set a custom CarPlay background image with cropping and rollback."),
        whatChanges: L("Планируется замена файла кэша обоев в контейнере CarPlayWallpaper. Другие данные CarPlay не затрагиваются.", "Planned: replace the wallpaper cache file in the CarPlayWallpaper container. Other CarPlay data is untouched."),
        supportedVersions: L("Планируется для iOS 16–27.3 RC при рабочем Hotd0g; на разных версиях путь к кэшу может отличаться.", "Planned for iOS 16 to 27.3 RC with working Hotd0g; the cache path may differ across versions."),
        risk: .medium,
        howToUndo: L("Функция пока не добавлена. Позже оригинал кэша будет сохраняться в NIME и возвращаться одной кнопкой.", "Not added yet. Later the cache original will be saved in NIME and restored with one button.")
    )

    static let experimentalInfo = TweakInfo(
        id: "section-experimental",
        title: L("Экспериментальное", "Experimental"),
        whatItDoes: L("Здесь появятся функции, которые работают не на всех версиях iOS. Сейчас в планах — установка своего шрифта TTF или OTF в /var/mobile/Library и его удаление.", "Features that do not work on every iOS version will appear here. Planned now: install a custom TTF or OTF font in /var/mobile/Library and remove it."),
        whatChanges: L("Планируется копирование файла шрифта в папку Library. Система может не подключить шрифт без дополнительного профиля, поэтому функция будет помечена как экспериментальная.", "Planned: copy the font file to the Library folder. The system may not load the font without an extra profile, so the feature will be marked experimental."),
        supportedVersions: L("Поведение зависит от версии iOS. Гарантировать работу на всех сборках нельзя.", "Behavior depends on the iOS version. Work on all builds cannot be guaranteed."),
        risk: .high,
        howToUndo: L("Функция пока не добавлена. Позже установленный шрифт можно будет удалить, а заменённый файл — вернуть из резервной копии.", "Not added yet. Later you can remove the installed font and restore a replaced file from backup.")
    )

    static let fontsInfo = TweakInfo(
        id: "soon-fonts",
        title: L("Шрифты (экспериментально)", "Fonts (experimental)"),
        whatItDoes: L("Позволит установить свой шрифт в формате TTF или OTF в /var/mobile/Library и удалить его.", "Will let you install a custom TTF or OTF font in /var/mobile/Library and remove it."),
        whatChanges: L("Планируется запись файла шрифта в папку Library. Система может не увидеть шрифт без профиля конфигурации, поэтому результат не гарантируется.", "Planned: write the font file to the Library folder. The system may not see the font without a configuration profile, so results are not guaranteed."),
        supportedVersions: L("Экспериментально, зависит от версии iOS и сборки.", "Experimental; depends on the iOS version and build."),
        risk: .high,
        howToUndo: L("Функция пока не добавлена. Позже можно будет удалить установленный шрифт и вернуть заменённый файл.", "Not added yet. Later you can remove the installed font and restore the replaced file.")
    )
}
