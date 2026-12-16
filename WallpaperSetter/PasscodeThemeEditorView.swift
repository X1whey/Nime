import SwiftUI
import UIKit

struct PasscodeThemeEditorView: View {
    @ObservedObject var editor: PasscodeThemeEditorModel
    @ObservedObject var model: AppModel
    let accentColor: Color
    var onImportTheme: () -> Void = {}
    var onOpenArchive: (URL) -> Void = { _ in }

    @State private var showPosterSourceDialog = false
    @State private var showPosterPhotoPicker = false
    @State private var showPosterDocumentPicker = false
    @State private var selectedKeyDigit: String?
    @State private var showKeySourceDialog = false
    @State private var showKeyPhotoPicker = false
    @State private var showKeyDocumentPicker = false
    @State private var showCatalog = false

    private var customResolutionBinding: Binding<Bool> {
        Binding(
            get: { editor.useCustomResolution },
            set: { value in editor.setCustomResolutionEnabled(value) }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            editorCard
            resourcesCard
            previewCard
        }
        .confirmationDialog(L("Откуда взять постер?", "Choose poster image source"), isPresented: $showPosterSourceDialog, titleVisibility: .visible) {
            Button(L("Фото", "Photos")) { showPosterPhotoPicker = true }
            Button(L("Файлы", "Files")) { showPosterDocumentPicker = true }
            Button(L("Отмена", "Cancel"), role: .cancel) {}
        }
        .sheet(isPresented: $showPosterPhotoPicker) {
            PhotoPicker { image in
                showPosterPhotoPicker = false
                if let image { editor.setPosterImage(image) }
            }
        }
        .sheet(isPresented: $showPosterDocumentPicker) {
            TendiesDocumentPicker { selection in
                showPosterDocumentPicker = false
                if case .selected(let url) = selection {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        if let data = try? Data(contentsOf: url),
                           let image = PasscodeEditorImageEngine.safeImageFromData(data, maxDimension: 2560) {
                            editor.setPosterImage(image)
                        } else {
                            editor.errorMessage = L("Не удалось открыть выбранное изображение.", "Could not open the selected image.")
                        }
                    }
                }
            }
        }
        .confirmationDialog(L("Картинка для клавиши \(selectedKeyDigit ?? "")", "Image for key \(selectedKeyDigit ?? "")"), isPresented: $showKeySourceDialog, titleVisibility: .visible) {
            Button(L("Фото", "Photos")) { showKeyPhotoPicker = true }
            Button(L("Файлы", "Files")) { showKeyDocumentPicker = true }
            Button(L("Отмена", "Cancel"), role: .cancel) { selectedKeyDigit = nil }
        }
        .sheet(isPresented: $showKeyPhotoPicker) {
            PhotoPicker { image in
                showKeyPhotoPicker = false
                if let image, let digit = selectedKeyDigit {
                    editor.setIndividualKey(digit: digit, image: image)
                }
                selectedKeyDigit = nil
            }
        }
        .sheet(isPresented: $showKeyDocumentPicker) {
            TendiesDocumentPicker { selection in
                showKeyDocumentPicker = false
                let digit = selectedKeyDigit
                selectedKeyDigit = nil
                if case .selected(let url) = selection, let digit {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        if let data = try? Data(contentsOf: url),
                           let image = PasscodeEditorImageEngine.safeImageFromData(data, maxDimension: 1024) {
                            editor.setIndividualKey(digit: digit, image: image)
                        } else {
                            editor.errorMessage = L("Не удалось открыть выбранное изображение.", "Could not open the selected image.")
                        }
                    }
                }
            }
        }
        .sheet(isPresented: $showCatalog) {
            PasscodeCatalogView(accentColor: accentColor, onPickArchive: { url in
                onOpenArchive(url)
            })
        }
    }

    private var editorCard: some View {
        GlassCard(surface: .quiet) {
            VStack(alignment: .leading, spacing: 14) {
                editorHeading(L("РЕДАКТОР ТЕМЫ", "THEME EDITOR"), symbol: "slider.horizontal.3")
                Picker(L("Режим редактора", "Editor mode"), selection: $editor.sliceMode) {
                    ForEach(PasscodeSliceMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("passcode-editor-mode-picker")

                if editor.sliceMode == .posterSlice {
                    posterSection
                } else {
                    individualKeysSection
                }
            }
        }
    }

    private var posterSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            GlassButton(prominent: editor.posterImage == nil) {
                editorHaptic()
                showPosterSourceDialog = true
            } label: {
                Label(editor.posterImage == nil ? L("Выбрать фото для клавиатуры", "Choose keypad photo") : L("Заменить фото", "Change photo"), systemImage: "photo")
                    .nimeFont(size: 13, weight: .semibold)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .accessibilityIdentifier("passcode-editor-poster-picker")

            if editor.posterImage != nil {
                VStack(alignment: .leading, spacing: 7) {
                    Text(L("Стиль нарезки", "Slicing style"))
                        .nimeFont(size: 11, weight: .semibold, design: .rounded)
                        .foregroundStyle(.secondary)
                    Picker(L("Стиль нарезки", "Slicing style"), selection: $editor.maskToCircles) {
                        Text(L("Бесшовный постер", "Seamless Poster")).tag(false)
                        Text(L("Круглые кнопки", "Circle Buttons")).tag(true)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("passcode-editor-slice-style-picker")
                    .onChange(of: editor.maskToCircles) { _ in
                        editor.updatePosterSlicing()
                    }
                    Text(editor.maskToCircles
                         ? L("Рисунок обрезается в отдельные круглые кнопки.", "Artwork is clipped into individual circular buttons.")
                         : L("Рисунок проходит сквозь клавиши без круглых вырезов.", "Artwork spans across the keys without circular cuts."))
                        .nimeFont(size: 10, weight: .medium, design: .rounded)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(L("Масштаб и положение", "Zoom and framing"))
                            .nimeFont(size: 11, weight: .semibold, design: .rounded)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button(L("Сбросить", "Reset position")) {
                            editorHaptic()
                            editor.resetPosterPosition()
                        }
                        .nimeFont(size: 11, weight: .semibold, design: .rounded)
                        .foregroundStyle(.primary)
                        .accessibilityIdentifier("passcode-editor-reset-position")
                    }
                    HStack(spacing: 8) {
                        Image(systemName: "minus.magnifyingglass")
                            .foregroundStyle(.secondary)
                            .font(.caption)
                        Slider(value: $editor.posterZoom, in: 0.5...3.0, step: 0.05)
                            .tint(accentColor)
                            .onChange(of: editor.posterZoom) { _ in
                                editor.updatePosterSlicing()
                            }
                            .accessibilityIdentifier("passcode-editor-zoom-slider")
                        Image(systemName: "plus.magnifyingglass")
                            .foregroundStyle(.secondary)
                            .font(.caption)
                        Text(String(format: "%.1fx", editor.posterZoom))
                            .nimeFont(size: 11, weight: .semibold, design: .monospaced)
                            .frame(width: 38, alignment: .trailing)
                    }
                    Text(L("Перетаскивай палец по превью, чтобы двигать постер.", "Drag on the preview to reposition the poster."))
                        .nimeFont(size: 10, weight: .medium, design: .rounded)
                        .foregroundStyle(.secondary)
                }

                GlassButton {
                    editorHaptic()
                    editor.fillTenCirclesFromPoster()
                } label: {
                    Label(L("Заполнить 10 кружков", "Fill 10 circles"), systemImage: "circle.grid.3x3.fill")
                        .nimeFont(size: 12, weight: .semibold)
                        .frame(maxWidth: .infinity, minHeight: 40)
                }
                .accessibilityIdentifier("passcode-editor-fill-circles")
            }
        }
    }

    private var individualKeysSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(L("Нажми на клавишу, чтобы выбрать картинку из Фото или Файлов.", "Tap a key to assign an image from Photos or Files."))
                .nimeFont(size: 11, weight: .medium, design: .rounded)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            ForEach(PasscodeEditorLayout.buttons, id: \.digit) { btn in
                HStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(Color.primary.opacity(0.08))
                            .frame(width: 42, height: 42)
                        if let image = editor.customKeys[btn.digit] {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 42, height: 42)
                                .clipShape(Circle())
                        } else {
                            Text(btn.digit)
                                .nimeFont(size: 18, weight: .semibold, design: .rounded)
                                .foregroundStyle(.primary)
                        }
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("Клавиша \(btn.digit)", "Key \(btn.digit)"))
                            .nimeFont(size: 13, weight: .semibold, design: .rounded)
                            .foregroundStyle(.primary)
                        if !btn.letters.isEmpty {
                            Text(btn.letters)
                                .nimeFont(size: 10, weight: .medium, design: .rounded)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    if editor.customKeys[btn.digit] != nil {
                        Button {
                            editorHaptic()
                            editor.clearIndividualKey(digit: btn.digit)
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                                .font(.title3)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(L("Убрать картинку клавиши \(btn.digit)", "Clear image for key \(btn.digit)"))
                    } else {
                        Image(systemName: "plus.circle.fill")
                            .foregroundStyle(.secondary)
                            .font(.title3)
                    }
                }
                .padding(.vertical, 3)
                .contentShape(Rectangle())
                .onTapGesture {
                    editorHaptic()
                    selectedKeyDigit = btn.digit
                    showKeySourceDialog = true
                }
                .accessibilityIdentifier("passcode-editor-key-\(btn.digit)")
            }
        }
    }

    private var resourcesCard: some View {
        GlassCard(surface: .quiet) {
            VStack(alignment: .leading, spacing: 2) {
                editorHeading(L("КАТАЛОГ И РЕСУРСЫ", "CATALOG AND RESOURCES"), symbol: "square.grid.2x2.fill")
                    .padding(.bottom, 4)
                resourceRow(
                    symbol: "square.grid.2x2.fill",
                    tint: Color(red: 0.20, green: 0.52, blue: 1.0),
                    title: L("Каталог тем пароля", "Passcode theme catalog"),
                    detail: L("Готовые темы из репозитория", "Ready themes from the repository")
                ) {
                    editorHaptic()
                    showCatalog = true
                }
                .accessibilityIdentifier("passcode-editor-catalog-row")
                resourceDivider
                resourceRow(
                    symbol: "square.and.arrow.down.fill",
                    tint: Color(red: 0.48, green: 0.40, blue: 1.0),
                    title: L("Импорт темы .passthm", "Import .passthm theme"),
                    detail: L("Открыть файл темы из Файлов", "Open a theme file from Files")
                ) {
                    editorHaptic()
                    onImportTheme()
                }
                .accessibilityIdentifier("passcode-editor-import-row")
                resourceDivider
                resourceRow(
                    symbol: "arrow.down.doc.fill",
                    tint: Color(red: 0.18, green: 0.78, blue: 0.38),
                    title: L("Загрузить текущие из TelephonyUI", "Load current from TelephonyUI"),
                    detail: L("Взять клавиши из кэша телефона", "Take keys from the phone cache")
                ) {
                    editorHaptic()
                    model.loadCurrentPasscodeIntoEditor(editor: editor)
                }
                .accessibilityIdentifier("passcode-editor-load-current-row")
                resourceDivider
                resourceRow(
                    symbol: "photo.badge.plus.fill",
                    tint: Color(red: 0.10, green: 0.68, blue: 0.86),
                    title: L("Добавить изображение", "Add image"),
                    detail: L("Фото или файл для постера", "Photo or file for the poster")
                ) {
                    editorHaptic()
                    editor.sliceMode = .posterSlice
                    showPosterSourceDialog = true
                }
                .accessibilityIdentifier("passcode-editor-add-image-row")
                resourceDivider
                resourceRow(
                    symbol: "circle.grid.3x3.fill",
                    tint: Color(red: 0.20, green: 0.52, blue: 1.0),
                    title: editor.maskToCircles
                        ? L("Режим кружков включён", "Circle mode is on")
                        : L("Перейти в режим кружков", "Switch to circle mode"),
                    detail: editor.maskToCircles
                        ? L("Рисунок режется на круглые кнопки", "Artwork is clipped into circular buttons")
                        : L("Включить круглые кнопки", "Enable circular buttons")
                ) {
                    editorHaptic()
                    editor.sliceMode = .posterSlice
                    editor.maskToCircles = true
                    editor.updatePosterSlicing()
                }
                .accessibilityIdentifier("passcode-editor-circle-mode-row")
            }
        }
    }

    private func resourceRow(symbol: String, tint: Color, title: String, detail: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(tint.opacity(0.20))
                    Image(systemName: symbol)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(tint)
                }
                .frame(width: 34, height: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .nimeFont(size: 13, weight: .semibold, design: .rounded)
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                    if !detail.isEmpty {
                        Text(detail)
                            .nimeFont(size: 10, weight: .medium, design: .rounded)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.leading)
                    }
                }
                Spacer(minLength: 6)
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary.opacity(0.7))
            }
            .padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var resourceDivider: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.08))
            .frame(height: 1)
            .padding(.leading, 46)
    }

    private var previewCard: some View {
        GlassCard(surface: .featured) {
            VStack(alignment: .leading, spacing: 13) {
                HStack(alignment: .center, spacing: 8) {
                    editorHeading(L("ИНТЕРАКТИВНОЕ ПРЕВЬЮ", "INTERACTIVE PREVIEW"), symbol: "eye.fill")
                    Spacer()
                    Text("iPhone \(editor.targetResolutionWidth)×\(editor.targetResolutionHeight)")
                        .nimeFont(size: 9, weight: .semibold, design: .rounded)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Color.primary.opacity(0.07), in: Capsule())
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }

                PasscodeEditorPreviewView(editor: editor)

                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L("Кастомное разрешение (res)", "Custom resolution (res)"))
                                .nimeFont(size: 13, weight: .semibold, design: .rounded)
                                .foregroundStyle(.primary)
                            Text(L("Размер, под который собирается тема", "Output size for generated theme images"))
                                .nimeFont(size: 10, weight: .medium, design: .rounded)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 8)
                        Toggle("", isOn: customResolutionBinding)
                            .labelsHidden()
                            .tint(accentColor)
                            .accessibilityLabel(L("Кастомное разрешение", "Custom resolution"))
                            .accessibilityIdentifier("passcode-editor-resolution-toggle")
                    }
                    if editor.useCustomResolution {
                        VStack(spacing: 8) {
                            resolutionStepperRow(
                                title: L("Высота", "Height"),
                                value: "\(editor.customHeightOffset)",
                                onMinus: { editorHaptic(); editor.adjustHeightOffset(by: -10) },
                                onPlus: { editorHaptic(); editor.adjustHeightOffset(by: 10) }
                            )
                            resolutionStepperRow(
                                title: L("Ширина", "Width"),
                                value: "\(editor.customWidthOffset)",
                                onMinus: { editorHaptic(); editor.adjustWidthOffset(by: -10) },
                                onPlus: { editorHaptic(); editor.adjustWidthOffset(by: 10) }
                            )
                            resolutionStepperRow(
                                title: L("Оба", "Both"),
                                value: editor.bothOffsetLabel,
                                onMinus: { editorHaptic(); editor.adjustBothOffsets(by: -10) },
                                onPlus: { editorHaptic(); editor.adjustBothOffsets(by: 10) }
                            )
                        }
                        HStack(spacing: 8) {
                            Text(L("База: 1170×2532", "Base: 1170×2532"))
                                .nimeFont(size: 10, weight: .medium, design: .rounded)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(L("Итого: \(editor.targetResolutionWidth) × \(editor.targetResolutionHeight)", "Total: \(editor.targetResolutionWidth) × \(editor.targetResolutionHeight)"))
                                .nimeFont(size: 10, weight: .bold, design: .rounded)
                                .foregroundStyle(accentColor)
                        }
                    }
                }
                .padding(12)
                .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                optionRow(title: L("Версия TelephonyUI", "TelephonyUI version")) {
                    Menu {
                        ForEach(PasscodeTelephonyTarget.allCases) { option in
                            Button {
                                editorHaptic()
                                editor.targetVersion = option
                            } label: {
                                Text(option.title)
                            }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Text(editor.targetVersion.title)
                                .nimeFont(size: 12, weight: .semibold, design: .rounded)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 11)
                        .frame(minHeight: 32)
                        .background(Color.primary.opacity(0.07), in: Capsule())
                    }
                    .accessibilityLabel(L("Версия TelephonyUI", "TelephonyUI version"))
                }

                if let error = editor.errorMessage {
                    Text(error)
                        .nimeFont(size: 11, weight: .medium, design: .rounded)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }

                GlassButton(prominent: true) {
                    editorHaptic()
                    model.applyCreatedPasscodeTheme(editor: editor)
                } label: {
                    HStack(spacing: 8) {
                        if model.busy {
                            ProgressView()
                        } else {
                            Image(systemName: "checkmark.circle.fill")
                        }
                        Text(model.busy ? L("Устанавливаю…", "Applying…") : L("Применить тему", "Apply theme"))
                            .nimeFont(size: 13, weight: .semibold)
                    }
                    .frame(maxWidth: .infinity, minHeight: 46)
                }
                .disabled(model.busy || editor.effectiveKeys.isEmpty)
                .accessibilityIdentifier("passcode-editor-apply-button")

                GlassButton {
                    editorHaptic()
                    if let url = editor.exportPassthm() {
                        model.append("Тема .passthm экспортирована: \(url.lastPathComponent)")
                    } else if let error = editor.errorMessage {
                        model.append("Экспорт темы не удался: \(error)")
                    }
                } label: {
                    Label(L("Экспорт .passthm", "Export .passthm"), systemImage: "square.and.arrow.up")
                        .nimeFont(size: 12, weight: .semibold)
                        .frame(maxWidth: .infinity, minHeight: 42)
                }
                .disabled(model.busy || editor.effectiveKeys.isEmpty)
                .accessibilityIdentifier("passcode-editor-export-button")

                GlassButton {
                    editorHaptic()
                    model.restorePasscodeTheme()
                } label: {
                    Label(L("Восстановить оригинал системы", "Restore system original"), systemImage: "arrow.counterclockwise.circle.fill")
                        .nimeFont(size: 12, weight: .semibold)
                        .foregroundStyle(.orange)
                        .frame(maxWidth: .infinity, minHeight: 42)
                }
                .disabled(model.busy)
                .accessibilityIdentifier("passcode-editor-restore-button")

                if !editor.effectiveKeys.isEmpty {
                    GlassButton {
                        editorHaptic()
                        editor.clearAll()
                    } label: {
                        Label(L("Очистить всё", "Clear all"), systemImage: "trash")
                            .nimeFont(size: 12, weight: .semibold)
                            .frame(maxWidth: .infinity, minHeight: 40)
                    }
                    .disabled(model.busy)
                    .accessibilityIdentifier("passcode-editor-clear-button")
                }

                Text(L("Клавиш в теме: \(editor.effectiveKeys.count) из 10", "Keys in theme: \(editor.effectiveKeys.count) of 10"))
                    .nimeFont(size: 10, weight: .medium, design: .rounded)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func resolutionStepperRow(title: String, value: String, onMinus: @escaping () -> Void, onPlus: @escaping () -> Void) -> some View {
        HStack(spacing: 10) {
            Text(title)
                .nimeFont(size: 12, weight: .semibold, design: .rounded)
                .foregroundStyle(.primary)
            Spacer(minLength: 8)
            HStack(spacing: 0) {
                Button(action: onMinus) {
                    Image(systemName: "minus")
                        .font(.system(size: 11, weight: .bold))
                        .frame(width: 34, height: 32)
                }
                .buttonStyle(.plain)
                Text(value)
                    .nimeFont(size: 12, weight: .semibold, design: .monospaced)
                    .frame(minWidth: 52)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Button(action: onPlus) {
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .bold))
                        .frame(width: 34, height: 32)
                }
                .buttonStyle(.plain)
            }
            .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }

    private func optionRow<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 10) {
            Text(title)
                .nimeFont(size: 12, weight: .semibold, design: .rounded)
                .foregroundStyle(.primary)
            Spacer(minLength: 8)
            content()
        }
        .frame(minHeight: 42)
    }

    private func editorHeading(_ title: String, symbol: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .nimeFont(size: 14, weight: .semibold)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(title)
                .kerning(0.9)
                .nimeFont(size: 11, weight: .bold, design: .rounded)
                .foregroundStyle(.secondary)
        }
    }
}
