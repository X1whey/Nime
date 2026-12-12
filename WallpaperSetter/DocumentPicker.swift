import SwiftUI
import UniformTypeIdentifiers
import UIKit

/// UIKit document picker configured for any file item, so provider-specific
/// type metadata for .tendies cannot prevent selecting the archive.
struct TendiesDocumentPicker: UIViewControllerRepresentable {
    enum Selection {
        case selected(URL)
        case failed(Error)
        case cancelled
    }

    let onFinish: (Selection) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onFinish: onFinish)
    }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: true)
        picker.delegate = context.coordinator
        picker.allowsMultipleSelection = false
        return picker
    }

    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        private let onFinish: (Selection) -> Void

        init(onFinish: @escaping (Selection) -> Void) {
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
