import SwiftUI
import UIKit
import AVFoundation
import CoreImage
import PhotosUI
import UniformTypeIdentifiers

enum VideoWallpaperError: LocalizedError {
    case invalidVideo
    case videoTooLong(Double)
    case noVideoTrack
    case frameFailed
    case copyFailed(String)
    case installFailed(String)
    case access(String)

    var errorDescription: String? {
        switch self {
        case .invalidVideo:
            return L("Это видео не читается или его длительность нулевая.", "This video cannot be read or has zero duration.")
        case .videoTooLong(let seconds):
            return L("Видео длиннее \(Int(seconds)) секунд. Выбери ролик до \(Int(seconds)) секунд.", "The video is longer than \(Int(seconds)) seconds. Pick a clip up to \(Int(seconds)) seconds.")
        case .noVideoTrack:
            return L("В файле нет видеодорожки.", "The file has no video track.")
        case .frameFailed:
            return L("Не удалось подготовить кадры видео-обоев.", "Could not prepare video wallpaper frames.")
        case .copyFailed(let detail):
            return L("Не удалось скопировать видео: \(detail)", "Could not copy the video: \(detail)")
        case .installFailed(let detail):
            return L("Не удалось установить видео-обои: \(detail)", "Could not install the video wallpaper: \(detail)")
        case .access(let detail):
            return L("Нет доступа к PosterBoard: \(detail)", "No access to PosterBoard: \(detail)")
        }
    }
}

struct VideoInfo: Equatable {
    let duration: Double
    let displaySize: CGSize
}

enum VideoInspector {
    static let maximumDuration: Double = 12

    static func inspect(url: URL) throws -> VideoInfo {
        let asset = AVURLAsset(url: url)
        let seconds = CMTimeGetSeconds(asset.duration)
        guard seconds.isFinite, seconds > 0 else { throw VideoWallpaperError.invalidVideo }
        guard seconds <= maximumDuration + 0.05 else { throw VideoWallpaperError.videoTooLong(maximumDuration) }
        guard let track = asset.tracks(withMediaType: .video).first else { throw VideoWallpaperError.noVideoTrack }
        let natural = track.naturalSize
        let transformed = natural.applying(track.preferredTransform)
        let width = abs(transformed.width) > 0 ? abs(transformed.width) : abs(natural.width)
        let height = abs(transformed.height) > 0 ? abs(transformed.height) : abs(natural.height)
        return VideoInfo(duration: seconds, displaySize: CGSize(width: width, height: height))
    }

    /// Generates a preview image of the first frame.
    static func firstFrame(url: URL) -> UIImage? {
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        let time = CMTime(seconds: 0.1, preferredTimescale: 600)
        if let image = try? generator.copyCGImage(at: time, actualTime: nil) {
            return UIImage(cgImage: image)
        }
        if let image = try? generator.copyCGImage(at: .zero, actualTime: nil) {
            return UIImage(cgImage: image)
        }
        return nil
    }
}

/// Pure descriptor helpers for a PosterBoard video (CAML frames) descriptor.
enum VideoWallpaperDescriptor {
    static let templateName = "9183.Custom-810w-1080h@2x~ipad"
    static let logicalScreenClass = "810w-1080h@2x~ipad"
    static let maximumLongEdge: CGFloat = 1920
    static let defaultFrameRate: Float = 15

    static func outputSize(sourceLongEdge: CGFloat, sourceShortEdge: CGFloat) -> (width: Int, height: Int) {
        let long = max(4, min(sourceLongEdge, maximumLongEdge))
        let ratio = sourceShortEdge > 0 && sourceLongEdge > 0 ? sourceShortEdge / sourceLongEdge : 0.5
        let shortRaw = max(2, (long * ratio).rounded(.down))
        let short = max(2, (shortRaw / 2).rounded(.down) * 2)
        let height = max(2, (long / 2).rounded(.down) * 2)
        return (Int(short), Int(height))
    }

    static func caml(width: Int, height: Int, frameNames: [String], duration: Double, autoReverses: Bool) -> String {
        let values = frameNames.map { "        <CGImage src=\"assets/\($0)\"/>" }.joined(separator: "\n")
        let reverse = autoReverses ? 1 : 0
        return """
        <?xml version="1.0" encoding="UTF-8"?>
        <caml xmlns="http://www.apple.com/CoreAnimation/1.0">
          <CALayer allowsEdgeAntialiasing="1" allowsGroupOpacity="1" bounds="0 0 \(width) \(height)" contentsFormat="RGBA8" cornerCurve="circular" hidden="0" name="_FLOATING" position="\(width / 2) \(height / 2)">
            <sublayers>
              <CATransformLayer allowsEdgeAntialiasing="1" allowsGroupOpacity="1" allowsHitTesting="1" bounds="0 0 \(width) \(height)" contentsFormat="RGBA8" cornerCurve="circular" name="Chip" position="\(width / 2) \(height / 2)">
                <sublayers>
                  <CALayer allowsEdgeAntialiasing="1" allowsGroupOpacity="1" bounds="0 0 \(width) \(height)" contentsFormat="RGBA8" cornerCurve="circular" name="CALayer1" position="\(width / 2) \(height / 2)">
                    <contents type="CGImage" src="assets/0.jpg"/>
                    <animations>
                      <animation type="CAKeyframeAnimation" calculationMode="linear" keyPath="contents" beginTime="1e-100" duration="\(duration)" removedOnCompletion="0" repeatCount="inf" repeatDuration="0" speed="1" timeOffset="0" autoreverses="\(reverse)">
                        <values>
        \(values)
                        </values>
                      </animation>
                    </animations>
                  </CALayer>
                </sublayers>
              </CATransformLayer>
            </sublayers>
        <states><LKState name="Locked"><elements/></LKState><LKState name="Unlock"><elements/></LKState><LKState name="Sleep"><elements/></LKState></states>
        <stateTransitions><LKStateTransition fromState="*" toState="Unlock"><elements/></LKStateTransition><LKStateTransition fromState="Unlock" toState="*"><elements/></LKStateTransition><LKStateTransition fromState="*" toState="Locked"><elements/></LKStateTransition><LKStateTransition fromState="Locked" toState="*"><elements/></LKStateTransition><LKStateTransition fromState="*" toState="Sleep"><elements/></LKStateTransition><LKStateTransition fromState="Sleep" toState="*"><elements/></LKStateTransition></stateTransitions>
          </CALayer>
        </caml>
        """
    }

    static func blankFloatingCAML() -> String {
        """
        <?xml version="1.0" encoding="UTF-8"?>
        <caml xmlns="http://www.apple.com/CoreAnimation/1.0">
          <CALayer allowsEdgeAntialiasing="1" allowsGroupOpacity="1" bounds="0 0 3176 3176" contentsFormat="RGBA8" cornerCurve="circular" hidden="0" name="_BACKGROUND" position="1588 1588">
            <sublayers><CALayer allowsEdgeAntialiasing="1" allowsGroupOpacity="1" anchorPoint="0 0" bounds="0 0 0 0" contentsFormat="RGBA8" cornerCurve="circular" name="_CENTER_BACKGROUND" position="1588 1588"/></sublayers>
            <states><LKState name="Locked"><elements/></LKState><LKState name="Unlock"><elements/></LKState><LKState name="Sleep"><elements/></LKState></states>
            <stateTransitions><LKStateTransition fromState="*" toState="Unlock"><elements/></LKStateTransition><LKStateTransition fromState="Unlock" toState="*"><elements/></LKStateTransition><LKStateTransition fromState="*" toState="Locked"><elements/></LKStateTransition><LKStateTransition fromState="Locked" toState="*"><elements/></LKStateTransition><LKStateTransition fromState="*" toState="Sleep"><elements/></LKStateTransition><LKStateTransition fromState="Sleep" toState="*"><elements/></LKStateTransition></stateTransitions>
          </CALayer>
        </caml>
        """
    }

    static func indexXML(width: Int, height: Int, scalesToFit: Bool = true) -> String {
        """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0"><dict>
          <key>assetManifest</key><string>assetManifest.caml</string>
          <key>documentHeight</key><real>\(Double(height))</real>
          <key>documentResizesToView</key><true/>
          <key>documentWidth</key><real>\(Double(width))</real>
          <key>dynamicGuidesEnabled</key><true/>
          <key>geometryFlipped</key><false/>
          <key>guidesEnabled</key><true/>
          <key>interactiveMouseEventsEnabled</key><true/>
          <key>interactiveShowsCursor</key><true/>
          <key>interactiveTouchEventsEnabled</key><false/>
          <key>loopEnd</key><real>0.0</real>
          <key>loopStart</key><real>0.0</real>
          <key>loopingEnabled</key><false/>
          <key>multitouchDisablesMouse</key><false/>
          <key>multitouchEnabled</key><false/>
          <key>presentationMouseEventsEnabled</key><true/>
          <key>presentationShowsCursor</key><true/>
          <key>presentationTouchEventsEnabled</key><false/>
          <key>rootDocument</key><string>main.caml</string>
          <key>savesWindowFrame</key><false/>
          <key>scalesToFitInPlayer</key><\(scalesToFit ? "true" : "false")/>
          <key>showsTouches</key><true/>
          <key>snappingEnabled</key><true/>
          <key>timelineMarkers</key><string>[(null)]</string>
          <key>touchesColor</key><string>1 1 0 0.8</string>
          <key>unitsInPixelsInPlayer</key><true/>
        </dict></plist>
        """
    }

    private static func writePlist(_ value: Any, to url: URL) throws {
        let data = try PropertyListSerialization.data(fromPropertyList: value, format: .binary, options: 0)
        try data.write(to: url, options: .atomic)
    }

    /// Writes descriptor metadata and wallpaper plist for the prepared frames.
    static func writeMetadata(at descriptorURL: URL, identifier: Int, outputSize: CGSize,
                              displayName: String, frameCount: Int) throws {
        let wallpaperName = "\(templateName).wallpaper"
        let backgroundName = "9183.Custom_Background-\(logicalScreenClass).ca"
        let floatingName = "9183.Custom_Floating-\(logicalScreenClass).ca"
        let fm = FileManager.default
        let contentsURL = descriptorURL.appendingPathComponent("versions/1/contents", isDirectory: true)
        let wallpaperURL = contentsURL.appendingPathComponent(wallpaperName, isDirectory: true)
        let backgroundURL = wallpaperURL.appendingPathComponent(backgroundName, isDirectory: true)
        let assetsURL = backgroundURL.appendingPathComponent("assets", isDirectory: true)
        let floatingURL = wallpaperURL.appendingPathComponent(floatingName, isDirectory: true)
        try fm.createDirectory(at: assetsURL, withIntermediateDirectories: true)
        try fm.createDirectory(at: floatingURL, withIntermediateDirectories: true)

        try Data(String(identifier).utf8).write(to: descriptorURL.appendingPathComponent("com.apple.posterkit.provider.descriptor.identifier"), options: .atomic)
        try Data("PRPosterRoleLockScreen".utf8).write(to: descriptorURL.appendingPathComponent("com.apple.posterkit.role.identifier"), options: .atomic)
        let providerInfo = try NSKeyedArchiver.archivedData(withRootObject: ["kConfigurationLastUseDateKey": Date()], requiringSecureCoding: false)
        try providerInfo.write(to: descriptorURL.appendingPathComponent("providerInfo.plist"), options: .atomic)

        let userInfo: [String: Any] = [
            "posterEnvironmentOverrides": Data("{}".utf8),
            "wallpaperRepresentingFileName": wallpaperName,
            "wallpaperRepresentingIdentifier": identifier
        ]
        try writePlist(userInfo, to: contentsURL.appendingPathComponent("com.apple.posterkit.provider.contents.userInfo"))

        let wallpaper: [String: Any] = [
            "appearanceAware": true,
            "assets": [
                "lockAndHome": [
                    "default": [
                        "backgroundAnimationFileName": backgroundName,
                        "floatingAnimationFileNameKey": floatingName,
                        "identifier": 9183,
                        "name": displayName,
                        "type": "LayeredAnimation"
                    ]
                ]
            ],
            "contentVersion": 2.01,
            "family": "Chip",
            "identifier": identifier,
            "logicalScreenClass": logicalScreenClass,
            "name": displayName,
            "preferredProminentColor": ["dark": "#000000", "default": "#FFFFFF"],
            "version": 1
        ]
        try writePlist(wallpaper, to: wallpaperURL.appendingPathComponent("Wallpaper.plist"))
        let names = (0..<max(1, frameCount)).map { "\($0).jpg" }
        try caml(width: Int(outputSize.width), height: Int(outputSize.height), frameNames: names, duration: 1, autoReverses: false)
            .write(to: backgroundURL.appendingPathComponent("main.caml"), atomically: true, encoding: .utf8)
        try indexXML(width: Int(outputSize.width), height: Int(outputSize.height))
            .write(to: backgroundURL.appendingPathComponent("index.xml"), atomically: true, encoding: .utf8)
        try blankFloatingCAML().write(to: floatingURL.appendingPathComponent("main.caml"), atomically: true, encoding: .utf8)
        try indexXML(width: 3176, height: 3176, scalesToFit: false).write(to: floatingURL.appendingPathComponent("index.xml"), atomically: true, encoding: .utf8)
    }

    /// Renders frames from the video (orientation fixed, aspect-fill crop, zoom/offset) into a PosterBoard descriptor.
    static func makeDescriptor(from videoURL: URL, workspace: URL, displayName: String,
                               zoom: CGFloat, offset: CGSize, frameRate: Float = defaultFrameRate) throws -> URL {
        let asset = AVURLAsset(url: videoURL)
        let duration = CMTimeGetSeconds(asset.duration)
        guard duration.isFinite, duration > 0 else { throw VideoWallpaperError.invalidVideo }
        guard duration <= VideoInspector.maximumDuration + 0.05 else { throw VideoWallpaperError.videoTooLong(VideoInspector.maximumDuration) }
        guard let track = asset.tracks(withMediaType: .video).first else { throw VideoWallpaperError.noVideoTrack }
        let natural = track.naturalSize
        let preferred = track.preferredTransform
        let transformed = natural.applying(preferred)
        let sourceWidth = abs(transformed.width) > 0 ? abs(transformed.width) : abs(natural.width)
        let sourceHeight = abs(transformed.height) > 0 ? abs(transformed.height) : abs(natural.height)
        let longEdge = max(sourceWidth, sourceHeight)
        let shortEdge = min(sourceWidth, sourceHeight)
        let output = outputSize(sourceLongEdge: longEdge, sourceShortEdge: shortEdge)
        let outputSizeCG = CGSize(width: output.width, height: output.height)

        let identifier = Int.random(in: 9_999...99_999)
        let descriptorURL = workspace.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let fm = FileManager.default
        let contentsURL = descriptorURL.appendingPathComponent("versions/1/contents", isDirectory: true)
        let wallpaperURL = contentsURL.appendingPathComponent("\(templateName).wallpaper", isDirectory: true)
        let backgroundURL = wallpaperURL.appendingPathComponent("9183.Custom_Background-\(logicalScreenClass).ca", isDirectory: true)
        let assetsURL = backgroundURL.appendingPathComponent("assets", isDirectory: true)
        try fm.createDirectory(at: assetsURL, withIntermediateDirectories: true)

        let reader = try AVAssetReader(asset: asset)
        let settings: [String: Any] = [kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA)]
        let outputTrack = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
        outputTrack.alwaysCopiesSampleData = false
        guard reader.canAdd(outputTrack) else { throw VideoWallpaperError.invalidVideo }
        reader.add(outputTrack)
        guard reader.startReading() else { throw reader.error ?? VideoWallpaperError.invalidVideo }

        let context = CIContext(options: nil)
        let nominal = track.nominalFrameRate > 0 ? track.nominalFrameRate : frameRate
        let effectiveRate = max(1, min(nominal, frameRate))
        let interval = CMTime(seconds: 1.0 / Double(effectiveRate), preferredTimescale: 600)
        let maxFrames = Int(ceil(duration * Double(effectiveRate))) + 2
        let safeZoom = max(1, zoom)
        var frameNames: [String] = []
        var lastTime: CMTime?

        while let sample = outputTrack.copyNextSampleBuffer() {
            let presentation = CMSampleBufferGetPresentationTimeStamp(sample)
            if let lastTime, CMTimeCompare(CMTimeSubtract(presentation, lastTime), interval) < 0 { continue }
            guard let pixelBuffer = CMSampleBufferGetImageBuffer(sample) else { continue }
            let jpeg: Data? = autoreleasepool { () -> Data? in
                var image = CIImage(cvPixelBuffer: pixelBuffer)
                image = image.transformed(by: preferred)
                let extent = image.extent
                guard extent.width > 0, extent.height > 0 else { return nil }
                image = image.transformed(by: CGAffineTransform(translationX: -extent.minX, y: -extent.minY))
                let normalizedExtent = image.extent
                let base = max(outputSizeCG.width / normalizedExtent.width, outputSizeCG.height / normalizedExtent.height) * safeZoom
                let scaled = image.transformed(by: CGAffineTransform(scaleX: base, y: base))
                let maxX = max(0, (scaled.extent.width - outputSizeCG.width) / 2)
                let maxY = max(0, (scaled.extent.height - outputSizeCG.height) / 2)
                let offX = min(max(offset.width, -maxX), maxX)
                let offY = min(max(offset.height, -maxY), maxY)
                let cropRect = CGRect(x: scaled.extent.midX - outputSizeCG.width / 2 + offX,
                                      y: scaled.extent.midY - outputSizeCG.height / 2 + offY,
                                      width: outputSizeCG.width, height: outputSizeCG.height)
                let cropped = scaled.cropped(to: cropRect)
                    .transformed(by: CGAffineTransform(translationX: -cropRect.minX, y: -cropRect.minY))
                guard let cgImage = context.createCGImage(cropped, from: CGRect(origin: .zero, size: outputSizeCG)) else { return nil }
                return UIImage(cgImage: cgImage).jpegData(compressionQuality: 0.7)
            }
            guard let jpeg else { continue }
            let name = "\(frameNames.count).jpg"
            do {
                try jpeg.write(to: assetsURL.appendingPathComponent(name), options: .atomic)
            } catch {
                throw VideoWallpaperError.frameFailed
            }
            frameNames.append(name)
            lastTime = presentation
            if frameNames.count >= maxFrames { break }
        }
        guard !frameNames.isEmpty else { throw VideoWallpaperError.frameFailed }

        try writeMetadata(at: descriptorURL, identifier: identifier, outputSize: outputSizeCG,
                          displayName: displayName, frameCount: frameNames.count)
        let camlText = caml(width: output.width, height: output.height, frameNames: frameNames,
                            duration: duration, autoReverses: false)
        try camlText.write(to: backgroundURL.appendingPathComponent("main.caml"), atomically: true, encoding: .utf8)
        return descriptorURL
    }
}

// MARK: - Installed video list store

struct InstalledVideoWallpaper: Codable, Equatable, Identifiable {
    let folderName: String
    let version: String
    let provider: String
    let name: String
    let createdAt: Date

    var id: String { folderName }

    var record: ManagedDescriptorRecord {
        ManagedDescriptorRecord(version: version, provider: provider, folderName: folderName)
    }
}

final class VideoWallpaperStore {
    let url: URL
    static let provider = "com.apple.PhotosUIPrivate.PhotosPosterProvider"

    init(url: URL? = nil) {
        if let url {
            self.url = url
        } else {
            self.url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("NimeVideoWallpapers.json", isDirectory: false)
        }
    }

    func load() -> [InstalledVideoWallpaper] {
        guard let data = try? Data(contentsOf: url),
              let list = try? JSONDecoder().decode([InstalledVideoWallpaper].self, from: data) else {
            return []
        }
        return list.sorted { $0.createdAt > $1.createdAt }
    }

    private func save(_ list: [InstalledVideoWallpaper]) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(list)
        try data.write(to: url, options: .atomic)
    }

    func add(_ item: InstalledVideoWallpaper) throws {
        var list = load()
        list.removeAll { $0.folderName == item.folderName }
        list.append(item)
        try save(list)
    }

    func remove(folderName: String) throws {
        var list = load()
        list.removeAll { $0.folderName == folderName }
        try save(list)
    }
}

// MARK: - Video picker (gallery only)

struct VideoPicker: UIViewControllerRepresentable {
    let onFinish: (URL?) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onFinish: onFinish)
    }

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var configuration = PHPickerConfiguration()
        configuration.filter = .videos
        configuration.selectionLimit = 1
        let picker = PHPickerViewController(configuration: configuration)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: PHPickerViewController, context: Context) {}

    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        private let onFinish: (URL?) -> Void

        init(onFinish: @escaping (URL?) -> Void) {
            self.onFinish = onFinish
        }

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            guard let provider = results.first?.itemProvider else {
                DispatchQueue.main.async { self.onFinish(nil) }
                return
            }
            let type = UTType.movie.identifier
            guard provider.hasItemConformingToTypeIdentifier(type) else {
                DispatchQueue.main.async { self.onFinish(nil) }
                return
            }
            provider.loadFileRepresentation(forTypeIdentifier: type) { url, _ in
                guard let url else {
                    DispatchQueue.main.async { self.onFinish(nil) }
                    return
                }
                let destination = FileManager.default.temporaryDirectory
                    .appendingPathComponent("Nime-video-\(UUID().uuidString).\(url.pathExtension.isEmpty ? "mov" : url.pathExtension)")
                do {
                    try FileManager.default.copyItem(at: url, to: destination)
                    DispatchQueue.main.async { self.onFinish(destination) }
                } catch {
                    DispatchQueue.main.async { self.onFinish(nil) }
                }
            }
        }
    }
}

/// Muted looping preview of the picked video.
struct LoopingVideoView: UIViewRepresentable {
    let url: URL

    func makeUIView(context: Context) -> LoopingPlayerContainer {
        LoopingPlayerContainer(url: url)
    }

    func updateUIView(_ uiView: LoopingPlayerContainer, context: Context) {}

    static func dismantleUIView(_ uiView: LoopingPlayerContainer, coordinator: Void) {
        uiView.stop()
    }
}

final class LoopingPlayerContainer: UIView {
    private let player = AVQueuePlayer()
    private var looper: AVPlayerLooper?

    override class var layerClass: AnyClass { AVPlayerLayer.self }
    private var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }

    init(url: URL) {
        super.init(frame: .zero)
        backgroundColor = .black
        player.isMuted = true
        playerLayer.player = player
        playerLayer.videoGravity = .resizeAspectFill
        looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
        player.play()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func stop() {
        player.pause()
        looper?.disableLooping()
        looper = nil
    }
}

// MARK: - Screen

final class VideoWallpaperModel: ObservableObject {
    @Published var installed: [InstalledVideoWallpaper] = []
    @Published var busy = false
    @Published var message: String?
    @Published var messageIsError = false
    @Published var pendingDelete: InstalledVideoWallpaper?

    let store = VideoWallpaperStore()
    let installer: Installer

    init() {
        installer = Installer { line in
            TweakOperationLog.shared.append("Видео-обои: \(line)")
        }
        installed = store.load()
    }

    func refresh() {
        installed = store.load()
    }

    func install(videoURL: URL, displayName: String, zoom: CGFloat, offset: CGSize, completion: @escaping (Bool) -> Void) {
        guard !busy else { completion(false); return }
        busy = true
        message = L("Готовлю кадры и устанавливаю в PosterBoard…", "Preparing frames and installing into PosterBoard…")
        messageIsError = false
        let name = displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? L("Видео-обои", "Video wallpaper") : displayName
        DispatchQueue.global(qos: .userInitiated).async {
            let workspace = FileManager.default.temporaryDirectory.appendingPathComponent("Nime-video-build-\(UUID().uuidString)", isDirectory: true)
            let result = Result { () -> InstalledVideoWallpaper in
                try FileManager.default.createDirectory(at: workspace, withIntermediateDirectories: true)
                let descriptor = try VideoWallpaperDescriptor.makeDescriptor(from: videoURL, workspace: workspace,
                                                                             displayName: name, zoom: zoom, offset: offset)
                let record = try self.installer.installDescriptor(source: descriptor)
                return InstalledVideoWallpaper(folderName: record.folderName, version: record.version,
                                               provider: record.provider, name: name, createdAt: Date())
            }
            try? FileManager.default.removeItem(at: workspace)
            DispatchQueue.main.async {
                self.busy = false
                switch result {
                case .success(let item):
                    do {
                        try self.store.add(item)
                    } catch {
                        self.message = L("Обои установлены, но запись списка не сохранилась: \(error.localizedDescription)", "The wallpaper is installed, but the list entry could not be saved: \(error.localizedDescription)")
                        self.messageIsError = true
                        self.refresh()
                        completion(true)
                        return
                    }
                    self.refresh()
                    self.message = L("Видео-обои «\(name)» установлены. Открой PosterBoard, закрой его через переключатель приложений и открой галерею обоев.", "Video wallpaper \(name) is installed. Open PosterBoard, close it from the app switcher and open the wallpaper gallery.")
                    self.messageIsError = false
                    TweakOperationLog.shared.append("Видео-обои: установлено «\(name)» (\(item.version))")
                    completion(true)
                case .failure(let error):
                    self.message = error.localizedDescription
                    self.messageIsError = true
                    TweakOperationLog.shared.append("Видео-обои: ошибка — \(error.localizedDescription)")
                    completion(false)
                }
            }
        }
    }

    func delete(_ item: InstalledVideoWallpaper, completion: @escaping () -> Void) {
        guard !busy else { completion(); return }
        busy = true
        message = L("Удаляю видео-обои «\(item.name)»…", "Removing video wallpaper \(item.name)…")
        messageIsError = false
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try self.installer.removeDescriptor(item.record) }
            DispatchQueue.main.async {
                self.busy = false
                switch result {
                case .success:
                    try? self.store.remove(folderName: item.folderName)
                    self.refresh()
                    self.message = L("Видео-обои «\(item.name)» удалены из PosterBoard.", "Video wallpaper \(item.name) was removed from PosterBoard.")
                    self.messageIsError = false
                    TweakOperationLog.shared.append("Видео-обои: удалено \(item.folderName)")
                case .failure(let error):
                    self.message = error.localizedDescription
                    self.messageIsError = true
                    TweakOperationLog.shared.append("Видео-обои: ошибка удаления — \(error.localizedDescription)")
                }
                completion()
            }
        }
    }
}

struct PosterBoardVideoView: View {
    let onClose: () -> Void

    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var model = VideoWallpaperModel()

    @State private var showPicker = false
    @State private var videoURL: URL?
    @State private var videoInfo: VideoInfo?
    @State private var displayName = ""
    @State private var zoom: CGFloat = 1
    @State private var baseZoom: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var baseOffset: CGSize = .zero
    @State private var message: String?
    @State private var messageIsError = false

    private var accentColor: Color { themeManager.accentColor }
    private var readableAccentText: Color { NIMEReadableTextColor.foreground(for: colorScheme) }

    var body: some View {
        TweakSheetScaffold(title: L("Видео-обои PosterBoard", "PosterBoard video wallpapers"),
                           subtitle: L("Видео до 12 секунд, кадрирование и установка", "Video up to 12 seconds, crop and install"),
                           info: TweakCatalog.videoWallpapersInfo,
                           identifier: "video-wallpapers-editor",
                           onClose: onClose) {
            TweakWarningBlock(text: L("Видео превращается в дескриптор PosterBoard (кадры + CAML) и ставится тем же маршрутом NIME, что и обои .tendies. Обычные обои .tendies и темы код-пароля не затрагиваются. После установки может понадобиться открыть PosterBoard заново.", "The video becomes a PosterBoard descriptor (frames and CAML) and is installed through the same NIME route as .tendies wallpapers. Regular .tendies wallpapers and passcode themes are untouched. PosterBoard may need to be reopened after installation."))

            GlassButton(prominent: true) {
                showPicker = true
            } label: {
                Label(videoURL == nil ? L("Выбрать видео из галереи", "Choose video from gallery") : L("Другое видео", "Another video"),
                      systemImage: "video.fill")
                    .nimeFont(size: 12, weight: .semibold, design: .rounded)
                    .frame(maxWidth: .infinity, minHeight: 46)
            }
            .disabled(model.busy)
            .accessibilityIdentifier("video-choose-button")

            if let videoURL, let videoInfo {
                cropCard(videoURL: videoURL, info: videoInfo)
                GlassCard {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(L("НАЗВАНИЕ И УСТАНОВКА", "NAME AND INSTALL"))
                            .nimeFont(size: 9, weight: .bold, design: .rounded)
                            .foregroundStyle(readableAccentText)
                        TextField(L("Название обоев", "Wallpaper name"), text: $displayName)
                            .nimeFont(size: 13, weight: .medium, design: .rounded)
                            .padding(.horizontal, 10)
                            .frame(minHeight: 40)
                            .background(Color.secondary.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .disabled(model.busy)
                            .accessibilityIdentifier("video-name-field")
                        Text(L("Длительность: \(String(format: "%.1f", videoInfo.duration)) с из 12 с. Кадров в секунду: до 15.", "Duration: \(String(format: "%.1f", videoInfo.duration)) s of 12 s. Frames per second: up to 15."))
                            .nimeFont(size: 10, weight: .medium, design: .rounded)
                            .foregroundStyle(.secondary)
                        GlassButton(prominent: true) {
                            model.install(videoURL: videoURL, displayName: displayName, zoom: zoom, offset: offset) { _ in }
                        } label: {
                            HStack(spacing: 8) {
                                if model.busy { ProgressView().tint(.white) }
                                else { Image(systemName: "arrow.down.circle.fill") }
                                Text(model.busy ? L("Устанавливаю…", "Installing…") : L("Установить видео-обои", "Install video wallpaper"))
                                    .nimeFont(size: 12, weight: .semibold, design: .rounded)
                            }
                            .frame(maxWidth: .infinity, minHeight: 46)
                        }
                        .disabled(model.busy)
                        .accessibilityIdentifier("video-install-button")
                    }
                }
            }

            if let message {
                TweakStatusText(message: message, isError: messageIsError, identifier: "video-status-message")
            }

            installedSection

            if let message = model.message {
                TweakStatusText(message: message, isError: model.messageIsError, identifier: "video-model-status-message")
            }
        }
        .sheet(isPresented: $showPicker) {
            VideoPicker { url in
                showPicker = false
                if let url {
                    loadVideo(url)
                }
            }
            .ignoresSafeArea()
        }
        .confirmationDialog(L("Удалить видео-обои?", "Remove video wallpaper?"),
                            isPresented: Binding(get: { model.pendingDelete != nil }, set: { if !$0 { model.pendingDelete = nil } }),
                            titleVisibility: .visible) {
            Button(L("Удалить", "Remove"), role: .destructive) {
                if let item = model.pendingDelete {
                    model.delete(item) { }
                }
                model.pendingDelete = nil
            }
            .accessibilityIdentifier("video-confirm-delete-button")
            Button(L("Отмена", "Cancel"), role: .cancel) { model.pendingDelete = nil }
        } message: {
            if let item = model.pendingDelete {
                Text(L("Будет удалён только дескриптор «\(item.name)», установленный NIME. Другие обои не затрагиваются.", "Only the descriptor \(item.name) installed by NIME will be removed. Other wallpapers are untouched."))
            }
        }
        .onAppear { model.refresh() }
    }

    private func cropCard(videoURL: URL, info: VideoInfo) -> some View {
        let output = VideoWallpaperDescriptor.outputSize(sourceLongEdge: max(info.displaySize.width, info.displaySize.height),
                                                         sourceShortEdge: min(info.displaySize.width, info.displaySize.height))
        let aspect = CGFloat(output.width) / CGFloat(max(1, output.height))
        return GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                Text(L("КАДРИРОВАНИЕ И ПРЕВЬЮ", "CROP AND PREVIEW"))
                    .nimeFont(size: 9, weight: .bold, design: .rounded)
                    .foregroundStyle(readableAccentText)
                GeometryReader { geometry in
                    let factor = geometry.size.width / CGFloat(max(1, output.width))
                    let target = CGSize(width: CGFloat(output.width), height: CGFloat(output.height))
                    let clamped = IconGeometry.clampedOffset(offset, imageSize: info.displaySize, target: target, zoom: zoom)
                    ZStack {
                        Color.black
                        LoopingVideoView(url: videoURL)
                            .scaleEffect(scaleForPreview(geometry: geometry, info: info, target: target, factor: factor))
                            .offset(x: clamped.width * factor, y: clamped.height * factor)
                            .frame(width: geometry.size.width, height: geometry.size.height)
                            .clipped()
                            .contentShape(Rectangle())
                            .gesture(
                                DragGesture()
                                    .onChanged { value in
                                        let proposed = CGSize(width: baseOffset.width + value.translation.width / max(0.01, factor),
                                                              height: baseOffset.height + value.translation.height / max(0.01, factor))
                                        offset = IconGeometry.clampedOffset(proposed, imageSize: info.displaySize, target: target, zoom: zoom)
                                    }
                                    .onEnded { _ in baseOffset = offset }
                            )
                            .simultaneousGesture(
                                MagnificationGesture()
                                    .onChanged { value in
                                        let newZoom = min(4, max(1, baseZoom * value))
                                        zoom = newZoom
                                        offset = IconGeometry.clampedOffset(offset, imageSize: info.displaySize, target: target, zoom: newZoom)
                                    }
                                    .onEnded { _ in
                                        baseZoom = zoom
                                        baseOffset = offset
                                    }
                            )
                    }
                    .frame(width: geometry.size.width, height: geometry.size.height)
                }
                .aspectRatio(aspect, contentMode: .fit)
                .frame(maxWidth: 260)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(.white.opacity(0.18), lineWidth: 0.8)
                }
                .accessibilityIdentifier("video-crop-preview")
                Text(L("Подвинь видео пальцем и меняй масштаб щипком. В кадр попадёт выбранная область в вертикальном формате экрана.", "Drag the video with your finger and pinch to zoom. The frame uses the selected area in the portrait screen format."))
                    .nimeFont(size: 10, weight: .medium, design: .rounded)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    Text("\(output.width)×\(output.height)")
                        .nimeFont(size: 10, weight: .semibold, design: .monospaced)
                        .foregroundStyle(.secondary)
                    Spacer()
                    TweakCapsuleButton(title: L("Сброс кадрирования", "Reset crop")) {
                        zoom = 1
                        baseZoom = 1
                        offset = .zero
                        baseOffset = .zero
                    }
                    .accessibilityIdentifier("video-reset-crop-button")
                }
            }
        }
    }

    private func scaleForPreview(geometry: GeometryProxy, info: VideoInfo, target: CGSize, factor: CGFloat) -> CGFloat {
        // The filled base size is set by LoopingVideoView's aspect fill; multiply by zoom in target space.
        return max(1, zoom)
    }

    private var installedSection: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                Text(L("УСТАНОВЛЕННЫЕ ВИДЕО-ОБОИ", "INSTALLED VIDEO WALLPAPERS"))
                    .nimeFont(size: 9, weight: .bold, design: .rounded)
                    .foregroundStyle(readableAccentText)
                if model.installed.isEmpty {
                    Text(L("Пока нет видео-обоев, установленных NIME.", "No video wallpapers installed by NIME yet."))
                        .nimeFont(size: 11, weight: .medium, design: .rounded)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(model.installed) { item in
                        HStack(alignment: .center, spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.name)
                                    .nimeFont(size: 13, weight: .semibold, design: .rounded)
                                    .foregroundStyle(.primary)
                                Text("\(item.provider) · v\(item.version)")
                                    .nimeFont(size: 9, weight: .medium, design: .monospaced)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                            Spacer(minLength: 0)
                            TweakCapsuleButton(title: L("Удалить", "Remove"), destructive: true) {
                                model.pendingDelete = item
                            }
                            .disabled(model.busy)
                            .accessibilityIdentifier("video-delete-\(item.folderName)")
                        }
                        .padding(.vertical, 6)
                        .accessibilityElement(children: .contain)
                        .accessibilityIdentifier("video-installed-row-\(item.folderName)")
                        if item != model.installed.last {
                            Rectangle().fill(Color.secondary.opacity(0.16)).frame(height: 1)
                        }
                    }
                }
                TweakCapsuleButton(title: L("Обновить список", "Refresh list")) {
                    model.refresh()
                }
                .accessibilityIdentifier("video-refresh-installed-button")
            }
        }
    }

    private func loadVideo(_ url: URL) {
        message = nil
        do {
            let info = try VideoInspector.inspect(url: url)
            videoURL = url
            videoInfo = info
            displayName = "NIME Video"
            zoom = 1
            baseZoom = 1
            offset = .zero
            baseOffset = .zero
            message = L("Видео проверено: \(String(format: "%.1f", info.duration)) с.", "Video checked: \(String(format: "%.1f", info.duration)) s.")
            messageIsError = false
        } catch {
            videoURL = nil
            videoInfo = nil
            message = error.localizedDescription
            messageIsError = true
        }
    }
}
