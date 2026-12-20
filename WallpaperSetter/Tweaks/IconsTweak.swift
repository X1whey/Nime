import SwiftUI
import UIKit

/// Built-in alternate icons that ship inside the app bundle.
enum NimeIconVariant: String, CaseIterable, Identifiable {
    case standard
    case violet

    var id: String { rawValue }

    var alternateName: String? {
        self == .violet ? "AppIconViolet" : nil
    }

    var title: String {
        switch self {
        case .standard: return L("Стандартная", "Standard")
        case .violet: return L("Фиолетовая", "Violet")
        }
    }
}

enum IconExportError: LocalizedError {
    case renderFailed
    case writeFailed(String)

    var errorDescription: String? {
        switch self {
        case .renderFailed:
            return L("Не удалось нарисовать квадратную картинку.", "Could not render the square image.")
        case .writeFailed(let detail):
            return L("Не удалось сохранить PNG: \(detail)", "Could not save the PNG: \(detail)")
        }
    }
}

/// Pure square-crop math shared by the editor preview, export and unit tests.
enum IconGeometry {
    static let shortcutSide: CGFloat = 1024

    static func normalized(_ image: UIImage) -> UIImage {
        guard image.imageOrientation != .up else { return image }
        let format = UIGraphicsImageRendererFormat()
        format.scale = image.scale
        format.opaque = false
        return UIGraphicsImageRenderer(size: image.size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: image.size))
        }
    }

    static func baseScale(imageSize: CGSize, target: CGSize) -> CGFloat {
        guard imageSize.width > 0, imageSize.height > 0, target.width > 0, target.height > 0 else { return 1 }
        return max(target.width / imageSize.width, target.height / imageSize.height)
    }

    static func clampedOffset(_ offset: CGSize, imageSize: CGSize, target: CGSize, zoom: CGFloat) -> CGSize {
        guard imageSize.width > 0, imageSize.height > 0 else { return .zero }
        let scale = baseScale(imageSize: imageSize, target: target) * max(1, zoom)
        let drawnWidth = imageSize.width * scale
        let drawnHeight = imageSize.height * scale
        let maxX = max(0, (drawnWidth - target.width) / 2)
        let maxY = max(0, (drawnHeight - target.height) / 2)
        return CGSize(width: min(max(offset.width, -maxX), maxX),
                      height: min(max(offset.height, -maxY), maxY))
    }

    /// Renders the crop into a target-size image at scale 1.
    static func renderCrop(image: UIImage, target: CGSize, zoom: CGFloat, offset: CGSize, opaque: Bool) -> UIImage {
        let source = normalized(image)
        let safeZoom = max(1, zoom)
        let clamped = clampedOffset(offset, imageSize: source.size, target: target, zoom: safeZoom)
        let scale = baseScale(imageSize: source.size, target: target) * safeZoom
        let drawSize = CGSize(width: source.size.width * scale, height: source.size.height * scale)
        let origin = CGPoint(x: (target.width - drawSize.width) / 2 + clamped.width,
                             y: (target.height - drawSize.height) / 2 + clamped.height)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = opaque
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            if opaque {
                UIColor.black.setFill()
                UIRectFill(CGRect(origin: .zero, size: target))
            }
            source.draw(in: CGRect(origin: origin, size: drawSize))
        }
    }
}

enum IconService {
    static var currentVariant: NimeIconVariant {
        UIApplication.shared.alternateIconName == NimeIconVariant.violet.alternateName ? .violet : .standard
    }

    static var supportsAlternateIcons: Bool {
        UIApplication.shared.supportsAlternateIcons
    }

    /// Writes a 1024x1024 PNG for the Shortcuts "Open App / Add to Home Screen" shortcut icon.
    static func exportShortcutPNG(image: UIImage, zoom: CGFloat, offset: CGSize,
                                  directory: URL = FileManager.default.temporaryDirectory,
                                  fileName: String? = nil) throws -> URL {
        let side = IconGeometry.shortcutSide
        let rendered = IconGeometry.renderCrop(image: image,
                                               target: CGSize(width: side, height: side),
                                               zoom: zoom, offset: offset, opaque: true)
        guard let data = rendered.pngData() else { throw IconExportError.renderFailed }
        let url = directory.appendingPathComponent(fileName ?? "Nime-shortcut-\(UUID().uuidString.prefix(8)).png")
        do {
            try data.write(to: url, options: .atomic)
        } catch {
            throw IconExportError.writeFailed(error.localizedDescription)
        }
        return url
    }
}

struct IconEditorView: View {
    let onClose: () -> Void

    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.colorScheme) private var colorScheme

    @State private var mode: Mode = .nime
    @State private var selectedVariant: NimeIconVariant = IconService.currentVariant
    @State private var selectedImage: UIImage?
    @State private var zoom: CGFloat = 1
    @State private var baseZoom: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var baseOffset: CGSize = .zero
    @State private var viewportSize: CGSize = CGSize(width: 280, height: 280)
    @State private var showPhotoPicker = false
    @State private var exportItem: PasscodeExportItem?
    @State private var message: String?
    @State private var messageIsError = false
    @State private var busy = false

    private enum Mode: String, CaseIterable, Identifiable {
        case nime
        case shortcut
        var id: String { rawValue }
        var title: String {
            switch self {
            case .nime: return L("Иконка NIME", "NIME icon")
            case .shortcut: return L("Картинка для ярлыка", "Shortcut image")
            }
        }
    }

    private var accentColor: Color { themeManager.accentColor }

    var body: some View {
        TweakSheetScaffold(title: L("Иконки приложений", "App icons"),
                           subtitle: L("Значок NIME из сборки или PNG для ярлыка в «Командах»", "A NIME icon from the build or a PNG for a Shortcuts shortcut"),
                           info: TweakCatalog.iconsInfo,
                           identifier: "icons-editor",
                           onClose: onClose) {
            Text(L("Через публичный iOS можно менять только значок самого NIME и только на вариант из сборки. Для любого другого приложения NIME готовит квадратный PNG и ярлык через «Команды».", "Public iOS APIs only let NIME change its own icon to a variant from the build. For any other app NIME prepares a square PNG and a shortcut through Shortcuts."))
                .nimeFont(size: 12, weight: .medium, design: .rounded)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            modePicker

            if mode == .nime {
                nimeSection
            } else {
                shortcutSection
            }

            if let message {
                TweakStatusText(message: message, isError: messageIsError, identifier: "icons-status-message")
            }

            Text(L("Иконка приложения меняется только у NIME. Список установленных приложений NIME не запрашивает.", "Only the NIME app icon changes. NIME does not request the list of installed apps."))
                .nimeFont(size: 10, weight: .medium, design: .rounded)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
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
        .sheet(item: $exportItem) { item in
            PasscodeShareSheet(items: item.urls)
        }
    }

    private var modePicker: some View {
        Picker("", selection: $mode) {
            ForEach(Mode.allCases) { item in
                Text(item.title).tag(item)
            }
        }
        .pickerStyle(.segmented)
        .disabled(busy)
        .accessibilityIdentifier("icons-mode-picker")
    }

    private var nimeSection: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 12) {
                Text(L("ИКОНКА NIME", "NIME ICON"))
                    .nimeFont(size: 9, weight: .bold, design: .rounded)
                    .foregroundStyle(NIMEReadableTextColor.foreground(for: colorScheme))
                ForEach(NimeIconVariant.allCases) { variant in
                    Button {
                        selectedVariant = variant
                    } label: {
                        HStack(spacing: 12) {
                            iconPreview(variant)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(variant.title)
                                    .nimeFont(size: 13, weight: .semibold, design: .rounded)
                                    .foregroundStyle(.primary)
                                Text(variant.alternateName ?? "AppIcon")
                                    .nimeFont(size: 10, weight: .medium, design: .rounded)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                            if selectedVariant == variant {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(accentColor)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(busy)
                    .accessibilityIdentifier("icons-variant-\(variant.rawValue)")
                }
                if !IconService.supportsAlternateIcons {
                    TweakWarningBlock(text: L("На этом устройстве альтернативные иконки недоступны. Вернуть стандартную иконку всё равно можно.", "Alternate icons are unavailable on this device. You can still restore the standard icon."))
                }
                GlassButton(prominent: true) {
                    applyVariant(selectedVariant)
                } label: {
                    Text(busy ? L("Применяю…", "Applying…") : L("Применить иконку", "Apply icon"))
                        .nimeFont(size: 13, weight: .semibold, design: .rounded)
                        .frame(maxWidth: .infinity, minHeight: 46)
                }
                .disabled(busy)
                .accessibilityIdentifier("icons-apply-icon-button")
                GlassButton {
                    applyVariant(.standard)
                } label: {
                    Label(L("Вернуть стандартную", "Restore standard"), systemImage: "arrow.counterclockwise")
                        .nimeFont(size: 12, weight: .semibold, design: .rounded)
                        .frame(maxWidth: .infinity, minHeight: 42)
                }
                .disabled(busy)
                .accessibilityIdentifier("icons-reset-icon-button")
            }
        }
    }

    @ViewBuilder
    private func iconPreview(_ variant: NimeIconVariant) -> some View {
        let name = variant == .standard ? "AppIcon" : (variant.alternateName ?? "AppIcon")
        if let image = UIImage(named: name) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: 42, height: 42)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        } else {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(accentColor.opacity(variant == .violet ? 0.55 : 0.18))
                .frame(width: 42, height: 42)
                .overlay {
                    Image(systemName: "app.fill")
                        .foregroundStyle(accentColor)
                }
        }
    }

    private func applyVariant(_ variant: NimeIconVariant) {
        guard !busy else { return }
        guard IconService.supportsAlternateIcons else {
            message = L("Альтернативные иконки не поддерживаются на этом устройстве.", "Alternate icons are not supported on this device.")
            messageIsError = true
            return
        }
        busy = true
        message = nil
        UIApplication.shared.setAlternateIconName(variant.alternateName) { error in
            DispatchQueue.main.async {
                busy = false
                selectedVariant = IconService.currentVariant
                if let error {
                    message = L("Не удалось сменить иконку: \(error.localizedDescription)", "Could not change the icon: \(error.localizedDescription)")
                    messageIsError = true
                    TweakOperationLog.shared.append("Иконки: ошибка смены — \(error.localizedDescription)")
                } else {
                    message = variant == .standard
                        ? L("Стандартная иконка возвращена.", "The standard icon is back.")
                        : L("Иконка NIME изменена: \(variant.title).", "NIME icon changed: \(variant.title).")
                    messageIsError = false
                    TweakOperationLog.shared.append("Иконки: значок NIME — \(variant.title)")
                }
            }
        }
    }

    private var shortcutSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L("Выбери фото из галереи. Квадрат 1024×1024 сохраняется как PNG во временную папку и открывается в системном меню «Поделиться».", "Pick a photo from the gallery. A 1024×1024 square is saved as PNG to the temporary folder and opened in the system share sheet."))
                .nimeFont(size: 12, weight: .medium, design: .rounded)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            squarePreview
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
                .accessibilityIdentifier("icons-choose-photo-button")
                if selectedImage != nil {
                    GlassButton {
                        resetCrop()
                    } label: {
                        Label(L("Сброс", "Reset"), systemImage: "arrow.counterclockwise")
                            .nimeFont(size: 11, weight: .semibold, design: .rounded)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 8)
                    }
                    .accessibilityIdentifier("icons-reset-crop-button")
                }
            }

            GlassButton(prominent: true) {
                exportShortcut()
            } label: {
                Label(L("Сохранить PNG и открыть «Поделиться»", "Save PNG and open Share"), systemImage: "square.and.arrow.up")
                    .nimeFont(size: 12, weight: .semibold, design: .rounded)
                    .frame(maxWidth: .infinity, minHeight: 46)
            }
            .disabled(selectedImage == nil)
            .opacity(selectedImage == nil ? 0.55 : 1)
            .accessibilityIdentifier("icons-export-button")

            GlassCard(inset: 14, surface: .quiet) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(L("КАК СОБРАТЬ ЯРЛЫК", "HOW TO BUILD A SHORTCUT"))
                        .nimeFont(size: 9, weight: .bold, design: .rounded)
                        .foregroundStyle(NIMEReadableTextColor.foreground(for: colorScheme))
                    Text(L("1. Сохрани картинку в «Фото».\n2. В приложении «Команды» добавь действие «Открыть приложение» и выбери нужное приложение.\n3. В меню команды выбери «На экран Домой» и укажи сохранённую картинку.\nЭто отдельный ярлык: при удалении ярлыка само приложение и его данные не меняются.", "1. Save the image to Photos.\n2. In Shortcuts add the Open App action and pick the app.\n3. In the shortcut menu choose Add to Home Screen and pick the saved image.\nThis is a separate shortcut: removing the shortcut does not change the app or its data."))
                        .nimeFont(size: 11, weight: .medium, design: .rounded)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var squarePreview: some View {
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
                                    let newZoom = min(4, max(1, baseZoom * value))
                                    zoom = newZoom
                                    offset = IconGeometry.clampedOffset(offset, imageSize: normalized.size,
                                                                        target: geometry.size, zoom: newZoom)
                                }
                                .onEnded { _ in
                                    baseZoom = zoom
                                    baseOffset = offset
                                }
                        )
                        .onAppear { viewportSize = geometry.size }
                        .onChange(of: geometry.size) { newSize in
                            viewportSize = newSize
                            if let image = selectedImage {
                                offset = IconGeometry.clampedOffset(offset, imageSize: IconGeometry.normalized(image).size,
                                                                    target: newSize, zoom: zoom)
                                baseOffset = offset
                            }
                        }
                }
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "square.dashed.and.pattern.diagonal")
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.7))
                    Text(L("Квадрат 1024×1024", "Square 1024×1024"))
                        .nimeFont(size: 11, weight: .semibold, design: .rounded)
                        .foregroundStyle(.white.opacity(0.7))
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .frame(maxWidth: 320)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(.white.opacity(0.18), lineWidth: 0.8)
        }
        .accessibilityIdentifier("icons-square-preview")
    }

    private func resetCrop() {
        zoom = 1
        baseZoom = 1
        offset = .zero
        baseOffset = .zero
    }

    private func exportShortcut() {
        guard let image = selectedImage else { return }
        do {
            let url = try IconService.exportShortcutPNG(image: image, zoom: zoom, offset: offset)
            exportItem = PasscodeExportItem(urls: [url])
            message = L("PNG сохранён: \(url.lastPathComponent)", "PNG saved: \(url.lastPathComponent)")
            messageIsError = false
            TweakOperationLog.shared.append("Иконки: PNG для ярлыка готов (\(url.lastPathComponent))")
        } catch {
            message = error.localizedDescription
            messageIsError = true
            TweakOperationLog.shared.append("Иконки: ошибка PNG — \(error.localizedDescription)")
        }
    }
}
