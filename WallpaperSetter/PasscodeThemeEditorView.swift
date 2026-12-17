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
    var onClose: () -> Void = {}

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var showCatalog = false
    @State private var showPhotoPicker = false
    @State private var showTrayPicker = false
    @State private var showHelp = false
    @State private var pendingDigit: String?
    @State private var replacingSelection = false
    @State private var showLayers = true
    @State private var showEditSection = true
    @State private var showFilters = false
    @State private var showColorSheet = false
    @State private var showDraftRestoreDialog = false
    @StateObject private var dragState = PasscodeLayerDragState()
    @State private var liveTransform = PasscodeLiveTransformState()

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
        ZStack {
            ThemeBackground(accent: accentColor)
                .ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                inlineEditorContent
            }
            .nimeTransparentScrollSurface()
            .accessibilityIdentifier("passcode-editor-sheet-scroll")
        }
        .sheet(isPresented: $showPhotoPicker) {
            PhotoPicker { image in
                showPhotoPicker = false
                let digit = pendingDigit
                let replacing = replacingSelection
                pendingDigit = nil
                replacingSelection = false
                if let image {
                    if replacing {
                        editor.replaceSelectedLayer(image: image)
                    } else {
                        editor.addLayer(image: image, digit: digit)
                    }
                }
            }
        }
        .sheet(isPresented: $showTrayPicker) {
            PasscodePhotoPicker(selectionLimit: 0) { images in
                showTrayPicker = false
                editor.addPhotosToTray(images)
            }
        }
        .sheet(isPresented: $showHelp) {
            PasscodeEditorHelpSheet(accentColor: accentColor)
        }
        .sheet(isPresented: $showCatalog) {
            PasscodeCatalogView(accentColor: accentColor, onPickArchive: { url in
                onOpenArchive(url)
            })
        }
        .sheet(isPresented: $showColorSheet) {
            PasscodeColorLayerSheet(accentColor: accentColor) { top, bottom in
                editor.addColorLayer(colorTop: top, colorBottom: bottom, digit: nil)
            }
        }
        // Автосохранение черновика при уходе из приложения.
        .onChange(of: scenePhase) { phase in
            if phase == .background || phase == .inactive {
                editor.saveDraft()
            }
        }
        // Предложение восстановить черновик — один раз за запуск, только если редактор пуст.
        .onAppear {
            guard !PasscodeThemeEditorModel.draftRestoreOfferedThisLaunch else { return }
            PasscodeThemeEditorModel.draftRestoreOfferedThisLaunch = true
            if editor.layerCount == 0, PasscodeThemeEditorModel.draftExists() {
                showDraftRestoreDialog = true
            }
        }
        .confirmationDialog(L("Найден незавершённый черновик темы", "Unfinished theme draft found"),
                            isPresented: $showDraftRestoreDialog, titleVisibility: .visible) {
            Button(L("Продолжить черновик", "Continue draft")) {
                editorHaptic()
                if editor.restoreDraft() {
                    model.append(L("Черновик восстановлен.", "Draft restored."))
                } else {
                    editor.clearDraft()
                }
            }
            Button(L("Удалить черновик", "Delete draft"), role: .destructive) {
                editor.clearDraft()
            }
            Button(L("Отмена", "Cancel"), role: .cancel) {}
        } message: {
            Text(L("Редактор сохранил прошлое состояние темы. Продолжить работу с ним?",
                   "The editor saved your previous theme state. Continue working on it?"))
        }
    }
    }

    private var editorHeader: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(L("Редактор темы", "Theme editor"))
                .nimeFont(size: 26, weight: .bold)
                .foregroundStyle(.primary)
            Text(L("Клавиши код-пароля, слои и живое превью", "Passcode keys, layers and live preview"))
                .nimeFont(size: 11, weight: .medium, design: .rounded)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 2)
    }

    private func openPhotoPicker(digit: String?, replacing: Bool = false) {
        editorHaptic()
        pendingDigit = digit
        replacingSelection = replacing
        showPhotoPicker = true
    }

    private var resourcesCard: some View {
        GlassCard(surface: .quiet) {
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
                resourceDivider
                resourceRow(symbol: "paintpalette.fill", tint: Color(red: 0.85, green: 0.30, blue: 0.75),
                            title: L("Добавить цвет или градиент", "Add color or gradient"),
                            detail: L("Слой-заливка без фото", "A fill layer without a photo")) {
                    editorHaptic()
                    showColorSheet = true
                }
                .accessibilityIdentifier("passcode-editor-add-color-row")
                if !editor.imageLayers.isEmpty {
                    resourceDivider
                    resourceRow(symbol: "circle.grid.3x3.fill", tint: Color(red: 0.20, green: 0.52, blue: 1.0),
                                title: L("Заполнить 10 кружков", "Fill 10 circles"),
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

    private var trayCard: some View {
        GlassCard(surface: .quiet) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    editorHeading(L("ФОТО-ЛОТОК", "PHOTO TRAY"), symbol: "photo.stack.fill")
                    Spacer(minLength: 4)
                    Button {
                        editorHaptic()
                        showTrayPicker = true
                    } label: {
                        Label(L("Добавить", "Add"), systemImage: "plus")
                            .nimeFont(size: 11, weight: .bold, design: .rounded)
                            .foregroundStyle(accentColor)
                            .padding(.horizontal, 10)
                            .frame(minHeight: 30)
                            .background(accentColor.opacity(0.14), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("passcode-editor-tray-add-button")
                }
                if editor.trayPhotos.isEmpty {
                    Text(L("Выбери несколько фото из галереи. Потом перетащи их на кружок или фон в превью.", "Pick several photos from the gallery. Then drag them onto a key or poster in the preview."))
                        .nimeFont(size: 11, weight: .medium, design: .rounded)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 9) {
                            ForEach(editor.trayPhotos) { photo in trayThumbnail(photo) }
                        }
                        .padding(.vertical, 2)
                    }
                    Text(L("Тап ставит фото на выбранный кружок или фон. Долгий тап убирает из лотка.", "Tap places a photo on the selected key or poster. Long press removes it from the tray."))
                        .nimeFont(size: 10, weight: .medium, design: .rounded)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func trayThumbnail(_ photo: PasscodeTrayPhoto) -> some View {
        Button { placeTrayPhoto(photo) } label: {
            Image(uiImage: photo.thumbnail)
                .resizable()
                .scaledToFill()
                .frame(width: 58, height: 58)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.white.opacity(0.24), lineWidth: 1))
        }
        .buttonStyle(NIMEPressButtonStyle())
        .onDrag {
            editorHaptic()
            return NSItemProvider(object: photo.id.uuidString as NSString)
        }
        .contextMenu {
            Button(role: .destructive) {
                editorHaptic()
                editor.removeTrayPhoto(id: photo.id)
            } label: { Label(L("Убрать из лотка", "Remove from tray"), systemImage: "trash") }
        }
        .accessibilityLabel(L("Фото в лотке", "Photo in tray"))
        .accessibilityIdentifier("passcode-editor-tray-photo")
    }

    private func placeTrayPhoto(_ photo: PasscodeTrayPhoto) {
        editorHaptic()
        if editor.sliceMode == .individualKeys {
            if let digit = editor.selectedLayerDigit ?? editor.firstEmptyDigit {
                editor.assignTrayPhoto(id: photo.id, toDigit: digit)
            } else {
                editor.assignTrayPhoto(id: photo.id, toDigit: "1")
            }
        } else {
            editor.assignTrayPhoto(id: photo.id, toDigit: nil)
        }
    }

    private var layersCard: some View {
        GlassCard(surface: .quiet) {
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
                        Text("\(editor.layerCount)/10")
                            .nimeFont(size: 11, weight: .bold, design: .monospaced)
                            .foregroundStyle(.primary)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .glassChip(in: Capsule())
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
        GlassCard(surface: .featured) {
            VStack(alignment: .leading, spacing: 13) {
                HStack(alignment: .center, spacing: 8) {
                    editorHeading(L("ИНТЕРАКТИВНОЕ ПРЕВЬЮ", "INTERACTIVE PREVIEW"), symbol: "eye.fill")
                    Spacer(minLength: 4)
                    Button {
                        editorHaptic()
                        showHelp = true
                    } label: {
                        Image(systemName: "questionmark")
                            .font(.system(size: 12, weight: .heavy))
                            .foregroundStyle(accentColor)
                            .frame(width: 32, height: 32)
                            .contentShape(Circle())
                            .glassChip(in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L("Справка по всем командам", "Help for all commands"))
                    .accessibilityIdentifier("passcode-editor-help-button")
                    Text("iPhone")
                        .nimeFont(size: 10, weight: .bold, design: .rounded)
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .glassChip(in: Capsule())
                }

                VStack(alignment: .leading, spacing: 10) {
                    toggleRow(title: L("Кастомное разрешение (res)", "Custom resolution (res)"),
                              subtitle: L("Размер, под который собирается тема", "Output size for generated theme images"),
                              isOn: customResolutionBinding,
                              identifier: "passcode-editor-resolution-toggle")
                    if editor.useCustomResolution {
                        VStack(spacing: 8) {
                            resolutionStepperRow(title: L("Высота", "Height"),
                                                 value: "\(editor.customHeightOffset)",
                                                 onMinus: { editorHaptic(); editor.adjustHeightOffset(by: -10) },
                                                 onPlus: { editorHaptic(); editor.adjustHeightOffset(by: 10) })
                            resolutionStepperRow(title: L("Ширина", "Width"),
                                                 value: "\(editor.customWidthOffset)",
                                                 onMinus: { editorHaptic(); editor.adjustWidthOffset(by: -10) },
                                                 onPlus: { editorHaptic(); editor.adjustWidthOffset(by: 10) })
                            resolutionStepperRow(title: L("Оба", "Both"),
                                                 value: editor.bothOffsetLabel,
                                                 onMinus: { editorHaptic(); editor.adjustBothOffsets(by: -10) },
                                                 onPlus: { editorHaptic(); editor.adjustBothOffsets(by: 10) })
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
                        }
                    }
                    toggleRow(title: L("Выключить обрезку", "Disable cropping"),
                              subtitle: L("Не обрезать картинку под круг клавиши", "Keep the image outside the circular key crop"),
                              isOn: disableCropBinding,
                              identifier: "passcode-editor-disable-crop-toggle")
                    toggleRow(title: L("Растянуть", "Stretch"),
                              subtitle: L("Растягивать картинку на весь холст или кружок", "Stretch the image to fill the poster or key"),
                              isOn: stretchBinding,
                              identifier: "passcode-editor-stretch-toggle")
                }
                .padding(12)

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

                PasscodeEditorPreviewView(editor: editor,
                                          liveTransform: liveTransform,
                                          onAddImage: { digit in
                                              openPhotoPicker(digit: digit)
                                          })
                    .accessibilityIdentifier("passcode-editor-stage")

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
            .glassChip(in: RoundedRectangle(cornerRadius: 12, style: .continuous))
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
                    PasscodeLiveTransformBadge(layer: layer, liveTransform: liveTransform)

                    PasscodeLayerJoystickPad(editor: editor, liveTransform: liveTransform, accentColor: accentColor) {
                        editorHaptic()
                    }
                    .frame(height: 150)
                    .accessibilityIdentifier("passcode-editor-joystick-pad")

                    HStack(spacing: 10) {
                        editUndoButton(title: L("Отменить", "Undo"), icon: "arrow.uturn.backward", enabled: editor.canUndo) { editor.undo() }
                        editUndoButton(title: L("Повторить", "Redo"), icon: "arrow.uturn.forward", enabled: editor.canRedo) { editor.redo() }
                        editUndoButton(title: L("Сбросить фильтры", "Reset filters"), icon: "slider.horizontal.3", enabled: editor.selectedLayer != nil) {
                            editorHaptic()
                            editor.resetSelectedFilters()
                        }
                    }

                    HStack(spacing: 8) {
                        editSmallButton(title: L("Дублировать", "Duplicate"), icon: "plus.square.on.square") {
                            editor.duplicateSelectedLayer()
                        }
                        editSmallButton(title: L("Заменить", "Replace"), icon: "photo.on.rectangle") {
                            openPhotoPicker(digit: editor.selectedLayerDigit, replacing: true)
                        }
                    }

                    HStack(spacing: 8) {
                        editSmallButton(title: L("Сбросить кадр", "Reset crop"), icon: "crop.rotate") {
                            editor.resetSelectedCrop()
                        }
                        editSmallButton(title: L("Сбросить калибровку", "Reset calibration"), icon: "arrow.counterclockwise") {
                            editor.resetSelectedCalibration()
                        }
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
            .glassChip(in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
    }

    private func editSmallButton(title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button {
            editorHaptic()
            action()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                Text(title)
                    .nimeFont(size: 10, weight: .bold, design: .rounded)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity, minHeight: 38)
            .glassChip(in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        }
        .buttonStyle(.plain)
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
            .glassChip(in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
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
                if editing {
                    editor.recordUndo()
                    editor.beginFastPreview()
                } else {
                    editor.endFastPreview()
                }
            })
            .accessibilityLabel(title)
            .accessibilityValue(String(format: "%.2f", value.wrappedValue))
                .tint(accentColor)
        }
    }

    private var actionsCard: some View {
        GlassCard(surface: .quiet) {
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
                resourceDivider
                optionMenuRow(title: L("Версия TelephonyUI", "TelephonyUI version"),
                              selection: editor.targetVersion.title,
                              identifier: "passcode-editor-version-menu") {
                    ForEach(PasscodeTelephonyTarget.allCases) { option in
                        Button {
                            editorHaptic()
                            editor.targetVersion = option
                        } label: {
                            if option == editor.targetVersion {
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

                GlassButton(transparent: true) {
                    editorHaptic()
                    if let urls = editor.exportPassthm() {
                        let names = urls.map(\.lastPathComponent).joined(separator: ", ")
                        model.append(L("Экспорт: \(names)", "Export: \(names)"))
                    } else if let error = editor.errorMessage {
                        model.append(L("Экспорт не удался: \(error)", "Export failed: \(error)"))
                    }
                } label: {
                    Label(L("Экспорт .passthm", "Export .passthm"), systemImage: "square.and.arrow.up")
                        .foregroundStyle(.white)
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

                Text(L("Клавиш в теме: \(editor.effectiveKeys.count) из 10", "Keys in theme: \(editor.effectiveKeys.count) of 10"))
                    .nimeFont(size: 10, weight: .medium, design: .rounded)
                    .foregroundStyle(.secondary)
            }
        }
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
            }
            .accessibilityLabel(title)
            .accessibilityIdentifier(identifier)
        }
        .frame(minHeight: 40)
            }

            @ViewBuilder
            var inlineEditorContent: some View {
                VStack(alignment: .leading, spacing: 16) {
                    editorHeader
                    resourcesCard
                    trayCard
                    layersCard
                    Group {
                        if true { // useStaticPreview for inline
                            staticPreviewCard
                        } else {
                            previewCard
                        }
                    }
                    actionsCard
                }
                .frame(maxWidth: 720, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.horizontal, 20)
                .padding(.top, 22)
                .padding(.bottom, 34)
            }

            private var staticPreviewCard: some View {
                GlassCard(surface: .featured) {
                    VStack(alignment: .leading, spacing: 13) {
                        HStack(alignment: .center, spacing: 8) {
                            editorHeading(L("ПРЕВЬЮ", "PREVIEW"), symbol: "eye.fill")
                            Spacer(minLength: 4)
                            Text("iPhone")
                                .nimeFont(size: 10, weight: .bold, design: .rounded)
                                .foregroundStyle(.primary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .glassChip(in: Capsule())
                        }

                        if let staticPreview = editor.staticPreview {
                            Image(uiImage: staticPreview)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(maxWidth: .infinity)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        } else {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(Color(red: 0.07, green: 0.07, blue: 0.09))
                                .frame(height: 230)
                                .overlay(
                                    Text(L("Добавьте слои для предпросмотра", "Add layers for preview"))
                                        .nimeFont(size: 13, weight: .medium, design: .rounded)
                                        .foregroundStyle(.secondary)
                                )
                        }
                    }
                }
            }

            private var editorHeader: some View {
                VStack(alignment: .leading, spacing: 3) {
                    Text(L("Редактор темы", "Theme editor"))
                        .nimeFont(size: 26, weight: .bold)
                        .foregroundStyle(.primary)
                    Text(L("Клавиши код-пароля, слои и живое превью", "Passcode keys, layers and live preview"))
                        .nimeFont(size: 11, weight: .medium, design: .rounded)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 2)
            }

            private func openPhotoPicker(digit: String?, replacing: Bool = false) {
                editorHaptic()
                pendingDigit = digit
                replacingSelection = replacing
                showPhotoPicker = true
            }

            private var resourcesCard: some View {
                GlassCard(surface: .quiet) {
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
                        resourceDivider
                        resourceRow(symbol: "paintpalette.fill", tint: Color(red: 0.85, green: 0.30, blue: 0.75),
                                    title: L("Добавить цвет или градиент", "Add color or gradient"),
                                    detail: L("Слой-заливка без фото", "A fill layer without a photo")) {
                            editorHaptic()
                            showColorSheet = true
                        }
                        .accessibilityIdentifier("passcode-editor-add-color-row")
                        if !editor.imageLayers.isEmpty {
                            resourceDivider
                            resourceRow(symbol: "circle.grid.3x3.fill", tint: Color(red: 0.20, green: 0.52, blue: 1.0),
                                        title: L("Заполнить 10 кружков", "Fill 10 circles"),
                                        detail: L("Нарезать изображение на круглые клавиши", "Slice the image into circular keys")) {
                                editorHaptic()
                                editor.fillTenCirclesFromPoster()
                            }
                            .accessibilityIdentifier("passcode-editor-fill-circles")
                        }
                        resourceDivider
                    }
                }
            }

            private var trayCard: some View {
                GlassCard(surface: .quiet) {
                    VStack(alignment: .leading, spacing: 2) {
                        editorHeading(L("ТРЕЙ ФОТО", "PHOTO TRAY"), symbol: "photo.on.rectangle.angled")
                            .padding(.bottom, 4)
                        if editor.trayPhotos.isEmpty {
                            Text(L("Трей пуст. Добавьте фото для быстрого доступа.", "Tray is empty. Add photos for quick access."))
                                .nimeFont(size: 11, weight: .medium, design: .rounded)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        } else {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 9) {
                                    ForEach(editor.trayPhotos) { photo in trayThumbnail(photo) }
                                }
                            }
                            .padding(.vertical, 2)
                        }
                        HStack(spacing: 8) {
                            Button {
                                editorHaptic()
                                showTrayPicker = true
                            } label: {
                                Label(L("Добавить", "Add"), systemImage: "plus")
                                    .nimeFont(size: 11, weight: .bold, design: .rounded)
                                    .foregroundStyle(accentColor)
                                    .padding(.horizontal, 10)
                                    .frame(minHeight: 30)
                                    .background(accentColor.opacity(0.14), in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            private var layersCard: some View {
                GlassCard(surface: .quiet) {
                    VStack(alignment: .leading, spacing: 2) {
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
                            Text("\(editor.layerCount)/10")
                                .nimeFont(size: 11, weight: .bold, design: .monospaced)
                                .foregroundStyle(.primary)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .glassChip(in: Capsule())
                            Image(systemName: showLayers ? "chevron.down" : "chevron.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            withAnimation(NIMEAnimation.spring(reduceMotion: reduceMotion)) {
                                showLayers.toggle()
                            }
                        }
                        .accessibilityLabel(L("Слои", "Layers"))
                        .accessibilityHint(L("Раскрыть список слоёв", "Expand layer list"))

                        if showLayers {
                            if editor.sliceMode == .posterSlice {
                                if editor.imageLayers.isEmpty {
                                    Text(L("Нет слоёв. Добавьте изображение через каталог или галерею.", "No layers. Add an image via catalog or gallery."))
                                        .nimeFont(size: 11, weight: .medium, design: .rounded)
                                        .foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                        .padding(.vertical, 6)
                                } else {
                                    ForEach(editor.imageLayers) { layer in
                                        layerRow(layer, digit: nil)
                                    }
                                }
                            } else {
                                if editor.circleLayers.isEmpty {
                                    Text(L("Нет слоёв на клавишах.", "No layers on keys."))
                                        .nimeFont(size: 11, weight: .medium, design: .rounded)
                                        .foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                        .padding(.vertical, 6)
                                } else {
                                    ForEach(PasscodeEditorLayout.buttons, id: \.digit) { button in
                                        if let layers = editor.circleLayers[button.digit], !layers.isEmpty {
                                            ForEach(layers) { layer in
                                                layerRow(layer, digit: button.digit)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            private var previewCard: some View {
                GlassCard(surface: .featured) {
                    VStack(alignment: .leading, spacing: 13) {
                        HStack(alignment: .center, spacing: 8) {
                            editorHeading(L("ИНТЕРАКТИВНОЕ ПРЕВЬЮ", "INTERACTIVE PREVIEW"), symbol: "eye.fill")
                            Spacer(minLength: 4)
                            Button {
                                editorHaptic()
                                showHelp = true
                            } label: {
                                Image(systemName: "questionmark")
                                    .font(.system(size: 12, weight: .heavy))
                                    .foregroundStyle(accentColor)
                                    .frame(width: 32, height: 32)
                                    .contentShape(Circle())
                                    .glassChip(in: Circle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(L("Справка по всем командам", "Help for all commands"))
                            .accessibilityIdentifier("passcode-editor-help-button")
                            Text("iPhone")
                                .nimeFont(size: 10, weight: .bold, design: .rounded)
                                .foregroundStyle(.primary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .glassChip(in: Capsule())
                        }

                        VStack(alignment: .leading, spacing: 10) {
                            toggleRow(title: L("Кастомное разрешение (res)", "Custom resolution (res)"),
                                      subtitle: L("Размер, под который собирается тема", "Output size for generated theme images"),
                                      isOn: customResolutionBinding,
                                      identifier: "passcode-editor-resolution-toggle")
                            if editor.useCustomResolution {
                                VStack(spacing: 8) {
                                    resolutionStepperRow(title: L("Высота", "Height"),
                                                         value: "\(editor.customHeightOffset)",
                                                         onMinus: { editorHaptic(); editor.adjustHeightOffset(by: -10) },
                                                         onPlus: { editorHaptic(); editor.adjustHeightOffset(by: 10) })
                                    resolutionStepperRow(title: L("Ширина", "Width"),
                                                         value: "\(editor.customWidthOffset)",
                                                         onMinus: { editorHaptic(); editor.adjustWidthOffset(by: -10) },
                                                         onPlus: { editorHaptic(); editor.adjustWidthOffset(by: 10) })
                                    resolutionStepperRow(title: L("Оба", "Both"),
                                                         value: editor.bothOffsetLabel,
                                                         onMinus: { editorHaptic(); editor.adjustBothOffsets(by: -10) },
                                                         onPlus: { editorHaptic(); editor.adjustBothOffsets(by: 10) })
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
                                }
                            }
                            toggleRow(title: L("Выключить обрезку", "Disable cropping"),
                                      subtitle: L("Не обрезать картинку под круг клавиши", "Keep the image outside the circular key crop"),
                                      isOn: disableCropBinding,
                                      identifier: "passcode-editor-disable-crop-toggle")
                            toggleRow(title: L("Растянуть", "Stretch"),
                                      subtitle: L("Растягивать картинку на весь холст или кружок", "Stretch the image to fill the poster or key"),
                                      isOn: stretchBinding,
                                      identifier: "passcode-editor-stretch-toggle")
                        }
                        .padding(12)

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

                        PasscodeEditorPreviewView(editor: editor,
                                                  liveTransform: liveTransform,
                                                  onAddImage: { digit in
                                                      openPhotoPicker(digit: digit)
                                                  })
                            .accessibilityIdentifier("passcode-editor-stage")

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

            private var actionsCard: some View {
                GlassCard(surface: .quiet) {
                    VStack(alignment: .leading, spacing: 12) {
                        editorHeading(L("ДЕЙСТВИЯ", "ACTIONS"), symbol: "bolt.fill")

                        GlassButton(prominent: true) {
                            editorHaptic()
                            model.applyLoadedPasscodeTheme()
                        } label: {
                            Label(L("Применить тему", "Apply theme"), systemImage: "checkmark.circle.fill")
                                .nimeFont(size: 13, weight: .semibold)
                                .frame(maxWidth: .infinity, minHeight: 48)
                        }
                        .disabled(model.busy || editor.effectiveKeys.isEmpty)
                        .accessibilityIdentifier("passcode-editor-apply-button")

                        GlassButton(transparent: true) {
                            editorHaptic()
                            if let urls = editor.exportPassthm() {
                                let names = urls.map(\.lastPathComponent).joined(separator: ", ")
                                model.append(L("Экспорт: \(names)", "Export: \(names)"))
                            } else if let error = editor.errorMessage {
                                model.append(L("Экспорт не удался: \(error)", "Export failed: \(error)"))
                            }
                        } label: {
                            Label(L("Экспорт .passthm", "Export .passthm"), systemImage: "square.and.arrow.up")
                                .foregroundStyle(.white)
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

                        Text(L("Клавиш в теме: \(editor.effectiveKeys.count) из 10", "Keys in theme: \(editor.effectiveKeys.count) of 10"))
                            .nimeFont(size: 10, weight: .medium, design: .rounded)
                            .foregroundStyle(.secondary)
                    }
                }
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

            private func editorHaptic() {
                let gen = UIImpactFeedbackGenerator(style: .light)
                gen.impactOccurred()
            }

            private func resourceRow(symbol: String, tint: Color, title: String, detail: String, action: @escaping () -> Void) -> some View {
                Button(action: action) {
                    HStack(spacing: 12) {
                        Image(systemName: symbol)
                            .nimeFont(size: 18, weight: .semibold)
                            .foregroundStyle(tint)
                            .frame(width: 28, height: 28)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(title)
                                .nimeFont(size: 13, weight: .semibold, design: .rounded)
                                .foregroundStyle(.primary)
                            Text(detail)
                                .nimeFont(size: 10, weight: .medium, design: .rounded)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.right")
                            .nimeFont(size: 12, weight: .semibold)
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.vertical, 10)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            private var resourceDivider: some View {
                Divider()
                    .padding(.leading, 40)
            }

            private func layerRow(_ layer: PasscodeEditorLayer, digit: String?) -> some View {
                HStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color(red: 0.20, green: 0.58, blue: 1.0).opacity(0.18))
                        if let thumb = layer.image.resizeThumbnail(maxDimension: 32) {
                            Image(uiImage: thumb)
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                                .frame(width: 28, height: 28)
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        } else {
                            Image(systemName: "photo")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(Color(red: 0.20, green: 0.58, blue: 1.0))
                        }
                    }
                    .frame(width: 36, height: 36)

                    VStack(alignment: .leading, spacing: 1) {
                        Text(digit != nil ? "\(L("Клавиша", "Key")) \(digit!): \(layer.name)" : layer.name)
                            .nimeFont(size: 12, weight: .semibold, design: .rounded)
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        HStack(spacing: 6) {
                            Text("\(Int(layer.opacity * 100))%")
                                .nimeFont(size: 10, weight: .semibold, design: .monospaced)
                                .foregroundStyle(.secondary)
                            if layer.rotation != 0 {
                                Text("\(Int(layer.rotation))°")
                                    .nimeFont(size: 10, weight: .semibold, design: .monospaced)
                                    .foregroundStyle(.secondary)
                            }
                            if layer.scale != 1.0 {
                                Text(String(format: "%.2fx", layer.scale))
                                    .nimeFont(size: 10, weight: .semibold, design: .monospaced)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    Spacer(minLength: 8)
                    Button {
                        editorHaptic()
                        editor.removeLayer(id: layer.id)
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.red)
                            .frame(width: 36, height: 36)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L("Удалить слой", "Delete layer"))
                }
                .padding(.vertical, 4)
            }

            private func trayThumbnail(_ photo: PasscodeTrayPhoto) -> some View {
                ZStack {
                    if let thumb = photo.image.resizeThumbnail(maxDimension: 64) {
                        Image(uiImage: thumb)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: 56, height: 56)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    } else {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color(red: 0.20, green: 0.58, blue: 1.0).opacity(0.18))
                            .frame(width: 56, height: 56)
                    }
                    VStack {
                        HStack {
                            Spacer()
                            Button {
                                editorHaptic()
                                editor.removeTrayPhoto(id: photo.id)
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundStyle(.white)
                                    .shadow(radius: 2)
                            }
                            .buttonStyle(.plain)
                            .padding(4)
                        }
                        Spacer()
                    }
                }
                .frame(width: 56, height: 56)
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
                    .glassChip(in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }

            private var editSection: some View {
                VStack(alignment: .leading, spacing: 11) {
                    if editor.sliceMode == .posterSlice {
                        HStack(spacing: 12) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.blue.opacity(0.20))
                                Image(systemName: "square.3.layers.3d")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(Color.blue)
                            }
                            .frame(width: 34, height: 34)
                            Text(L("Режим: постер", "Mode: poster"))
                                .nimeFont(size: 14, weight: .semibold, design: .rounded)
                                .foregroundStyle(.primary)
                            Spacer()
                            Text("\(editor.layerCount)/10")
                                .nimeFont(size: 11, weight: .bold, design: .monospaced)
                                .foregroundStyle(.primary)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .glassChip(in: Capsule())
                            Image(systemName: showEditSection ? "chevron.down" : "chevron.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            withAnimation(NIMEAnimation.spring(reduceMotion: reduceMotion)) {
                                showEditSection.toggle()
                            }
                        }
                        .accessibilityLabel(L("Режим редактирования", "Edit mode"))
                        .accessibilityHint(L("Раскрыть настройки режима", "Expand mode settings"))

                        if showEditSection {
                            VStack(spacing: 10) {
                                toggleRow(title: L("Обрезка по кругам", "Crop to circles"),
                                          subtitle: L("Обрезать изображение под форму клавиш", "Crop image to key shape"),
                                          isOn: $editor.maskToCircles,
                                          identifier: "passcode-editor-mask-circles-toggle")
                                toggleRow(title: L("Растянуть", "Stretch"),
                                          subtitle: L("Растягивать картинку на весь холст", "Stretch image to fill canvas"),
                                          isOn: $editor.stretchImage,
                                          identifier: "passcode-editor-stretch-global-toggle")
                            }
                            .padding(.top, 4)
                        }
                    } else {
                        HStack(spacing: 12) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.orange.opacity(0.20))
                                Image(systemName: "circle.lefthalf.filled")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(Color.orange)
                            }
                            .frame(width: 34, height: 34)
                            Text(L("Режим: клавиши", "Mode: keys"))
                                .nimeFont(size: 14, weight: .semibold, design: .rounded)
                                .foregroundStyle(.primary)
                            Spacer()
                            Text("\(editor.filledKeyCount)/10")
                                .nimeFont(size: 11, weight: .bold, design: .monospaced)
                                .foregroundStyle(.primary)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .glassChip(in: Capsule())
                            Image(systemName: showEditSection ? "chevron.down" : "chevron.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            withAnimation(NIMEAnimation.spring(reduceMotion: reduceMotion)) {
                                showEditSection.toggle()
                            }
                        }
                        .accessibilityLabel(L("Режим редактирования", "Edit mode"))
                        .accessibilityHint(L("Раскрыть настройки режима", "Expand mode settings"))

                        if showEditSection {
                            VStack(spacing: 10) {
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
                                resourceDivider
                                optionMenuRow(title: L("Версия TelephonyUI", "TelephonyUI version"),
                                              selection: editor.targetVersion.title,
                                              identifier: "passcode-editor-version-menu") {
                                    ForEach(PasscodeTelephonyTarget.allCases) { option in
                                        Button {
                                            editorHaptic()
                                            editor.targetVersion = option
                                        } label: {
                                            if option == editor.targetVersion {
                                                Label(option.title, systemImage: "checkmark")
                                            } else {
                                                Text(option.title)
                                            }
                                        }
                                    }
                                }
                                resourceDivider
                                filterSlider(title: L("Яркость", "Brightness"),
                                             value: $editor.brightness,
                                             range: -1.0...1.0)
                                resourceDivider
                                filterSlider(title: L("Контраст", "Contrast"),
                                             value: $editor.contrast,
                                             range: 0.0...2.0)
                                resourceDivider
                                filterSlider(title: L("Насыщенность", "Saturation"),
                                             value: $editor.saturation,
                                             range: 0.0...2.0)
                                resourceDivider
                                filterSlider(title: L("Размытие", "Blur"),
                                             value: $editor.blur,
                                             range: 0.0...30.0)
                            }
                            .padding(.top, 4)
                        }
                    }
                }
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
                                .nimeFont(size: 13, weight: .semibold, design: .rounded)
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .glassChip(in: Capsule())
                    }
                    .accessibilityLabel(title)
                    .accessibilityIdentifier(identifier)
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
                        if editing {
                            editor.recordUndo()
                            editor.beginFastPreview()
                        } else {
                            editor.endFastPreview()
                        }
                    })
                    .accessibilityLabel(title)
                    .accessibilityValue(String(format: "%.2f", value.wrappedValue))
                        .tint(accentColor)
                }
            }

private struct PasscodeLiveTransformBadge: View {
    let layer: PasscodeEditorLayer
    @ObservedObject var liveTransform: PasscodeLiveTransformState

    var body: some View {
        let live = liveTransform.values(for: layer)
        HStack(spacing: 8) {
            Text(layer.name)
                .nimeFont(size: 12, weight: .semibold, design: .rounded)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: 6)
            Text("X: \(Int(live.offset.x.rounded())) Y: \(Int(live.offset.y.rounded())) · \(String(format: "%.2fx", live.scale)) · \(Int(live.rotation.rounded()))°")
                .nimeFont(size: 10, weight: .bold, design: .monospaced)
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .glassChip(in: Capsule())
                .accessibilityIdentifier("passcode-editor-transform-values")
        }
    }
}

/// Лёгкий инлайн-редактор для экрана «Пароли» — только статический превью и базовые карточки,
/// без тяжёлых @State и жестов.
struct PasscodeInlineEditor: View {
    @ObservedObject var editor: PasscodeThemeEditorModel
    @ObservedObject var model: AppModel
    let accentColor: Color
    var onImportTheme: () -> Void = {}
    var onOpenArchive: (URL) -> Void = { _ in }
    var onClose: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            editorHeader
            resourcesCard
            trayCard
            layersCard
            staticPreviewCard
            actionsCard
        }
        .frame(maxWidth: 720, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .center)
        .padding(.horizontal, 20)
        .padding(.top, 22)
        .padding(.bottom, 34)
    }

    private var editorHeader: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(L("Редактор темы", "Theme editor"))
                .nimeFont(size: 26, weight: .bold)
                .foregroundStyle(.primary)
            Text(L("Клавиши код-пароля, слои и живое превью", "Passcode keys, layers and live preview"))
                .nimeFont(size: 11, weight: .medium, design: .rounded)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 2)
    }

    private var resourcesCard: some View {
        GlassCard(surface: .quiet) {
            VStack(alignment: .leading, spacing: 2) {
                editorHeading(L("КАТАЛОГ И РЕСУРСЫ", "CATALOG AND RESOURCES"), symbol: "square.grid.2x2.fill")
                    .padding(.bottom, 4)
                resourceRow(symbol: "square.grid.2x2.fill", tint: Color(red: 0.20, green: 0.52, blue: 1.0),
                            title: L("Каталог тем пароля", "Passcode theme catalog"),
                            detail: L("Готовые темы из репозиториев", "Ready themes from repositories")) {
                    editorHaptic()
                    onOpenArchive(URL(string: "https://example.com")!) // placeholder, actual catalog opens via full editor
                }
                .accessibilityIdentifier("passcode-inline-catalog-row")
                resourceDivider
                resourceRow(symbol: "square.and.arrow.down.fill", tint: Color(red: 0.48, green: 0.40, blue: 1.0),
                            title: L("Импорт темы .passthm", "Import .passthm theme"),
                            detail: L("Открыть файл темы из Файлов", "Open a theme file from Files")) {
                    editorHaptic()
                    onImportTheme()
                }
                .accessibilityIdentifier("passcode-inline-import-row")
                resourceDivider
                resourceRow(symbol: "arrow.down.doc.fill", tint: Color(red: 0.18, green: 0.78, blue: 0.38),
                            title: L("Загрузить текущие из TelephonyUI", "Load current from TelephonyUI"),
                            detail: L("Взять клавиши из кэша телефона", "Take keys from the phone cache")) {
                    editorHaptic()
                    model.loadCurrentPasscodeIntoEditor(editor: editor)
                }
                .accessibilityIdentifier("passcode-inline-load-current-row")
                resourceDivider
                resourceRow(symbol: "photo.badge.plus.fill", tint: Color(red: 0.10, green: 0.68, blue: 0.86),
                            title: L("Добавить изображение", "Add image"),
                            detail: L("Выбрать фото из галереи", "Pick a photo from the gallery")) {
                    editorHaptic()
                    // Would need photo picker - simplified for inline
                }
                .accessibilityIdentifier("passcode-inline-add-image-row")
            }
        }
    }

    private var trayCard: some View {
        GlassCard(surface: .quiet) {
            VStack(alignment: .leading, spacing: 2) {
                editorHeading(L("ТРЕЙ ФОТО", "PHOTO TRAY"), symbol: "photo.on.rectangle.angled")
                    .padding(.bottom, 4)
                Text(L("Фото в трее будут доступны в полном редакторе", "Photos in tray available in full editor"))
                    .nimeFont(size: 11, weight: .medium, design: .rounded)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var layersCard: some View {
        GlassCard(surface: .quiet) {
            VStack(alignment: .leading, spacing: 2) {
                editorHeading(L("СЛОИ", "LAYERS"), symbol: "square.3.layers.3d")
                    .padding(.bottom, 4)
                Text(L("Управление слоями доступно в полном редакторе", "Layer management available in full editor"))
                    .nimeFont(size: 11, weight: .medium, design: .rounded)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var staticPreviewCard: some View {
        GlassCard(surface: .featured) {
            VStack(alignment: .leading, spacing: 13) {
                HStack(alignment: .center, spacing: 8) {
                    editorHeading(L("ПРЕВЬЮ", "PREVIEW"), symbol: "eye.fill")
                    Spacer(minLength: 4)
                    Text("iPhone")
                        .nimeFont(size: 10, weight: .bold, design: .rounded)
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .glassChip(in: Capsule())
                }

                if let staticPreview = editor.staticPreview {
                    Image(uiImage: staticPreview)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                } else {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color(red: 0.07, green: 0.07, blue: 0.09))
                        .frame(height: 230)
                        .overlay(
                            Text(L("Добавьте слои для предпросмотра", "Add layers for preview"))
                                .nimeFont(size: 13, weight: .medium, design: .rounded)
                                .foregroundStyle(.secondary)
                        )
                }
            }
        }
    }

    private var actionsCard: some View {
        GlassCard(surface: .quiet) {
            VStack(alignment: .leading, spacing: 12) {
                editorHeading(L("ДЕЙСТВИЯ", "ACTIONS"), symbol: "bolt.fill")

                GlassButton(prominent: true) {
                    editorHaptic()
                    model.applyLoadedPasscodeTheme()
                } label: {
                    Label(L("Применить тему", "Apply theme"), systemImage: "checkmark.circle.fill")
                        .nimeFont(size: 13, weight: .semibold)
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
                .disabled(model.busy || editor.effectiveKeys.isEmpty)
                .accessibilityIdentifier("passcode-inline-apply-button")

                GlassButton(transparent: true) {
                    editorHaptic()
                    if let urls = editor.exportPassthm() {
                        let names = urls.map(\.lastPathComponent).joined(separator: ", ")
                        model.append(L("Экспорт: \(names)", "Export: \(names)"))
                    } else if let error = editor.errorMessage {
                        model.append(L("Экспорт не удался: \(error)", "Export failed: \(error)"))
                    }
                } label: {
                    Label(L("Экспорт .passthm", "Export .passthm"), systemImage: "square.and.arrow.up")
                        .foregroundStyle(.white)
                        .nimeFont(size: 12, weight: .semibold)
                        .frame(maxWidth: .infinity, minHeight: 42)
                }
                .disabled(model.busy || editor.effectiveKeys.isEmpty)
                .accessibilityIdentifier("passcode-inline-export-button")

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
                .accessibilityIdentifier("passcode-inline-restore-button")

                Text(L("Клавиш в теме: \(editor.effectiveKeys.count) из 10", "Keys in theme: \(editor.effectiveKeys.count) of 10"))
                    .nimeFont(size: 10, weight: .medium, design: .rounded)
                    .foregroundStyle(.secondary)
            }
        }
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

    private func editorHaptic() {
        let gen = UIImpactFeedbackGenerator(style: .light)
        gen.impactOccurred()
    }

    private func resourceRow(symbol: String, tint: Color, title: String, detail: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .nimeFont(size: 18, weight: .semibold)
                    .foregroundStyle(tint)
                    .frame(width: 28, height: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .nimeFont(size: 13, weight: .semibold, design: .rounded)
                        .foregroundStyle(.primary)
                    Text(detail)
                        .nimeFont(size: 10, weight: .medium, design: .rounded)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .nimeFont(size: 12, weight: .semibold)
                    .foregroundStyle(.tertiary)
            }
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var resourceDivider: some View {
        Divider()
            .padding(.leading, 40)
    }
}

/// Лист добавления цветового слоя: заливка или градиент из двух цветов,
/// готовые пресеты и живой предпросмотр.
struct PasscodeColorLayerSheet: View {
    var accentColor: Color
    var onAdd: (UIColor, UIColor) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var top = UIColor(red: 0.55, green: 0.20, blue: 0.95, alpha: 1)
    @State private var bottom = UIColor(red: 0.05, green: 0.65, blue: 0.95, alpha: 1)
    @State private var useGradient = true

    private static let presets: [(top: UIColor, bottom: UIColor, name: String)] = [
        (UIColor(red: 0.55, green: 0.20, blue: 0.95, alpha: 1), UIColor(red: 0.05, green: 0.65, blue: 0.95, alpha: 1), "violet"),
        (UIColor(red: 0.98, green: 0.25, blue: 0.45, alpha: 1), UIColor(red: 0.95, green: 0.55, blue: 0.10, alpha: 1), "sunset"),
        (UIColor(red: 0.10, green: 0.75, blue: 0.55, alpha: 1), UIColor(red: 0.05, green: 0.35, blue: 0.75, alpha: 1), "ocean"),
        (UIColor(red: 0.95, green: 0.75, blue: 0.05, alpha: 1), UIColor(red: 0.95, green: 0.30, blue: 0.35, alpha: 1), "gold"),
        (UIColor(white: 0.10, alpha: 1), UIColor(white: 0.45, alpha: 1), "graphite"),
        (UIColor(white: 1, alpha: 1), UIColor(white: 0.85, alpha: 1), "light")
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(L("Цветовой слой", "Color layer"))
                    .nimeFont(size: 15, weight: .bold, design: .rounded)
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 44, height: 44)
                        .contentShape(Circle())
                        .glassChip(in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L("Закрыть", "Close"))
            }

            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(LinearGradient(colors: [Color(top), Color(useGradient ? bottom : top)],
                                     startPoint: .top, endPoint: .bottom))
                .frame(height: 130)
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color.white.opacity(0.12), lineWidth: 1))
                .accessibilityLabel(L("Предпросмотр цветового слоя", "Color layer preview"))

            Toggle(isOn: $useGradient) {
                Text(L("Два цвета (градиент)", "Two colors (gradient)"))
                    .nimeFont(size: 12, weight: .semibold, design: .rounded)
            }
            .tint(accentColor)

            colorRow(title: L("Верхний цвет", "Top color"), color: $top)
            if useGradient {
                colorRow(title: L("Нижний цвет", "Bottom color"), color: $bottom)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(Self.presets, id: \.name) { preset in
                        Button {
                            editorHaptic()
                            top = preset.top
                            bottom = preset.bottom
                            useGradient = true
                        } label: {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(LinearGradient(colors: [Color(preset.top), Color(preset.bottom)],
                                                     startPoint: .top, endPoint: .bottom))
                                .frame(width: 52, height: 52)
                                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(Color.white.opacity(0.15), lineWidth: 1))
                        }
                        .accessibilityLabel(L("Пресет \(preset.name)", "Preset \(preset.name)"))
                    }
                }
            }

            GlassButton(prominent: true) {
                editorHaptic()
                onAdd(top, useGradient ? bottom : top)
                dismiss()
            } label: {
                Text(L("Добавить слой", "Add layer"))
                    .nimeFont(size: 13, weight: .semibold)
                    .frame(maxWidth: .infinity, minHeight: 46)
            }
        }
        .padding(20)
    }

    private func colorRow(title: String, color: Binding<UIColor>) -> some View {
        HStack {
            Text(title)
                .nimeFont(size: 12, weight: .semibold, design: .rounded)
            Spacer()
            ColorPicker("", selection: Binding(
                get: { Color(color.wrappedValue) },
                set: { color.wrappedValue = UIColor($0) }
            ), supportsOpacity: false)
            .labelsHidden()
            .scaleEffect(0.9)
        }
    }
}
