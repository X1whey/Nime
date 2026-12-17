import SwiftUI
import UIKit
import PhotosUI
import UniformTypeIdentifiers

struct PasscodeTrayPhoto: Identifiable {
    let id: UUID
    let image: UIImage
    let thumbnail: UIImage
}

/// Multi-select system gallery picker. It uses PHPicker and opens only the photo library.
struct PasscodePhotoPicker: UIViewControllerRepresentable {
    var selectionLimit: Int = 0
    let onFinish: ([UIImage]) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onFinish: onFinish)
    }

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var configuration = PHPickerConfiguration()
        configuration.filter = .images
        configuration.selectionLimit = selectionLimit
        let picker = PHPickerViewController(configuration: configuration)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: PHPickerViewController, context: Context) { }

    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        private let onFinish: ([UIImage]) -> Void

        init(onFinish: @escaping ([UIImage]) -> Void) {
            self.onFinish = onFinish
        }

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            guard !results.isEmpty else {
                DispatchQueue.main.async { self.onFinish([]) }
                return
            }
            let group = DispatchGroup()
            let lock = NSLock()
            var images = Array<UIImage?>(repeating: nil, count: results.count)
            for (index, result) in results.enumerated() {
                let provider = result.itemProvider
                guard provider.canLoadObject(ofClass: UIImage.self) else { continue }
                group.enter()
                provider.loadObject(ofClass: UIImage.self) { object, _ in
                    lock.lock()
                    images[index] = object as? UIImage
                    lock.unlock()
                    group.leave()
                }
            }
            group.notify(queue: .main) {
                self.onFinish(images.compactMap { $0 })
            }
        }
    }
}

/// Accepts photos dragged from the photo tray and places them on a key or the poster.
struct PasscodePhotoDropDelegate: DropDelegate {
    let targetDigit: String?
    let editor: PasscodeThemeEditorModel

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .copy)
    }

    func performDrop(info: DropInfo) -> Bool {
        guard let provider = info.itemProviders(for: [UTType.text]).first else { return false }
        provider.loadObject(ofClass: NSString.self) { object, _ in
            guard let value = object as? String, let id = UUID(uuidString: value) else { return }
            DispatchQueue.main.async {
                if let digit = targetDigit {
                    editor.assignTrayPhoto(id: id, toDigit: digit)
                } else if editor.sliceMode == .posterSlice {
                    editor.assignTrayPhoto(id: id, toDigit: nil)
                } else if let digit = editor.selectedLayerDigit ?? editor.firstEmptyDigit {
                    editor.assignTrayPhoto(id: id, toDigit: digit)
                }
            }
        }
        return true
    }
}
