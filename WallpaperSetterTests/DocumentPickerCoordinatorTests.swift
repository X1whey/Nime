import XCTest
import UniformTypeIdentifiers
import UIKit
@testable import WallpaperSetter

@MainActor
final class DocumentPickerCoordinatorTests: XCTestCase {
    func testCancelDelegateReportsCancelledSelection() {
        var wasCancelled = false
        let coordinator = TendiesDocumentPicker.Coordinator { selection in
            if case .cancelled = selection { wasCancelled = true }
        }
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: true)

        coordinator.documentPickerWasCancelled(picker)

        XCTAssertTrue(wasCancelled)
    }

    func testSelectedDocumentDelegateReturnsSelectedURL() {
        let expectedURL = URL(fileURLWithPath: "/tmp/wallpaper.tendies")
        var returnedURL: URL?
        let coordinator = TendiesDocumentPicker.Coordinator { selection in
            if case .selected(let url) = selection { returnedURL = url }
        }
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: true)

        coordinator.documentPicker(picker, didPickDocumentsAt: [expectedURL])

        XCTAssertEqual(returnedURL, expectedURL)
    }

    func testEmptySelectionReportsFailure() {
        var didFail = false
        let coordinator = TendiesDocumentPicker.Coordinator { selection in
            if case .failed = selection { didFail = true }
        }
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: true)

        coordinator.documentPicker(picker, didPickDocumentsAt: [])

        XCTAssertTrue(didFail)
    }
}
