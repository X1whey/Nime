import XCTest
import UIKit

final class ThemeBackgroundUITests: XCTestCase {
    @MainActor
    func testEmptyCollectionOffersAccessibleWallpaperPickerAction() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-lastImportedArchiveFileName", "", "-lastImportedArchiveDisplayName", ""]
        app.launch()

        let chooseWallpapers = app.buttons["empty-state-import-button"]
        XCTAssertTrue(chooseWallpapers.waitForExistence(timeout: 10))
        XCTAssertTrue(chooseWallpapers.isEnabled)
        XCTAssertTrue(chooseWallpapers.label.contains("Выбрать обои"))
        XCTAssertTrue(app.staticTexts["Здесь пока пусто"].exists)
    }

    @MainActor
    func testPasswordsTabAndNestedHotd0gSettingsAreAvailable() throws {
        let app = XCUIApplication()
        app.launch()
        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.waitForExistence(timeout: 10))

        tapTab(1, in: tabBar)
        XCTAssertTrue(app.staticTexts["Пароли"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["passcode-theme-import-button"].exists)
        XCTAssertTrue(app.buttons["passcode-theme-restore-button"].exists)
        XCTAssertTrue(app.tabBars.buttons["Движок"].exists == false, "The engine is no longer a main tab")

        tapTab(2, in: tabBar)
        let engineSection = app.segmentedControls.buttons["Движок"]
        XCTAssertTrue(engineSection.waitForExistence(timeout: 5))
        engineSection.tap()
        XCTAssertTrue(app.buttons["engine-check-connection-button"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testResetControlAndConfirmationPreferenceAreAvailable() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-lastImportedArchiveFileName", "", "-lastImportedArchiveDisplayName", "", "-confirmReset", "YES"]
        app.launch()
        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.waitForExistence(timeout: 10))
        tapTab(2, in: tabBar)
        let customizationTab = app.segmentedControls.buttons["Кастомизация"]
        XCTAssertTrue(customizationTab.waitForExistence(timeout: 5))
        customizationTab.tap()
        XCTAssertFalse(app.sliders["animation-smoothness-slider"].exists,
                        "Animation timing is controlled by Apple's native SwiftUI animations, not an app-specific slider")
        XCTAssertFalse(app.sliders["glass-transparency-slider"].exists,
                        "Card glass should use the maximum native transparency without a manual slider")
        let generalTab = app.segmentedControls.buttons["Основные"]
        generalTab.tap()

        let confirmationSwitch = app.switches["Подтверждать очистку"]
        for _ in 0..<5 where !confirmationSwitch.isHittable {
            app.scrollViews["settings-scroll-view"].swipeUp()
        }
        XCTAssertTrue(confirmationSwitch.waitForExistence(timeout: 5))
        XCTAssertEqual(confirmationSwitch.value as? String, "1", "Reset confirmation should default to enabled")

        let telegramLink = app.descendants(matching: .any).matching(identifier: "author-telegram-link").firstMatch
        let githubLink = app.descendants(matching: .any).matching(identifier: "project-github-link").firstMatch
        for _ in 0..<10 where !telegramLink.isHittable || !githubLink.isHittable {
            app.scrollViews["settings-scroll-view"].swipeUp()
        }
        XCTAssertTrue(telegramLink.isHittable, "The author Telegram link should be available in General settings")
        XCTAssertTrue(githubLink.isHittable, "The project GitHub link should be available in General settings")

        tapTab(0, in: tabBar)
        let reset = app.buttons["home-reset-button"]
        XCTAssertTrue(reset.waitForExistence(timeout: 5))
        XCTAssertTrue(reset.isEnabled)
        XCTAssertTrue(reset.label.contains("Очистить"))
        let posterBoard = app.buttons["home-posterboard-button"]
        XCTAssertTrue(posterBoard.waitForExistence(timeout: 5))
        XCTAssertTrue(posterBoard.isEnabled)
        XCTAssertTrue(posterBoard.label.contains("PosterBoard"))
    }

    @MainActor
    func testSettingsTitleStartsBelowFloatingHeaderAndBackgroundDragScrolls() throws {
        let app = XCUIApplication()
        app.launch()
        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.waitForExistence(timeout: 10))
        tapTab(2, in: tabBar)

        let headerStatus = app.descendants(matching: .any).matching(identifier: "engine-connection-status").firstMatch
        let settingsPicker = app.segmentedControls["settings-section-picker"]
        let scroll = app.scrollViews["settings-scroll-view"]
        XCTAssertTrue(headerStatus.waitForExistence(timeout: 5))
        XCTAssertTrue(settingsPicker.waitForExistence(timeout: 5))
        XCTAssertGreaterThanOrEqual(settingsPicker.frame.minY, headerStatus.frame.maxY, "Settings content must start below, not underneath, the floating capsule")

        let globalClear = app.buttons["clear-all-wallpapers-button"]
        XCTAssertFalse(globalClear.isHittable, "The lower settings action should begin below the fold")
        XCTAssertTrue(globalClear.waitForExistence(timeout: 5))
        for _ in 0..<8 where !globalClear.isHittable {
            let start = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.025, dy: 0.72))
            let end = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.025, dy: 0.28))
            start.press(forDuration: 0.05, thenDragTo: end)
        }
        XCTAssertTrue(globalClear.isHittable, "Repeated drags beginning on the empty background gutter should scroll the page")
    }

    @MainActor
    func testAllPagesKeepTheirFirstContentBelowTheFloatingHeader() throws {
        let app = XCUIApplication()
        app.launch()
        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.waitForExistence(timeout: 10))

        let pageMarkers: [(Int, XCUIElement)] = [
            (0, app.staticTexts["КОЛЛЕКЦИЯ"]),
            (1, app.staticTexts["Пароли"]),
            (2, app.segmentedControls["settings-section-picker"]),
            (3, app.staticTexts["Журнал"])
        ]
        let headerStatus = app.descendants(matching: .any).matching(identifier: "engine-connection-status").firstMatch
        XCTAssertTrue(headerStatus.waitForExistence(timeout: 5))

        for (index, marker) in pageMarkers {
            tapTab(index, in: tabBar)
            XCTAssertTrue(marker.waitForExistence(timeout: 5), "Page \(index) should expose its first content marker")
            XCTAssertGreaterThanOrEqual(marker.frame.minY, headerStatus.frame.maxY,
                                         "Page \(index) content should begin below the floating header")
        }
    }

    @MainActor
    func testFullClearIsASeparateClearlyLabeledAction() throws {
        let app = XCUIApplication()
        app.launch()
        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.waitForExistence(timeout: 10))
        tapTab(2, in: tabBar)

        let clearAll = app.buttons["clear-all-wallpapers-button"]
        let settingsScroll = app.scrollViews["settings-scroll-view"]
        for _ in 0..<10 where !clearAll.isHittable {
            settingsScroll.swipeUp()
        }
        XCTAssertTrue(clearAll.isHittable, "The global wipe must be discoverable in Settings")
        XCTAssertTrue(clearAll.label.contains("Удалить все обои"))
    }

    @MainActor
    func testLogCanBeCopiedAndEngineStatusIsAccessible() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-saveLogs", "YES"]
        app.launch()
        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.waitForExistence(timeout: 10))

        tapTab(3, in: tabBar)
        let copyButton = app.buttons["copy-log-button"]
        XCTAssertTrue(copyButton.waitForExistence(timeout: 5))
        for _ in 0..<20 where !copyButton.isEnabled {
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        XCTAssertTrue(copyButton.isEnabled, "Startup diagnostics should be copyable")
        copyButton.tap()
        let copiedMessage = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "журнал скопирован")).firstMatch
        XCTAssertTrue(copiedMessage.waitForExistence(timeout: 5), "Copying logs should append a visible confirmation")

        tapTab(2, in: tabBar)
        app.segmentedControls.buttons["Движок"].tap()
        let status = app.descendants(matching: .any).matching(identifier: "engine-connection-status").firstMatch
        XCTAssertTrue(status.waitForExistence(timeout: 5))
        XCTAssertEqual(status.label, "Hotd0g не подключён")
        XCTAssertTrue(app.staticTexts["engine-connection-detail"].exists, "Engine diagnostics should show the last concrete response or a next step")
        XCTAssertTrue(app.buttons["engine-check-connection-button"].exists, "The engine page should expose an actionable retry")
    }

    @MainActor
    func testSettingsRemainReachableAtAccessibilityTextSize() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityM"]
        app.launch()

        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.waitForExistence(timeout: 10), "The app tab bar should appear with accessibility text enabled")
        XCTAssertTrue(app.staticTexts["NIME"].exists, "The brand title should remain visible in the adaptive header")

        tapTab(2, in: tabBar)
        let headerStatus = app.descendants(matching: .any).matching(identifier: "engine-connection-status").firstMatch
        let settingsPicker = app.segmentedControls["settings-section-picker"]
        XCTAssertTrue(headerStatus.waitForExistence(timeout: 5))
        XCTAssertTrue(settingsPicker.waitForExistence(timeout: 5))
        XCTAssertGreaterThanOrEqual(settingsPicker.frame.minY, headerStatus.frame.maxY, "Adaptive heading spacing should account for the larger floating header")
        let customizationTab = app.segmentedControls.buttons["Кастомизация"]
        for _ in 0..<5 where !customizationTab.isHittable {
            app.scrollViews["settings-scroll-view"].swipeUp()
        }
        XCTAssertTrue(customizationTab.isHittable, "Customization section should remain reachable with accessibility text")
        customizationTab.tap()

        XCTAssertFalse(app.sliders["app-text-scale-slider"].exists, "App-specific font scaling has been removed; system Dynamic Type remains supported")
        let themePicker = app.descendants(matching: .any).matching(identifier: "theme-picker").firstMatch
        for _ in 0..<5 where !themePicker.isHittable {
            app.scrollViews["settings-scroll-view"].swipeUp()
        }
        XCTAssertTrue(themePicker.isHittable, "Customization controls should remain reachable with accessibility text")
    }

    @MainActor
    func testCustomAccentPickerAndBrightnessControlAreAvailable() throws {
        let app = XCUIApplication()
        app.launch()
        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.waitForExistence(timeout: 10))
        tapTab(2, in: tabBar)

        let customizationTab = app.segmentedControls.buttons["Кастомизация"]
        XCTAssertTrue(customizationTab.waitForExistence(timeout: 5))
        customizationTab.tap()

        let ownColor = app.segmentedControls.buttons["Свой"]
        for _ in 0..<10 where !ownColor.isHittable {
            app.scrollViews["settings-scroll-view"].swipeUp()
        }
        XCTAssertTrue(ownColor.isHittable)
        ownColor.tap()

        let picker = app.descendants(matching: .any)
            .matching(identifier: "custom-accent-color-picker").firstMatch
        XCTAssertTrue(picker.waitForExistence(timeout: 5), "The native custom color picker should appear")
        let brightness = app.sliders["custom-accent-brightness-slider"]
        XCTAssertTrue(brightness.waitForExistence(timeout: 5), "Custom accent should expose its brightness slider")
        for _ in 0..<6 where !brightness.isHittable {
            app.scrollViews["settings-scroll-view"].swipeUp()
        }
        XCTAssertTrue(brightness.isHittable, "Custom accent brightness should be reachable")
        let oldValue = brightness.value as? String
        brightness.adjust(toNormalizedSliderPosition: 0.45)
        XCTAssertNotEqual(brightness.value as? String, oldValue, "Brightness slider should update custom accent tone")

        // Keep the shared simulator's persisted app preferences isolated for subsequent UI tests.
        let icePreset = app.segmentedControls.buttons["Лёд"]
        if icePreset.isHittable { icePreset.tap() }
    }

    @MainActor
    func testSelectedThemeUpdatesEveryTabImmediately() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-accentPalette", "Лёд"]
        app.launch()

        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.waitForExistence(timeout: 10), "The app tab bar should appear")

        tapTab(0, in: tabBar)
        tapTab(2, in: tabBar)

        let settingsSections = app.segmentedControls.buttons
        let generalTab = settingsSections["Основные"]
        let customizationTab = settingsSections["Кастомизация"]
        XCTAssertTrue(generalTab.waitForExistence(timeout: 5), "General settings should be listed first")
        XCTAssertTrue(generalTab.isSelected, "Settings should open on the General section by default")
        customizationTab.tap()

        let waveSlider = app.sliders["background-wave-intensity-slider"]
        for _ in 0..<8 where !waveSlider.isHittable {
            app.scrollViews["settings-scroll-view"].swipeUp()
        }
        XCTAssertTrue(waveSlider.isHittable, "Wave intensity control should be reachable")
        let initialWaveIntensity = waveSlider.value as? String
        waveSlider.adjust(toNormalizedSliderPosition: 0.68)
        XCTAssertNotEqual(waveSlider.value as? String, initialWaveIntensity, "Wave intensity slider should update the background")

        XCTAssertTrue(generalTab.exists, "General settings subtab should be available")
        for _ in 0..<4 where !generalTab.isHittable {
            app.scrollViews["settings-scroll-view"].swipeDown()
        }
        generalTab.tap()
        let hapticSwitch = app.switches["Тактильный отклик"]
        let settingsScroll = app.scrollViews["settings-scroll-view"]
        for _ in 0..<8 where !hapticSwitch.isHittable {
            settingsScroll.swipeDown()
        }
        XCTAssertTrue(hapticSwitch.exists, "Settings toggles should expose their visible labels to assistive technology")
        customizationTab.tap()

        let sunset = app.segmentedControls.buttons["Закат"]
        XCTAssertTrue(sunset.waitForExistence(timeout: 5), "Theme picker should be available in Settings")
        for _ in 0..<10 where !sunset.isHittable {
            app.scrollViews["settings-scroll-view"].swipeUp()
        }
        XCTAssertTrue(sunset.isHittable, "Theme picker should be reachable in Settings")
        sunset.tap()
        XCTAssertTrue(sunset.isSelected, "Sunset theme should become active immediately")

        let tabIDs = ["tab-home", "tab-passwords", "tab-settings", "tab-logs"]
        for (index, identifier) in tabIDs.enumerated() {
            tapTab(index, in: tabBar)
            let screenshot = app.screenshot()
            let attachment = XCTAttachment(screenshot: screenshot)
            attachment.name = "sunset-theme-\(identifier)"
            attachment.lifetime = .keepAlways
            add(attachment)
            let redExcess = waitForSunsetTheme(in: app)
            XCTAssertGreaterThan(redExcess ?? Int.min, 8,
                                 "Theme color did not propagate to \(identifier); sampled R-B delta=\(redExcess.map(String.init) ?? "no pixel")")
        }
    }

    @MainActor
    private func tapTab(_ index: Int, in tabBar: XCUIElement) {
        let count = max(1, tabBar.buttons.count)
        tabBar.coordinate(withNormalizedOffset: CGVector(dx: (Double(index) + 0.5) / Double(count), dy: 0.5)).tap()
    }

    @MainActor
    private func waitForSunsetTheme(in app: XCUIApplication) -> Int? {
        let deadline = Date().addingTimeInterval(0.55)
        var latest: Int?
        while Date() < deadline {
            latest = redThemePixelExcess(in: app.screenshot().image)
            if let latest, latest > 8 { return latest }
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        return latest
    }

    private func redThemePixelExcess(in image: UIImage) -> Int? {
        guard let cgImage = image.cgImage else { return nil }
        let width = cgImage.width
        let height = cgImage.height
        guard width > 10, height > 10 else { return nil }

        var pixel = [UInt8](repeating: 0, count: 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        let rendered = pixel.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data: bytes.baseAddress,
                                          width: 1,
                                          height: 1,
                                          bitsPerComponent: 8,
                                          bytesPerRow: 4,
                                          space: colorSpace,
                                          bitmapInfo: bitmapInfo) else { return false }
            // Sample the far edge in a safe-area corner, away from cards and wide wave ribbons.
            context.draw(cgImage, in: CGRect(x: 0.485, y: -0.48, width: 1, height: 1))
            return true
        }
        guard rendered else { return nil }
        return Int(pixel[0]) - Int(pixel[2])
    }
}
