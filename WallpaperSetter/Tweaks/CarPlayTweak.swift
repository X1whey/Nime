import SwiftUI
import UIKit

/// Pixel canvas for the CarPlay wallpaper editor. Exports an image only; it never installs anything in a car.
struct CarPlayCanvas: Codable, Equatable, Identifiable {
    var width: Int
    var height: Int

    static let maxLongSide = 4096
    static let presets: [CarPlayCanvas] = [
        CarPlayCanvas(width: 1920, height: 1080)!,
        CarPlayCanvas(width: 1920, height: 960)!
    ]
    static let presetTitles = ["16:9", "2:1"]

    init?(width: Int, height: Int) {
        guard width > 0, height > 0, max(width, height) <= Self.maxLongSide else { return nil }
        self.width = width
        self.height = height
    }

    var id: String { "\(width)x\(height)" }
    var size: CGSize { CGSize(width: CGFloat(width), height: CGFloat(height)) }
    var aspect: CGFloat { CGFloat(width) / CGFloat(height) }
}

struct CarPlayExportState: Codable, Equatable {
    var active: String?
    var previous: String?
}

enum CarPlayError: LocalizedError {
    case invalidCanvas
    case renderFailed
    case writeFailed(String)
    case noPrevious

    var errorDescription: String? {
        switch self {
        case .invalidCanvas:
            return L("Размер холста должен быть от 1 до 4096 пикселей по длинной стороне.", "Canvas size must be from 1 to 4096 pixels on the long side.")
        case .renderFailed:
            return L("Не удалось нарисовать PNG.", "Could not render the PNG.")
        case .writeFailed(let detail):
            return L("Не удалось сохранить PNG: \(detail)", "Could not save the PNG: \(detail)")
        case .noPrevious:
            return L("Предыдущего файла нет.", "There is no previous file.")
        }
    }
}

/// Exports CarPlay canvas images to Application Support. A new file is activated only after a verified write.
final class CarPlayWallpaperService {
    let rootURL: URL
    private let fileManager: FileManager

    init(rootURL: URL? = nil, fileManager: FileManager = .default) {
        self.fileManager = fileManager
        if let rootURL {
            self.rootURL = rootURL
        } else {
            self.rootURL = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("CarPlayWallpapers", isDirectory: true)
        }
    }

    private var stateURL: URL { rootURL.appendingPathComponent("state.json") }

    func loadState() -> CarPlayExportState {
        guard let data = try? Data(contentsOf: stateURL),
              let state = try? JSONDecoder().decode(CarPlayExportState.self, from: data) else {
            return CarPlayExportState()
        }
        return state
    }

    func saveState(_ state: CarPlayExportState) throws {
        try fileManager.createDirectory(at: rootURL, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(state)
        try data.write(to: stateURL, options: .atomic)
    }

    func fileURL(named name: String) -> URL? {
        guard !name.isEmpty, !name.contains("/"), !name.contains("..") else { return nil }
        return rootURL.appendingPathComponent(name)
    }

    func existingURL(for name: String?) -> URL? {
        guard let name, let url = fileURL(named: name), fileManager.fileExists(atPath: url.path) else { return nil }
        return url
    }

    func activeURL() -> URL? {
        existingURL(for: loadState().active)
    }

    func previousURL() -> URL? {
        existingURL(for: loadState().previous)
    }

    /// Renders the crop into a PNG at scale 1 with exact pixel dimensions of the canvas.
    func renderPNG(image: UIImage, canvas: CarPlayCanvas, zoom: CGFloat, offset: CGSize) throws -> Data {
        let rendered = IconGeometry.renderCrop(image: image, target: canvas.size, zoom: zoom, offset: offset, opaque: true)
        guard rendered.size.width == canvas.size.width, rendered.size.height == canvas.size.height,
              let data = rendered.pngData() else {
            throw CarPlayError.renderFailed
        }
        return data
    }

    /// Writes a uniquely named PNG, verifies it, then updates the active variant. A failed write leaves the old active file.
    func export(image: UIImage, canvas: CarPlayCanvas, zoom: CGFloat, offset: CGSize) throws -> URL {
        let data = try renderPNG(image: image, canvas: canvas, zoom: zoom, offset: offset)
        try fileManager.createDirectory(at: rootURL, withIntermediateDirectories: true)
        let name = "carplay-\(UUID().uuidString).png"
        guard let url = fileURL(named: name) else { throw CarPlayError.writeFailed("bad name") }
        do {
            try data.write(to: url, options: .atomic)
        } catch {
            throw CarPlayError.writeFailed(error.localizedDescription)
        }
        guard let check = try? Data(contentsOf: url), check == data else {
            try? fileManager.removeItem(at: url)
            throw CarPlayError.writeFailed("verify failed")
        }
        var state = loadState()
        if let old = state.active, old != name, existingURL(for: old) != nil {
            state.previous = old
        }
        state.active = name
        do {
            try saveState(state)
        } catch {
            try? fileManager.removeItem(at: url)
            throw CarPlayError.writeFailed(error.localizedDescription)
        }
        return url
    }

    /// Switches the active variant to the previous file and keeps the old active as the new previous.
    func switchToPrevious() throws -> URL {
        var state = loadState()
        guard let previous = state.previous, let previousURL = fileURL(named: previous),
              fileManager.fileExists(atPath: previousURL.path) else {
            throw CarPlayError.noPrevious
        }
        let oldActive = state.active
        state.active = previous
        state.previous = oldActive
        try saveState(state)
        return previousURL
    }
}

struct CarPlayWallpaperView: View {
    let onClose: () -> Void

    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.colorScheme) private var colorScheme

    @State private var selectedImage: UIImage?
    @State private var canvas = CarPlayCanvas.presets[0]
    @State private var widthText = "1920"
    @State private var heightText = "1080"
    @State private var showSidePanelOnRight = true
    @State private var showPhotoPicker = false
    @State private var zoom: CGFloat = 1
    @State private var baseZoom: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var baseOffset: CGSize = .zero
    @State private var previewSize: CGSize = CGSize(width: 320, height: 180)
    @State private var exportedURL: URL?
    @State private var shareItem: PasscodeExportItem?
    @State private var message: String?
    @State private var messageIsError = false
    @State private var hasPrevious = false

    private let service = CarPlayWallpaperService()
    private var accentColor: Color { themeManager.accentColor }
    private var readableAccentText: Color { NIMEReadableTextColor.foreground(for: colorScheme) }

    var body: some View {
        TweakSheetScaffold(title: L("Обои CarPlay", "CarPlay wallpapers"),
                           subtitle: L("Редактор и экспорт изображения", "Image editor and export"),
                           info: TweakCatalog.carPlayInfo,
                           identifier: "carplay-editor",
                           onClose: onClose) {
            TweakWarningBlock(text: L("Публичного API для назначения обоев CarPlay нет. NIME создаёт и экспортирует красивую картинку. Экспорт не означает установку в автомобиле.", "There is no public API to set CarPlay wallpapers. NIME creates and exports an image. Export does not install it in a car."))

            canvasSection
            photoSection
            if let exportedURL {
                exportedSection(exportedURL)
            }
            if let message {
                TweakStatusText(message: message, isError: messageIsError, identifier: "carplay-status-message")
            }
        }
        .sheet(isPresented: $showPhotoPicker) {
            PhotoPicker { image in
                showPhotoPicker = false
                if let image {
                    selectedImage = image
                    resetCrop()
                }
            }
            .ignoresSafeArea()
        }
        .sheet(item: $shareItem) { item in
            PasscodeShareSheet(items: item.urls)
        }
        .onAppear { refreshState() }
    }

    private var canvasSection: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 12) {
                Text(L("ХОЛСТ В ПИКСЕЛЯХ", "CANVAS IN PIXELS"))
                    .nimeFont(size: 9, weight: .bold, design: .rounded)
                    .foregroundStyle(readableAccentText)
                HStack(spacing: 8) {
                    ForEach(Array(CarPlayCanvas.presets.enumerated()), id: \.offset) { index, preset in
                        TweakCapsuleButton(title: "\(CarPlayCanvas.presetTitles[index]) · \(preset.width)×\(preset.height)") {
                            applyPreset(preset)
                        }
                        .accessibilityIdentifier("carplay-preset-\(index)")
                    }
                }
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(L("Ширина", "Width"))
                            .nimeFont(size: 10, weight: .semibold, design: .rounded)
                            .foregroundStyle(.secondary)
                        TextField("1920", text: $widthText)
                            .keyboardType(.numberPad)
                            .nimeFont(size: 13, weight: .semibold, design: .rounded)
                            .padding(.horizontal, 10)
                            .frame(minHeight: 40)
                            .background(Color.secondary.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .accessibilityIdentifier("carplay-width-field")
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(L("Высота", "Height"))
                            .nimeFont(size: 10, weight: .semibold, design: .rounded)
                            .foregroundStyle(.secondary)
                        TextField("1080", text: $heightText)
                            .keyboardType(.numberPad)
                            .nimeFont(size: 13, weight: .semibold, design: .rounded)
                            .padding(.horizontal, 10)
                            .frame(minHeight: 40)
                            .background(Color.secondary.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .accessibilityIdentifier("carplay-height-field")
                    }
                }
                TweakCapsuleButton(title: L("Применить размеры", "Apply size")) {
                    applyManualSize()
                }
                .accessibilityIdentifier("carplay-apply-size-button")
                HStack {
                    Text(L("Пример интерфейса: сетка приложений и боковая панель", "Interface preview: app grid and side panel"))
                        .nimeFont(size: 10, weight: .medium, design: .rounded)
                        .foregroundStyle(.secondary)
                    Spacer()
                    TweakCapsuleButton(title: showSidePanelOnRight ? L("Панель справа", "Panel right") : L("Панель слева", "Panel left")) {
                        showSidePanelOnRight.toggle()
                    }
                    .accessibilityIdentifier("carplay-side-panel-toggle")
                }
                Text(L("На экспорт попадает только фотография: сетка и рамки не рисуются.", "Only the photo is exported; the grid and frames are not drawn."))
                    .nimeFont(size: 10, weight: .medium, design: .rounded)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var photoSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            cropPreview
                .frame(maxWidth: .infinity)

            HStack(spacing: 10) {
                GlassButton(prominent: true) {
                    showPhotoPicker = true
                } label: {
                    Label(selectedImage == nil ? L("Выбрать фото", "Choose photo") : L("Другое фото", "Another photo"),
                          systemImage: "photo.on.rectangle.angled")
                        .nimeFont(size: 12, weight: .semibold, design: .rounded)
                        .frame(maxWidth: .infinity, minHeight: 46)
                }
                .accessibilityIdentifier("carplay-choose-photo-button")
                if selectedImage != nil {
                    GlassButton {
                        resetCrop()
                    } label: {
                        Label(L("Сброс", "Reset"), systemImage: "arrow.counterclockwise")
                            .nimeFont(size: 11, weight: .semibold, design: .rounded)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 8)
                    }
                    .accessibilityIdentifier("carplay-reset-crop-button")
                }
            }

            GlassButton(prominent: true) {
                exportNow()
            } label: {
                Label(L("Экспортировать PNG", "Export PNG"), systemImage: "square.and.arrow.up")
                    .nimeFont(size: 12, weight: .semibold, design: .rounded)
                    .frame(maxWidth: .infinity, minHeight: 46)
            }
            .disabled(selectedImage == nil)
            .opacity(selectedImage == nil ? 0.55 : 1)
            .accessibilityIdentifier("carplay-export-button")

            if hasPrevious {
                GlassButton {
                    switchToPrevious()
                } label: {
                    Label(L("Назад к прошлому файлу", "Back to previous file"), systemImage: "arrow.uturn.backward")
                        .nimeFont(size: 12, weight: .semibold, design: .rounded)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .accessibilityIdentifier("carplay-previous-button")
            }
        }
    }

    private var cropPreview: some View {
        ZStack {
            Color.black
            if let image = selectedImage {
                GeometryReader { geometry in
                    let normalized = IconGeometry.normalized(image)
                    let base = IconGeometry.baseScale(imageSize: normalized.size, target: geometry.size)
                    let displayed = CGSize(width: normalized.size.width * base * zoom,
                                           height: normalized.size.height * base * zoom)
                    Image(uiImage: normalized)
                        .resizable()
                        .frame(width: displayed.width, height: displayed.height)
                        .offset(x: offset.width, y: offset.height)
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .clipped()
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture()
                                .onChanged { value in
                                    let proposed = CGSize(width: baseOffset.width + value.translation.width,
                                                          height: baseOffset.height + value.translation.height)
                                    offset = IconGeometry.clampedOffset(proposed, imageSize: normalized.size,
                                                                        target: geometry.size, zoom: zoom)
                                }
                                .onEnded { _ in baseOffset = offset }
                        )
                        .simultaneousGesture(
                            MagnificationGesture()
                                .onChanged { value in
                                    let newZoom = min(5, max(1, baseZoom * value))
                                    zoom = newZoom
                                    offset = IconGeometry.clampedOffset(offset, imageSize: normalized.size,
                                                                        target: geometry.size, zoom: newZoom)
                                }
                                .onEnded { _ in
                                    baseZoom = zoom
                                    baseOffset = offset
                                }
                        )
                        .onAppear { previewSize = geometry.size }
                        .onChange(of: geometry.size) { newSize in
                            previewSize = newSize
                            if let image = selectedImage {
                                offset = IconGeometry.clampedOffset(offset, imageSize: IconGeometry.normalized(image).size,
                                                                    target: newSize, zoom: zoom)
                                baseOffset = offset
                            }
                        }
                }
            } else {
                VStack(spacing: 6) {
                    Image(systemName: "car.fill")
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.72))
                    Text(L("Выбери фото для обоев CarPlay", "Choose a photo for CarPlay wallpaper"))
                        .nimeFont(size: 11, weight: .semibold, design: .rounded)
                        .foregroundStyle(.white.opacity(0.72))
                }
            }
            interfaceMockLayer
                .allowsHitTesting(false)
        }
        .aspectRatio(canvas.aspect, contentMode: .fit)
        .frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(.white.opacity(0.18), lineWidth: 0.8)
        }
        .accessibilityIdentifier("carplay-crop-preview")
    }

    private var interfaceMockLayer: some View {
        GeometryReader { geometry in
            let panelWidth = geometry.size.width * 0.30
            HStack(spacing: 0) {
                if !showSidePanelOnRight {
                    sidePanel
                        .frame(width: panelWidth)
                }
                VStack(spacing: geometry.size.height * 0.06) {
                    Spacer(minLength: 0)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 10) {
                        ForEach(0..<9, id: \.self) { _ in
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(Color.white.opacity(0.22))
                                .frame(height: max(14, geometry.size.height * 0.10))
                        }
                    }
                    .padding(.horizontal, 14)
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity)
                if showSidePanelOnRight {
                    sidePanel
                        .frame(width: panelWidth)
                }
            }
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color.white.opacity(0.16), lineWidth: 1))
        }
    }

    private var sidePanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L("CarPlay", "CarPlay"))
                .nimeFont(size: 9, weight: .bold, design: .rounded)
                .foregroundStyle(.white.opacity(0.85))
            ForEach(0..<5, id: \.self) { _ in
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Color.white.opacity(0.16))
                    .frame(height: 14)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(Color.black.opacity(0.35))
    }

    private func exportedSection(_ url: URL) -> some View {
        GlassCard(inset: 14, surface: .quiet) {
            VStack(alignment: .leading, spacing: 10) {
                Text(L("ЭКСПОРТ ГОТОВ", "EXPORT READY"))
                    .nimeFont(size: 9, weight: .bold, design: .rounded)
                    .foregroundStyle(readableAccentText)
                if let image = UIImage(contentsOfFile: url.path) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxHeight: 180)
                        .frame(maxWidth: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                Text("\(url.lastPathComponent) · \(canvas.width)×\(canvas.height)")
                    .nimeFont(size: 10, weight: .medium, design: .monospaced)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("carplay-export-label")
                GlassButton {
                    shareItem = PasscodeExportItem(urls: [url])
                } label: {
                    Label(L("Поделиться", "Share"), systemImage: "square.and.arrow.up")
                        .nimeFont(size: 12, weight: .semibold, design: .rounded)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .accessibilityIdentifier("carplay-share-button")
            }
        }
    }

    private func applyPreset(_ preset: CarPlayCanvas) {
        canvas = preset
        widthText = String(preset.width)
        heightText = String(preset.height)
        message = L("Выбран пресет \(preset.width)×\(preset.height).", "Preset \(preset.width)×\(preset.height) selected.")
        messageIsError = false
    }

    private func applyManualSize() {
        guard let width = Int(widthText), let height = Int(heightText),
              let valid = CarPlayCanvas(width: width, height: height) else {
            message = CarPlayError.invalidCanvas.localizedDescription
            messageIsError = true
            return
        }
        canvas = valid
        message = L("Размер холста: \(valid.width)×\(valid.height).", "Canvas size: \(valid.width)×\(valid.height).")
        messageIsError = false
    }

    private func resetCrop() {
        zoom = 1
        baseZoom = 1
        offset = .zero
        baseOffset = .zero
    }

    private func exportNow() {
        guard let image = selectedImage else { return }
        guard let current = CarPlayCanvas(width: max(1, canvas.width), height: max(1, canvas.height)) else {
            message = CarPlayError.invalidCanvas.localizedDescription
            messageIsError = true
            return
        }
        do {
            let url = try service.export(image: image, canvas: current, zoom: zoom, offset: offset)
            exportedURL = url
            refreshState()
            message = L("PNG сохранён: \(url.lastPathComponent). Прошлый файл остался доступен кнопкой «Назад».", "PNG saved: \(url.lastPathComponent). The previous file stays available with Back.")
            messageIsError = false
            TweakOperationLog.shared.append("CarPlay: экспорт \(current.width)×\(current.height) — \(url.lastPathComponent)")
        } catch {
            message = error.localizedDescription
            messageIsError = true
            TweakOperationLog.shared.append("CarPlay: ошибка экспорта — \(error.localizedDescription)")
        }
    }

    private func switchToPrevious() {
        do {
            let url = try service.switchToPrevious()
            exportedURL = url
            refreshState()
            message = L("Активен прошлый файл: \(url.lastPathComponent).", "Previous file is active: \(url.lastPathComponent).")
            messageIsError = false
        } catch {
            message = error.localizedDescription
            messageIsError = true
        }
    }

    private func refreshState() {
        if exportedURL == nil { exportedURL = service.activeURL() }
        hasPrevious = service.previousURL() != nil
    }
}
