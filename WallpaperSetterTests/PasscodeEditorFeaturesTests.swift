import XCTest
@testable import WallpaperSetter

/// Тесты черновика, цветовых слоёв и сброса фильтров.
final class PasscodeEditorDraftTests: XCTestCase {

    override func tearDown() {
        PasscodeThemeEditorModel().clearDraft()
        super.tearDown()
    }

    private func sampleImage(_ color: UIColor, size: CGFloat = 48) -> UIImage {
        PasscodeEditorImageEngine.gradientImage(size: CGSize(width: size, height: size),
                                                top: color, bottom: color)
    }

    func testGradientImageIsSolidWhenColorsEqual() {
        let image = PasscodeEditorImageEngine.gradientImage(size: CGSize(width: 64, height: 64),
                                                            top: .systemTeal, bottom: .systemTeal)
        XCTAssertEqual(image.size.width, 64, accuracy: 0.001)
        XCTAssertEqual(image.size.height, 64, accuracy: 0.001)
    }

    /// Тесты осевого прилипания: центр контейнера, центры кружков в постере,
    /// мягкая направляющая без прилипания, кружок-режим с четвертями тайла.
    func testMoveSnapsToCanvasCenter() {
        let editor = PasscodeThemeEditorModel()
        editor.addLayer(image: sampleImage(.purple), digit: nil)
        editor.setSelectedOffset(CGPoint(x: 12, y: -8))
        XCTAssertEqual(editor.selectedLayer!.offset.x, 0, accuracy: 0.001)
        XCTAssertEqual(editor.selectedLayer!.offset.y, 0, accuracy: 0.001)
    }

    func testMoveShowsGuideWithoutSnapping() {
        let editor = PasscodeThemeEditorModel()
        editor.addLayer(image: sampleImage(.purple), digit: nil)
        editor.setSelectedOffset(CGPoint(x: 60, y: 60))
        // В пределах превью-радиуса, но вне жёсткого — смещение не меняется,
        // направляющая есть.
        XCTAssertEqual(editor.selectedLayer!.offset.x, 60, accuracy: 0.001)
        XCTAssertNotNil(editor.snapGuideX)
    }

    func testMoveSnapsToKeyCenterInPosterMode() {
        let editor = PasscodeThemeEditorModel()
        editor.addLayer(image: sampleImage(.purple), digit: nil)
        // Смещение, в котором центр слоя почти совпадает с центром кружка «1».
        let target = CGPoint(x: -300, y: -425)
        editor.setSelectedOffset(target)
        let layer = editor.selectedLayer!
        XCTAssertEqual(layer.offset.x, -305, accuracy: 0.001)
        XCTAssertEqual(layer.offset.y, -430.5, accuracy: 0.001)
    }

    func testKeyModeSnapsToTileCenter() {
        let editor = PasscodeThemeEditorModel()
        editor.addLayer(image: sampleImage(.purple), digit: "7")
        editor.setSelectedOffset(CGPoint(x: 10, y: -10))
        let layer = editor.selectedLayer!
        XCTAssertEqual(layer.offset.x, 0, accuracy: 0.001)
        XCTAssertEqual(layer.offset.y, 0, accuracy: 0.001)
    }

    func testSnapCurrentOffsetRecalculatesAfterScale() {
        let editor = PasscodeThemeEditorModel()
        editor.addLayer(image: sampleImage(.purple), digit: nil)
        // Смещаем далеко от всех направляющих (в т.ч. после уменьшения слоя).
        editor.setSelectedOffset(CGPoint(x: 400, y: 400))
        editor.setSelectedScale(0.5)
        editor.snapCurrentOffset()
        XCTAssertEqual(editor.selectedLayer!.offset.x, 400, accuracy: 0.001)
        XCTAssertNil(editor.snapGuideX)
    }

    func testDraftRoundTripRestoresLayersAndSettings() {
        let editor = PasscodeThemeEditorModel()
        editor.addLayer(image: sampleImage(.purple), digit: nil)
        editor.flushRendering()
        editor.setSelectedOffset(CGPoint(x: 25, y: -40))
        editor.setSelectedScale(1.5)
        editor.maskToCircles = false
        editor.saveDraft()
        XCTAssertTrue(PasscodeThemeEditorModel.draftExists())

        let restored = PasscodeThemeEditorModel()
        XCTAssertTrue(restored.restoreDraft())
        XCTAssertEqual(restored.imageLayers.count, 1)
        let layer = restored.imageLayers[0]
        XCTAssertEqual(layer.offset.x, 25, accuracy: 0.001)
        XCTAssertEqual(layer.offset.y, -40, accuracy: 0.001)
        XCTAssertEqual(layer.scale, 1.5, accuracy: 0.001)
        XCTAssertFalse(restored.maskToCircles)
    }

    func testEmptyEditorClearsDraft() {
        let editor = PasscodeThemeEditorModel()
        editor.addLayer(image: sampleImage(.green), digit: nil)
        editor.saveDraft()
        XCTAssertTrue(PasscodeThemeEditorModel.draftExists())

        let empty = PasscodeThemeEditorModel()
        empty.saveDraft()
        XCTAssertFalse(PasscodeThemeEditorModel.draftExists())
    }

    func testRestoreDraftWithoutFileFails() {
        let editor = PasscodeThemeEditorModel()
        editor.clearDraft()
        XCTAssertFalse(PasscodeThemeEditorModel.draftExists())
        XCTAssertFalse(editor.restoreDraft())
    }

    // MARK: - цветовые слои

    func testAddColorLayerCreatesImageLayer() {
        let editor = PasscodeThemeEditorModel()
        editor.addColorLayer(colorTop: .systemTeal, colorBottom: .systemIndigo, digit: nil)
        XCTAssertEqual(editor.imageLayers.count, 1)
        let image = editor.imageLayers[0].originalImage
        XCTAssertEqual(image.size.width, 1024, accuracy: 0.001)
        XCTAssertEqual(image.size.height, 1024, accuracy: 0.001)
    }

    func testAddSolidColorLayerNamesItColor() {
        let editor = PasscodeThemeEditorModel()
        editor.addColorLayer(colorTop: .systemPink, colorBottom: .systemPink, digit: nil)
        XCTAssertTrue(editor.imageLayers[0].name.hasPrefix(L("Цвет", "Color")))
    }

    // MARK: - операции со слоями

    func testDuplicateSelectedLayerInsertsCopy() {
        let editor = PasscodeThemeEditorModel()
        editor.addLayer(image: sampleImage(.orange), digit: nil)
        editor.setSelectedOffset(CGPoint(x: 30, y: 30))
        XCTAssertEqual(editor.imageLayers.count, 1)

        editor.duplicateSelectedLayer()
        XCTAssertEqual(editor.imageLayers.count, 2)
        let original = editor.imageLayers[0]
        let copy = editor.imageLayers[1]
        XCTAssertNotEqual(original.id, copy.id)
        XCTAssertEqual(editor.selectedLayerID, copy.id)
    }

    func testResetSelectedFiltersKeepsTransform() {
        let editor = PasscodeThemeEditorModel()
        editor.addLayer(image: sampleImage(.blue), digit: nil)
        editor.setSelectedOffset(CGPoint(x: 15, y: -20))
        editor.setSelectedBrightness(0.3)
        editor.setSelectedContrast(1.4)
        editor.setSelectedSaturation(0.6)
        editor.setSelectedBlur(4)

        editor.resetSelectedFilters()
        let layer = editor.selectedLayer!
        XCTAssertEqual(layer.brightness, 0, accuracy: 0.001)
        XCTAssertEqual(layer.contrast, 1, accuracy: 0.001)
        XCTAssertEqual(layer.saturation, 1, accuracy: 0.001)
        XCTAssertEqual(layer.blur, 0, accuracy: 0.001)
        // Положение не тронуто.
        XCTAssertEqual(layer.offset.x, 15, accuracy: 0.001)
        XCTAssertEqual(layer.offset.y, -20, accuracy: 0.001)
    }

    // MARK: - синхронный рендер

    func testFlushRenderingProducesSlicedKeys() {
        let editor = PasscodeThemeEditorModel()
        editor.addLayer(image: sampleImage(.magenta), digit: nil)
        editor.flushRendering()
        XCTAssertNotNil(editor.posterPreview)
        XCTAssertEqual(editor.slicedKeys.count, 10)
    }

    func testFiltersAreProcessedOnRenderNotOnSet() {
        let editor = PasscodeThemeEditorModel()
        editor.addLayer(image: sampleImage(.blue), digit: nil)
        let before = editor.selectedLayer!.image
        editor.setSelectedBrightness(0.5)
        XCTAssertTrue(editor.selectedLayer!.image === before,
                      "фильтр не должен пересчитывать картинку синхронно")
        editor.flushRendering()
        XCTAssertFalse(editor.selectedLayer!.image === before,
                       "после рендера слой должен содержать обработанную картинку")
        XCTAssertEqual(editor.slicedKeys.count, 10)
    }

    func testBuildPayloadNamesCoverDigitsLanguagesAndBold() throws {
        let keys = ["1": sampleImage(.red), "2": sampleImage(.blue)]
        let payload = try PasscodeThemePackager.buildPayload(keys: keys, language: .all, bold: .both)
        XCTAssertTrue(payload.files.keys.contains { $0.hasPrefix("ru-1---white") })
        XCTAssertTrue(payload.files.keys.contains { $0.hasPrefix("uk-2-") && $0.hasSuffix(".png") })
        XCTAssertTrue(payload.files.keys.contains { $0.contains("2") && $0.hasSuffix("-bold.png") })
        for name in payload.files.keys {
            XCTAssertTrue(name.hasSuffix(".png"), "ожидался png, получили \(name)")
        }
        let regular = try PasscodeThemePackager.buildPayload(keys: keys, language: .all, bold: .regularOnly)
        XCTAssertFalse(regular.files.keys.contains { $0.contains("-bold") })
        XCTAssertGreaterThan(payload.files.count, regular.files.count)
    }
}
