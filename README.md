# AETHER / WallpaperSetter

SwiftUI-приложение для выбора `.tendies`-файлов, безопасного импорта в app-owned `Documents`, предварительной проверки ZIP-архива, настроек темы и диагностического журнала.

## Поддержка системной установки

iOS не предоставляет публичный API, позволяющий стороннему приложению записывать дескрипторы непосредственно в закрытое хранилище PosterBoard, очищать его или запускать PosterBoard через private LaunchServices. Поэтому прямая установка и системная очистка намеренно отключены: приложение выдаёт понятную ошибку и не изменяет системные данные. Наличие App Group entitlement само по себе не является разрешением на доступ к чужому контейнеру.

В проекте сохранены исторические исходники прежнего backend в `Hotd0g/` с их upstream notices. Они не включаются в Xcode target и не вызываются. Их приватные framework / sandbox-extension маршруты не являются поддерживаемым способом установки. См. [границы платформы](docs/platform-support.md).

## Безопасный импорт

1. Выбрать `.tendies` через системный документ-пикер.
2. Проверить ZIP-структуру и ограничение размера.
3. Скопировать файл во внутренний `Documents` приложения, корректно завершив security-scoped доступ.
4. Просмотреть диагностический журнал.

Импортированный архив ещё не означает, что обои установлены в PosterBoard. Приложение не умеет преобразовать `.tendies` в системный формат или передать его PosterBoard; для применения нужен совместимый Apple-поддерживаемый процесс.

## Сборка

На Mac с Xcode и XcodeGen:

```sh
brew install xcodegen
xcodegen generate
xcodebuild -project WallpaperSetter.xcodeproj -scheme WallpaperSetter -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
```

GitHub Actions собирает unsigned IPA и запускает тесты выбора темы на iOS Simulator. Сборка CI не заменяет проверку на реальном устройстве.

## Основные компоненты

- `WallpaperSetter/ContentView.swift` — экраны и UI-переходы.
- `WallpaperSetter/ThemeBackground.swift` — одна тема приложения, сохранение выбранной палитры и глобальный фон.
- `WallpaperSetter/GlassComponents.swift` — Liquid Glass на iOS 26+ и системные материалы для более ранних iOS.
- `WallpaperSetter/DocumentPicker.swift` — системный выбор файлов.
- `WallpaperSetter/ZipExtractor.swift` — ZIP-проверка/распаковка с ограничениями безопасности.
- `WallpaperSetter/Installer.swift` — fail-closed граница для неподдерживаемой прямой записи в PosterBoard.
- `WallpaperSetterTests/` и `WallpaperSetterUITests/` — тесты менеджера темы и UI-переключений.
