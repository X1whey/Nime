import SwiftUI
import UIKit
import QuartzCore

// MARK: - SpringBoard options (local to NIME)

enum SpringOptionMode: String {
    case local
    case preview
    case unavailable

    var title: String {
        switch self {
        case .local: return L("в NIME", "in NIME")
        case .preview: return L("макет", "mock")
        case .unavailable: return L("недоступно", "unavailable")
        }
    }
}

enum SpringOption: String, CaseIterable, Identifiable {
    case hideLowBatteryWarning
    case hideReturnToAppHint
    case keepScreenOnCharging
    case showBuildNumber
    case freezeClockSeconds
    case metalHUD
    case dynamicIslandInExport

    var id: String { rawValue }
    var storageKey: String { "nime.spring.\(rawValue)" }

    var title: String {
        switch self {
        case .hideLowBatteryWarning: return L("Скрыть предупреждение о низком заряде", "Hide low battery warning")
        case .hideReturnToAppHint: return L("Скрыть подсказку «Вернуться»", "Hide return-to-app hint")
        case .keepScreenOnCharging: return L("Не выключать экран на зарядке", "Keep screen on while charging")
        case .showBuildNumber: return L("Показать номер сборки", "Show build number")
        case .freezeClockSeconds: return L("Заморозить секундную стрелку", "Freeze clock seconds")
        case .metalHUD: return L("Metal HUD (FPS NIME)", "Metal HUD (FPS NIME)")
        case .dynamicIslandInExport: return L("Островок в экспорте макета", "Dynamic Island in mock export")
        }
    }

    var subtitle: String {
        switch self {
        case .hideLowBatteryWarning:
            return L("Демонстрационный баннер в макете. Системное предупреждение iOS остаётся.", "Demo banner in the mock. The iOS system warning stays.")
        case .hideReturnToAppHint:
            return L("Условная кнопка «Вернуться» в верхней панели макета. Системная навигация не меняется.", "A conditional Back button in the mock top bar. System navigation is untouched.")
        case .keepScreenOnCharging:
            return L("Держит экран включённым, пока NIME открыт и телефон заряжается.", "Keeps the screen on while NIME is open and the phone charges.")
        case .showBuildNumber:
            return L("Версия iOS и сборка NIME показаны раздельно. Системный номер сборки на рабочий стол не выводится.", "iOS version and NIME build are shown separately. The system build number is never shown on the home screen.")
        case .freezeClockSeconds:
            return L("Часы с секундами в NIME: при заморозке сохраняется дата и статичное время.", "Clock with seconds in NIME: freezing saves the date and a static time.")
        case .metalHUD:
            return L("Средний FPS за последнюю секунду с подписью «FPS NIME». Останавливается при закрытии.", "Average FPS over the last second labelled FPS NIME. Stops when you close the screen.")
        case .dynamicIslandInExport:
            return L("Рисует капсулу Dynamic Island поверх своего макета перед сохранением.", "Draws a Dynamic Island capsule over the mock before saving.")
        }
    }

    var symbol: String {
        switch self {
        case .hideLowBatteryWarning: return "battery.25"
        case .hideReturnToAppHint: return "arrow.uturn.left"
        case .keepScreenOnCharging: return "bolt.fill"
        case .showBuildNumber: return "number"
        case .freezeClockSeconds: return "snowflake"
        case .metalHUD: return "gauge"
        case .dynamicIslandInExport: return "capsule.fill"
        }
    }

    var mode: SpringOptionMode {
        switch self {
        case .hideLowBatteryWarning, .hideReturnToAppHint:
            return .preview
        case .keepScreenOnCharging, .showBuildNumber, .freezeClockSeconds, .metalHUD, .dynamicIslandInExport:
            return .local
        }
    }

    var isAvailable: Bool {
        mode != .unavailable
    }
}

struct SpringBoardStore {
    let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func isEnabled(_ option: SpringOption) -> Bool {
        option.isAvailable && defaults.bool(forKey: option.storageKey)
    }

    /// Unavailable options are never persisted as enabled.
    @discardableResult
    func set(_ enabled: Bool, for option: SpringOption) -> Bool {
        guard option.isAvailable else {
            defaults.set(false, forKey: option.storageKey)
            return false
        }
        defaults.set(enabled, forKey: option.storageKey)
        return true
    }

    func resetAll() {
        for option in SpringOption.allCases {
            defaults.removeObject(forKey: option.storageKey)
        }
    }

    static func allKeys() -> [String] { SpringOption.allCases.map(\.storageKey) }
}

// MARK: - Battery monitor and formatting

enum BatteryLevelFormatter {
    /// Returns nil for "no data" levels (below zero). 0...1 is scaled to 0...100 and rounded.
    static func percent(level: Float) -> Int? {
        guard level >= 0 else { return nil }
        let clamped = min(1, max(0, Double(level)))
        return Int((clamped * 100).rounded())
    }

    static func text(level: Float) -> String {
        guard let percent = percent(level: level) else { return "—" }
        return "\(percent) %"
    }

    static func accessibilityText(level: Float, charging: Bool) -> String {
        guard let percent = percent(level: level) else { return L("Заряд недоступен", "Battery level unavailable") }
        return charging
            ? L("Заряд \(percent) %, идёт зарядка", "Battery \(percent) percent, charging")
            : L("Заряд \(percent) %", "Battery \(percent) percent")
    }
}

@MainActor
final class BatteryMonitor: ObservableObject {
    static let shared = BatteryMonitor()

    @Published private(set) var level: Float = -1
    @Published private(set) var state: UIDevice.BatteryState = .unknown
    @Published private(set) var isMonitoring = false

    private var subscribers = 0
    private var originalMonitoringEnabled: Bool?
    private var observers: [NSObjectProtocol] = []

    private init() {}

    var percentText: String { BatteryLevelFormatter.text(level: level) }
    var isCharging: Bool { state == .charging || state == .full }

    /// First subscriber saves the original flag and enables monitoring. Closing a panel does not
    /// turn monitoring off; only disable() restores the original value.
    func subscribe() {
        if subscribers == 0 {
            if originalMonitoringEnabled == nil {
                originalMonitoringEnabled = UIDevice.current.isBatteryMonitoringEnabled
            }
            UIDevice.current.isBatteryMonitoringEnabled = true
            isMonitoring = true
            addObservers()
            read()
        }
        subscribers += 1
    }

    func unsubscribe() {
        subscribers = max(0, subscribers - 1)
    }

    /// Restores the original battery monitoring flag and removes every subscription.
    func disable() {
        subscribers = 0
        removeObservers()
        if let original = originalMonitoringEnabled {
            UIDevice.current.isBatteryMonitoringEnabled = original
        }
        originalMonitoringEnabled = nil
        isMonitoring = false
        level = -1
        state = .unknown
    }

    func refreshAfterForeground() {
        guard isMonitoring else { return }
        read()
    }

    private func read() {
        level = UIDevice.current.batteryLevel
        state = UIDevice.current.batteryState
    }

    private func addObservers() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        let update: (Notification) -> Void = { [weak self] _ in
            DispatchQueue.main.async { self?.read() }
        }
        observers.append(center.addObserver(forName: UIDevice.batteryLevelDidChangeNotification, object: nil, queue: .main, using: update))
        observers.append(center.addObserver(forName: UIDevice.batteryStateDidChangeNotification, object: nil, queue: .main, using: update))
        observers.append(center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.async { self?.refreshAfterForeground() }
        })
    }

    private func removeObservers() {
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
        observers.removeAll()
    }
}

/// Row with a system battery symbol and a monospaced percent value. One VoiceOver label.
struct BatteryPercentRow: View {
    @ObservedObject private var monitor = BatteryMonitor.shared

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: monitor.isCharging ? "battery.100.bolt" : "battery.75")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.primary)
            Text(monitor.percentText)
                .font(.system(size: 14, weight: .semibold).monospacedDigit())
                .foregroundStyle(.primary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(BatteryLevelFormatter.accessibilityText(level: monitor.level, charging: monitor.isCharging))
        .accessibilityIdentifier("battery-percent-row")
        .onAppear { monitor.subscribe() }
        .onDisappear { monitor.unsubscribe() }
    }
}

// MARK: - Local clock

enum LocalClockFormatter {
    static func text(for date: Date, timeZone: TimeZone = .current, locale: Locale = .current) -> String {
        var style = Date.FormatStyle(date: .omitted, time: .standard)
        style.timeZone = timeZone
        style.locale = locale
        return date.formatted(style)
    }
}

/// Live clock for the NIME status bar preview. Uses TimelineView only while the scene is active.
struct LocalClockView: View {
    @Environment(\.scenePhase) private var scenePhase
    var frozenDate: Date?
    var locale: Locale = .current
    var timeZone: TimeZone = .current

    var body: some View {
        Group {
            if let frozenDate {
                text(LocalClockFormatter.text(for: frozenDate, timeZone: timeZone, locale: locale))
            } else if scenePhase == .active {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    text(LocalClockFormatter.text(for: context.date, timeZone: timeZone, locale: locale))
                }
            } else {
                text(LocalClockFormatter.text(for: Date(), timeZone: timeZone, locale: locale))
            }
        }
        .accessibilityIdentifier("local-clock-view")
    }

    private func text(_ value: String) -> some View {
        Text(value)
            .font(.system(size: 15, weight: .semibold).monospacedDigit())
            .foregroundStyle(.primary)
    }
}

// MARK: - Charging idle timer

final class ChargingIdleTimerController {
    private var originalValue: Bool?

    static func shouldHoldScreen(enabled: Bool, batteryState: UIDevice.BatteryState) -> Bool {
        enabled && (batteryState == .charging || batteryState == .full)
    }

    func refresh(enabled: Bool) {
        if originalValue == nil {
            originalValue = UIApplication.shared.isIdleTimerDisabled
        }
        if Self.shouldHoldScreen(enabled: enabled, batteryState: UIDevice.current.batteryState) {
            UIApplication.shared.isIdleTimerDisabled = true
        } else {
            restore()
        }
    }

    func restore() {
        guard let originalValue else { return }
        UIApplication.shared.isIdleTimerDisabled = originalValue
        self.originalValue = nil
    }
}

// MARK: - FPS meter

final class FPSMeter: ObservableObject {
    @Published private(set) var fps: Double = 0
    private var displayLink: CADisplayLink?
    private var windowStart: CFTimeInterval = 0
    private var frameCount = 0

    func start() {
        guard displayLink == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link.add(to: .main, forMode: .common)
        displayLink = link
        windowStart = 0
        frameCount = 0
        fps = 0
    }

    func stop() {
        displayLink?.invalidate()
        displayLink = nil
        fps = 0
    }

    @objc private func tick(_ link: CADisplayLink) {
        if windowStart == 0 {
            windowStart = link.timestamp
            frameCount = 0
            return
        }
        frameCount += 1
        let elapsed = link.timestamp - windowStart
        if elapsed >= 1.0 {
            let value = Double(frameCount) / elapsed
            DispatchQueue.main.async { [weak self] in self?.fps = value }
            windowStart = link.timestamp
            frameCount = 0
        }
    }

    deinit {
        displayLink?.invalidate()
    }
}

// MARK: - Mock home screen

struct SpringBoardMockView: View {
    let showLowBatteryBanner: Bool
    let showReturnHint: Bool
    let showBuildNumber: Bool
    let freezeSeconds: Bool
    let showDynamicIsland: Bool
    let showFPS: Bool
    let hideDemoBanner: Bool
    @ObservedObject private var fpsMeter: FPSMeter
    @State private var frozenDate: Date?
    @State private var now = Date()

    init(showLowBatteryBanner: Bool, showReturnHint: Bool, showBuildNumber: Bool,
         freezeSeconds: Bool, showDynamicIsland: Bool, showFPS: Bool, hideDemoBanner: Bool,
         fpsMeter: FPSMeter) {
        self.showLowBatteryBanner = showLowBatteryBanner
        self.showReturnHint = showReturnHint
        self.showBuildNumber = showBuildNumber
        self.freezeSeconds = freezeSeconds
        self.showDynamicIsland = showDynamicIsland
        self.showFPS = showFPS
        self.hideDemoBanner = hideDemoBanner
        self.fpsMeter = fpsMeter
    }

    private var nimeBuild: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
    }

    var body: some View {
        ZStack(alignment: .top) {
            LinearGradient(colors: [Color(red: 0.16, green: 0.19, blue: 0.36), Color(red: 0.34, green: 0.20, blue: 0.42), Color(red: 0.10, green: 0.12, blue: 0.22)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            VStack(spacing: 14) {
                topBar
                if showLowBatteryBanner && !hideDemoBanner {
                    lowBatteryBanner
                }
                HStack {
                    BatteryPercentRow()
                    Image(systemName: "wifi")
                    Image(systemName: "cellularbars")
                }
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                if showFPS {
                    Text(String(format: "FPS %.0f", fpsMeter.fps))
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.85))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.black.opacity(0.35), in: Capsule())
                        .accessibilityIdentifier("springboard-fps-label")
                }
                Spacer()
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 4), spacing: 18) {
                    ForEach(["photo.fill", "message.fill", "envelope.fill", "gearshape.fill",
                             "calendar", "map.fill", "note.text", "clock.fill"], id: \.self) { symbol in
                        RoundedRectangle(cornerRadius: 15, style: .continuous)
                            .fill(Color.white.opacity(0.18))
                            .frame(width: 56, height: 56)
                            .overlay {
                                Image(systemName: symbol)
                                    .font(.system(size: 22, weight: .semibold))
                                    .foregroundStyle(.white)
                            }
                    }
                }
                .padding(.horizontal, 22)
                Spacer()
            }
            .padding(.top, 10)
            if showDynamicIsland {
                Capsule()
                    .fill(Color.black)
                    .frame(width: 116, height: 34)
                    .offset(y: 10)
                    .accessibilityIdentifier("springboard-dynamic-island")
            }
        }
        .frame(width: 320, height: 560)
        .clipShape(RoundedRectangle(cornerRadius: 32, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 32, style: .continuous)
                .strokeBorder(.white.opacity(0.18), lineWidth: 1)
        }
        .onAppear {
            now = Date()
            if freezeSeconds, frozenDate == nil { frozenDate = Date() }
        }
        .onChange(of: freezeSeconds) { frozen in
            if frozen { frozenDate = Date() } else { frozenDate = nil }
        }
    }

    private var topBar: some View {
        HStack {
            if showReturnHint {
                Button {
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "chevron.left")
                        Text(L("Вернуться", "Back"))
                    }
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.white.opacity(0.18), in: Capsule())
                }
                .accessibilityIdentifier("springboard-return-hint")
            }
            Spacer()
            if showBuildNumber {
                HStack(spacing: 6) {
                    Text("iOS \(UIDevice.current.systemVersion)")
                    Text("NIME \(nimeBuild)")
                }
                .font(.system(size: 9, weight: .semibold, design: .monospaced))
                .foregroundStyle(.white.opacity(0.85))
                .accessibilityIdentifier("springboard-build-label")
            }
            Spacer()
            LocalClockView(frozenDate: freezeSeconds ? (frozenDate ?? now) : nil)
                .foregroundStyle(.white)
        }
        .padding(.horizontal, 16)
    }

    private var lowBatteryBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "battery.25")
            Text(L("Демо: предупреждение о низком заряде скрыто в NIME", "Demo: low battery warning hidden in NIME"))
                .font(.system(size: 10, weight: .semibold))
                .multilineTextAlignment(.leading)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(Color.black.opacity(0.42), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .padding(.horizontal, 14)
        .accessibilityIdentifier("springboard-low-battery-banner")
    }
}

// MARK: - SpringBoard extras screen

struct SpringBoardExtrasView: View {
    let onClose: () -> Void

    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase

    @AppStorage("nime.spring.hideLowBatteryWarning") private var hideLowBatteryWarning = false
    @AppStorage("nime.spring.hideReturnToAppHint") private var hideReturnToAppHint = false
    @AppStorage("nime.spring.keepScreenOnCharging") private var keepScreenOnCharging = false
    @AppStorage("nime.spring.showBuildNumber") private var showBuildNumber = false
    @AppStorage("nime.spring.freezeClockSeconds") private var freezeClockSeconds = false
    @AppStorage("nime.spring.metalHUD") private var metalHUD = false
    @AppStorage("nime.spring.dynamicIslandInExport") private var dynamicIslandInExport = false

    @State private var hideDemoBanner = false
    @State private var exportedImage: UIImage?
    @State private var shareItem: PasscodeExportItem?
    @State private var message: String?
    @State private var messageIsError = false
    @StateObject private var fpsMeter = FPSMeter()
    @State private var idleController = ChargingIdleTimerController()

    private var accentColor: Color { themeManager.accentColor }

    var body: some View {
        TweakSheetScaffold(title: L("SpringBoard-мелочи", "SpringBoard extras"),
                           subtitle: L("Локальные настройки NIME и демонстрации в макете", "Local NIME settings and mock demonstrations"),
                           info: TweakCatalog.springBoardInfo,
                           identifier: "springboard-editor",
                           onClose: onClose) {
            Text(L("Приложение не управляет глобальным SpringBoard через публичный SDK. Эффекты внутри NIME и демонстрации в макете явно разделены ниже.", "The app cannot control the global SpringBoard through the public SDK. Effects inside NIME and mock demonstrations are clearly separated below."))
                .nimeFont(size: 12, weight: .medium, design: .rounded)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            previewSection

            GlassCard {
                VStack(alignment: .leading, spacing: 0) {
                    Text(L("НАСТРОЙКИ", "OPTIONS"))
                        .nimeFont(size: 9, weight: .bold, design: .rounded)
                        .foregroundStyle(NIMEReadableTextColor.foreground(for: colorScheme))
                        .padding(.bottom, 6)
                    ForEach(SpringOption.allCases) { option in
                        optionRow(option)
                        if option != SpringOption.allCases.last {
                            Rectangle().fill(Color.secondary.opacity(0.16)).frame(height: 1).padding(.leading, 36)
                        }
                    }
                }
            }

            HStack(spacing: 10) {
                GlassButton(prominent: true) {
                    exportMock()
                } label: {
                    Label(L("Сохранить макет", "Save mock"), systemImage: "square.and.arrow.up")
                        .nimeFont(size: 12, weight: .semibold, design: .rounded)
                        .frame(maxWidth: .infinity, minHeight: 46)
                }
                .accessibilityIdentifier("springboard-export-button")

                GlassButton {
                    resetAll()
                } label: {
                    Label(L("Сбросить всё", "Reset all"), systemImage: "arrow.counterclockwise")
                        .nimeFont(size: 12, weight: .semibold, design: .rounded)
                        .frame(maxWidth: .infinity, minHeight: 46)
                }
                .accessibilityIdentifier("springboard-reset-button")
            }

            if let exportedImage {
                GlassCard(inset: 14, surface: .quiet) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(L("ИТОГ ЭКСПОРТА", "EXPORT RESULT"))
                            .nimeFont(size: 9, weight: .bold, design: .rounded)
                            .foregroundStyle(NIMEReadableTextColor.foreground(for: colorScheme))
                        Image(uiImage: exportedImage)
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 260)
                            .frame(maxWidth: .infinity)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .accessibilityIdentifier("springboard-export-preview")
                        Text(L("Островок: \(dynamicIslandInExport ? "добавлен" : "не добавлен"). Размер: \(Int(exportedImage.size.width))×\(Int(exportedImage.size.height)).", "Island: \(dynamicIslandInExport ? "included" : "not included"). Size: \(Int(exportedImage.size.width))×\(Int(exportedImage.size.height))."))
                            .nimeFont(size: 10, weight: .medium, design: .rounded)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if let message {
                TweakStatusText(message: message, isError: messageIsError, identifier: "springboard-status-message")
            }
        }
        .sheet(item: $shareItem) { item in
            PasscodeShareSheet(items: item.urls)
        }
        .onAppear {
            BatteryMonitor.shared.subscribe()
            if metalHUD { fpsMeter.start() }
            idleController.refresh(enabled: keepScreenOnCharging)
        }
        .onDisappear {
            BatteryMonitor.shared.unsubscribe()
            fpsMeter.stop()
            idleController.restore()
        }
        .onChange(of: metalHUD) { enabled in
            if enabled { fpsMeter.start() } else { fpsMeter.stop() }
        }
        .onChange(of: keepScreenOnCharging) { enabled in
            idleController.refresh(enabled: enabled)
        }
        .onChange(of: scenePhase) { phase in
            if phase == .active {
                BatteryMonitor.shared.refreshAfterForeground()
                idleController.refresh(enabled: keepScreenOnCharging)
                if metalHUD { fpsMeter.start() }
            } else {
                idleController.restore()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.batteryStateDidChangeNotification)) { _ in
            DispatchQueue.main.async {
                idleController.refresh(enabled: keepScreenOnCharging)
            }
        }
    }

    private var previewSection: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                Text(L("МАКЕТ РАБОЧЕГО СТОЛА", "HOME SCREEN MOCK"))
                    .nimeFont(size: 9, weight: .bold, design: .rounded)
                    .foregroundStyle(NIMEReadableTextColor.foreground(for: colorScheme))
                SpringBoardMockView(showLowBatteryBanner: hideLowBatteryWarning,
                                    showReturnHint: hideReturnToAppHint,
                                    showBuildNumber: showBuildNumber,
                                    freezeSeconds: freezeClockSeconds,
                                    showDynamicIsland: dynamicIslandInExport,
                                    showFPS: metalHUD,
                                    hideDemoBanner: hideDemoBanner,
                                    fpsMeter: fpsMeter)
                    .frame(maxWidth: .infinity)
                if hideLowBatteryWarning && !hideDemoBanner {
                    TweakCapsuleButton(title: L("Скрыть в макете", "Hide in mock")) {
                        hideDemoBanner = true
                    }
                    .accessibilityIdentifier("springboard-hide-banner-button")
                }
            }
        }
    }

    private func optionRow(_ option: SpringOption) -> some View {
        let binding = Binding<Bool>(
            get: {
                switch option {
                case .hideLowBatteryWarning: return hideLowBatteryWarning
                case .hideReturnToAppHint: return hideReturnToAppHint
                case .keepScreenOnCharging: return keepScreenOnCharging
                case .showBuildNumber: return showBuildNumber
                case .freezeClockSeconds: return freezeClockSeconds
                case .metalHUD: return metalHUD
                case .dynamicIslandInExport: return dynamicIslandInExport
                }
            },
            set: { newValue in
                if option.isAvailable {
                    SpringBoardStore(defaults: .standard).set(newValue, for: option)
                }
            }
        )
        return HStack(alignment: .center, spacing: 12) {
            Image(systemName: option.symbol)
                .nimeFont(size: 15, weight: .semibold)
                .foregroundStyle(accentColor.opacity(option.isAvailable ? 1 : 0.5))
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 3) {
                Text(option.title)
                    .nimeFont(size: 13, weight: .semibold, design: .rounded)
                    .foregroundStyle(.primary)
                Text(option.subtitle)
                    .nimeFont(size: 10, weight: .medium, design: .rounded)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 6)
            if option.isAvailable {
                Toggle("", isOn: binding)
                    .labelsHidden()
                    .tint(accentColor)
                    .accessibilityIdentifier("springboard-toggle-\(option.rawValue)")
            } else {
                TweakScopePill(text: option.mode.title, active: false)
            }
        }
        .padding(.vertical, 10)
        .frame(minHeight: 60, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("springboard-row-\(option.rawValue)")
    }

    private func resetAll() {
        SpringBoardStore(defaults: .standard).resetAll()
        hideLowBatteryWarning = false
        hideReturnToAppHint = false
        keepScreenOnCharging = false
        showBuildNumber = false
        freezeClockSeconds = false
        metalHUD = false
        dynamicIslandInExport = false
        hideDemoBanner = false
        exportedImage = nil
        fpsMeter.stop()
        idleController.restore()
        message = L("Все локальные настройки SpringBoard сброшены.", "All local SpringBoard options were reset.")
        messageIsError = false
    }

    private func exportMock() {
        let content = SpringBoardMockView(showLowBatteryBanner: hideLowBatteryWarning,
                                          showReturnHint: hideReturnToAppHint,
                                          showBuildNumber: showBuildNumber,
                                          freezeSeconds: freezeClockSeconds,
                                          showDynamicIsland: dynamicIslandInExport,
                                          showFPS: metalHUD,
                                          hideDemoBanner: hideDemoBanner,
                                          fpsMeter: fpsMeter)
            .padding(12)
            .background(Color.black)
        let image: UIImage?
        if #available(iOS 16.0, *) {
            let renderer = ImageRenderer(content: content)
            renderer.scale = 2
            image = renderer.uiImage
        } else {
            let size = CGSize(width: 344, height: 584)
            let host = UIHostingController(rootView: content)
            host.view.bounds = CGRect(origin: .zero, size: size)
            host.view.backgroundColor = .black
            UIGraphicsBeginImageContextWithOptions(size, true, 2)
            if let context = UIGraphicsGetCurrentContext() {
                host.view.layer.render(in: context)
            }
            image = UIGraphicsGetImageFromCurrentImageContext()
            UIGraphicsEndImageContext()
        }
        guard let image, let data = image.pngData() else {
            message = L("Не удалось подготовить макет.", "Could not prepare the mock.")
            messageIsError = true
            return
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("NIME-springboard-\(UUID().uuidString.prefix(8)).png")
        do {
            try data.write(to: url, options: .atomic)
            exportedImage = image
            message = L("Макет готов: островок \(dynamicIslandInExport ? "добавлен" : "не добавлен"). Нажми «Поделиться», чтобы сохранить.", "Mock ready: island \(dynamicIslandInExport ? "included" : "not included"). Size: \(Int(exportedImage.size.width))×\(Int(exportedImage.size.height))."))
            messageIsError = false
            shareItem = PasscodeExportItem(urls: [url])
            TweakOperationLog.shared.append("SpringBoard: макет экспортирован (островок: \(dynamicIslandInExport ? "да" : "нет"))")
        } catch {
            message = L("Не удалось сохранить макет: \(error.localizedDescription)", "Could not save the mock: \(error.localizedDescription)")
            messageIsError = true
        }
    }
}

// MARK: - Status bar local panels

struct BatteryPercentPanelView: View {
    let onClose: () -> Void
    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("nime.battery.percent.enabled") private var enabled = true
    @ObservedObject private var monitor = BatteryMonitor.shared

    var body: some View {
        TweakSheetScaffold(title: L("Процент заряда", "Battery percentage"),
                           subtitle: L("Живой процент рядом со значком NIME", "Live percentage next to the NIME icon"),
                           info: TweakCatalog.statusBarFeatureInfo(.batteryPercent, iosMajor: ProcessInfo.processInfo.operatingSystemVersion.majorVersion),
                           identifier: "battery-percent-panel",
                           onClose: onClose) {
            TweakWarningBlock(text: L("Системный индикатор батареи через файл переопределений не обновляется. Живой процент показывается рядом со значком батареи внутри NIME и обновляется автоматически.", "The system battery indicator does not update through the override file. The live percentage appears next to the battery icon inside NIME and updates automatically."))

            GlassCard {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text(L("ПОКАЗЫВАТЬ В NIME", "SHOW IN NIME"))
                            .nimeFont(size: 9, weight: .bold, design: .rounded)
                            .foregroundStyle(NIMEReadableTextColor.foreground(for: colorScheme))
                        Spacer()
                        Toggle("", isOn: $enabled)
                            .labelsHidden()
                            .tint(themeManager.accentColor)
                            .accessibilityIdentifier("battery-percent-toggle")
                    }
                    if enabled {
                        HStack(spacing: 12) {
                            BatteryPercentRow()
                            Spacer()
                        }
                        .padding(.vertical, 4)
                        Text(L("Закрытие этой панели не отключает мониторинг зарядки. Подписки снимаются только при выключении переключателя или при выходе из приложения.", "Closing this panel does not stop battery monitoring. Subscriptions are removed only when you turn the switch off or leave the app."))
                            .nimeFont(size: 10, weight: .medium, design: .rounded)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text(L("Строка скрыта, подписки на зарядку сняты.", "The row is hidden and battery subscriptions are removed."))
                            .nimeFont(size: 11, weight: .medium, design: .rounded)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            GlassCard(inset: 14, surface: .quiet) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(L("СИСТЕМНЫЙ ИНДИКАТОР", "SYSTEM INDICATOR"))
                        .nimeFont(size: 9, weight: .bold, design: .rounded)
                        .foregroundStyle(NIMEReadableTextColor.foreground(for: colorScheme))
                    Text(L("Чтобы процент показывался внутри системного значка батареи, открой «Настройки → Аккумулятор → Заряд в процентах», если этот пункт доступен на устройстве.", "To show the percentage inside the system battery icon, open Settings > Battery > Battery Percentage when this item is available on the device."))
                        .nimeFont(size: 11, weight: .medium, design: .rounded)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .onAppear {
            if enabled { monitor.subscribe() }
        }
        .onChange(of: enabled) { isOn in
            if isOn { monitor.subscribe() } else { monitor.disable() }
        }
    }
}

struct LocalClockPanelView: View {
    let onClose: () -> Void
    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("nime.clock.seconds.visible") private var visible = true

    var body: some View {
        TweakSheetScaffold(title: L("Секунды в часах", "Clock seconds"),
                           subtitle: L("Живые часы в предпросмотре статус-бара NIME", "Live clock in the NIME status bar preview"),
                           info: TweakCatalog.statusBarFeatureInfo(.clockSeconds, iosMajor: ProcessInfo.processInfo.operatingSystemVersion.majorVersion),
                           identifier: "clock-seconds-panel",
                           onClose: onClose) {
            TweakWarningBlock(text: L("Строка времени в системном переопределении не меняется: она была бы статичной и не тикала. Секунды работают только в живом предпросмотре NIME. StatusBarStore не изменяется.", "The system override time string is not touched: it would be static and would not tick. Seconds work only in the NIME live preview. StatusBarStore is not changed."))

            GlassCard {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text(L("ПОКАЗЫВАТЬ СЕКУНДЫ", "SHOW SECONDS"))
                            .nimeFont(size: 10, weight: .bold, design: .rounded)
                            .foregroundStyle(NIMEReadableTextColor.foreground(for: colorScheme))
                        Spacer()
                        Toggle("", isOn: $visible)
                            .labelsHidden()
                            .tint(themeManager.accentColor)
                            .accessibilityIdentifier("clock-seconds-toggle")
                    }
                    if visible {
                        HStack(spacing: 10) {
                            Image(systemName: "clock")
                                .foregroundStyle(themeManager.accentColor)
                            LocalClockView()
                            Spacer()
                        }
                        .padding(12)
                        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        Text(L("Формат берётся из системных настроек (12 или 24 часа) и системного часового пояса. В фоне TimelineView исключается и при возврате создаётся с текущей датой.", "The format follows system settings (12 or 24 hour) and the system time zone. In the background TimelineView is removed and recreated with the current date when you return."))
                            .nimeFont(size: 10, weight: .medium, design: .rounded)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            GlassButton {
                UserDefaults.standard.removeObject(forKey: "nime.clock.seconds.visible")
                visible = true
            } label: {
                Label(L("Сбросить локальную настройку", "Reset local setting"), systemImage: "arrow.counterclockwise")
                    .nimeFont(size: 12, weight: .semibold, design: .rounded)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .accessibilityIdentifier("clock-seconds-reset-button")

            Text(L("Это отдельная настройка NIME и она не связана с отключённым пунктом clockSeconds. Все три локальных теста StatusBarAvailability по-прежнему возвращают false.", "This is a separate NIME setting and is not linked to the disabled clockSeconds item. All three local StatusBarAvailability tests still return false."))
                .nimeFont(size: 10, weight: .medium, design: .rounded)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
