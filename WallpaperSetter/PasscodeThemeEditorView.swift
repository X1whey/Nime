import SwiftUI
import UIKit
import UniformTypeIdentifiers

final class PasscodeLayerDragState: ObservableObject {
    @Published var draggingID: UUID?
}

struct PasscodeLayerDropDelegate: DropDelegate {
    let targetID: UUID
    let targetDigit: String?
    let editor: PasscodeThemeEditorModel
    let dragState: PasscodeLayerDragState

    func dropEntered(info: DropInfo) {
        guard let draggingID = dragState.draggingID, draggingID != targetID,
              let dragged = editor.flatLayers.first(where: { $0.id == draggingID }),
              dragged.digit == targetDigit else { return }
        editor.moveLayer(id: draggingID, to: targetID, digit: targetDigit)
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        dragState.draggingID = nil
        return true
    }
}

struct PasscodeThemeEditorView: View {
    @ObservedObject var editor: PasscodeThemeEditorModel
    @ObservedObject var model: AppModel
    let accentColor: Color
    var onImportTheme: () -> Void = {}
    var onOpenArchive: (URL) -> Void = { _ in }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showCatalog = false
    @State private var showPhotoPicker = false
    @State private var pendingDigit: String?
    @State private var showLayers = true
    @State private var showEditSection = true
    @State private var showFilters = false
    @State private var showControlPad = false
    @StateObject private var dragState = PasscodeLayerDragState()

    private var keypadLayoutBinding: Binding<PasscodeKeypadLayout> {
        Binding(get: { editor.keypadLayout },
                set: { editorHaptic(); editor.setKeypadLayout($0) })
    }

    private var customResolutionBinding: Binding<Bool> {
        Binding(get: { editor.useCustomResolution },
                set: { editorHaptic(); editor.setCustomResolutionEnabled($0) })
    }

    private var disableCropBinding: Binding<Bool> {
        Binding(get: { !editor.maskToCircles },
                set: { editorHaptic(); editor.setMaskToCircles(!$0) })
    }

    private var stretchBinding: Binding<Bool> {
        Binding(get: { editor.stretchImage },
                set: { editorHaptic(); editor.setStretchImage($0) })
    }

    var body: some View {
        Group {
            if showControlPad {
                controlPadScreen
            } else if showCatalog {
                catalogScreen
            } else {
                VStack(alignment: .leading, spacing: 16) {
                    resourcesCard
                    layersCard
                    previewCard
                    actionsCard
                }
            }
        }
        .sheet(isPresented: $showPhotoPicker) {
            PhotoPicker { image in
                showPhotoPicker = false
                let digit = pendingDigit
                pendingDigit = nil
                if let image { editor.addLayer(image: image, digit: digit) }
            }
        }
        .alert(L("Выключить обрезку?", "Disable cropping?"), isPresented: Binding(
            get: { editor.showCropPrompt },
            set: { editor.showCropPrompt = $0 }
        )) {
            Button(L("Оставить", "Keep")) { editor.resolveCropPrompt(disableCrop: false) }
            Button(L("Выключить", "Disable")) { editor.resolveCropPrompt(disableCrop: true) }
        } message: {
            Text(L("В темах вроде Among Us картинка выходит за границы кружков. Выключить обрезку для этой темы?",
                   "In themes like Among Us the picture goes outside the circles. Disable cropping for this theme?"))
        }
    }

    private func openPhotoPicker(digit: String?) {
        editorHaptic()
        pendingDigit = digit
        showPhotoPicker = true
    }

    private var resourcesCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                editorHeading(L("КАТАЛОГ И РЕСУРСЫ", "CATALOG AND RESOURCES"), symbol: "square.grid.2x2.fill")
                    .padding(.bottom, 4)
                resourceRow(symbol: "square.grid.2x2.fill", tint: Color(red: 0.20, green: 0.52, blue: 1.0),
                            title: L("Каталог тем пароля", "Passcode theme catalog"),
                            detail: L("Готовые темы из репозиториев", "Ready themes from repositories")) {
                    editorHaptic()
                    showCatalog = true
                }
                .accessibilityIdentifier("passcode-editor-catalog-row")
                resourceDivider
                resourceRow(symbol: "square.and.arrow.down.fill", tint: Color(red: 0.48, green: 0.40, blue: 1.0),
                            title: L("Импорт темы .passthm", "Import .passthm theme"),
                            detail: L("Открыть файл темы из Файлов", "Open a theme file from Files")) {
                    editorHaptic()
                    onImportTheme()
                }
                .accessibilityIdentifier("passcode-editor-import-row")
                resourceDivider
                resourceRow(symbol: "arrow.down.doc.fill", tint: Color(red: 0.18, green: 0.78, blue: 0.38),
                            title: L("Загрузить текущие из TelephonyUI", "Load current from TelephonyUI"),
                            detail: L("Взять клавиши из кэша телефона", "Take keys from the phone cache")) {
                    editorHaptic()
                    model.loadCurrentPasscodeIntoEditor(editor: editor)
                }
                .accessibilityIdentifier("passcode-editor-load-current-row")
                resourceDivider
                resourceRow(symbol: "photo.badge.plus.fill", tint: Color(red: 0.10, green: 0.68, blue: 0.86),
                            title: L("Добавить изображение", "Add image"),
                            detail: L("Выбрать фото из галереи", "Pick a photo from the gallery")) {
                    openPhotoPicker(digit: nil)
                }
                .accessibilityIdentifier("passcode-editor-add-image-row")
                if !editor.imageLayers.isEmpty {
                    resourceDivider
                    resourceRow(symbol: "circle.grid.3x3.fill", tint: Color(red: 0.20, green: 0.52, blue: 1.0),
                                title: L("Заполнить \(editor.keyCount) кружков", "Fill \(editor.keyCount) circles"),
                                detail: L("Нарезать изображение на круглые клавиши", "Slice the image into circular keys")) {
                        editorHaptic()
                        editor.fillTenCirclesFromPoster()
                    }
                    .accessibilityIdentifier("passcode-editor-fill-circles")
                }
                resourceDivider
                resourceRow(symbol: editor.sliceMode == .posterSlice ? "circle.grid.3x3.fill" : "photo.fill",
                            tint: Color(red: 0.25, green: 0.62, blue: 1.0),
                            title: editor.sliceMode == .posterSlice
                                ? L("Перейти в режим кружков", "Switch to circle mode")
                                : L("Перейти в режим изображения", "Switch to image mode"),
                            detail: editor.sliceMode == .posterSlice
                                ? L("Редактировать каждый кружок отдельно", "Edit every circle separately")
                                : L("Собрать кружки в одно изображение", "Combine circles into one image")) {
                    editorHaptic()
                    if editor.sliceMode == .posterSlice {
                        editor.switchMode(to: .individualKeys)
                    } else {
                        editor.convertToImage()
                    }
                }
                .accessibilityIdentifier("passcode-editor-circle-mode-row")
            }
        }
        .padding(14)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func resourceRow(symbol: String, tint: Color, title: String, detail: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous).fill(tint.opacity(0.20))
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

    private var layersCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 12) {
                editorHeading(L("УПРАВЛЕНИЕ СЛОЯМИ", "LAYER MANAGEMENT"), symbol: "square.3.layers.3d")
                Button {
                    editorHaptic()
                    withAnimation(NIMEAnimation.spring(reduceMotion: reduceMotion)) {
                        showLayers.toggle()
                    }
                } label: {
                    HStack(spacing: 12) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.blue.opacity(0.20))
                            Image(systemName: "square.3.layers.3d")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(Color.blue)
                        }
                        .frame(width: 34, height: 34)
                        Text(L("Слои", "Layers"))
                            .nimeFont(size: 14, weight: .semibold, design: .rounded)
                            .foregroundStyle(.primary)
                        Spacer()
                        Text("\(editor.layerCount)/\(editor.keyCount)")
                            .nimeFont(size: 11, weight: .bold, design: .monospaced)
                            .foregroundStyle(.primary)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(Color.primary.opacity(0.08), in: Capsule())
                        Image(systemName: showLayers ? "chevron.down" : "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if showLayers {
                    if editor.flatLayers.isEmpty {
                        Text(editor.sliceMode == .posterSlice
                             ? L("Добавь изображение, затем двигай, масштабируй и вращай его в превью.", "Add an image, then move, scale and rotate it in the preview.")
                             : L("Нажми на плюс в кружке или «Добавить изображение», чтобы начать.", "Tap the plus in a circle or Add image to begin."))
                            .nimeFont(size: 11, weight: .medium, design: .rounded)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.vertical, 4)
                    } else {
                        VStack(spacing: 0) {
                            ForEach(editor.flatLayers) { item in
                                layerRow(item)
                                if item.id != editor.flatLayers.last?.id {
                                    Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 1)
                                }
                            }
                        }
                    }
                }
            }
        }
        .padding(14)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    @ViewBuilder
    private func layerRow(_ item: PasscodeFlatLayer) -> some View {
        let isSelected = editor.selectedLayerID == item.id
        HStack(spacing: 10) {
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.blue.opacity(0.85))
                .frame(width: 24, height: 44)
                .contentShape(Rectangle())
                .onDrag {
                    editorHaptic()
                    dragState.draggingID = item.id
                    return NSItemProvider(object: item.id.uuidString as NSString)
                }
            Button {
                editorHaptic()
                editor.selectLayer(id: item.id, digit: item.digit)
            } label: {
                HStack(spacing: 10) {
                    ZStack {
                        Circle().stroke(Color.blue.opacity(isSelected ? 1.0 : 0.45), lineWidth: 2)
                        Image(uiImage: item.layer.image)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 40, height: 40)
                            .clipShape(Circle())
                    }
                    .frame(width: 44, height: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.layer.name)
                            .nimeFont(size: 13, weight: .bold, design: .rounded)
                            .foregroundStyle(isSelected ? Color.blue : Color.primary)
                            .lineLimit(1)
                        Text(L("Масштаб: ", "Scale: ") + String(format: "%.2fx", item.layer.scale))
                            .nimeFont(size: 10, weight: .medium, design: .rounded)
                            .foregroundStyle(.secondary)
                        Text(L("· Прозрачность: ", "· Opacity: ") + "\(Int((item.layer.opacity * 100).rounded()))%")
                            .nimeFont(size: 10, weight: .medium, design: .rounded)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button {
                editorHaptic()
                editor.deleteLayer(id: item.id, digit: item.digit)
            } label: {
                Image(systemName: "trash.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color(red: 1.0, green: 0.30, blue: 0.34))
                    .frame(width: 34, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L("Удалить слой \(item.layer.name)", "Delete layer \(item.layer.name)"))
        }
        .padding(.vertical, 3)
        .background(isSelected ? Color.blue.opacity(0.07) : Color.clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onDrop(of: [UTType.text], delegate: PasscodeLayerDropDelegate(targetID: item.id,
                                                                         targetDigit: item.digit,
                                                                         editor: editor,
                                                                         dragState: dragState))
    }

    private var previewCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 13) {
                HStack(alignment: .center, spacing: 8) {
                    editorHeading(L("ИНТЕРАКТИВНОЕ ПРЕВЬЮ", "INTERACTIVE PREVIEW"), symbol: "eye.fill")
                    Spacer()
                    Text("iPhone")
                        .nimeFont(size: 10, weight: .bold, design: .rounded)
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.primary.opacity(0.09), in: Capsule())
                }

                Picker("", selection: keypadLayoutBinding) {
                    ForEach(PasscodeKeypadLayout.allCases) { layout in
                        Text(layout.title).tag(layout)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("passcode-editor-keypad-layout")

                VStack(alignment: .leading, spacing: 10) {
                    toggleRow(title: L("Кастомное разрешение (res)", "Custom resolution (res)"),
                              subtitle: L("Размер, под который собирается тема", "Output size for generated theme images"),
                              isOn: customResolutionBinding,
                              identifier: "passcode-editor-resolution-toggle")
                    if editor.useCustomResolution {
                        VStack(spacing: 8) {
                            resolutionStepperRow(title: L("Высота", "Height"),
                                                 value: "\(editor.verticalBlockSpacing)",
                                                 onMinus: { editorHaptic(); editor.adjustVerticalSpacing(by: -10) },
                                                 onPlus: { editorHaptic(); editor.adjustVerticalSpacing(by: 10) })
                            resolutionStepperRow(title: L("Ширина", "Width"),
                                                 value: "\(editor.horizontalBlockSpacing)",
                                                 onMinus: { editorHaptic(); editor.adjustHorizontalSpacing(by: -10) },
                                                 onPlus: { editorHaptic(); editor.adjustHorizontalSpacing(by: 10) })
                            resolutionStepperRow(title: L("Оба", "Both"),
                                                 value: editor.bothOffsetLabel,
                                                 onMinus: { editorHaptic(); editor.adjustCombinedSpacing(by: -10) },
                                                 onPlus: { editorHaptic(); editor.adjustCombinedSpacing(by: 10) })
                        }
                        HStack(spacing: 8) {
                            resolutionInputField(title: L("Ширина", "Width"), value: Binding(
                                get: { editor.customResolutionWidth },
                                set: { editor.setCustomResolutionSize(width: $0, height: editor.customResolutionHeight) }),
                                range: 240...6000)
                            resolutionInputField(title: L("Высота", "Height"), value: Binding(
                                get: { editor.customResolutionHeight },
                                set: { editor.setCustomResolutionSize(width: editor.customResolutionWidth, height: $0) }),
                                range: 480...8000)
                        }
                        HStack(spacing: 8) {
                            Text(L("База: 1170×2532", "Base: 1170×2532"))
                                .nimeFont(size: 10, weight: .medium, design: .rounded)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(L("Итого: \(editor.targetResolutionWidth) × \(editor.targetResolutionHeight)",
                                   "Total: \(editor.targetResolutionWidth) × \(editor.targetResolutionHeight)"))
                                .nimeFont(size: 10, weight: .bold, design: .rounded)
                                .foregroundStyle(accentColor)
                            if !editor.isCustomResolutionAtBase {
                                Button {
                                    editorHaptic()
                                    editor.resetCustomResolutionToBase()
                                } label: {
                                    Image(systemName: "arrow.counterclockwise")
                                        .font(.system(size: 11, weight: .semibold))
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(accentColor)
                            }
                        }
                        if !editor.isCustomResolutionSaved {
                            Button {
                                editorHaptic()
                                editor.saveCustomResolution()
                            } label: {
                                Label(L("Сохранить разрешение", "Save resolution"), systemImage: "square.and.arrow.down")
                                    .nimeFont(size: 11, weight: .semibold, design: .rounded)
                                    .frame(maxWidth: .infinity, minHeight: 34)
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(accentColor)
                        }
                    }
                    toggleRow(title: L("Выключить обрезку", "Disable cropping"),
                              subtitle: L("Не обрезать картинку под круг клавиши", "Keep the image outside the circular key crop"),
                              isOn: disableCropBinding,
                              identifier: "passcode-editor-disable-crop-toggle")
                    if editor.sliceMode == .individualKeys {
                        toggleRow(title: L("Растянуть", "Stretch"),
                                  subtitle: L("Растягивать картинку на весь кружок", "Stretch the image to fill the circle"),
                                  isOn: stretchBinding,
                                  identifier: "passcode-editor-stretch-toggle")
                    }
                }
                .padding(12)
                .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                GlassButton(prominent: true) {
                    editorHaptic()
                    if editor.sliceMode == .posterSlice {
                        editor.fillTenCirclesFromPoster()
                    } else {
                        editor.convertToImage()
                    }
                } label: {
                    Label(editor.sliceMode == .posterSlice
                          ? L("Нарезать на кружочки", "Slice into circles")
                          : L("Превратить в изображение", "Convert to image"),
                          systemImage: editor.sliceMode == .posterSlice ? "circle.grid.3x3.fill" : "photo.fill")
                        .nimeFont(size: 13, weight: .semibold)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .accessibilityIdentifier("passcode-editor-convert-button")

                PasscodeEditorPreviewView(editor: editor, live: editor.previewLive, onAddImage: { digit in
                    openPhotoPicker(digit: digit)
                })

                if model.passcodeInspecting {
                    HStack(spacing: 7) {
                        ProgressView()
                        Text(L("Загружаю тему…", "Loading theme…"))
                            .nimeFont(size: 11, weight: .medium, design: .rounded)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .center)
                    .accessibilityIdentifier("passcode-editor-loading")
                }

                if let error = editor.errorMessage {
                    Text(error)
                        .nimeFont(size: 11, weight: .medium, design: .rounded)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }

                editSection
            }
        }
    }

    private var controlPadScreen: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Button {
                        showControlPad = false
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.primary)
                            .frame(width: 34, height: 34)
                            .contentShape(Circle())
                    }
                    .accessibilityLabel(L("Назад", "Back"))
                    .accessibilityIdentifier("control-pad-back-button")
                    Spacer()
                }
                PasscodeControlPadView(editor: editor, live: editor.previewLive, accentColor: accentColor)
                Spacer(minLength: 8)
            }
            .padding(20)
            .frame(maxWidth: 640, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .nimeTransparentScrollSurface()
        .background(ThemeBackground(accent: accentColor).ignoresSafeArea())
    }

    private var catalogScreen: some View {
        PasscodeCatalogView(accentColor: accentColor, onPickArchive: { url in
            onOpenArchive(url)
            showCatalog = false
        }, onClose: {
            showCatalog = false
        })
    }

    private func toggleRow(title: String, subtitle: String, isOn: Binding<Bool>, identifier: String) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .nimeFont(size: 13, weight: .semibold, design: .rounded)
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .nimeFont(size: 10, weight: .medium, design: .rounded)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Toggle("", isOn: isOn)
                .labelsHidden()
                .tint(accentColor)
                .accessibilityLabel(title)
                .accessibilityIdentifier(identifier)
        }
        .padding(.vertical, 2)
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

    @ViewBuilder
    private var editSection: some View {
        if let layer = editor.selectedLayer {
            VStack(alignment: .leading, spacing: 11) {
                Button {
                    editorHaptic()
                    withAnimation(NIMEAnimation.spring(reduceMotion: reduceMotion)) {
                        showEditSection.toggle()
                    }
                } label: {
                    HStack {
                        Text(L("Редактировать", "Edit"))
                            .nimeFont(size: 14, weight: .bold, design: .rounded)
                            .foregroundStyle(.primary)
                        Spacer()
                        Image(systemName: showEditSection ? "chevron.down" : "chevron.right")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if showEditSection {
                    HStack(spacing: 8) {
                        Text(layer.name)
                            .nimeFont(size: 12, weight: .semibold, design: .rounded)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Spacer(minLength: 6)
                        Text("X: \(Int(layer.offset.x.rounded())) Y: \(Int(layer.offset.y.rounded())) · \(String(format: "%.2fx", layer.scale)) · \(Int(layer.rotation.rounded()))°")
                            .nimeFont(size: 10, weight: .bold, design: .monospaced)
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(Color.primary.opacity(0.08), in: Capsule())
                    }

                    GlassButton(prominent: false) {
                        editorHaptic()
                        showControlPad = true
                    } label: {
                        Label(L("Открыть панель управления", "Open control pad"), systemImage: "hand.draw.fill")
                            .nimeFont(size: 12, weight: .semibold, design: .rounded)
                            .frame(maxWidth: .infinity, minHeight: 40)
                    }
                    .accessibilityIdentifier("passcode-editor-open-control-pad")


                    HStack(spacing: 10) {
                        editUndoButton(title: L("Отменить", "Undo"), icon: "arrow.uturn.backward", enabled: editor.canUndo) { editor.undo() }
                        editUndoButton(title: L("Повторить", "Redo"), icon: "arrow.uturn.forward", enabled: editor.canRedo) { editor.redo() }
                    }

                    if editor.layerCount >= 2 {
                        Toggle(isOn: $editor.editAllLayers) {
                            HStack {
                                Text(L("Редактировать все слои", "Edit all layers"))
                                    .nimeFont(size: 12, weight: .semibold, design: .rounded)
                                    .foregroundStyle(.primary)
                                Spacer()
                                Text(editor.editAllLayers ? L("включено", "on") : L("выкл", "off"))
                                    .nimeFont(size: 11, weight: .semibold, design: .rounded)
                                    .foregroundStyle(editor.editAllLayers ? accentColor : .secondary)
                            }
                        }
                        .tint(accentColor)
                        .padding(.vertical, 2)
                    }

                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text(L("Прозрачность", "Opacity"))
                                .nimeFont(size: 11, weight: .semibold, design: .rounded)
                                .foregroundStyle(.primary)
                            Spacer()
                            Text("\(Int((layer.opacity * 100).rounded()))%")
                                .nimeFont(size: 11, weight: .semibold, design: .monospaced)
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: Binding(get: { editor.selectedLayer?.opacity ?? 1.0 },
                                              set: { editor.setSelectedOpacity($0) }),
                               in: 0...1,
                               onEditingChanged: { editing in if editing { editor.recordUndo() } })
                            .tint(accentColor)
                    }

                    DisclosureGroup(isExpanded: $showFilters) {
                        VStack(alignment: .leading, spacing: 10) {
                            filterSlider(title: L("Яркость", "Brightness"),
                                         value: Binding(get: { editor.selectedLayer?.brightness ?? 0 },
                                                        set: { editor.setSelectedBrightness($0) }),
                                         range: -1...1)
                            filterSlider(title: L("Контраст", "Contrast"),
                                         value: Binding(get: { editor.selectedLayer?.contrast ?? 1 },
                                                        set: { editor.setSelectedContrast($0) }),
                                         range: 0.5...2.0)
                            filterSlider(title: L("Насыщенность", "Saturation"),
                                         value: Binding(get: { editor.selectedLayer?.saturation ?? 1 },
                                                        set: { editor.setSelectedSaturation($0) }),
                                         range: 0...2.0)
                            filterSlider(title: L("Размытие", "Blur"),
                                         value: Binding(get: { editor.selectedLayer?.blur ?? 0 },
                                                        set: { editor.setSelectedBlur($0) }),
                                         range: 0...20)
                            GlassButton {
                                editorHaptic()
                                editor.removeBackgroundFromSelectedLayer()
                            } label: {
                                HStack(spacing: 8) {
                                    if editor.busyRemovingBackground { ProgressView() }
                                    else { Image(systemName: "person.crop.rectangle.badge.minus") }
                                    Text(editor.busyRemovingBackground
                                         ? L("Удаляю фон…", "Removing background…")
                                         : L("Удалить фон", "Remove background"))
                                        .nimeFont(size: 12, weight: .semibold)
                                }
                                .frame(maxWidth: .infinity, minHeight: 40)
                            }
                            .disabled(editor.busyRemovingBackground)
                        }
                        .padding(.top, 8)
                    } label: {
                        Text(L("Фильтры и фон", "Filters and background"))
                            .nimeFont(size: 12, weight: .semibold, design: .rounded)
                            .foregroundStyle(.primary)
                    }
                    .tint(accentColor)

                    GlassButton {
                        editorHaptic()
                        editor.resetSelectedCalibration()
                    } label: {
                        Label(L("Сбросить калибровку", "Reset calibration"), systemImage: "arrow.counterclockwise")
                            .nimeFont(size: 12, weight: .semibold)
                            .foregroundStyle(.orange)
                            .frame(maxWidth: .infinity, minHeight: 40)
                    }
                    .accessibilityIdentifier("passcode-editor-reset-position")

                    GlassButton {
                        editorHaptic()
                        editor.clearAll()
                    } label: {
                        Label(L("Удалить всё", "Delete all"), systemImage: "trash.fill")
                            .nimeFont(size: 12, weight: .semibold)
                            .foregroundStyle(Color(red: 1.0, green: 0.32, blue: 0.36))
                            .frame(maxWidth: .infinity, minHeight: 40)
                    }
                    .accessibilityIdentifier("passcode-editor-clear-button")
                }
            }
            .padding(12)
            .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
    }

    private func editUndoButton(title: String, icon: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button {
            editorHaptic()
            action()
        } label: {
            HStack(spacing: 7) {
                Image(systemName: icon)
                Text(title)
                    .nimeFont(size: 11, weight: .semibold, design: .rounded)
            }
            .foregroundStyle(enabled ? Color.primary : Color.secondary.opacity(0.45))
            .frame(maxWidth: .infinity, minHeight: 40)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }

    private func resolutionInputField(title: String, value: Binding<Int>, range: ClosedRange<Int>) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .nimeFont(size: 11, weight: .semibold, design: .rounded)
                .foregroundStyle(.secondary)
            TextField("", text: Binding(
                get: { String(value.wrappedValue) },
                set: { text in
                    let digits = text.filter { $0.isNumber }
                    if let v = Int(digits), range.contains(v) { value.wrappedValue = v }
                }
            ))
            .nimeFont(size: 12, weight: .semibold, design: .monospaced)
            .foregroundStyle(.primary)
            .keyboardType(.numberPad)
            .frame(width: 72)
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
    }

    private func filterSlider(title: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                    .nimeFont(size: 11, weight: .semibold, design: .rounded)
                    .foregroundStyle(.primary)
                Spacer()
                Text(String(format: "%.2f", value.wrappedValue))
                    .nimeFont(size: 10, weight: .semibold, design: .monospaced)
                    .foregroundStyle(.secondary)
            }
            Slider(value: value, in: range, onEditingChanged: { editing in
                if editing { editor.recordUndo() }
            })
                .tint(accentColor)
        }
    }

    private var actionsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 12) {
                editorHeading(L("ДЕЙСТВИЯ", "ACTIONS"), symbol: "bolt.fill")
                optionMenuRow(title: L("Язык код-пароля", "Passcode language"),
                              selection: editor.languageTarget.title,
                              identifier: "passcode-editor-language-menu") {
                    ForEach(PasscodeLanguageTarget.allCases) { option in
                        Button {
                            editorHaptic()
                            editor.languageTarget = option
                        } label: {
                            if option == editor.languageTarget {
                                Label(option.title, systemImage: "checkmark")
                            } else {
                                Text(option.title)
                            }
                        }
                    }
                }
                resourceDivider
                optionMenuRow(title: L("Шрифт", "Font weight"),
                              selection: editor.boldTarget.title,
                              identifier: "passcode-editor-bold-menu") {
                    ForEach(PasscodeBoldTarget.allCases) { option in
                        Button {
                            editorHaptic()
                            editor.boldTarget = option
                        } label: {
                            if option == editor.boldTarget {
                                Label(option.title, systemImage: "checkmark")
                            } else {
                                Text(option.title)
                            }
                        }
                    }
                }
                if let error = editor.errorMessage {
                    Text(error)
                        .nimeFont(size: 11, weight: .medium, design: .rounded)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let notice = model.passcodeNotice {
                    Text(notice)
                        .nimeFont(size: 11, weight: .medium, design: .rounded)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("passcode-editor-apply-success")
                }

                GlassButton(prominent: true) {
                    editorHaptic()
                    model.applyCreatedPasscodeTheme(editor: editor)
                } label: {
                    HStack(spacing: 8) {
                        if model.busy { ProgressView() }
                        else { Image(systemName: "checkmark.circle.fill") }
                        Text(model.busy ? L("Устанавливаю…", "Applying…") : L("Применить тему", "Apply theme"))
                            .nimeFont(size: 13, weight: .semibold)
                    }
                    .frame(maxWidth: .infinity, minHeight: 46)
                }
                .disabled(model.busy || editor.effectiveKeys.isEmpty)
                .accessibilityIdentifier("passcode-editor-apply-button")

                GlassButton {
                    editorHaptic()
                    model.applyCreatedPasscodeThemeToPhone(editor: editor)
                } label: {
                    HStack(spacing: 8) {
                        if model.busy { ProgressView() }
                        else { Image(systemName: "phone.fill") }
                        Text(L("Применить в Телефон", "Apply to Phone"))
                            .nimeFont(size: 13, weight: .semibold)
                    }
                    .frame(maxWidth: .infinity, minHeight: 42)
                }
                .disabled(model.busy || editor.effectiveKeys.isEmpty)
                .accessibilityIdentifier("passcode-editor-apply-phone-button")

                GlassButton {
                    editorHaptic()
                    if let urls = editor.exportPassthm() {
                        let names = urls.map(\.lastPathComponent).joined(separator: ", ")
                        model.append(L("Экспорт: \(names)", "Export: \(names)"))
                    } else if let error = editor.errorMessage {
                        model.append(L("Экспорт не удался: \(error)", "Export failed: \(error)"))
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

                Text(L("Клавиш в теме: \(editor.effectiveKeys.count) из \(editor.keyCount)", "Keys in theme: \(editor.effectiveKeys.count) of \(editor.keyCount)"))
                    .nimeFont(size: 10, weight: .medium, design: .rounded)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func optionMenuRow<Content: View>(title: String, selection: String, identifier: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 10) {
            Text(title)
                .nimeFont(size: 12, weight: .semibold, design: .rounded)
                .foregroundStyle(.primary)
                .lineLimit(2)
            Spacer(minLength: 8)
            Menu {
                content()
            } label: {
                HStack(spacing: 6) {
                    Text(selection)
                        .nimeFont(size: 11, weight: .semibold, design: .rounded)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .foregroundStyle(.primary)
                .padding(.horizontal, 10)
                .frame(minHeight: 32)
                .background(Color.primary.opacity(0.07), in: Capsule())
            }
            .accessibilityLabel(title)
            .accessibilityIdentifier(identifier)
        }
        .frame(minHeight: 40)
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


private struct PasscodeControlPadView: View {
    @ObservedObject var editor: PasscodeThemeEditorModel
    @ObservedObject var live: PasscodePreviewLiveState
    let accentColor: Color

    @State private var padPressed = false
    @State private var padDrag: CGSize = .zero
    @State private var padStartOffset: CGPoint?
    @State private var padStartScale: CGFloat?
    @State private var padStartRotation: CGFloat?
    @State private var padTouchStart: Date?
    @State private var padLastTap: Date?

    var body: some View {
        let normX = CGFloat(tanh(Double(padDrag.width / 80.0)))
        let normY = CGFloat(tanh(Double(padDrag.height / 60.0)))
        let dragMagnitude = min(1.0, hypot(normX, normY))
        let basePressScale: CGFloat = padPressed ? (1.018 + dragMagnitude * 0.024) : 1.0
        let stretchX: CGFloat = padPressed ? (basePressScale + abs(normX) * 0.042) : 1.0
        let stretchY: CGFloat = padPressed ? (basePressScale + abs(normY) * 0.052) : 1.0
        let layer = editor.selectedLayer
        let values = layer.map { live.values(for: $0) }

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(L("Панель управления", "Control pad"))
                    .nimeFont(size: 12, weight: .semibold, design: .rounded)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if let values {
                    Text("X: \(Int(values.offset.x.rounded())) Y: \(Int(values.offset.y.rounded())) · \(String(format: "%.2fx", values.scale)) · \(Int(values.rotation.rounded()))°")
                        .nimeFont(size: 10, weight: .bold, design: .monospaced)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(Color.primary.opacity(0.08), in: Capsule())
                }
            }
            ZStack {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(padPressed ? Color.primary.opacity(0.14) : Color.primary.opacity(0.07))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(padPressed ? accentColor.opacity(0.65) : Color.primary.opacity(0.10),
                                          lineWidth: padPressed ? 1.4 : 1.0)
                    )
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .scaleEffect(x: stretchX, y: stretchY,
                                 anchor: UnitPoint(x: 0.5 - Double(normX) * 0.24,
                                                   y: 0.5 - Double(normY) * 0.24))
                    .offset(x: normX * 5.0, y: normY * 4.5)
                    .animation(.spring(response: 0.32, dampingFraction: 0.72), value: padPressed)
            }
            .frame(height: 132)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .opacity(layer == nil ? 0.45 : 1.0)
            .highPriorityGesture(padMoveGesture)
            .simultaneousGesture(padZoomGesture)
            .simultaneousGesture(padRotateGesture)
        }
    }

    private func beginPadGesture() {
        guard !padPressed, let layer = editor.selectedLayer else { return }
        padPressed = true
        padStartOffset = layer.offset
        padStartScale = layer.scale
        padStartRotation = layer.rotation
        editor.beginTransformGesture()
        live.begin(layer)
    }

    private func finishPadGesture() {
        if padPressed {
            editor.commitSelectedTransform(offset: live.offset, scale: live.scale, rotation: live.rotation)
            live.end()
        }
        padPressed = false
        padDrag = .zero
        padStartOffset = nil
        padStartScale = nil
        padStartRotation = nil
        padTouchStart = nil
    }

    private func resetSelectedLayerTransform() {
        guard editor.selectedLayer != nil else { return }
        editorHaptic()
        editor.resetSelectedTransform()
    }

    private var padMoveGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                guard let layer = editor.selectedLayer else { return }
                if padTouchStart == nil { padTouchStart = Date() }
                let elapsed = Date().timeIntervalSince(padTouchStart ?? Date())
                if !padPressed {
                    let moved = hypot(value.translation.width, value.translation.height)
                    guard moved >= 4 || elapsed >= 0.12 else { return }
                    beginPadGesture()
                }
                padDrag = value.translation
                let start = padStartOffset ?? layer.offset
                let factor: CGFloat = editor.sliceMode == .posterSlice ? 2.5 : 0.3
                let raw = CGPoint(x: start.x + value.translation.width * factor,
                                  y: start.y + value.translation.height * factor)
                live.offset = PasscodeThemeEditorModel.snapNearZero(raw)
            }
            .onEnded { value in
                let moved = hypot(value.translation.width, value.translation.height)
                let elapsed = padTouchStart.map { Date().timeIntervalSince($0) } ?? 0
                if padPressed {
                    finishPadGesture()
                    padLastTap = nil
                    return
                }
                finishPadGesture()
                guard moved < 6, elapsed < 0.35 else {
                    padLastTap = nil
                    return
                }
                if let last = padLastTap, Date().timeIntervalSince(last) < 0.35 {
                    padLastTap = nil
                    resetSelectedLayerTransform()
                } else {
                    padLastTap = Date()
                }
            }
    }

    private var padZoomGesture: some Gesture {
        MagnificationGesture()
            .onChanged { value in
                guard let layer = editor.selectedLayer else { return }
                if !padPressed { beginPadGesture() }
                let start = padStartScale ?? layer.scale
                live.scale = max(0.2, min(8.0, start * value))
            }
            .onEnded { _ in finishPadGesture() }
    }

    private var padRotateGesture: some Gesture {
        RotationGesture()
            .onChanged { value in
                guard let layer = editor.selectedLayer else { return }
                if !padPressed { beginPadGesture() }
                let start = padStartRotation ?? layer.rotation
                live.rotation = start + CGFloat(value.degrees)
            }
            .onEnded { _ in finishPadGesture() }
    }
}
