import SwiftUI
import Foundation
import Network
import Combine

/// Converts a byte delta over a time interval into megabits per second.
enum WifiSpeedCalculator {
    static func mbps(deltaBytes: UInt64, seconds: Double) -> Double {
        guard seconds > 0 else { return 0 }
        return Double(deltaBytes) * 8.0 / seconds / 1_000_000.0
    }
}

/// Samples one counter per second and averages the last three intervals.
/// The first point is skipped. Non-positive intervals or a decreasing counter restart sampling.
struct WifiSpeedSampler {
    private(set) var lastBytes: UInt64?
    private(set) var lastUptime: TimeInterval?
    private(set) var intervals: [Double] = []

    mutating func reset() {
        lastBytes = nil
        lastUptime = nil
        intervals = []
    }

    mutating func record(bytes: UInt64, uptime: TimeInterval) -> Double? {
        guard let previousBytes = lastBytes, let previousUptime = lastUptime else {
            lastBytes = bytes
            lastUptime = uptime
            return nil
        }
        let deltaTime = uptime - previousUptime
        guard deltaTime > 0, bytes >= previousBytes else {
            lastBytes = bytes
            lastUptime = uptime
            intervals = []
            return nil
        }
        let deltaBytes = bytes - previousBytes
        let speed = WifiSpeedCalculator.mbps(deltaBytes: deltaBytes, seconds: deltaTime)
        lastBytes = bytes
        lastUptime = uptime
        intervals.append(speed)
        if intervals.count > 3 { intervals.removeFirst(intervals.count - 3) }
        return speed
    }

    var average: Double? {
        guard !intervals.isEmpty else { return nil }
        return intervals.reduce(0, +) / Double(intervals.count)
    }
}

/// Sums per-callback byte deltas in one actor so concurrent tasks do not corrupt the counter.
actor DownloadByteCounter {
    private var bytes: UInt64 = 0

    func add(_ delta: UInt64) {
        bytes += delta
    }

    func value() -> UInt64 {
        bytes
    }

    func reset() {
        bytes = 0
    }
}

/// Runs a user-initiated download and counts bytes written by URLSession callbacks.
final class MeasuredDownloadSession: NSObject, URLSessionDownloadDelegate {
    let counter = DownloadByteCounter()
    private var lastReported: [Int: Int64] = [:]
    private var session: URLSession?
    private var completion: ((Result<URL, Error>) -> Void)?

    func start(url: URL, wifiOnly: Bool, completion: @escaping (Result<URL, Error>) -> Void) {
        self.completion = completion
        lastReported = [:]
        let configuration = URLSessionConfiguration.default
        configuration.allowsCellularAccess = !wifiOnly
        configuration.waitsForConnectivity = false
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        let session = URLSession(configuration: configuration, delegate: self, delegateQueue: queue)
        self.session = session
        session.downloadTask(with: url).resume()
    }

    func cancel() {
        session?.invalidateAndCancel()
        session = nil
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                    totalBytesExpectedToWrite: Int64) {
        let id = downloadTask.taskIdentifier
        let previous = lastReported[id] ?? 0
        let delta = totalBytesWritten - previous
        lastReported[id] = totalBytesWritten
        guard delta > 0 else { return }
        let counter = self.counter
        Task { await counter.add(UInt64(delta)) }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent("nime-speed-\(UUID().uuidString).tmp")
        do {
            try FileManager.default.copyItem(at: location, to: temp)
            DispatchQueue.main.async { self.completion?(.success(temp)) }
        } catch {
            DispatchQueue.main.async { self.completion?(.failure(error)) }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error {
            DispatchQueue.main.async { self.completion?(.failure(error)) }
        }
    }
}

/// NWPathMonitor wrapper. The path status does not measure speed by itself.
final class WifiPathMonitor: ObservableObject {
    @Published private(set) var isWifiAvailable = false
    private var monitor: NWPathMonitor?
    private let queue = DispatchQueue(label: "com.zaka.nime.wifimeter")

    func start() {
        stop()
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            let wifi = path.status == .satisfied && path.usesInterfaceType(.wifi)
            DispatchQueue.main.async { self?.isWifiAvailable = wifi }
        }
        monitor.start(queue: queue)
        self.monitor = monitor
    }

    func stop() {
        monitor?.cancel()
        monitor = nil
        isWifiAvailable = false
    }

    deinit {
        monitor?.cancel()
    }
}

final class WifiSpeedModel: ObservableObject {
    @Published var isWifiAvailable = false
    @Published var downloadAverageMbps: Double?
    @Published var isDownloading = false
    @Published var message: String?
    @Published var messageIsError = false

    private let pathMonitor = WifiPathMonitor()
    private let downloadSession = MeasuredDownloadSession()
    private var sampler = WifiSpeedSampler()
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []
    private var pathCancellable: AnyCancellable?
    private let testURL = URL(string: "https://speed.cloudflare.com/__down?bytes=25000000")!

    init() {
        pathCancellable = pathMonitor.$isWifiAvailable
            .receive(on: DispatchQueue.main)
            .sink { [weak self] available in
                guard let self else { return }
                if self.isWifiAvailable != available {
                    self.isWifiAvailable = available
                    if !available && self.isDownloading {
                        self.message = L("Wi-Fi потерян: замер сброшен.", "Wi-Fi lost: measurement reset.")
                        self.messageIsError = true
                        self.cancelDownload()
                    }
                }
            }
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            self?.suspendMeter()
        })
        observers.append(center.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
            self?.resumeMeter()
        })
    }

    deinit {
        timer?.invalidate()
        downloadSession.cancel()
        pathMonitor.stop()
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
    }

    var speedText: String {
        guard let average = downloadAverageMbps else { return "—" }
        return String(format: "%.1f Мбит/с", average)
    }

    func onAppear() {
        startMonitor()
    }

    func onDisappear() {
        stopEverything()
    }

    private func startMonitor() {
        pathMonitor.start()
    }

    /// Called by the panel when the user explicitly taps the download button.
    func startUserDownload() {
        guard !isDownloading else { return }
        guard isWifiAvailable else {
            message = L("Нет Wi-Fi: замер недоступен.", "No Wi-Fi: measurement is unavailable.")
            messageIsError = true
            return
        }
        isDownloading = true
        downloadAverageMbps = nil
        message = L("Идёт загрузка NIME для замера…", "NIME download for measurement is running…")
        messageIsError = false
        sampler.reset()
        Task { await downloadSession.counter.reset() }
        downloadSession.start(url: testURL, wifiOnly: true) { [weak self] result in
            guard let self else { return }
            self.stopTimer()
            self.isDownloading = false
            self.downloadAverageMbps = nil
            switch result {
            case .success(let url):
                try? FileManager.default.removeItem(at: url)
                self.message = L("Загрузка завершена. Средняя скорость показана во время загрузки.", "Download finished. The average speed was shown during the download.")
                self.messageIsError = false
            case .failure(let error):
                if (error as NSError).code == NSURLErrorCancelled {
                    self.message = L("Загрузка отменена.", "Download cancelled.")
                } else {
                    self.message = L("Ошибка загрузки: \(error.localizedDescription)", "Download error: \(error.localizedDescription)")
                    self.messageIsError = true
                }
            }
        }
        startTimer()
    }

    func cancelDownload() {
        downloadSession.cancel()
        stopTimer()
        isDownloading = false
        downloadAverageMbps = nil
        sampler.reset()
    }

    private func startTimer() {
        stopTimer()
        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func tick() {
        guard isDownloading else { return }
        let counter = downloadSession.counter
        let uptime = ProcessInfo.processInfo.systemUptime
        Task { [weak self] in
            let bytes = await counter.value()
            await MainActor.run {
                guard let self, self.isDownloading else { return }
                _ = self.sampler.record(bytes: bytes, uptime: uptime)
                self.downloadAverageMbps = self.sampler.average
            }
        }
    }

    private func suspendMeter() {
        stopTimer()
        pathMonitor.stop()
        isWifiAvailable = false
    }

    private func resumeMeter() {
        startMonitor()
        if isDownloading { startTimer() }
    }

    private func stopEverything() {
        cancelDownload()
        pathMonitor.stop()
    }
}

struct WifiSpeedPanelView: View {
    let onClose: () -> Void

    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var model = WifiSpeedModel()

    private var accentColor: Color { themeManager.accentColor }
    private var readableAccentText: Color { NIMEReadableTextColor.foreground(for: colorScheme) }

    var body: some View {
        TweakSheetScaffold(title: L("Скорость Wi-Fi", "Wi-Fi speed"),
                           subtitle: L("Диагностическая панель трафика NIME", "Diagnostic panel for NIME traffic"),
                           info: TweakCatalog.statusBarFeatureInfo(.wifiSpeed, iosMajor: ProcessInfo.processInfo.operatingSystemVersion.majorVersion),
                           identifier: "wifi-speed-panel",
                           onClose: onClose) {
            TweakWarningBlock(text: L("Панель измеряет трафик самого приложения NIME, а не всех программ и не роутер. Наличие Wi-Fi не измеряет скорость. Метрики не записываются в файл статус-бара.", "The panel measures NIME traffic only, not other apps and not the router. Having Wi-Fi does not measure speed. Metrics are not written to the status bar file."))

            GlassCard {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 10) {
                        Image(systemName: model.isWifiAvailable ? "wifi" : "wifi.slash")
                            .foregroundStyle(model.isWifiAvailable ? accentColor : .secondary)
                        Text(model.isWifiAvailable ? L("Wi-Fi подключён", "Wi-Fi connected") : L("Нет Wi-Fi", "No Wi-Fi"))
                            .nimeFont(size: 13, weight: .semibold, design: .rounded)
                            .foregroundStyle(.primary)
                        Spacer()
                    }
                    .accessibilityIdentifier("wifi-speed-path-status")

                    Rectangle().fill(Color.secondary.opacity(0.16)).frame(height: 1)

                    VStack(alignment: .leading, spacing: 4) {
                        Text(L("Загрузка NIME", "NIME download"))
                            .nimeFont(size: 10, weight: .bold, design: .rounded)
                            .foregroundStyle(readableAccentText)
                        Text(model.speedText)
                            .font(.system(size: 30, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(.primary)
                            .accessibilityIdentifier("wifi-speed-value")
                        if model.isDownloading {
                            ProgressView().tint(accentColor)
                        }
                    }

                    HStack(spacing: 10) {
                        GlassButton(prominent: true) {
                            model.startUserDownload()
                        } label: {
                            Label(model.isDownloading ? L("Идёт замер…", "Measuring…") : L("Загрузить для замера", "Download to measure"),
                                  systemImage: "arrow.down.circle.fill")
                                .nimeFont(size: 12, weight: .semibold, design: .rounded)
                                .frame(maxWidth: .infinity, minHeight: 46)
                        }
                        .disabled(model.isDownloading || !model.isWifiAvailable)
                        .accessibilityIdentifier("wifi-speed-start-button")

                        if model.isDownloading {
                            GlassButton {
                                model.cancelDownload()
                            } label: {
                                Text(L("Отмена", "Cancel"))
                                    .nimeFont(size: 12, weight: .semibold, design: .rounded)
                                    .padding(.horizontal, 6)
                                    .frame(minHeight: 46)
                            }
                            .accessibilityIdentifier("wifi-speed-cancel-button")
                        }
                    }

                    if let message = model.message {
                        TweakStatusText(message: message, isError: model.messageIsError, identifier: "wifi-speed-status-message")
                    }
                }
            }

            Text(L("Скорость считается как (байты сейчас − байты раньше) × 8 / секунды / 1 000 000. Первая точка пропускается, показывается среднее последних трёх интервалов. В фоне таймер и монитор останавливаются.", "Speed is (bytes now minus bytes before) times 8 divided by seconds and 1,000,000. The first point is skipped and the average of the last three intervals is shown. The timer and monitor stop in the background."))
                .nimeFont(size: 10, weight: .medium, design: .rounded)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .onAppear { model.onAppear() }
        .onDisappear { model.onDisappear() }
    }
}
