# NIME

**NIME** is an iOS companion app for importing compatible `.tendies` wallpaper descriptor archives and applying them through PosterBoard on supported system versions. It also includes engine diagnostics, an operation log, and a customizable glass-style interface.

**NIME** — приложение-компаньон для импорта совместимых архивов дескрипторов обоев `.tendies` и их применения через PosterBoard на поддерживаемых версиях iOS. В приложении также есть диагностика движка, журнал операций и настройка оформления.

> **Compatibility note / Важно:** PosterBoard access is version- and signing-dependent. An available route on one iOS release may stop working after a system update; NIME cannot guarantee compatibility with every device or release. / Доступ к PosterBoard зависит от версии iOS и подписи. Способ, работающий на одной версии, может перестать работать после обновления; совместимость со всеми устройствами и версиями не гарантируется.

## Features / Возможности

- Import a `.tendies` archive using the system document picker and validate it before installation.
- Apply compatible wallpaper descriptors and optionally open PosterBoard afterward.
- Check engine availability and review or copy diagnostic logs.
- Import supported `.passthm` passcode-key themes through a validated, narrowly scoped Hotd0g route; reset cached key images to let iOS recreate Apple's stock theme.
- Choose from four built-in palettes or create a custom accent color and adjust its brightness.
- Use system glass and material surfaces, haptic feedback, and Reduce Motion-aware transitions; newer visual effects fall back on iOS 15–25.
- Импорт `.tendies` через системный выбор файлов с проверкой архива перед установкой.
- Применение совместимых дескрипторов обоев и возможность открыть PosterBoard после установки.
- Проверка доступности движка, просмотр и копирование диагностического журнала.
- Импорт поддерживаемых тем клавиш код-пароля `.passthm` через ограниченный маршрут Hotd0g; сброс кэша клавиш для повторного создания стандартной темы iOS.
- Четыре готовые палитры или собственный акцентный цвет с настройкой яркости.
- Системные стеклянные и материальные поверхности, тактильный отклик и анимации с учётом Reduce Motion; новые визуальные эффекты заменяются совместимыми вариантами на iOS 15–25.

## Requirements / Требования

- iPhone or iPad running **iOS 15 or later**. Passcode-theme access depends on Hotd0g working on that device; PosterBoard wallpaper installation requires iOS 16 or later.
- macOS, Xcode, and XcodeGen to build from source.
- Hotd0g access is device- and iOS-build-dependent; an app signature alone cannot guarantee that the system route is available.

- iPhone или iPad с **iOS 15 или новее**. Доступ к темам код-пароля зависит от работы Hotd0g на устройстве; установка обоев PosterBoard требует iOS 16 или новее.
- Для сборки из исходников нужны macOS, Xcode и XcodeGen.
- Для выбранного движка требуется совместимый способ доступа к PosterBoard и соответствующая подпись приложения.

The deployment target is iOS 15. On iOS 17 and later, NIME keeps its native SwiftUI haptics, content transitions, and system glass; older releases use compatible state, haptic, and material fallbacks. Passcode theme application checks the actual TelephonyUI cache and write access before changing files. PosterBoard wallpaper installation is guarded to iOS 16 and later.

Минимальная версия iOS — 15. На iOS 17 и новее сохраняются системные SwiftUI-отклики, переходы и стеклянные эффекты; на старых версиях используются совместимые реализации состояния, тактильного отклика и материалов. Перед изменением файлов NIME проверяет фактический доступ к кэшу TelephonyUI. Установка обоев PosterBoard доступна только на iOS 16 и новее.

## Quick start / Быстрый старт

1. Install and open NIME, then use **Engine** to check the connection and read the result in **Log**.
2. Open **Wallpapers**, choose a compatible `.tendies` archive, and tap **Apply Wallpapers**.
3. If needed, open PosterBoard and refresh the wallpaper gallery. The system may take a moment to show the new entry.
4. To apply a passcode theme, first open the system passcode keypad once so iOS creates its TelephonyUI cache. Then open **Passwords**, choose a compatible `.passthm` package, and apply it. Use **Settings → Engine** for Hotd0g diagnostics.
5. Use **Settings → Customization** to choose a palette or set a custom accent color.

1. Установите и откройте NIME. Для диагностики Hotd0g откройте **Настройки → Движок**.
2. Перейдите в **Обои**, выберите совместимый архив `.tendies` и нажмите **Применить обои**.
3. Если нужно, откройте PosterBoard и обновите галерею. Новая запись может появиться не сразу.
4. Для темы код-пароля сначала открой системную клавиатуру код-пароля, чтобы iOS создала кэш TelephonyUI. Затем открой **Пароли**, выбери совместимый `.passthm` и примени его.
5. В разделе **Настройки → Кастомизация** выбери палитру или задай собственный акцентный цвет.

### Tweaks tab / Вкладка «Твики»

The **Tweaks** tab opens each module in its own sheet with a help button, an operation log and rollback where files change. What runs on the device and what stays local inside NIME:

- **Icons**: switches the NIME app icon to the bundled `AppIconViolet` alternate icon and exports a 1024×1024 PNG for a Shortcuts home screen shortcut. Local/public iOS APIs only.
- **Badges**: sets the real NIME badge through UserNotifications and manages local mock badges on a home screen mockup inside NIME. System icons and SpringBoard data are not touched.
- **SpringBoard**: local switches and mockup (warning banner, return hint, charging screen-on, build label, frozen clock, FPS meter, Dynamic Island in exported mock) plus the **Battery percentage** and **Clock seconds** panels. Nothing is written to SpringBoard.
- **Sounds**: silences the call recording start/end tone through Hotd0g with backup and locks, and plays bundled NIME event sounds (import, verification error, action done) inside the app only.
- **CarPlay**: editor and export of a 1600×900 PNG for CarPlay wallpapers. Files and cache inside CarPlay are not changed.
- **Fonts (experimental)**: copies a TTF/OTF up to 20 MB into NIME's folder in `/var/mobile/Library/Fonts` through Hotd0g, lists and removes them. iOS may not load the font without a profile.
- **PosterBoard video wallpapers**: imports a gallery video up to 12 seconds, renders JPEG frames and a PosterBoard descriptor (CAML, index, Wallpaper.plist, providerInfo), installs it through the same route as `.tendies`, and lists/removes NIME video descriptors. Regular `.tendies` wallpapers and passcode themes are untouched.
- **Cache cleaner**: scans app containers available through Hotd0g, measures `Library/Caches` and `tmp`, deletes only their contents after confirmation and reports freed bytes. Large-file search is read-only.
- **Screen resolution (ResSet27)**: iPhone 13 Pro preset and manual width/height, writes `canvas_width`/`canvas_height` into `com.apple.iokit.IOMobileGraphicsFamily.plist` through Hotd0g with a backup, applies with NeoSpring respring, resets to the native size and warns about a reboot.
- **MobileGestalt**: shows and searches `CacheExtra`, edits only allowlisted safe fields (string, integer, real, boolean, data, date, array, dictionary), applies region and safe flag presets with confirmation, keeps a journal and supports per-field and full rollback. Face ID, model, board, CPU, unique identifiers and kernel methods are read-only; Disable Daemons is not used.
- **Status bar speed, battery percent and clock panels**: local NIME panels opened from the Status bar section; the system status bar and its override file are not changed.

Вкладка **«Твики»** открывает каждый модуль в отдельном листе со справкой, журналом операций и откатом там, где меняются файлы. Что работает на устройстве, а что остаётся локально в NIME:

- **Иконки**: переключение значка NIME на альтернативную иконку `AppIconViolet` из сборки и экспорт PNG 1024×1024 для ярлыка в «Командах». Только публичные API iOS.
- **Бейджи**: настоящий бейдж NIME через UserNotifications и локальные бейджи на макете домашнего экрана внутри NIME. Системные иконки и база SpringBoard не меняются.
- **SpringBoard**: локальные переключатели и макет (баннер низкого заряда, подсказка возврата, экран на зарядке, номер сборки, заморозка часов, FPS-счётчик, Dynamic Island в экспорте макета) и панели **«Процент заряда»** и **«Секунды в часах»**. В SpringBoard ничего не записывается.
- **Звуки**: тишина для тона начала и конца записи звонка через Hotd0g с бэкапом и блокировкой файлов и встроенные звуки событий NIME (импорт, ошибка проверки, действие выполнено) только внутри приложения.
- **CarPlay**: редактор и экспорт PNG 1600×900 для фона CarPlay. Файлы и кэш CarPlay не изменяются.
- **Шрифты (экспериментально)**: копирование TTF/OTF до 20 МБ в папку NIME в `/var/mobile/Library/Fonts` через Hotd0g, список и удаление. iOS может не подключить шрифт без профиля.
- **Видео-обои PosterBoard**: импорт видео из галереи до 12 секунд, нарезка JPEG-кадров и дескриптора PosterBoard (CAML, index, Wallpaper.plist, providerInfo), установка тем же маршрутом, что и `.tendies`, список и удаление видео-дескрипторов NIME. Обычные обои `.tendies` и темы код-пароля не затрагиваются.
- **Чистка кэша**: контейнеры приложений, доступные через Hotd0g, размер `Library/Caches` и `tmp`, удаление только их содержимого по подтверждению и отчёт об освобождённом месте. Поиск больших файлов ничего не удаляет.
- **Разрешение экрана (ResSet27)**: пресет iPhone 13 Pro и ручной ввод ширины/высоты, запись `canvas_width`/`canvas_height` в `com.apple.iokit.IOMobileGraphicsFamily.plist` через Hotd0g с бэкапом, применение с respring NeoSpring, сброс к родному и предупреждение о перезагрузке.
- **MobileGestalt**: просмотр и поиск `CacheExtra`, правка только безопасных полей (строка, целое, дробное, bool, data, дата, массив, словарь), пресеты региона и безопасных флагов с подтверждением, журнал и откат поля или полный откат. Face ID, модель, плата, CPU, уникальные идентификаторы и ядровые методы доступны только для просмотра; Disable Daemons не используется.
- **Панели скорости Wi-Fi, процента заряда и секунд**: локальные панели NIME из раздела «Статус-бар»; системный статус-бар и файл переопределений не меняются.

### Wallpaper removal / Удаление обоев

The **Clear** action on the Wallpapers tab removes entries tracked by NIME. A separate, explicitly confirmed full-cleanup action is available in **Settings → General → Utilities**; it attempts to remove recognized descriptors from NIME, third-party, and Apple providers. This operation is destructive, system behavior can vary, and restoration may require an iOS update. Review the confirmation carefully before proceeding.

Кнопка **Очистить** на вкладке «Обои» удаляет записи, отслеживаемые NIME. Отдельная команда полной очистки с обязательным подтверждением находится в **Настройки → Основные → Утилиты**; она пытается удалить распознанные дескрипторы NIME, сторонних и Apple-провайдеров. Операция разрушительная, поведение зависит от системы, а восстановление может потребовать обновления iOS. Перед подтверждением внимательно прочитайте предупреждение.

## Build and test / Сборка и тесты

```sh
brew install xcodegen
xcodegen generate
open WallpaperSetter.xcodeproj
```

Select the `WallpaperSetter` scheme in Xcode and configure signing for device installation. The project also has a GitHub Actions workflow that builds an unsigned IPA and runs the `WallpaperSetterTests` unit tests on an iOS Simulator. The UI test target is kept compiling and current but is not run in CI. An unsigned IPA is not ready to install on a device until it has been signed.

Выберите в Xcode схему `WallpaperSetter` и настройте подпись для установки на устройство. GitHub Actions также собирает неподписанный IPA и запускает unit-тесты `WallpaperSetterTests` на симуляторе iOS. Цель UI-тестов поддерживается в актуальном и компилируемом состоянии, но в CI не запускается. Неподписанный IPA нельзя установить на устройство без подписи.

The application bundle identifier is `com.zaka.wallpapersetter`; the on-device app name is **NIME**. Technical target and scheme names are retained for compatibility with existing project tooling.

Bundle ID приложения — `com.zaka.wallpapersetter`; имя приложения на устройстве — **NIME**. Технические имена target и scheme сохранены для совместимости с инструментами проекта.

## Compatibility and limitations / Совместимость и ограничения

- NIME supports `.tendies` descriptor archives, not a full PosterBoard container or database dump.
- The passcode importer accepts the `.passthm` layout observed in the provided sample: PNG assets under `CustomPasscodeTheme/TelephonyUI-8`, `-9`, or `-10`. Static strings in the examined SwissKnife IPA show the `PasscodeKey-%s.png` naming pattern and explicitly describe resetting known-key cache files so iOS can recreate them. NIME replaces only matching files already present and its Apple reset action clears only those cached key images; runtime regeneration still requires device-level validation. Other package layouts are rejected.
- NIME uses Hotd0g as its single engine. The upstream author claims iOS 15.0–27.3 RC support, but access must be verified on the actual device and OS build; compatibility is not guaranteed.
- Free Apple ID signing generally expires after seven days and may require reinstalling or re-signing the app.
- Clearing NIME-tracked entries is different from the separate full-cleanup action. Neither operation should be treated as a guaranteed way to restore or modify every system wallpaper.

- NIME работает с архивами дескрипторов `.tendies`, а не с полным дампом контейнера PosterBoard или его базы данных.
- Импортёр код-пароля принимает структуру `.passthm` из предоставленного образца: PNG в `CustomPasscodeTheme/TelephonyUI-8`, `-9` или `-10`. Статические строки SwissKnife IPA указывают на имена `PasscodeKey-%s.png` и сброс известных файлов кэша, чтобы iOS могла создать системные изображения заново. NIME заменяет только уже существующие клавиши и при сбросе удаляет только эти кэшированные изображения. Автоматическое восстановление системных изображений всё равно требует проверки на устройстве. Другие структуры архива отклоняются.
- NIME использует Hotd0g как единственный движок. Автор заявляет поддержку iOS 15.0–27.3 RC, но доступ нужно проверять на конкретном устройстве и сборке iOS; совместимость не гарантируется.
- Подпись бесплатным Apple ID обычно действует семь дней; может потребоваться повторная подпись или установка приложения.
- Очистка записей NIME и отдельная полная очистка — разные операции. Ни одна из них не гарантирует восстановление или изменение всех системных обоев.

## Privacy / Приватность

NIME processes the archive selected by the user on-device and does not provide a cloud installation service. The app may open the Telegram or GitHub links below only when the user taps them.

NIME обрабатывает выбранный пользователем архив на устройстве и не предоставляет облачный сервис установки. Ссылки на Telegram и GitHub открываются только по нажатию пользователя.

## Author and project / Автор и проект

- **Author / Автор:** [@clugg on Telegram](https://t.me/clugg)
- **Source code / Исходный код:** [X1whey/Nime on GitHub](https://github.com/X1whey/Nime)

## Third-party notices and license / Лицензии и сторонние компоненты

The project includes the Hotd0g engine under GPLv3. See [`Hotd0g/LICENSE.upstream.txt`](Hotd0g/LICENSE.upstream.txt) and follow the license terms when redistributing the app or its source.

В проект входит движок Hotd0g под GPLv3. См. [`Hotd0g/LICENSE.upstream.txt`](Hotd0g/LICENSE.upstream.txt) и соблюдайте условия лицензии при распространении приложения или исходников.
