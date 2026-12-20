import SwiftUI
import UIKit
import UniformTypeIdentifiers
import CoreText

enum FontPickerSelection {
    case selected(URL)
    case failed(Error)
    case cancelled
}

/// Document picker limited to font files. Copies the file so the user's original stays untouched.
struct FontPicker: UIViewControllerRepresentable {
    let onFinish: (FontPickerSelection) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onFinish: onFinish)
    }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [UTType.font], asCopy: true)
        picker.delegate = context.coordinator
        picker.allowsMultipleSelection = false
        return picker
    }

    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        private let onFinish: (FontPickerSelection) -> Void

        init(onFinish: @escaping (FontPickerSelection) -> Void) {
            self.onFinish = onFinish
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            guard let url = urls.first else {
                onFinish(.failed(CocoaError(.fileReadUnknown)))
                return
            }
            onFinish(.selected(url))
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            onFinish(.cancelled)
        }
    }
}

enum FontInstallError: LocalizedError {
    case invalidExtension(String)
    case fileTooLarge(Int)
    case invalidFont
    case duplicate(String)
    case readFailed(String)
    case copyFailed(String)
    case registerFailed(String)
    case unregisterFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidExtension(let ext):
            return L("Поддерживаются только TTF и OTF. Расширение «\(ext)» не подходит.", "Only TTF and OTF are supported. The extension \(ext) is not valid.")
        case .fileTooLarge(let limitMB):
            return L("Файл больше \(limitMB) МБ и был отклонён до чтения.", "The file is larger than \(limitMB) MB and was rejected before reading.")
        case .invalidFont:
            return L("Core Text не нашёл ни одного начертания в этом файле.", "Core Text found no font faces in this file.")
        case .duplicate(let name):
            return L("Начертание «\(name)» уже установлено или зарегистрировано.", "The face \(name) is already installed or registered.")
        case .readFailed(let detail):
            return L("Не удалось прочитать файл шрифта: \(detail)", "Could not read the font file: \(detail)")
        case .copyFailed(let detail):
            return L("Не удалось скопировать шрифт: \(detail)", "Could not copy the font: \(detail)")
        case .registerFailed(let detail):
            return L("Core Text не смог зарегистрировать шрифт: \(detail)", "Core Text could not register the font: \(detail)")
        case .unregisterFailed(let detail):
            return L("Не удалось снять регистрацию шрифта, файл не удалён: \(detail)", "Could not unregister the font; the file was not removed: \(detail)")
        }
    }
}

struct InstalledFont: Codable, Equatable, Identifiable {
    let id: String
    let fileName: String
    let postScriptNames: [String]
    let addedAt: Date
}

/// Registers fonts in the NIME process through Core Text. Other apps and the system font are not changed.
final class FontInstallerService {
    static let shared = FontInstallerService()
    static let activeFontKey = "nime.font.active"
    static let defaultMaxFileSize = 20 * 1024 * 1024

    let rootURL: URL
    let maxFileSize: Int
    private let fileManager: FileManager
    private let defaults: UserDefaults

    init(rootURL: URL? = nil, fileManager: FileManager = .default,
         defaults: UserDefaults = .standard, maxFileSize: Int = FontInstallerService.defaultMaxFileSize) {
        self.fileManager = fileManager
        self.defaults = defaults
        self.maxFileSize = maxFileSize
        if let rootURL {
            self.rootURL = rootURL
        } else {
            self.rootURL = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("NimeFonts", isDirectory: true)
        }
    }

    var filesDirectory: URL { rootURL.appendingPathComponent("Files", isDirectory: true) }
    var catalogURL: URL { rootURL.appendingPathComponent("catalog.json") }

    static func isValidFontExtension(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        return ext == "ttf" || ext == "otf"
    }

    func loadCatalog() -> [InstalledFont] {
        guard let data = try? Data(contentsOf: catalogURL),
              let list = try? JSONDecoder().decode([InstalledFont].self, from: data) else {
            return []
        }
        return list
    }

    private func saveCatalog(_ list: [InstalledFont]) throws {
        try fileManager.createDirectory(at: rootURL, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(list)
        try data.write(to: catalogURL, options: .atomic)
    }

    static func postScriptNames(from url: URL) -> [String] {
        guard let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor],
              !descriptors.isEmpty else {
            return []
        }
        var names: [String] = []
        for descriptor in descriptors {
            let font = CTFontCreateWithFontDescriptor(descriptor, 12, nil)
            let name = CTFontCopyPostScriptName(font) as String
            if !name.isEmpty, !names.contains(name) {
                names.append(name)
            }
        }
        return names
    }

    func activeFontID() -> String? {
        defaults.string(forKey: Self.activeFontKey)
    }

    func setActiveFont(_ id: String?) {
        if let id {
            defaults.set(id, forKey: Self.activeFontKey)
        } else {
            defaults.removeObject(forKey: Self.activeFontKey)
        }
    }

    func activeFont(in catalog: [InstalledFont]? = nil) -> (font: InstalledFont, face: String)? {
        let list = catalog ?? loadCatalog()
        guard let id = activeFontID(), let font = list.first(where: { $0.id == id }),
              let face = font.postScriptNames.first else { return nil }
        return (font, face)
    }

    /// Copies the font under a UUID, validates faces, registers it in the process and records it.
    func install(from sourceURL: URL) throws -> InstalledFont {
        guard Self.isValidFontExtension(sourceURL) else {
            throw FontInstallError.invalidExtension(sourceURL.pathExtension)
        }
        let size: Int
        do {
            let values = try sourceURL.resourceValues(forKeys: [.fileSizeKey])
            size = values.fileSize ?? 0
        } catch {
            throw FontInstallError.readFailed(error.localizedDescription)
        }
        guard size <= maxFileSize else {
            throw FontInstallError.fileTooLarge(maxFileSize / (1024 * 1024))
        }
        let data: Data
        do {
            data = try Data(contentsOf: sourceURL)
        } catch {
            throw FontInstallError.readFailed(error.localizedDescription)
        }
        guard data.count <= maxFileSize else {
            throw FontInstallError.fileTooLarge(maxFileSize / (1024 * 1024))
        }

        let id = UUID().uuidString
        let ext = sourceURL.pathExtension.lowercased()
        let fileName = "\(id).\(ext)"
        try fileManager.createDirectory(at: filesDirectory, withIntermediateDirectories: true)
        let destination = filesDirectory.appendingPathComponent(fileName)
        do {
            try data.write(to: destination, options: .atomic)
        } catch {
            throw FontInstallError.copyFailed(error.localizedDescription)
        }

        let names = Self.postScriptNames(from: destination)
        guard !names.isEmpty else {
            try? fileManager.removeItem(at: destination)
            throw FontInstallError.invalidFont
        }
        let existingNames = Set(loadCatalog().flatMap(\.postScriptNames))
        if let duplicate = names.first(where: { existingNames.contains($0) }) {
            try? fileManager.removeItem(at: destination)
            throw FontInstallError.duplicate(duplicate)
        }

        var cfError: Unmanaged<CFError>?
        let registered = CTFontManagerRegisterFontsForURL(destination as CFURL, .process, &cfError)
        guard registered else {
            try? fileManager.removeItem(at: destination)
            let detail = cfError.map { (($0.takeRetainedValue()) as Error).localizedDescription } ?? "unknown error"
            throw FontInstallError.registerFailed(detail)
        }

        let record = InstalledFont(id: id, fileName: fileName, postScriptNames: names, addedAt: Date())
        var catalog = loadCatalog()
        catalog.append(record)
        do {
            try saveCatalog(catalog)
        } catch {
            CTFontManagerUnregisterFontsForURL(destination as CFURL, .process, nil)
            try? fileManager.removeItem(at: destination)
            throw FontInstallError.copyFailed(error.localizedDescription)
        }
        return record
    }

    /// Registers saved fonts again at launch. Missing files fall back to the system font.
    @discardableResult
    func restoreAtLaunch() -> [InstalledFont] {
        var catalog = loadCatalog()
        var kept: [InstalledFont] = []
        for record in catalog {
            let url = filesDirectory.appendingPathComponent(record.fileName)
            guard fileManager.fileExists(atPath: url.path) else { continue }
            var cfError: Unmanaged<CFError>?
            if CTFontManagerRegisterFontsForURL(url as CFURL, .process, &cfError) {
                kept.append(record)
            } else {
                let already = cfError.map { (($0.takeRetainedValue() as Error) as NSError).code == 105 } ?? false
                if already { kept.append(record) }
            }
        }
        if kept != catalog {
            if let activeID = activeFontID(), !kept.contains(where: { $0.id == activeID }) {
                setActiveFont(nil)
            }
            do {
                try saveCatalog(kept)
                catalog = kept
            } catch {
                TweakOperationLog.shared.append("Шрифты: не удалось обновить каталог — \(error.localizedDescription)")
            }
        }
        if activeFontID() != nil, activeFont(in: catalog) == nil {
            setActiveFont(nil)
        }
        return catalog
    }

    /// Unregisters the font first. On unregister failure the copy and catalog record stay untouched.
    func remove(_ font: InstalledFont) throws {
        let url = filesDirectory.appendingPathComponent(font.fileName)
        if fileManager.fileExists(atPath: url.path) {
            var cfError: Unmanaged<CFError>?
            let unregistered = CTFontManagerUnregisterFontsForURL(url as CFURL, .process, &cfError)
            let already = cfError.map { (($0.takeRetainedValue() as Error) as NSError).code == 105 } ?? false
            guard unregistered || already else {
                let detail = cfError.map { (($0.takeRetainedValue()) as Error).localizedDescription } ?? "unknown error"
                throw FontInstallError.unregisterFailed(detail)
            }
        }
        if fileManager.fileExists(atPath: url.path) {
            do {
                try fileManager.removeItem(at: url)
            } catch {
                throw FontInstallError.unregisterFailed(error.localizedDescription)
            }
        }
        var catalog = loadCatalog()
        catalog.removeAll { $0.id == font.id }
        try saveCatalog(catalog)
        if activeFontID() == font.id {
            setActiveFont(nil)
        }
    }
}

final class FontsViewModel: ObservableObject {
    @Published var fonts: [InstalledFont] = []
    @Published var activeID: String?
    @Published var message: String?
    @Published var messageIsError = false
    @Published var busy = false
    @Published var pendingDelete: InstalledFont?

    private let service = FontInstallerService.shared

    var activeFont: (font: InstalledFont, face: String)? {
        guard let activeID, let font = fonts.first(where: { $0.id == activeID }),
              let face = font.postScriptNames.first else { return nil }
        return (font, face)
    }

    init() {
        refresh()
    }

    func refresh() {
        fonts = service.restoreAtLaunch()
        activeID = service.activeFontID()
    }

    func importFont(from url: URL) {
        guard !busy else { return }
        busy = true
        message = nil
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try self.service.install(from: url) }
            DispatchQueue.main.async {
                self.busy = false
                switch result {
                case .success(let font):
                    self.refresh()
                    self.message = L("Шрифт установлен в NIME: \(font.postScriptNames.joined(separator: ", ")).", "Font installed in NIME: \(font.postScriptNames.joined(separator: ", ")).")
                    self.messageIsError = false
                    TweakOperationLog.shared.append("Шрифты: импорт \(font.fileName)")
                case .failure(let error):
                    self.message = error.localizedDescription
                    self.messageIsError = true
                    TweakOperationLog.shared.append("Шрифты: ошибка импорта — \(error.localizedDescription)")
                }
            }
        }
    }

    func select(_ font: InstalledFont) {
        service.setActiveFont(font.id)
        activeID = font.id
        message = L("Выбран шрифт: \(font.postScriptNames.first ?? font.id).", "Font selected: \(font.postScriptNames.first ?? font.id).")
        messageIsError = false
    }

    func useSystemFont() {
        service.setActiveFont(nil)
        activeID = nil
        message = L("Возвращён системный шрифт.", "System font restored.")
        messageIsError = false
    }

    func remove(_ font: InstalledFont) {
        guard !busy else { return }
        busy = true
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try self.service.remove(font) }
            DispatchQueue.main.async {
                self.busy = false
                switch result {
                case .success:
                    self.refresh()
                    self.message = L("Шрифт удалён. Файл пользователя в «Файлах» не тронут.", "Font removed. The user's file in Files is untouched.")
                    self.messageIsError = false
                    TweakOperationLog.shared.append("Шрифты: удалён \(font.fileName)")
                case .failure(let error):
                    self.message = error.localizedDescription
                    self.messageIsError = true
                    TweakOperationLog.shared.append("Шрифты: ошибка удаления — \(error.localizedDescription)")
                }
            }
        }
    }
}

struct FontsView: View {
    let onClose: () -> Void

    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var model = FontsViewModel()
    @State private var showPicker = false
    @State private var deleteCandidate: InstalledFont?

    private var accentColor: Color { themeManager.accentColor }
    private var readableAccentText: Color { NIMEReadableTextColor.foreground(for: colorScheme) }

    var body: some View {
        TweakSheetScaffold(title: L("Шрифты", "Fonts"),
                           subtitle: L("Экспериментально: TTF/OTF только внутри NIME", "Experimental: TTF/OTF inside NIME only"),
                           info: TweakCatalog.fontsInfo,
                           identifier: "fonts-editor",
                           onClose: onClose) {
            Text(L("Простая запись файла не устанавливает системный шрифт. NIME регистрирует шрифт в своём процессе через Core Text. Другие приложения и системный шрифт не меняются.", "Writing a file does not install a system font. NIME registers the font in its own process through Core Text. Other apps and the system font are not changed."))
                .nimeFont(size: 12, weight: .medium, design: .rounded)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            previewCard

            HStack(spacing: 10) {
                GlassButton(prominent: true) {
                    showPicker = true
                } label: {
                    HStack(spacing: 8) {
                        if model.busy { ProgressView().tint(.white) }
                        else { Image(systemName: "textformat") }
                        Text(model.busy ? L("Импортирую…", "Importing…") : L("Импортировать шрифт", "Import font"))
                            .nimeFont(size: 12, weight: .semibold, design: .rounded)
                    }
                    .frame(maxWidth: .infinity, minHeight: 46)
                }
                .disabled(model.busy)
                .accessibilityIdentifier("fonts-import-button")

                if model.activeID != nil {
                    GlassButton {
                        model.useSystemFont()
                    } label: {
                        Text(L("Системный", "System"))
                            .nimeFont(size: 12, weight: .semibold, design: .rounded)
                            .padding(.horizontal, 4)
                            .frame(minHeight: 46)
                    }
                    .accessibilityIdentifier("fonts-system-button")
                }
            }

            GlassCard {
                VStack(alignment: .leading, spacing: 8) {
                    Text(L("УСТАНОВЛЕННЫЕ В NIME", "INSTALLED IN NIME"))
                        .nimeFont(size: 9, weight: .bold, design: .rounded)
                        .foregroundStyle(readableAccentText)
                    if model.fonts.isEmpty {
                        Text(L("Пока нет шрифтов. Поддерживаются TTF и OTF до 20 МБ.", "No fonts yet. TTF and OTF up to 20 MB are supported."))
                            .nimeFont(size: 11, weight: .medium, design: .rounded)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(model.fonts) { font in
                            fontRow(font)
                            if font != model.fonts.last {
                                Rectangle().fill(Color.secondary.opacity(0.16)).frame(height: 1)
                            }
                        }
                    }
                }
            }

            if let message = model.message {
                TweakStatusText(message: message, isError: model.messageIsError, identifier: "fonts-status-message")
            }

            Text(L("Проверка: файл читается только с расширением ttf или otf. Имя файла не считается идентификатором: используются PostScript-имена начертаний. Исходный документ пользователя сохраняется. Файл пропал — NIME возвращается к системному шрифту.", "Checks: only .ttf or .otf files are read. File names are not identifiers: PostScript face names are used. The user's original document is kept. If the file disappears, NIME falls back to the system font."))
                .nimeFont(size: 10, weight: .medium, design: .rounded)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .sheet(isPresented: $showPicker) {
            FontPicker { selection in
                showPicker = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    switch selection {
                    case .selected(let url):
                        model.importFont(from: url)
                    case .failed(let error):
                        model.message = L("Не удалось открыть файл: \(error.localizedDescription)", "Could not open the file: \(error.localizedDescription)")
                        model.messageIsError = true
                    case .cancelled:
                        break
                    }
                }
            }
            .ignoresSafeArea()
        }
        .confirmationDialog(L("Удалить шрифт из NIME?", "Remove font from NIME?"),
                            isPresented: Binding(get: { deleteCandidate != nil }, set: { if !$0 { deleteCandidate = nil } }),
                            titleVisibility: .visible) {
            Button(L("Удалить", "Remove"), role: .destructive) {
                if let font = deleteCandidate {
                    model.remove(font)
                }
                deleteCandidate = nil
            }
            Button(L("Отмена", "Cancel"), role: .cancel) { deleteCandidate = nil }
        } message: {
            if let font = deleteCandidate {
                Text(L("Будут сняты начертания: \(font.postScriptNames.joined(separator: ", ")). Исходный файл пользователя не удаляется.", "These faces will be unregistered: \(font.postScriptNames.joined(separator: ", ")). The user's original file is not removed."))
            }
        }
        .onAppear { model.refresh() }
    }

    private var previewCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 8) {
                Text(L("ПРЕДПРОСМОТР", "PREVIEW"))
                    .nimeFont(size: 9, weight: .bold, design: .rounded)
                    .foregroundStyle(readableAccentText)
                if let active = model.activeFont {
                    Text(L("Активное начертание: \(active.face)", "Active face: \(active.face)"))
                        .nimeFont(size: 10, weight: .semibold, design: .rounded)
                        .foregroundStyle(.secondary)
                    previewText(fontName: active.face)
                } else {
                    Text(L("Системный шрифт", "System font"))
                        .nimeFont(size: 10, weight: .semibold, design: .rounded)
                        .foregroundStyle(.secondary)
                    previewText(fontName: nil)
                }
            }
        }
        .accessibilityIdentifier("fonts-preview-card")
    }

    private func previewText(fontName: String?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Кириллица: Съешь же ещё этих мягких булок")
                .font(previewFont(fontName, size: 15))
            Text("Latin: The quick brown fox jumps over the lazy dog")
                .font(previewFont(fontName, size: 15))
            Text("0123456789 №%₽")
                .font(previewFont(fontName, size: 15))
        }
        .foregroundStyle(.primary)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityIdentifier("fonts-preview-text")
    }

    private func previewFont(_ name: String?, size: CGFloat) -> Font {
        if let name {
            return Font.custom(name, size: size, relativeTo: .body)
        }
        return Font.system(size: size, design: .rounded)
    }

    private func fontRow(_ font: InstalledFont) -> some View {
        let isActive = model.activeID == font.id
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(font.postScriptNames.first ?? font.fileName)
                        .nimeFont(size: 13, weight: .semibold, design: .rounded)
                        .foregroundStyle(.primary)
                    if font.postScriptNames.count > 1 {
                        Text(L("Начертания: \(font.postScriptNames.joined(separator: ", "))", "Faces: \(font.postScriptNames.joined(separator: ", "))"))
                            .nimeFont(size: 9, weight: .medium, design: .rounded)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
                if isActive {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(accentColor)
                }
            }
            HStack(spacing: 8) {
                TweakCapsuleButton(title: isActive ? L("Выбран", "Selected") : L("Выбрать", "Select")) {
                    model.select(font)
                }
                .accessibilityIdentifier("fonts-select-\(font.id)")
                TweakCapsuleButton(title: L("Удалить", "Remove"), destructive: true) {
                    deleteCandidate = font
                }
                .accessibilityIdentifier("fonts-delete-\(font.id)")
            }
        }
        .padding(.vertical, 8)
    }
}
