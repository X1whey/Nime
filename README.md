# Nime

**RU:** Установка совместимых динамических обоев в PosterBoard на поддерживаемых версиях iOS. Настрой внешний вид приложения: выбери палитру или задай собственный цвет.

**EN:** Install compatible animated wallpapers into PosterBoard on supported iOS versions. Make the app yours with built-in palettes or a custom interface color.

> **Важно / Important:** Nime использует публичные, зависящие от версии iOS механизмы доступа. Совместимость может измениться после обновления системы; приложение не гарантирует работу на каждом устройстве. / Nime relies on public, iOS-version-dependent access mechanisms. Compatibility may change with system updates; operation is not guaranteed on every device.

---

## Возможности / Features

- Установка `.tendies`-архивов с дескрипторами обоев в PosterBoard.
- Очистка только записей, отслеживаемых собственным manifest приложения; неизвестные и системные элементы не удаляются.
- Четыре готовые темы и системный ColorPicker для собственного оттенка.
- Регулировка яркости акцентного цвета; настройка сохраняется и применяется по всему интерфейсу и фону.
- Русский интерфейс, журнал состояния движка и понятные статусы.

- Install `.tendies` archives containing wallpaper descriptors into PosterBoard.
- Reset only entries tracked by the app-owned manifest; unknown and system entries are left untouched.
- Four built-in themes plus the native system color picker for a custom accent.
- Adjust custom accent brightness; the choice persists and is used throughout the interface and background.
- Russian-language UI, engine status, and an operation log.

## Совместимость и ограничения / Compatibility & limitations

- Требуется iPhone/iPad и версия iOS, на которой поддерживается используемый маршрут доступа PosterBoard. Доступность зависит от версии системы и подписи приложения; гарантии для всех версий нет.
- Проект рассчитан на iOS 17.0+ на уровне deployment target, но это не означает, что эксплойт/маршрут PosterBoard работает на каждой версии.
- Маршрут class-7 требует entitlement `group.com.zaka.wallpapersetter` и недоступен при бесплатной подписи, если entitlement не выдан. На iOS 27.3+ предусмотрен Legacy-маршрут.
- Бесплатная подпись Apple ID обычно истекает через 7 дней и требует повторной установки/подписи. Nime не предоставляет подпись, сертификаты или установочный сервис.
- Поддерживаются архивы дескрипторов `.tendies`, не полный дамп контейнера PosterBoard с базой данных.
- PosterBoard ограничивает число дескрипторов (ориентировочно около 10); фактическое поведение зависит от системы.
- Очистка не удаляет старые элементы, добавленные до manifest-функции.

- Requires an iPhone/iPad and an iOS version where the selected PosterBoard access route is supported. Availability depends on the OS version and signing; universal compatibility is not promised.
- The deployment target is iOS 17.0+, but that does not imply the PosterBoard access method works on every release.
- The class-7 route requires the `group.com.zaka.wallpapersetter` entitlement, which is unavailable with free signing unless granted. A Legacy route is used on iOS 27.3+.
- Free Apple ID signing typically expires after 7 days and must be renewed. Nime does not provide signing, certificates, or an installation service.
- Supports `.tendies` descriptor archives, not a complete PosterBoard container dump with its database.
- PosterBoard limits the number of descriptors (approximately 10); actual behavior depends on iOS.
- Reset does not remove legacy entries installed before manifest tracking was introduced.

## Быстрый старт / Quick start

1. Открой Nime и нажми **Подключить движок**. Проверь статус и журнал.
2. Выбери совместимый `.tendies`-архив и нажми **Установить в PosterBoard**.
3. При необходимости открой PosterBoard и обнови галерею обоев. Иногда кэш обновляется не сразу.
4. В разделе кастомизации выбери пресет или **Свой** цвет; дополнительный ползунок задаёт его яркость.

1. Open Nime and tap **Connect engine**; check the status and log.
2. Choose a compatible `.tendies` archive and tap **Install in PosterBoard**.
3. If needed, open PosterBoard and refresh the wallpaper gallery. Cache updates may take time.
4. In Customization, select a preset or **Custom** color; the additional slider controls its brightness.

## Сборка / Build

Требуются macOS, Xcode и XcodeGen. В репозитории настроен GitHub Actions workflow для unsigned-сборки IPA, unit-тестов и UI-проверки в симуляторе.

Requires macOS, Xcode, and XcodeGen. The repository includes a GitHub Actions workflow for an unsigned IPA build, unit tests, and a simulator UI check.

```sh
brew install xcodegen
xcodegen generate
open WallpaperSetter.xcodeproj
```

Для локальной сборки выбери схему `WallpaperSetter` и настрой подпись в Xcode. Технические имя схемы/цели и Bundle ID намеренно сохранены для совместимости существующих установок; имя приложения на устройстве — **Nime**, Bundle ID — `com.zaka.wallpapersetter`, версия — **1.0 (1)**. CI создаёт unsigned IPA: для установки на устройство потребуется подходящая подпись. Артефакт CI называется `Nime-unsigned.ipa`.

For a local build, select the `WallpaperSetter` scheme and configure signing in Xcode. The technical scheme/target names and bundle ID are intentionally retained to preserve compatibility with existing installs; the on-device app name is **Nime**, the bundle ID is `com.zaka.wallpapersetter`, and the version is **1.0 (1)**. CI produces an unsigned IPA; device installation requires suitable signing. The CI artifact is named `Nime-unsigned.ipa`.

## Приватность / Privacy

Приложение предназначено для локальной обработки выбранных архивов; не добавляйте в них личные данные. Аналитика и сетевой сервис установки не заявлены. Механизмы доступа PosterBoard затрагивают системные компоненты и могут перестать работать после обновления iOS.

The app is intended to process archives selected by the user locally; do not include personal data in them. No analytics or network-based installation service is claimed. PosterBoard access mechanisms interact with system components and may stop working after iOS updates.

## Лицензия / License

В составе проекта есть движок Hotd0g, лицензированный GPLv3, и адаптация KAMUI с уведомлением MIT. См. `WallpaperSetter/Hotd0g/LICENSE.upstream.txt` и `WallpaperSetter/Hotd0g/KAMUI-NOTICE.txt`. Распространяемые сборки должны соблюдать применимые условия исходных лицензий; включайте исходный код и уведомления, как того требуют лицензии.

This project includes the Hotd0g engine under GPLv3 and a KAMUI adaptation with an MIT notice. See `WallpaperSetter/Hotd0g/LICENSE.upstream.txt` and `WallpaperSetter/Hotd0g/KAMUI-NOTICE.txt`. Distributed builds must comply with the applicable upstream license terms; include source and notices as required.
