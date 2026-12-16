import SwiftUI

final class StatusBarTweaksModel: ObservableObject {
    @Published var settings = StatusBarSettings()
    @Published var busy = false
    @Published var busyTitle = ""
    @Published var message: String?
    @Published var messageIsError = false
    @Published var hasLoaded = false

    let store: StatusBarStore
    let iosMajor: Int

    init(store: StatusBarStore = StatusBarStore()) {
        self.store = store
        self.iosMajor = store.iosMajor
        self.settings = store.loadSettings()
    }

    var hasChanges: Bool {
        !settings.isEmpty || store.hasBackup()
    }

    func isSupported(_ feature: StatusBarFeature) -> Bool {
        StatusBarAvailability.isSupported(feature, iosMajor: iosMajor)
    }

    func unsupportedReason(_ feature: StatusBarFeature) -> String {
        StatusBarAvailability.unsupportedReason(feature, iosMajor: iosMajor)
    }

    func load() {
        settings = store.loadSettings()
        hasLoaded = true
    }

    func update(_ transform: (inout StatusBarSettings) -> Void) {
        guard !busy else { return }
        var desired = settings
        transform(&desired)
        commit(desired)
    }

    func applyCarrier(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        update { $0.carrier = trimmed.isEmpty ? nil : String(trimmed.prefix(64)) }
    }

    func revertCarrier() {
        update { $0.carrier = nil }
    }

    func applyNetworkType(_ value: Int) {
        update { $0.networkType = value }
    }

    func revertNetworkType() {
        update { $0.networkType = nil }
    }

    func revertAll() {
        guard !busy else { return }
        busy = true
        busyTitle = "Возвращаю оригинал…"
        message = nil
        let store = self.store
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try store.revertAll() }
            DispatchQueue.main.async {
                self.busy = false
                switch result {
                case .success(let restored):
                    self.settings = StatusBarSettings()
                    if restored > 0 {
                        self.message = "Оригинал статус-бара возвращён и проверен чтением. Нажми «Перезапустить рабочий стол» в разделе «Твики», чтобы изменения применились."
                    } else {
                        self.message = "Сохранённых изменений статус-бара не было."
                    }
                    self.messageIsError = false
                    TweakOperationLog.shared.append("Статус-бар: возвращён оригинал (файлов \(restored))")
                case .failure(let error):
                    self.message = error.localizedDescription
                    self.messageIsError = true
                    TweakOperationLog.shared.append("Статус-бар: ошибка возврата — \(error.localizedDescription)")
                }
            }
        }
    }

    private func commit(_ desired: StatusBarSettings) {
        guard !busy else { return }
        busy = true
        busyTitle = desired.isEmpty ? "Возвращаю пункт…" : "Записываю статус-бар…"
        message = nil
        let store = self.store
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try store.apply(desired) }
            DispatchQueue.main.async {
                self.busy = false
                switch result {
                case .success(let report):
                    self.settings = report.settings
                    if report.settings.isEmpty {
                        self.message = "Пункт возвращён к исходному значению."
                    } else {
                        self.message = "Сохранено и проверено чтением (\(report.writtenBytes) байт). Изменения применит перезагрузка SpringBoard (respring). Кнопка «Перезапустить рабочий стол» есть в разделе «Твики»."
                    }
                    self.messageIsError = false
                    TweakOperationLog.shared.append("Статус-бар: сохранено пунктов — \(report.settings.activeFeatureCount)")
                case .failure(let error):
                    self.message = error.localizedDescription
                    self.messageIsError = true
                    TweakOperationLog.shared.append("Статус-бар: ошибка записи — \(error.localizedDescription)")
                }
            }
        }
    }
}

struct StatusBarSectionView: View {
    @ObservedObject var model: StatusBarTweaksModel
    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.colorScheme) private var colorScheme
    @State private var carrierDraft = ""
    @State private var showRevertAllConfirmation = false

    private var accentColor: Color { themeManager.accentColor }
    private var readableAccentText: Color { NIMEReadableTextColor.foreground(for: colorScheme) }

    var body: some View {
        GlassCard(surface: .featured) {
            VStack(alignment: .leading, spacing: 0) {
                TweakSectionHeader(title: L("Статус-бар","Status Bar"), symbol: "antenna.radiowaves.left.and.right",
                                   info: TweakCatalog.statusBarInfo)
                divider
                hintBlock
                if model.hasChanges || model.busy {
                    actionRow
                }
                if let message = model.message, !message.isEmpty {
                    Text(message)
                        .nimeFont(size: 11, weight: .medium, design: .rounded)
                        .foregroundStyle(model.messageIsError ? Color(red: 1, green: 0.42, blue: 0.44) : .secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.vertical, 8)
                        .accessibilityIdentifier("statusbar-status-message")
                }
                carrierRow
                divider
                networkTypeRow
                divider
                toggleRow(.numericSignal, title: L("Уровень сигнала цифрами","Signal strength as a number"),
                          subtitle: L("Сырое числовое значение сотового сигнала вместо шкалы","Raw cellular signal value instead of bars"),
                          symbol: "cellularbars", isOn: binding(\.numericSignal))
                divider
                unsupportedRow(.wifiSpeed, title: L("Скорость Wi-Fi в реальном времени","Live Wi-Fi speed"),
                               subtitle: L("Текущая скорость Wi-Fi в статус-баре","Current Wi-Fi speed in the status bar"),
                               symbol: "wifi.slash")
                divider
                toggleRow(.hideWiFi, title: L("Скрыть значок Wi-Fi","Hide Wi-Fi icon"),
                          subtitle: L("Значок Wi-Fi скрыт, сеть продолжает работать","Wi-Fi icon hidden, network keeps working"),
                          symbol: "wifi", isOn: binding(\.hideWiFi))
                divider
                unsupportedRow(.batteryPercent, title: L("Процент заряда рядом с батареей","Battery percentage"),
                               subtitle: L("Живой процент заряда рядом со значком батареи","Live battery percentage next to the battery icon"),
                               symbol: "battery.100")
                divider
                unsupportedRow(.clockSeconds, title: L("Секунды в часах","Clock seconds"),
                               subtitle: L("Секунды в часах статус-бара","Seconds in the status bar clock"),
                               symbol: "clock")
                divider
                toggleRow(.hideBattery, title: L("Скрыть значок батареи","Hide battery icon"),
                          subtitle: L("Значок батареи скрыт, заряд не меняется","Battery icon hidden, charge works as usual"),
                          symbol: "battery.75", isOn: binding(\.hideBattery))
                divider
                toggleRow(.hideBluetooth, title: L("Скрыть значок Bluetooth","Hide Bluetooth icon"),
                          subtitle: L("Значок Bluetooth скрыт, Bluetooth продолжает работать","Bluetooth icon hidden, Bluetooth keeps working"),
                          symbol: "bolt.horizontal.circle", isOn: binding(\.hideBluetooth))
                divider
                toggleRow(.hideSignal, title: L("Скрыть индикатор сигнала","Hide signal indicator"),
                          subtitle: L("Шкала сотового сигнала скрыта, связь работает","Cellular bars hidden, connection keeps working"),
                          symbol: "cellularbars", isOn: binding(\.hideSignal))
                divider
                toggleRow(.hideFocus, title: L("Скрыть значок оповещений (Focus)","Hide Focus icon"),
                          subtitle: L("Значок режима фокусировки / «Не беспокоить»","Focus / Do Not Disturb icon"),
                          symbol: "bell.slash", isOn: binding(\.hideFocus))
            }
        }
        .accessibilityIdentifier("tweak-section-statusbar")
        .confirmationDialog(L("Вернуть оригинал статус-бара?","Restore original status bar?"), isPresented: $showRevertAllConfirmation, titleVisibility: .visible) {
            Button(L("Вернуть всё","Restore all"), role: .destructive) {
                model.revertAll()
            }
            Button(L("Отмена","Cancel"), role: .cancel) { }
        } message: {
            Text(L("NIME запишет сохранённый оригинал файла переопределений обратно (или удалит файл, если его не было) и проверит запись.","NIME writes the saved original overrides file back (or removes it if it did not exist) and verifies the write."))
        }
        .onAppear {
            model.load()
            carrierDraft = model.settings.carrier ?? ""
        }
        .onChange(of: model.settings.carrier) { newValue in
            if !model.busy { carrierDraft = newValue ?? "" }
        }
    }

    private var hintBlock: some View {
        Text(L("После изменения нужен respring — перезагрузка SpringBoard. Кнопка «Перезапустить рабочий стол» находится в разделе «Твики» выше.","A respring is required after changes. The Restart Home Screen button is in Tweaks above."))
            .nimeFont(size: 10, weight: .medium, design: .rounded)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 8)
            .accessibilityIdentifier("statusbar-respring-hint")
    }

    private var actionRow: some View {
        HStack(spacing: 10) {
            if model.busy {
                ProgressView().tint(accentColor)
                Text(model.busyTitle)
                    .nimeFont(size: 11, weight: .semibold, design: .rounded)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if model.hasChanges && !model.busy {
                smallButton(L("Вернуть всё","Restore all"), destructive: true) {
                    showRevertAllConfirmation = true
                }
                .accessibilityIdentifier("statusbar-revert-all-button")
            }
        }
        .padding(.bottom, 8)
    }

    private var carrierRow: some View {
        let feature = StatusBarFeature.carrier
        let info = TweakCatalog.statusBarFeatureInfo(feature, iosMajor: model.iosMajor)
        let supported = model.isSupported(feature)
        let activeCarrier = (model.settings.carrier ?? "").isEmpty ? nil : model.settings.carrier
        return VStack(alignment: .leading, spacing: 0) {
            TweakItemRow(title: L("Своё имя оператора","Custom carrier name"),
                         subtitle: supported
                            ? (activeCarrier.map { "Сейчас: \($0)" } ?? L("Текст вместо названия оператора в статус-баре","Text instead of the carrier name in the status bar"))
                            : "не поддерживается на этой iOS · \(model.unsupportedReason(feature))",
                         symbol: "antenna.radiowaves.left.and.right", info: info, dimmed: !supported) {
                if activeCarrier != nil {
                    activePill(L("включено","enabled"))
                } else if !supported {
                    unsupportedPill
                }
            }
            if supported {
                HStack(spacing: 8) {
                    TextField(L("Например, NIME","For example, NIME"), text: $carrierDraft)
                        .nimeFont(size: 12, weight: .medium, design: .rounded)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(.horizontal, 10)
                        .frame(minHeight: 38)
                        .background(Color.secondary.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .disabled(model.busy)
                        .accessibilityIdentifier("statusbar-carrier-field")
                    smallButton(L("Применить","Apply")) {
                        model.applyCarrier(carrierDraft)
                    }
                    .disabled(model.busy || carrierDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("statusbar-carrier-apply-button")
                    if activeCarrier != nil {
                        smallButton(L("Вернуть","Restore"), destructive: true) {
                            carrierDraft = ""
                            model.revertCarrier()
                        }
                        .disabled(model.busy)
                        .accessibilityIdentifier("statusbar-carrier-revert-button")
                    }
                }
                .padding(.leading, 36)
                .padding(.bottom, 10)
            }
        }
    }

    private var networkTypeRow: some View {
        let feature = StatusBarFeature.networkType
        let info = TweakCatalog.statusBarFeatureInfo(feature, iosMajor: model.iosMajor)
        let supported = model.isSupported(feature)
        let current = model.settings.networkType.flatMap { StatusBarNetworkType(rawValue: $0) }
        return TweakItemRow(title: L("Тип сети (4G / LTE / 5G)","Network type (4G / LTE / 5G)"),
                            subtitle: supported
                                ? L("Подпись типа сети в статус-баре. Скорость интернета не меняется.","Network type label in the status bar. Internet speed is unchanged.")
                                : "не поддерживается на этой iOS · \(model.unsupportedReason(feature))",
                            symbol: "network", info: info, dimmed: !supported) {
            if supported {
                HStack(spacing: 6) {
                    if current != nil {
                        smallButton(L("Вернуть","Restore"), destructive: true) {
                            model.revertNetworkType()
                        }
                        .disabled(model.busy)
                        .accessibilityIdentifier("statusbar-network-revert-button")
                    }
                    Menu {
                        ForEach(StatusBarNetworkType.allCases) { type in
                            Button(type.title) {
                                model.applyNetworkType(type.rawValue)
                            }
                        }
                        if current != nil {
                            Button(L("Вернуть по умолчанию","Reset to default"), role: .destructive) {
                                model.revertNetworkType()
                            }
                        }
                    } label: {
                        Text(current?.title ?? L("Выбрать","Choose"))
                            .nimeFont(size: 10, weight: .bold, design: .rounded)
                            .foregroundStyle(readableAccentText)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6)
                            .background(accentColor.opacity(0.14), in: Capsule())
                    }
                    .disabled(model.busy)
                    .accessibilityIdentifier("statusbar-network-menu")
                }
            } else {
                unsupportedPill
            }
        }
    }

    private func toggleRow(_ feature: StatusBarFeature, title: String, subtitle: String,
                           symbol: String, isOn: Binding<Bool>) -> some View {
        let info = TweakCatalog.statusBarFeatureInfo(feature, iosMajor: model.iosMajor)
        let supported = model.isSupported(feature)
        return TweakItemRow(title: title,
                            subtitle: supported ? subtitle : "не поддерживается на этой iOS · \(model.unsupportedReason(feature))",
                            symbol: symbol, info: info, dimmed: !supported) {
            if supported {
                Toggle("", isOn: isOn)
                    .labelsHidden()
                    .tint(accentColor)
                    .disabled(model.busy)
                    .accessibilityIdentifier("statusbar-toggle-\(feature.rawValue)")
            } else {
                unsupportedPill
            }
        }
    }

    private func unsupportedRow(_ feature: StatusBarFeature, title: String, subtitle: String,
                                symbol: String) -> some View {
        let info = TweakCatalog.statusBarFeatureInfo(feature, iosMajor: model.iosMajor)
        return TweakItemRow(title: title,
                            subtitle: "не поддерживается на этой iOS · \(model.unsupportedReason(feature))",
                            symbol: symbol, info: info, dimmed: true) {
            unsupportedPill
        }
    }

    private func binding(_ keyPath: WritableKeyPath<StatusBarSettings, Bool>) -> Binding<Bool> {
        Binding(
            get: { model.settings[keyPath: keyPath] },
            set: { newValue in
                model.update { $0[keyPath: keyPath] = newValue }
            }
        )
    }

    private var unsupportedPill: some View {
        Text(L("не поддерживается на этой iOS","not supported on this iOS"))
            .nimeFont(size: 8, weight: .bold, design: .rounded)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.trailing)
            .frame(maxWidth: 82)
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .accessibilityLabel(L("Не поддерживается на этой iOS","Not supported on this iOS"))
    }

    private func activePill(_ text: String) -> some View {
        Text(text.uppercased())
            .nimeFont(size: 8, weight: .bold, design: .rounded)
            .foregroundStyle(readableAccentText)
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .background(accentColor.opacity(0.14), in: Capsule())
    }

    private func smallButton(_ title: String, destructive: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .nimeFont(size: 10, weight: .bold, design: .rounded)
                .foregroundStyle(destructive ? Color(red: 1, green: 0.42, blue: 0.44) : readableAccentText)
                .padding(.horizontal, 9)
                .padding(.vertical, 7)
                .background((destructive ? Color(red: 1, green: 0.42, blue: 0.44) : accentColor).opacity(0.14), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private var divider: some View {
        Rectangle()
            .fill(Color.secondary.opacity(0.16))
            .frame(height: 1)
            .padding(.leading, 36)
    }
}
