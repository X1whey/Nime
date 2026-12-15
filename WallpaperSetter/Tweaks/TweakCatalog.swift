import Foundation

/// Russian help texts for the "Твики" tab. Later tweaks add their own entries here.
enum TweakCatalog {
    static let mainSectionInfo = TweakInfo(
        id: "section-main",
        title: "Основное",
        whatItDoes: "Ссылки на уже готовые возможности NIME: обои PosterBoard и темы экрана код-пароля. Они остаются на своих вкладках и работают как раньше.",
        whatChanges: "Ничего не меняется само по себе. Кнопки в этом разделе только открывают нужную вкладку приложения.",
        supportedVersions: "Зависит от выбранной функции: обои — iOS 16+, темы код-пароля — iOS 15.0–27.3 RC при рабочем Hotd0g.",
        risk: .low,
        howToUndo: "Ничего отменять не нужно: раздел только открывает существующие экраны."
    )

    static let wallpapersInfo = TweakInfo(
        id: "wallpapers-link",
        title: "Обои PosterBoard (.tendies)",
        whatItDoes: "Открывает вкладку «Обои»: там можно выбрать архив .tendies и применить обои через PosterBoard.",
        whatChanges: "NIME добавляет новые дескрипторы обоев в хранилище PosterBoard. Системные и чужие обои не удаляются.",
        supportedVersions: "iOS 16 и новее. Нужен рабочий доступ Hotd0g на конкретном устройстве.",
        risk: .low,
        howToUndo: "На вкладке «Обои» нажми «Очистить»: удалятся только дескрипторы, установленные NIME. Системные обои останутся."
    )

    static let passcodeInfo = TweakInfo(
        id: "passcode-link",
        title: "Темы экрана пароля (.passthm)",
        whatItDoes: "Открывает вкладку «Пароли»: там можно установить тему .passthm на клавиатуру экрана ввода код-пароля.",
        whatChanges: "Заменяет PNG-файлы клавиш в кэше TelephonyUI-8, -9 или -10 и сохраняет оригиналы в NIME.",
        supportedVersions: "iOS 15.0–27.3 RC при рабочем Hotd0g. Сначала открой экран код-пароля, чтобы iOS создала кэш.",
        risk: .medium,
        howToUndo: "На вкладке «Пароли» нажми «Вернуть тему Apple» или восстанови сохранённые оригиналы клавиш."
    )

    static let walletInfo = TweakInfo(
        id: "section-wallet",
        title: "Карточки Apple Wallet",
        whatItDoes: "Заменяет обложку выбранной карты Apple Wallet на твою картинку. Ты сам выбираешь кадр: двигаешь фото пальцем и меняешь масштаб щипком.",
        whatChanges: "В папке карты /var/mobile/Library/Passes/Cards/<карта>.pkpass заменяются только существующие файлы обложки (cardBackgroundCombined, background, strip, diffuse) с сохранением их размера: 1536×969 (@3x), 1024×646 (@2x), 512×323 (1x) или PDF. Рядом помечается кэш .cache/.pkcache, чтобы Wallet перерисовал карту. Баланс, номер карты и платёжные данные не меняются.",
        supportedVersions: "iOS 16.0–27.3 RC при рабочем Hotd0g. Используется тот же путь и формат, что в Facet, HotSkins и HotCards. У Apple Card и Apple Cash нет статичной обложки — для них замена не сработает.",
        risk: .medium,
        howToUndo: "Перед первой записью NIME сохраняет оригиналы в свою папку. Нажми «Вернуть как было» у карты или «Вернуть все карты» — оригиналы запишутся обратно байт в байт. После этого открой Wallet заново или закрой его из переключателя приложений."
    )

    static let statusBarInfo = TweakInfo(
        id: "section-statusbar",
        title: "Статус-бар",
        whatItDoes: "Меняет отдельные части статус-бара без инъекций: текст оператора, тип сети (4G/LTE/5G), числовой уровень сотового сигнала и скрытие некоторых значков. Для каждого пункта есть свой выключатель и возврат.",
        whatChanges: "NIME пишет файл переопределений SpringBoard: на iOS 16–26 это /var/mobile/Library/SpringBoard/statusBarOverrides (бинарная структура), на iOS 27+ — StatusBarOverrides.archive (бинарный plist). Файлы /System, Keychain, TCC, Health, MobileGestalt и Dynamic Island не затрагиваются. Перед первой записью оригинал сохраняется в хранилище NIME.",
        supportedVersions: "iOS 16–26 — основной классический формат; iOS 27+ — архивный plist с ограниченным набором пунктов. Нужен рабочий Hotd0g. На iOS 15 раздел недоступен.",
        risk: .medium,
        howToUndo: "Выключи отдельный переключатель или нажми «Вернуть» у пункта — он перестанет действовать, остальные останутся. Кнопка «Вернуть всё» запишет сохранённый оригинал файла байт в байт (или удалит файл, если его не было). После возврата нужен respring."
    )

    static func statusBarFeatureInfo(_ feature: StatusBarFeature, iosMajor: Int) -> TweakInfo {
        let supported = StatusBarAvailability.isSupported(feature, iosMajor: iosMajor)
        let reason = StatusBarAvailability.unsupportedReason(feature, iosMajor: iosMajor)
        switch feature {
        case .carrier:
            return TweakInfo(
                id: "status-carrier",
                title: "Своё имя оператора",
                whatItDoes: "Показывает твой текст вместо названия сотового оператора в статус-баре.",
                whatChanges: "В файле переопределений заполняются строки serviceString и serviceCrossfadeString. Название оператора в настройках SIM и тариф не меняются.",
                supportedVersions: supported ? "iOS 16–27+ при рабочем Hotd0g: классическая структура на iOS 16–26 и архив iOS 27+." : reason,
                risk: .low,
                howToUndo: "Нажми «Вернуть» у пункта или очисти текст и примени: переопределение имени оператора снимется, остальные пункты останутся."
            )
        case .networkType:
            return TweakInfo(
                id: "status-network-type",
                title: "Тип сети (4G / LTE / 5G)",
                whatItDoes: "Меняет подпись типа мобильной сети в статус-баре, например показывает 4G вместо LTE, если сеть это поддерживает.",
                whatChanges: "В переопределении задаётся dataNetworkType (5 — 4G, 6 — LTE, 10 — 5G). Скорость интернета и реальный тип соединения не меняются, меняется только подпись.",
                supportedVersions: supported ? "iOS 16–27+ при рабочем Hotd0g. На iOS 27+ подпись задаётся в архивном plist." : reason,
                risk: .low,
                howToUndo: "Выбери «Вернуть» в меню типа сети: подпись снова будет определять система."
            )
        case .numericSignal:
            return TweakInfo(
                id: "status-numeric-signal",
                title: "Уровень сигнала цифрами",
                whatItDoes: "Просит SpringBoard показывать числовое (сырое) значение сотового сигнала вместо обычной шкалы из палочек или вместе с ней, если система это поддерживает.",
                whatChanges: "В переопределении включается displayRawGSMSignal и overrideDisplayRawGSMSignal. Это не точный dBm-график: iOS показывает своё сырое значение сигнала, и оно обновляется системой.",
                supportedVersions: supported ? "iOS 16–26 при рабочем Hotd0g. На iOS 27+ не поддерживается без инъекции." : reason,
                risk: .low,
                howToUndo: "Выключи переключатель или нажми «Вернуть»: снова показывается обычная шкала сигнала."
            )
        case .wifiSpeed:
            return TweakInfo(
                id: "status-wifi-speed",
                title: "Скорость Wi-Fi в реальном времени",
                whatItDoes: "Показывал бы текущую скорость Wi-Fi (Мбит/с) в статус-баре.",
                whatChanges: "Пункт отключён и ничего не меняет: без инъекции в SpringBoard нельзя обновлять скорость каждую секунду через файл переопределений.",
                supportedVersions: reason,
                risk: .low,
                howToUndo: "Ничего возвращать не нужно: пункт не изменяет файлы."
            )
        case .hideWiFi:
            return TweakInfo(
                id: "status-hide-wifi",
                title: "Скрыть значок Wi-Fi",
                whatItDoes: "Убирает значок Wi-Fi из статус-бара. Wi-Fi при этом продолжает работать.",
                whatChanges: "В классическом переопределении отключается элемент статус-бара с индексом 9 (индикатор сети Wi-Fi). Сам Wi-Fi не выключается.",
                supportedVersions: supported ? "iOS 16–26 при рабочем Hotd0g. На iOS 27+ не поддерживается через архив." : reason,
                risk: .low,
                howToUndo: "Выключи переключатель или нажми «Вернуть»: значок Wi-Fi снова появится."
            )
        case .batteryPercent:
            return TweakInfo(
                id: "status-battery-percent",
                title: "Процент заряда рядом с батареей",
                whatItDoes: "Показывал бы живой процент заряда рядом со значком батареи.",
                whatChanges: "Пункт отключён и ничего не меняет: файл переопределений умеет задать только фиксированное число или строку, а не живой заряд. В настройках iOS «Аккумулятор → Процент заряда» процент уже показывается внутри значка.",
                supportedVersions: reason,
                risk: .low,
                howToUndo: "Ничего возвращать не нужно: пункт не изменяет файлы."
            )
        case .clockSeconds:
            return TweakInfo(
                id: "status-clock-seconds",
                title: "Секунды в часах",
                whatItDoes: "Показывал бы секунды в часах статус-бара.",
                whatChanges: "Пункт отключён и ничего не меняет: переопределение статус-бара может подставить только статичную строку времени, которая не будет тикать. Настоящие секунды требуют инъекции в SpringBoard.",
                supportedVersions: reason,
                risk: .low,
                howToUndo: "Ничего возвращать не нужно: пункт не изменяет файлы."
            )
        case .hideBattery:
            return TweakInfo(
                id: "status-hide-battery",
                title: "Скрыть значок батареи",
                whatItDoes: "Убирает значок батареи из статус-бара. Заряд и работа телефона не меняются.",
                whatChanges: "В классическом переопределении отключается элемент статус-бара с индексом 12 (основная батарея).",
                supportedVersions: supported ? "iOS 16–26 при рабочем Hotd0g. На iOS 27+ не поддерживается через архив." : reason,
                risk: .low,
                howToUndo: "Выключи переключатель или нажми «Вернуть»: значок батареи вернётся."
            )
        case .hideBluetooth:
            return TweakInfo(
                id: "status-hide-bluetooth",
                title: "Скрыть значок Bluetooth",
                whatItDoes: "Убирает значок Bluetooth из статус-бара. Bluetooth продолжает работать.",
                whatChanges: "На iOS 16–26 отключается элемент статус-бара с индексом 16. На iOS 27+ в архив записывается отключённая запись bluetoothEntry.",
                supportedVersions: supported ? "iOS 16–27+ при рабочем Hotd0g." : reason,
                risk: .low,
                howToUndo: "Выключи переключатель или нажми «Вернуть»: значок Bluetooth снова появится, когда он включён."
            )
        case .hideSignal:
            return TweakInfo(
                id: "status-hide-signal",
                title: "Скрыть индикатор сигнала",
                whatItDoes: "Убирает шкалу сотового сигнала из статус-бара. Связь и звонки работают как обычно.",
                whatChanges: "В классическом переопределении отключается элемент статус-бара с индексом 4 (шкала сотового сигнала). Имя оператора остаётся.",
                supportedVersions: supported ? "iOS 16–26 при рабочем Hotd0g. На iOS 27+ не поддерживается через архив." : reason,
                risk: .low,
                howToUndo: "Выключи переключатель или нажми «Вернуть»: шкала сигнала вернётся."
            )
        case .hideFocus:
            return TweakInfo(
                id: "status-hide-focus",
                title: "Скрыть значок оповещений (Focus)",
                whatItDoes: "Убирает из статус-бара значок режима фокусировки / «Не беспокоить». На iPhone это и есть значок оповещений в статус-баре; отдельного общего значка уведомлений там нет.",
                whatChanges: "На iOS 16–26 отключается элемент статус-бара с индексом 2 (Quiet Mode / Focus). На iOS 27+ в архив записывается отключённая запись quietModeEntry.",
                supportedVersions: supported ? "iOS 16–27+ при рабочем Hotd0g." : reason,
                risk: .low,
                howToUndo: "Выключи переключатель или нажми «Вернуть»: значок Focus снова появится."
            )
        }
    }

    static let iconsInfo = TweakInfo(
        id: "section-icons",
        title: "Иконки приложений",
        whatItDoes: "Позволит выбрать установленное приложение, выбрать картинку, обрезать её в квадрат и заменить иконку на домашнем экране.",
        whatChanges: "Планируется создание локальной иконки-обёртки и замена значка на домашнем экране. Данные самого приложения не меняются.",
        supportedVersions: "Планируется для iOS 15.0–27.3 RC при рабочем Hotd0g; поведение зависит от версии SpringBoard.",
        risk: .medium,
        howToUndo: "Функция пока не добавлена. Позже можно будет вернуть исходную иконку для одного приложения или для всех сразу."
    )

    static let badgesInfo = TweakInfo(
        id: "section-badges",
        title: "Бейджи на иконках",
        whatItDoes: "Позволит задать свой красный бейдж с числом или текстом на иконке любого приложения и очистить все бейджи.",
        whatChanges: "Планируется запись значения бейджа в базу состояния SpringBoard. Уведомления и данные приложений не затрагиваются.",
        supportedVersions: "Планируется для iOS 15.0–27.3 RC при рабочем Hotd0g; на части сборок может понадобиться респринг.",
        risk: .low,
        howToUndo: "Функция пока не добавлена. Позже NIME сохранит исходные бейджи и сможет вернуть их одной кнопкой."
    )

    static let respringInfo = TweakInfo(
        id: "section-respring",
        title: "Перезапустить рабочий стол",
        whatItDoes: "Перезапускает рабочий стол (SpringBoard). NIME по очереди пробует послать SIGKILL процессу SpringBoard, выполнить launchctl kickstart -k system/com.apple.SpringBoard и отправить системное уведомление.",
        whatChanges: "Файлы и настройки не меняются. Экран мигнёт, приложение NIME закроется, рабочий стол загрузится заново. Несохранённые данные в других приложениях могут прерваться.",
        supportedVersions: "Зависит от прав на конкретной iOS. NIME пробует три способа по порядку и показывает в журнале, какой из них ответил успехом. На части сборок ни один способ может не сработать.",
        risk: .medium,
        howToUndo: "Перезапуск ничего не меняет в файлах, отменять его не нужно. Если рабочий стол не вернулся, подожди несколько секунд или перезагрузи телефон."
    )

    static let springBoardInfo = TweakInfo(
        id: "section-springboard",
        title: "SpringBoard",
        whatItDoes: "Позволит включать мелкие переключатели SpringBoard: скрыть предупреждение о низком заряде, скрыть подсказку «вернуться в приложение», не выключать экран на зарядке, показывать номер сборки, заморозить секундную стрелку часов, включить Metal HUD и всегда сохранять Dynamic Island на скриншоте.",
        whatChanges: "Планируется правка пользовательских настроек SpringBoard. На iOS 27 часть ключей может не применяться без перезагрузки.",
        supportedVersions: "Планируется для iOS 15.0–27.3 RC при рабочем Hotd0g; набор доступных переключателей зависит от версии iOS.",
        risk: .medium,
        howToUndo: "Функция пока не добавлена. Позже каждый переключатель получит сохранение исходного значения и откат."
    )

    static let soundsInfo = TweakInfo(
        id: "section-sounds",
        title: "Звуки",
        whatItDoes: "Позволит выключить тон начала и конца записи звонка, заменив файлы на тишину. Свои рингтоны и звуки сообщений сюда не входят: их и так можно выбрать в настройках.",
        whatChanges: "Планируется замена двух файлов в /var/mobile/Library/CallServices/Greetings/default на тишину той же длины и блокировка файлов от изменений.",
        supportedVersions: "Планируется для iOS 15.0–27.3 RC при рабочем Hotd0g; доступность зависит от версии iOS.",
        risk: .medium,
        howToUndo: "Функция пока не добавлена. Позже оригиналы будут сохраняться до первой замены, а файлы можно будет разблокировать и вернуть."
    )

    static let carPlayInfo = TweakInfo(
        id: "section-carplay",
        title: "CarPlay",
        whatItDoes: "Позволит поставить свою картинку на фон CarPlay с обрезкой и откатом.",
        whatChanges: "Планируется замена файла кэша обоев в контейнере CarPlayWallpaper. Другие данные CarPlay не затрагиваются.",
        supportedVersions: "Планируется для iOS 16–27.3 RC при рабочем Hotd0g; на разных версиях путь к кэшу может отличаться.",
        risk: .medium,
        howToUndo: "Функция пока не добавлена. Позже оригинал кэша будет сохраняться в NIME и возвращаться одной кнопкой."
    )

    static let experimentalInfo = TweakInfo(
        id: "section-experimental",
        title: "Экспериментальное",
        whatItDoes: "Здесь появятся функции, которые работают не на всех версиях iOS. Сейчас в планах — установка своего шрифта TTF или OTF в /var/mobile/Library и его удаление.",
        whatChanges: "Планируется копирование файла шрифта в папку Library. Система может не подключить шрифт без дополнительного профиля, поэтому функция будет помечена как экспериментальная.",
        supportedVersions: "Поведение зависит от версии iOS. Гарантировать работу на всех сборках нельзя.",
        risk: .high,
        howToUndo: "Функция пока не добавлена. Позже установленный шрифт можно будет удалить, а заменённый файл — вернуть из резервной копии."
    )

    static let fontsInfo = TweakInfo(
        id: "soon-fonts",
        title: "Шрифты (экспериментально)",
        whatItDoes: "Позволит установить свой шрифт в формате TTF или OTF в /var/mobile/Library и удалить его.",
        whatChanges: "Планируется запись файла шрифта в папку Library. Система может не увидеть шрифт без профиля конфигурации, поэтому результат не гарантируется.",
        supportedVersions: "Экспериментально, зависит от версии iOS и сборки.",
        risk: .high,
        howToUndo: "Функция пока не добавлена. Позже можно будет удалить установленный шрифт и вернуть заменённый файл."
    )
}
