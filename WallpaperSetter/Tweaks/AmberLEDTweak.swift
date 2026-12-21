import SwiftUI
import Foundation

/// State for the private Amber LED control. All writes go through AmberLED.m.
@MainActor
final class AmberLEDModel: ObservableObject {
    @Published var white: Double = 0
    @Published var amber: Double = 0
    @Published var whiteBalance: Double = 50
    @Published var amberBalance: Double = 50
    @Published var busy = false
    @Published var busyTitle = ""
    @Published var message: String?
    @Published var messageIsError = false
    @Published var log: [String] = []
    @Published var diagnostics = ""
    @Published var activeMethod: String?

    var canApply: Bool { white > 0 || amber > 0 }

    func apply() {
        guard !busy else { return }
        if white == 0 && amber == 0 {
            turnOff()
            return
        }
        busy = true
        busyTitle = L("Записываю уровни светодиодов…", "Writing LED levels…")
        message = nil
        let w = Int(white.rounded())
        let a = Int(amber.rounded())
        let wb = Int(whiteBalance.rounded())
        let ab = Int(amberBalance.rounded())
        DispatchQueue.global(qos: .userInitiated).async {
            let result = AmberLEDApply(Int32(w), Int32(a), Int32(wb), Int32(ab))
            let ok = (result["ok"] as? NSNumber)?.boolValue ?? false
            let lines = result["log"] as? [String] ?? []
            let method = result["method"] as? String
            let pack = result["totalPack"] as? String
            DispatchQueue.main.async {
                self.busy = false
                self.log = lines
                if ok {
                    self.activeMethod = method
                    let packText = pack.map { " · \($0)" } ?? ""
                    self.message = L("Светодиоды обновлены", "LED levels updated") + packText
                    self.messageIsError = false
                    TweakOperationLog.shared.append("Amber: светодиоды обновлены (white \(w)%, amber \(a)%)")
                } else {
                    self.activeMethod = nil
                    self.message = L("Не удалось записать уровни. Светодиоды выключены. Смотри лог шагов ниже.", "Could not write LED levels. LEDs were turned off. See the step log below.")
                    self.messageIsError = true
                    TweakOperationLog.shared.append("Amber: ошибка записи уровней светодиодов")
                    DispatchQueue.global(qos: .userInitiated).async {
                        _ = AmberLEDTurnOff()
                    }
                }
            }
        }
    }

    func turnOff() {
        guard !busy else { return }
        busy = true
        busyTitle = L("Выключаю светодиоды…", "Turning LEDs off…")
        message = nil
        DispatchQueue.global(qos: .userInitiated).async {
            let text = AmberLEDTurnOff()
            DispatchQueue.main.async {
                self.busy = false
                self.white = 0
                self.amber = 0
                self.activeMethod = nil
                self.log = text.split(separator: "\n").map(String.init)
                self.message = L("Светодиоды выключены, поток камеры закрыт.", "LEDs are off and the camera stream is closed.")
                self.messageIsError = false
                TweakOperationLog.shared.append("Amber: светодиоды выключены")
            }
        }
    }

    func runDiagnostics() {
        guard !busy else { return }
        busy = true
        busyTitle = L("Проверяю приватные пути…", "Checking private paths…")
        DispatchQueue.global(qos: .userInitiated).async {
            var text = AmberLEDDiagnostics()
            text += "\n\n--- hotd0g grant ---\n"
            let paths = [
                "/System/Library/PrivateFrameworks/CMCapture.framework/CMCapture",
                "/System/Library/PrivateFrameworks/Celestial.framework/Celestial",
                "/System/Library/Frameworks/IOKit.framework/IOKit",
                "/System/Library/MediaCapture",
                "/System/Library/Frameworks/CoreMedia.framework/CoreMedia"
            ]
            if !Engine.connected { _ = Engine.connect() }
            for path in paths {
                let outcome = Engine.grant(path: path)
                if outcome.handle >= 0 { _ = Engine.releaseGrant(handle: outcome.handle) }
                text += "\ngrant \(path): \(outcome.ok ? "ok" : "failed") — \(outcome.detail)"
            }
            DispatchQueue.main.async {
                self.busy = false
                self.diagnostics = text
                self.log = text.split(separator: "\n").map(String.init)
                self.message = L("Диагностика собрана.", "Diagnostics collected.")
                self.messageIsError = false
            }
        }
    }
}

struct AmberLEDScreen: View {
    let topInset: CGFloat
    let onBack: () -> Void

    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var model = AmberLEDModel()

    private var accentColor: Color { themeManager.accentColor }
    private var readableAccentText: Color { NIMEReadableTextColor.foreground(for: colorScheme) }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                TweakSubpageBackButton(title: L("Твики", "Tweaks"), identifier: "amber-back-button", action: onBack)
                header
                TweakWarningBlock(text: L("Управление светодиодами идёт приватным путём через камеру (CMCapture, BWFigCaptureDeviceVendor, flashlight stream). На iOS 27 без специальных прав и entitlement (iokit-user-access, mach-lookup к appleh13camerad и др.) запись может не работать. NIME показывает честную ошибку и лог шагов, свет не имитирует.", "LED control uses a private camera path (CMCapture, BWFigCaptureDeviceVendor, flashlight stream). On iOS 27 without special rights and entitlements (iokit-user-access, mach-lookup to appleh13camerad and others) writing may fail. NIME shows the real error and step log and never fakes light."))
                brightnessCard
                correctionCard
                actionsCard
                if let message = model.message, !message.isEmpty {
                    TweakStatusText(message: message, isError: model.messageIsError, identifier: "amber-status-message")
                }
                if !model.log.isEmpty { logCard }
                if !model.diagnostics.isEmpty { diagnosticsCard }
                footer
                Spacer(minLength: 8)
            }
            .frame(maxWidth: 720, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.horizontal, 20)
            .padding(.top, topInset + 10)
            .padding(.bottom, 24)
        }
        .accessibilityIdentifier("amber-scroll-view")
        .nimeTransparentScrollSurface()
        .onDisappear {
            // Do not leave the torch on after leaving the tab.
            DispatchQueue.global(qos: .utility).async {
                _ = AmberLEDTurnOff()
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(L("КАСТОМИЗАЦИЯ", "CUSTOMIZATION"))
                .nimeFont(size: 10, weight: .bold, design: .rounded)
                .foregroundStyle(readableAccentText)
            Text("Amber")
                .nimeFont(size: 34, weight: .bold)
                .foregroundStyle(.primary)
            Text(L("Раздельное управление белым и янтарным светодиодами вспышки", "Separate control of the white and amber flashlight LEDs"))
                .nimeFont(size: 14, weight: .medium, design: .rounded)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 4)
    }

    private var brightnessCard: some View {
        card(title: L("Яркость", "Brightness"), symbol: "sun.max.fill") {
            sliderRow(title: L("Белый светодиод", "White LED"),
                      value: $model.white,
                      identifier: "amber-white-slider",
                      tint: Color.white.opacity(colorScheme == .dark ? 0.92 : 0.55))
            divider
            sliderRow(title: L("Янтарный светодиод", "Amber LED"),
                      value: $model.amber,
                      identifier: "amber-amber-slider",
                      tint: Color.orange)
        }
    }

    private var correctionCard: some View {
        card(title: L("Коррекция цвета", "Color correction"), symbol: "slider.horizontal.3") {
            sliderRow(title: L("Белый: баланс White1 ↔ White2", "White: White1 ↔ White2 balance"),
                      value: $model.whiteBalance,
                      identifier: "amber-white-balance-slider",
                      tint: Color.white.opacity(colorScheme == .dark ? 0.92 : 0.55))
            divider
            sliderRow(title: L("Янтарный: баланс Amber1 ↔ Amber2", "Amber: Amber1 ↔ Amber2 balance"),
                      value: $model.amberBalance,
                      identifier: "amber-amber-balance-slider",
                      tint: Color.orange)
            footer(L("0% — работает только первый кристалл цвета, 100% — только второй, 50% — оба поровну. Это отдельная настройка для белого и для янтарного.", "0% uses only the first die of that colour, 100% only the second, 50% splits evenly. White and amber are adjusted separately."))
        }
    }

    private var actionsCard: some View {
        card(title: L("Управление", "Control"), symbol: "power") {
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
                model.turnOff()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "power")
                    Text(L("Выключить", "Turn off"))
                        .nimeFont(size: 12, weight: .semibold, design: .rounded)
                }
                .frame(maxWidth: .infinity, minHeight: 46)
            }
            .disabled(model.busy)
            .accessibilityIdentifier("amber-off-button")
            divider
            GlassButton(prominent: false) {
                model.runDiagnostics()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "stethoscope")
                    Text(L("Диагностика путей", "Path diagnostics"))
                        .nimeFont(size: 12, weight: .semibold, design: .rounded)
                }
                .frame(maxWidth: .infinity, minHeight: 42)
            }
            .disabled(model.busy)
            .accessibilityIdentifier("amber-diagnostics-button")
            footer(L("Ползунки применяются после отпускания. Значения передаются как 8-битные уровни White1/White2/Amber1/Amber2 (0–255) и как параметры TorchManualParameters.", "Sliders apply when released. Values are sent as 8-bit White1/White2/Amber1/Amber2 levels (0–255) and as TorchManualParameters values."))
        }
    }

    private var logCard: some View {
        card(title: L("Лог шагов", "Step log"), symbol: "doc.text.fill") {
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
            .accessibilityIdentifier("amber-log")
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
                .accessibilityIdentifier("amber-diagnostics")
        }
    }

    private var footer: some View {
        Text(L("Если телефон отказывает, NIME не показывает фальшивый свет: в логе будет шаг, код ошибки или причина отказа. Закрой приложение камеры перед проверкой — поток вспышки может быть занят другим клиентом.", "If the phone refuses, NIME does not fake light: the log shows the failing step and error code. Close the Camera app before testing — another client may hold the flashlight stream."))
            .nimeFont(size: 11, weight: .medium, design: .rounded)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func sliderRow(title: String, value: Binding<Double>, identifier: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .nimeFont(size: 13, weight: .semibold, design: .rounded)
                    .foregroundStyle(.primary)
                Spacer(minLength: 6)
                Text("\(Int(value.wrappedValue.rounded()))%")
                    .nimeFont(size: 12, weight: .bold, design: .rounded)
                    .foregroundStyle(accentColor)
            }
            Slider(value: value, in: 0...100, step: 1, onEditingChanged: { editing in
                if !editing { model.apply() }
            })
            .tint(tint == .orange ? accentColor : tint)
            .accessibilityLabel(Text(title))
            .accessibilityValue(Text("\(Int(value.wrappedValue.rounded()))%"))
            .accessibilityIdentifier(identifier)
        }
        .padding(.vertical, 6)
    }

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
