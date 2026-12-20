// Ported from Facet StatusBarTool.swift, adapted to Nime's tool page layout,
// GlassCard components, L(ru, en) and RespringModel.

import SwiftUI

struct FacetStatusBarScreen: View {
    let topInset: CGFloat

    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var model = FacetStatusBarModel()
    @StateObject private var respring = RespringModel()
    @State private var carrierPreset = "NIME"

    private var accentColor: Color { themeManager.accentColor }
    private var readableAccentText: Color { NIMEReadableTextColor.foreground(for: colorScheme) }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                pageTitle
                carrierCard
                clockCard
                batteryCard
                barsCard
                if model.usesArchive { hideIconsCard }
                presetsCard
                actionsCard
                if !model.log.isEmpty { logCard }
                if !model.diagnostics.isEmpty { diagnosticsCard }
                Spacer(minLength: 8)
            }
            .frame(maxWidth: 720, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.horizontal, 20)
            .padding(.top, topInset + 10)
        }
        .accessibilityIdentifier("statusbar-scroll-view")
        .nimeTransparentScrollSurface()
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Color.clear.frame(height: 20).accessibilityHidden(true)
        }
        .alert(L("Статус-бар", "Status Bar"), isPresented: Binding(
            get: { model.alertMessage != nil },
            set: { if !$0 { model.alertMessage = nil } }
        )) {
            if model.offerRespring {
                Button(L("Перезапустить SpringBoard", "Refresh SpringBoard")) {
                    model.alertMessage = nil
                    model.offerRespring = false
                    respring.requestConfirmation()
                }
                Button(L("Позже", "Later"), role: .cancel) {
                    model.alertMessage = nil
                    model.offerRespring = false
                }
            } else {
                Button("OK") { model.alertMessage = nil }
            }
        } message: {
            Text(model.alertMessage ?? "")
        }
        .confirmationDialog(L("Перезапустить SpringBoard?", "Refresh SpringBoard?"), isPresented: $respring.showConfirmation, titleVisibility: .visible) {
            Button(L("Перезапустить", "Refresh"), role: .destructive) { respring.confirm() }
            Button(L("Отмена", "Cancel"), role: .cancel) { respring.cancel() }
        } message: {
            Text(L("Экран может мигнуть, NIME закроется. Если экран не мигнул — перезагрузи iPhone вручную.", "The screen may flash and NIME will close. If the screen did not flash, restart the iPhone manually."))
        }
    }

    // MARK: - Header

    private var pageTitle: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(L("КАСТОМИЗАЦИЯ", "CUSTOMIZATION"))
                .nimeFont(size: 10, weight: .bold, design: .rounded)
                .foregroundStyle(readableAccentText)
            Text(L("Статус-бар", "Status Bar"))
                .nimeFont(size: 34, weight: .bold)
                .foregroundStyle(.primary)
            Text(L("Имя оператора, часы, батарея, полоски и скрытие иконок через Hotd0g", "Carrier name, clock, battery, bars and hidden icons via Hotd0g"))
                .nimeFont(size: 14, weight: .medium, design: .rounded)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 2)
            Text(model.usesArchive
                 ? L("Путь записи: StatusBarOverrides.archive (iOS 27+)", "Write route: StatusBarOverrides.archive (iOS 27+)")
                 : L("Путь записи: statusBarOverrides (старый формат)", "Write route: statusBarOverrides (classic format)"))
                .nimeFont(size: 11, weight: .semibold, design: .rounded)
                .foregroundStyle(readableAccentText)
                .padding(.top, 2)
        }
        .padding(.top, 8)
        .padding(.bottom, 2)
    }

    // MARK: - Cards

    private var carrierCard: some View {
        card(title: L("Оператор", "Carrier"), symbol: "antenna.radiowaves.left.and.right") {
            toggleRow(L("Имя оператора", "Carrier name"), isOn: $model.config.carrierOn)
            if model.config.carrierOn {
                textField(L("Текст имени оператора", "Carrier text"), text: $model.config.carrier)
            }
            divider
            toggleRow(L("Имя второй SIM", "Second SIM name"), isOn: $model.config.secondaryCarrierOn)
            if model.config.secondaryCarrierOn {
                textField(L("Текст второй SIM", "Second SIM text"), text: $model.config.secondaryCarrier)
            }
            if model.usesArchive {
                divider
                VStack(alignment: .leading, spacing: 6) {
                    Text(L("Тип сети", "Network type"))
                        .nimeFont(size: 13, weight: .semibold, design: .rounded)
                        .foregroundStyle(.primary)
                    Picker(L("Тип сети", "Network type"), selection: $model.config.cellularType) {
                        Text("5G").tag(10)
                        Text("5GA").tag(15)
                        Text("5G+").tag(11)
                        Text("5G UW").tag(12)
                        Text("5G UC").tag(13)
                        Text("5GE").tag(7)
                        Text("4G").tag(5)
                        Text("LTE").tag(6)
                        Text("LTE-A").tag(8)
                        Text("LTE+").tag(9)
                        Text("3G").tag(4)
                        Text("EDGE").tag(3)
                        Text("GPRS").tag(2)
                        Text("1x").tag(1)
                        Text(L("Спутник", "Satellite")).tag(14)
                        Text(L("Нет", "None")).tag(0)
                    }
                    .pickerStyle(.menu)
                    .tint(accentColor)
                }
                .padding(.vertical, 6)
            }
            footer(L("Имя оператора показывается в статус-баре. Вторая SIM видна только на устройствах с двумя SIM.", "Overrides the cellular name shown in the status bar. The second SIM only appears on a dual-SIM device."))
        }
    }

    private var clockCard: some View {
        card(title: L("Часы", "Clock"), symbol: "clock.fill") {
            toggleRow(L("Текст часов вместо времени", "Clock text instead of time"), isOn: $model.config.timeOn)
            if model.config.timeOn {
                textField(L("Текст часов", "Clock text"), text: $model.config.time)
            }
            if model.usesArchive {
                divider
                toggleRow(L("Скрыть часы целиком", "Hide the whole clock"), isOn: $model.config.hideClock)
            }
        }
    }

    private var batteryCard: some View {
        card(title: L("Батарея", "Battery"), symbol: "battery.75") {
            toggleRow(L("Процент батареи", "Battery percentage"), isOn: $model.config.batteryOn)
            if model.config.batteryOn {
                Stepper(value: $model.config.battery, in: 0...100) {
                    HStack {
                        Text(L("Показывать значение", "Shown value"))
                            .nimeFont(size: 13, weight: .semibold, design: .rounded)
                        Spacer()
                        Text("\(model.config.battery)%")
                            .nimeFont(size: 13, weight: .bold, design: .rounded)
                            .foregroundStyle(accentColor)
                    }
                }
                .padding(.vertical, 4)
            }
            if model.usesArchive {
                divider
                toggleRow(L("Скрыть иконку батареи целиком", "Hide the battery icon"), isOn: $model.config.hideBatteryIcon)
            }
        }
    }

    private var barsCard: some View {
        card(title: L("Полоски сигнала", "Signal bars"), symbol: "cellularbars") {
            stepperRow(L("Сотовая связь", "Cellular bars"), value: $model.config.gsmBars, range: 0...4) { on in
                toggleRow(L("Полоски сотовой связи", "Cellular bars"), isOn: Binding(get: { model.config.gsmOn }, set: { model.config.gsmOn = $0 }))
            }
            divider
            stepperRow(L("Вторая SIM", "Second SIM bars"), value: $model.config.secondaryGsmBars, range: 0...4) { _ in
                toggleRow(L("Полоски второй SIM", "Second SIM bars"), isOn: Binding(get: { model.config.secondaryGsmOn }, set: { model.config.secondaryGsmOn = $0 }))
            }
            divider
            stepperRow(L("Wi-Fi", "Wi-Fi bars"), value: $model.config.wifiBars, range: 0...3) { _ in
                toggleRow(L("Полоски Wi-Fi", "Wi-Fi bars"), isOn: Binding(get: { model.config.wifiOn }, set: { model.config.wifiOn = $0 }))
            }
        }
    }

    private var hideIconsCard: some View {
        card(title: L("Скрыть иконки", "Hide icons"), symbol: "eye.slash.fill") {
            toggleRow(L("VPN", "VPN"), isOn: $model.config.hideVPN)
            divider
            toggleRow(L("Геолокация", "Location"), isOn: $model.config.hideLocation)
            divider
            toggleRow(L("Блокировка поворота", "Rotation Lock"), isOn: $model.config.hideRotationLock)
            divider
            toggleRow(L("Будильник", "Alarm"), isOn: $model.config.hideAlarm)
            divider
            toggleRow(L("Тихий звонок", "Silent Bell"), isOn: $model.config.hideRingerSilence)
            divider
            toggleRow(L("Фокус", "Focus"), isOn: $model.config.hideQuietMode)
            divider
            toggleRow(L("Bluetooth", "Bluetooth"), isOn: $model.config.hideBluetooth)
            divider
            toggleRow(L("Хлебная крошка «← имя приложения»", "Back breadcrumb “← app name”"), isOn: $model.config.breadcrumbOn)
            if model.config.breadcrumbOn {
                textField(L("Текст крошки (имя приложения)", "Breadcrumb text (app name)"), text: $model.config.breadcrumb)
            }
        }
    }

    private var presetsCard: some View {
        card(title: L("Готовые пресеты", "Presets"), symbol: "wand.and.stars") {
            GlassButton(prominent: false) {
                model.applyOldiPhonePreset()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "candybarphone")
                    Text(L("Как на старом iPhone", "Like an old iPhone"))
                        .nimeFont(size: 12, weight: .semibold, design: .rounded)
                }
                .frame(maxWidth: .infinity, minHeight: 42)
            }
            .accessibilityIdentifier("statusbar-preset-old-iphone")
            divider
            VStack(alignment: .leading, spacing: 8) {
                Text(L("Свой оператор", "Own carrier"))
                    .nimeFont(size: 13, weight: .semibold, design: .rounded)
                textField(L("Имя оператора для пресета", "Carrier name for preset"), text: $carrierPreset)
                GlassButton(prominent: false) {
                    model.applyCarrierPreset(carrierPreset)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "person.crop.circle.badge.checkmark")
                        Text(L("Применить пресет «Свой оператор»", "Apply “Own carrier” preset"))
                            .nimeFont(size: 12, weight: .semibold, design: .rounded)
                    }
                    .frame(maxWidth: .infinity, minHeight: 42)
                }
                .accessibilityIdentifier("statusbar-preset-carrier")
            }
            .padding(.vertical, 4)
            footer(L("Пресет заполняет поля. Чтобы изменения попали в систему, нажми «Применить».", "A preset fills the fields. Tap Apply to write changes to the system."))
        }
    }

    private var actionsCard: some View {
        card(title: L("Применение", "Apply"), symbol: "arrow.up.circle.fill") {
            if model.busy {
                HStack(spacing: 8) {
                    ProgressView().tint(accentColor)
                    Text(model.busyTitle.isEmpty ? L("Работаю…", "Working…") : model.busyTitle)
                        .nimeFont(size: 12, weight: .semibold, design: .rounded)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 6)
            }
            GlassButton(prominent: true) {
                Task { await model.apply() }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                    Text(L("Применить", "Apply"))
                        .nimeFont(size: 12, weight: .semibold, design: .rounded)
                }
                .frame(maxWidth: .infinity, minHeight: 46)
            }
            .disabled(model.busy || !model.canApply)
            .accessibilityIdentifier("statusbar-apply-button")
            divider
            GlassButton(prominent: false) {
                Task { await model.restoreOriginal() }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.uturn.backward")
                    Text(L("Вернуть оригинал", "Restore original"))
                        .nimeFont(size: 12, weight: .semibold, design: .rounded)
                }
                .frame(maxWidth: .infinity, minHeight: 42)
            }
            .disabled(model.busy)
            .accessibilityIdentifier("statusbar-restore-button")
            divider
            GlassButton(prominent: false) {
                Task { await model.runDiagnostics() }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "stethoscope")
                    Text(L("Диагностика записи", "Write diagnostics"))
                        .nimeFont(size: 12, weight: .semibold, design: .rounded)
                }
                .frame(maxWidth: .infinity, minHeight: 42)
            }
            .disabled(model.busy)
            .accessibilityIdentifier("statusbar-diagnostics-button")
            if let message = respring.message, !message.isEmpty {
                Text(message)
                    .nimeFont(size: 11, weight: .medium, design: .rounded)
                    .foregroundStyle(respring.messageIsError ? Color(red: 1, green: 0.42, blue: 0.44) : .secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 6)
            }
            footer(model.hasBackup
                   ? L("Резервная копия оригинала есть.", "A backup of the original exists.")
                   : L("Резервной копии пока нет: она создаётся перед первой записью.", "No backup yet: it is created before the first write."))
        }
    }

    private var logCard: some View {
        card(title: L("Лог записи", "Write log"), symbol: "doc.text.fill") {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(model.log.enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .font(.system(size: 11, weight: .regular, design: .monospaced))
                        .foregroundStyle(.primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
            }
            .padding(10)
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .accessibilityIdentifier("statusbar-log")
        }
    }

    private var diagnosticsCard: some View {
        card(title: L("Диагностика", "Diagnostics"), symbol: "stethoscope") {
            Text(model.diagnostics)
                .font(.system(size: 11, weight: .regular, design: .monospaced))
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
                .padding(10)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityIdentifier("statusbar-diagnostics")
        }
    }

    // MARK: - Building blocks

    private func card<Content: View>(title: String, symbol: String, @ViewBuilder content: () -> Content) -> some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    Image(systemName: symbol)
                        .nimeFont(size: 11, weight: .bold)
                        .foregroundStyle(accentColor)
                        .accessibilityHidden(true)
                    Text(title.uppercased())
                        .nimeFont(size: 10, weight: .bold, design: .rounded)
                        .foregroundStyle(readableAccentText)
                }
                .padding(.bottom, 8)
                content()
            }
            .padding(.vertical, 4)
        }
    }

    private func toggleRow(_ title: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            Text(title)
                .nimeFont(size: 13, weight: .semibold, design: .rounded)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .tint(accentColor)
        .padding(.vertical, 6)
    }

    private func textField(_ placeholder: String, text: Binding<String>) -> some View {
        TextField(placeholder, text: text)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled(true)
            .nimeFont(size: 13, weight: .medium, design: .rounded)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .padding(.vertical, 4)
    }

    private func stepperRow(_ title: String, value: Binding<Int>, range: ClosedRange<Int>, @ViewBuilder toggle: (Bool) -> some View) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            toggle(true)
            Stepper(value: value, in: range) {
                HStack {
                    Text(L("Количество полосок", "Bars"))
                        .nimeFont(size: 12, weight: .medium, design: .rounded)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(value.wrappedValue) / \(range.upperBound)")
                        .nimeFont(size: 12, weight: .bold, design: .rounded)
                        .foregroundStyle(accentColor)
                }
            }
            .padding(.bottom, 6)
        }
    }

    private var divider: some View {
        Rectangle()
            .fill(Color.secondary.opacity(0.16))
            .frame(height: 1)
            .padding(.vertical, 2)
    }

    private func footer(_ text: String) -> some View {
        Text(text)
            .nimeFont(size: 11, weight: .medium, design: .rounded)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 8)
    }
}
