# NIME

**NIME** is an iOS companion app for importing compatible `.tendies` wallpaper descriptor archives and applying them through PosterBoard on supported system versions. It also includes engine diagnostics, an operation log, and a customizable glass-style interface.

**NIME** — приложение-компаньон для импорта совместимых архивов дескрипторов обоев `.tendies` и их применения через PosterBoard на поддерживаемых версиях iOS. В приложении также есть диагностика движка, журнал операций и настройка оформления.

> **Compatibility note / Важно:** PosterBoard access is version- and signing-dependent. An available route on one iOS release may stop working after a system update; NIME cannot guarantee compatibility with every device or release. / Доступ к PosterBoard зависит от версии iOS и подписи. Способ, работающий на одной версии, может перестать работать после обновления; совместимость со всеми устройствами и версиями не гарантируется.

## Features / Возможности

- Import a `.tendies` archive using the system document picker and validate it before installation.
- Apply compatible wallpaper descriptors and optionally open PosterBoard afterward.
- Check engine availability and review or copy diagnostic logs.
- Choose from four built-in palettes or create a custom accent color and adjust its brightness.
- Use system glass and material surfaces, haptic feedback, and Reduce Motion-aware transitions.
- Импорт `.tendies` через системный выбор файлов с проверкой архива перед установкой.
- Применение совместимых дескрипторов обоев и возможность открыть PosterBoard после установки.
- Проверка доступности движка, просмотр и копирование диагностического журнала.
- Четыре готовые палитры или собственный акцентный цвет с настройкой яркости.
- Системные стеклянные и материальные поверхности, тактильный отклик и анимации с учётом Reduce Motion.

## Requirements / Требования

- iPhone or iPad running **iOS 17 or later**.
- macOS, Xcode, and XcodeGen to build from source.
- A compatible PosterBoard access route and appropriate app signing for the selected engine.

- iPhone или iPad с **iOS 17 или новее**.
- Для сборки из исходников нужны macOS, Xcode и XcodeGen.
- Для выбранного движка требуется совместимый способ доступа к PosterBoard и соответствующая подпись приложения.

The deployment target is iOS 17 so the app can use Swift Observation, SwiftUI `sensoryFeedback`, and `contentTransition`. PosterBoard support itself is more restrictive and depends on the device, iOS release, and signing configuration.

Минимальная версия iOS — 17: приложение использует Swift Observation, SwiftUI `sensoryFeedback` и `contentTransition`. Доступность PosterBoard зависит от устройства, версии iOS и конфигурации подписи.

## Quick start / Быстрый старт

1. Install and open NIME, then use **Engine** to check the connection and read the result in **Log**.
2. Open **Wallpapers**, choose a compatible `.tendies` archive, and tap **Apply Wallpapers**.
3. If needed, open PosterBoard and refresh the wallpaper gallery. The system may take a moment to show the new entry.
4. Use **Settings → Customization** to choose a palette or set a custom accent color.

1. Установите и откройте NIME, затем во вкладке **Движок** проверьте подключение и изучите результат в **Журнале**.
2. Перейдите в **Обои**, выберите совместимый архив `.tendies` и нажмите **Применить обои**.
3. Если нужно, откройте PosterBoard и обновите галерею. Новая запись может появиться не сразу.
4. В разделе **Настройки → Кастомизация** выберите палитру или задайте собственный акцентный цвет.

### Wallpaper removal / Удаление обоев

The **Clear** action on the Wallpapers tab removes entries tracked by NIME. A separate, explicitly confirmed full-cleanup action is available in **Settings → General → Utilities**; it attempts to remove recognized descriptors from NIME, third-party, and Apple providers. This operation is destructive, system behavior can vary, and restoration may require an iOS update. Review the confirmation carefully before proceeding.

Кнопка **Очистить** на вкладке «Обои» удаляет записи, отслеживаемые NIME. Отдельная команда полной очистки с обязательным подтверждением находится в **Настройки → Основные → Утилиты**; она пытается удалить распознанные дескрипторы NIME, сторонних и Apple-провайдеров. Операция разрушительная, поведение зависит от системы, а восстановление может потребовать обновления iOS. Перед подтверждением внимательно прочитайте предупреждение.

## Build and test / Сборка и тесты

```sh
brew install xcodegen
xcodegen generate
open WallpaperSetter.xcodeproj
```

Select the `WallpaperSetter` scheme in Xcode and configure signing for device installation. The project also has a GitHub Actions workflow that builds an unsigned IPA and runs unit and UI tests. An unsigned IPA is not ready to install on a device until it has been signed.

Выберите в Xcode схему `WallpaperSetter` и настройте подпись для установки на устройство. GitHub Actions также собирает неподписанный IPA и запускает unit- и UI-тесты. Неподписанный IPA нельзя установить на устройство без подписи.

The application bundle identifier is `com.zaka.wallpapersetter`; the on-device app name is **NIME**. Technical target and scheme names are retained for compatibility with existing project tooling.

Bundle ID приложения — `com.zaka.wallpapersetter`; имя приложения на устройстве — **NIME**. Технические имена target и scheme сохранены для совместимости с инструментами проекта.

## Compatibility and limitations / Совместимость и ограничения

- NIME supports `.tendies` descriptor archives, not a full PosterBoard container or database dump.
- Engine routes are version-specific. The Class-7 route requires the `group.com.zaka.wallpapersetter` entitlement; the Legacy route is intended for newer supported releases. The correct route depends on the device and iOS version.
- Free Apple ID signing generally expires after seven days and may require reinstalling or re-signing the app.
- Clearing NIME-tracked entries is different from the separate full-cleanup action. Neither operation should be treated as a guaranteed way to restore or modify every system wallpaper.

- NIME работает с архивами дескрипторов `.tendies`, а не с полным дампом контейнера PosterBoard или его базы данных.
- Маршруты движка зависят от версии системы. Для Class-7 требуется entitlement `group.com.zaka.wallpapersetter`; Legacy предназначен для некоторых более новых поддерживаемых версий. Подходящий маршрут зависит от устройства и версии iOS.
- Подпись бесплатным Apple ID обычно действует семь дней; может потребоваться повторная подпись или установка приложения.
- Очистка записей NIME и отдельная полная очистка — разные операции. Ни одна из них не гарантирует восстановление или изменение всех системных обоев.

## Privacy / Приватность

NIME processes the archive selected by the user on-device and does not provide a cloud installation service. The app may open the Telegram or GitHub links below only when the user taps them.

NIME обрабатывает выбранный пользователем архив на устройстве и не предоставляет облачный сервис установки. Ссылки на Telegram и GitHub открываются только по нажатию пользователя.

## Author and project / Автор и проект

- **Author / Автор:** [@clugg on Telegram](https://t.me/clugg)
- **Source code / Исходный код:** [X1whey/Nime on GitHub](https://github.com/X1whey/Nime)

## Third-party notices and license / Лицензии и сторонние компоненты

The project includes the Hotd0g engine under GPLv3 and a KAMUI adaptation with an MIT notice. See [`Hotd0g/LICENSE.upstream.txt`](Hotd0g/LICENSE.upstream.txt) and [`Hotd0g/KAMUI-NOTICE.txt`](Hotd0g/KAMUI-NOTICE.txt). Follow the applicable license terms when redistributing the app or its source.

В проект входят движок Hotd0g под GPLv3 и адаптация KAMUI с уведомлением MIT. См. [`Hotd0g/LICENSE.upstream.txt`](Hotd0g/LICENSE.upstream.txt) и [`Hotd0g/KAMUI-NOTICE.txt`](Hotd0g/KAMUI-NOTICE.txt). При распространении приложения или исходников соблюдайте применимые условия лицензий.
