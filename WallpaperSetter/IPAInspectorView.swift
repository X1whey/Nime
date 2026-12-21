import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct IPAInspectorView: View {
    let onClose: () -> Void
    @StateObject private var model = IPAInspectorModel()
    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.colorScheme) private var colorScheme

    @State private var showPicker = false
    @State private var showResult = false

    private var accentColor: Color { themeManager.accentColor }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(L("Инспектор IPA", "IPA Inspector"))
                            .nimeFont(size: 22, weight: .bold, design: .rounded)
                            .foregroundStyle(.primary)
                        Text(L("Только чтение: bundle, entitlements, подпись, плагины, размеры", "Read-only: bundle, entitlements, signing, plugins, sizes"))
                            .nimeFont(size: 12, weight: .medium, design: .rounded)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Button {
                        onClose()
                    } label: {
                        Image(systemName: "xmark")
                            .nimeFont(size: 11, weight: .bold)
                            .foregroundStyle(.primary)
                            .frame(width: 30, height: 30)
                            .background(Color.primary.opacity(0.08), in: Circle())
                    }
                    .accessibilityLabel(L("Закрыть", "Close"))
                    .accessibilityIdentifier("ipa-inspector-close-button")
                }

                if model.isBusy {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text(model.busyTitle)
                            .nimeFont(size: 12, weight: .medium, design: .rounded)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 20)
                } else if let result = model.result {
                    if showResult {
                        resultTab(result)
                    } else {
                        pickerTab
                    }
                } else {
                    pickerTab
                }

                if let err = model.errorMessage, !err.isEmpty {
                    Text(err)
                        .nimeFont(size: 12, weight: .medium, design: .rounded)
                        .foregroundStyle(Color(red: 1, green: 0.42, blue: 0.44))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("ipa-inspector-error")
                }
            }
            .padding(20)
            .frame(maxWidth: 720, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .nimeTransparentScrollSurface()
        .background(ThemeBackground(accent: accentColor).ignoresSafeArea())
        .accessibilityIdentifier("ipa-inspector-scroll-view")
        .sheet(isPresented: $showPicker) {
            DocumentPickerView { url in
                showPicker = false
                if let url { model.inspect(url: url) }
            }
        }
    }

    private var pickerTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            GlassButton(prominent: true) {
                showPicker = true
            } label: {
                Label(L("Выбрать .ipa / .tipa / .deb", "Pick .ipa / .tipa / .deb"), systemImage: "doc.badge.plus")
                    .nimeFont(size: 13, weight: .semibold, design: .rounded)
                    .frame(maxWidth: .infinity, minHeight: 46)
            }
            .accessibilityIdentifier("ipa-inspector-pick-button")

            if let url = model.selectedURL {
                Text(url.lastPathComponent)
                    .nimeFont(size: 11, weight: .medium, design: .rounded)
                    .foregroundStyle(.secondary)
            }

            if model.result != nil {
                GlassButton {
                    showResult = true
                } label: {
                    Label(L("Показать результат", "Show result"), systemImage: "doc.text.magnifyingglass")
                        .nimeFont(size: 12, weight: .semibold, design: .rounded)
                        .frame(maxWidth: .infinity, minHeight: 42)
                }
                .accessibilityIdentifier("ipa-inspector-show-result-button")
            }
        }
    }

    private func resultTab(_ r: IPAInspectorResult) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Button {
                    showResult = false
                } label: {
                    Image(systemName: "chevron.left")
                        .nimeFont(size: 13, weight: .bold)
                        .foregroundStyle(.primary)
                        .frame(width: 30, height: 30)
                        .background(Color.primary.opacity(0.08), in: Circle())
                }
                .accessibilityLabel(L("Назад", "Back"))
                .accessibilityIdentifier("ipa-inspector-back-button")
                Spacer()
                Text(L("Результат", "Result"))
                    .nimeFont(size: 14, weight: .bold, design: .rounded)
                    .foregroundStyle(.primary)
            }

            infoSection(title: L("Архив", "Archive"), rows: [
                (L("Файл", "File"), r.archiveName),
                (L("Тип", "Type"), r.archiveType),
                (L("Размер", "Size"), formatBytes(r.archiveSize)),
            ])

            infoSection(title: L("Приложение", "App"), rows: [
                (L("Bundle ID", "Bundle ID"), r.bundleID),
                (L("Имя", "Name"), r.displayName),
                (L("Версия", "Version"), r.version),
                (L("Билд", "Build"), r.build),
                (L("Мин. iOS", "Min iOS"), r.minOS),
                (L("Устройства", "Devices"), r.devices),
                (L("Исполняемый", "Executable"), r.executable),
            ])

            if !r.signingType.isEmpty || !r.teamID.isEmpty {
                infoSection(title: L("Подпись", "Signing"), rows: [
                    (L("Тип", "Type"), r.signingType),
                    (L("Team ID", "Team ID"), r.teamID),
                    (L("Профиль до", "Profile expires"), r.profileExpiry),
                ])
            }

            if !r.entitlements.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(L("ENTITLEMENTS / РАЗРЕШЕНИЯ", "ENTITLEMENTS / PERMISSIONS"))
                        .nimeFont(size: 10, weight: .bold, design: .rounded)
                        .foregroundStyle(.secondary)
                    ForEach(r.entitlements.sorted(by: { $0.key < $1.key }), id: \.key) { k, v in
                        HStack(alignment: .top, spacing: 8) {
                            Text(k).nimeFont(size: 11, weight: .semibold, design: .rounded).foregroundStyle(.primary)
                            Spacer()
                            Text(v).nimeFont(size: 10, weight: .medium, design: .rounded).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
                        }
                    }
                }
                .padding(12)
                .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }

            if !r.plugins.isEmpty {
                listSection(title: L("Плагины (AppExtensions)", "Plugins (AppExtensions)"), items: r.plugins)
            }
            if !r.frameworks.isEmpty {
                listSection(title: L("Фреймворки", "Frameworks"), items: r.frameworks)
            }
            if !r.dylibs.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(L("DYLIB", "DYLIB"))
                        .nimeFont(size: 10, weight: .bold, design: .rounded)
                        .foregroundStyle(.secondary)
                    ForEach(r.dylibs, id: \.self) { d in
                        Text(d).nimeFont(size: 11, weight: .medium, design: .monospaced).foregroundStyle(.primary)
                    }
                }
                .padding(12)
                .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }

            if !r.sizes.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(L("РАЗМЕРЫ", "SIZES"))
                        .nimeFont(size: 10, weight: .bold, design: .rounded)
                        .foregroundStyle(.secondary)
                    ForEach(r.sizes) { s in
                        HStack {
                            Text(s.name).nimeFont(size: 11, weight: .medium, design: .rounded).foregroundStyle(.primary)
                            Spacer()
                            Text(formatBytes(s.bytes)).nimeFont(size: 11, weight: .semibold, design: .monospaced).foregroundStyle(.secondary)
                        }
                    }
                    HStack {
                        Text(L("Распаковано", "Unpacked")).nimeFont(size: 11, weight: .bold, design: .rounded).foregroundStyle(.primary)
                        Spacer()
                        Text(formatBytes(r.totalUncompressed)).nimeFont(size: 11, weight: .bold, design: .monospaced).foregroundStyle(.primary)
                    }
                }
                .padding(12)
                .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }

            GlassButton {
                model.clear()
                showResult = false
            } label: {
                Label(L("Очистить", "Clear"), systemImage: "trash")
                    .nimeFont(size: 12, weight: .semibold, design: .rounded)
                    .frame(maxWidth: .infinity, minHeight: 42)
            }
            .accessibilityIdentifier("ipa-inspector-clear-button")
        }
    }

    private func infoSection(title: String, rows: [(String, String)]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title.uppercased())
                .nimeFont(size: 10, weight: .bold, design: .rounded)
                .foregroundStyle(.secondary)
            ForEach(rows, id: \.0) { (k, v) in
                if !v.isEmpty {
                    HStack(alignment: .top, spacing: 8) {
                        Text(k).nimeFont(size: 11, weight: .semibold, design: .rounded).foregroundStyle(.primary)
                        Spacer()
                        Text(v).nimeFont(size: 11, weight: .medium, design: .rounded).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
                    }
                }
            }
        }
        .padding(12)
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func listSection(title: String, items: [IPAPlugin]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title.uppercased())
                .nimeFont(size: 10, weight: .bold, design: .rounded)
                .foregroundStyle(.secondary)
            ForEach(items) { p in
                HStack(alignment: .top, spacing: 8) {
                    Text(p.name).nimeFont(size: 11, weight: .semibold, design: .rounded).foregroundStyle(.primary)
                    Spacer()
                    Text(p.bundleID).nimeFont(size: 10, weight: .medium, design: .monospaced).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
                }
            }
        }
        .padding(12)
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

struct DocumentPickerView: UIViewControllerRepresentable {
    var onPick: (URL?) -> Void
    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        var types: [UTType] = []
        for ext in ["ipa", "tipa", "deb"] { if let t = UTType(filenameExtension: ext) { types.append(t) } }
        types.append(.data)
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
        picker.delegate = context.coordinator
        picker.allowsMultipleSelection = false
        return picker
    }
    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }
    class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: (URL?) -> Void
        init(onPick: @escaping (URL?) -> Void) { self.onPick = onPick }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            onPick(urls.first)
        }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            onPick(nil)
        }
    }
}
