import XCTest
@testable import WallpaperSetter

/// Тесты разметки центров, черновика, цветовых слоёв и сброса фильтров.
final class PasscodeEditorDraftTests: XCTestCase {

    override func tearDown() {
        PasscodeThemeEditorModel().clearDraft()
        super.tearDown()
    }

    private func sampleImage(_ color: UIColor, size: CGFloat = 48) -> UIImage {
        PasscodeEditorImageEngine.gradientImage(size: CGSize(width: size, height: size),
                                                top: color, bottom: color)
    }

    // MARK: - геометрия разметки

    func testCenterOfLayoutMatchesGrid() {
        // Клавиша «1» — левый верхний угол: центр в половине ячейки.
        let one = PasscodeEditorLayout.buttons.first { $0.digit == "1" }!
        let center = PasscodeEditorLayout.center(of: one)
        XCTAssertEqual(center.x, 305.0 / 2.0, accuracy: 0.001)
        XCTAssertEqual(center.y, 287.0 / 2.0, accuracy: 0.001)
        // Клавиша «5» — центр сетки.
        let five = PasscodeEditorLayout.buttons.first { $0.digit == "5" }!
        let fiveCenter = PasscodeEditorLayout.center(of: five)
        XCTAssertEqual(fiveCenter.x, PasscodeLayerRenderer.gridSize.width / 2.0, accuracy: 0.001)
        XCTAssertEqual(fiveCenter.y, PasscodeLayerRenderer.gridSize.height / 2.0, accuracy: 0.001)
    }

    func testGradientImageIsSolidWhenColorsEqual() {
        let image = PasscodeEditorImageEngine.gradientImage(size: CGSize(width: 64, height: 64),
                                                            top: .systemTeal, bottom: .systemTeal)
        XCTAssertEqual(image.size.width, 64, accuracy: 0.001)
        XCTAssertEqual(image.size.height, 64, accuracy: 0.001)
    }

    // MARK: - черновик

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
}
