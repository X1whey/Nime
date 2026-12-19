import XCTest
import UIKit

final class ThemeBackgroundUITests: XCTestCase {
    @MainActor
    private func launchApp(extraArguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(ru)", "-AppleLocale", "ru_RU"]
        app.launchArguments += extraArguments
        app.launch()
        return app
    }

    @MainActor
    private func toolButton(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        let direct = app.buttons[identifier]
        if direct.exists { return direct }
        let titles: [String: (String, String)] = [
            "tool-link-wallpapers": ("Обои PosterBoard", "PosterBoard Wallpapers"),
            "tool-link-passcode": ("Темы код-пароля", "Passcode Themes"),
            "tool-link-tweaks": ("Твики и тюнинг", "Tweaks & Tuning"),
            "tool-link-journal": ("Журнал", "Session Log"),
            "tool-link-settings": ("Настройки", "Settings")
        ]
        if let (ru, en) = titles[identifier] {
            return app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ OR label BEGINSWITH %@", ru, en)).firstMatch
        }
        return direct
    }

    @MainActor
    private func tapTool(_ identifier: String, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let link = toolButton(identifier, in: app)
        XCTAssertTrue(link.waitForExistence(timeout: 10), "Tool link \(identifier) should exist", file: file, line: line)
        if !link.isHittable {
            app.scrollViews["tools-scroll-view"].swipeUp()
        }
        link.tap()
    }

    @MainActor
    private func goBack(in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let back = app.buttons["navigation-back-button"]
        XCTAssertTrue(back.waitForExistence(timeout: 5), "Back button should exist", file: file, line: line)
        back.tap()
    }

    @MainActor
    private func openSettingsTab(in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let tab = app.tabBars.buttons["tab-settings"]
        XCTAssertTrue(tab.waitForExistence(timeout: 10), "Settings tab should exist", file: file, line: line)
        tab.tap()
    }

    @MainActor
    func testEmptyCollectionOffersAccessibleWallpaperPickerAction() throws {
        let app = launchApp(extraArguments: ["-lastImportedArchiveFileName", "", "-lastImportedArchiveDisplayName", ""])

        tapTool("tool-link-wallpapers", in: app)
        let chooseWallpapers = app.buttons["empty-state-import-button"]
        XCTAssertTrue(chooseWallpapers.waitForExistence(timeout: 10))
        XCTAssertTrue(chooseWallpapers.isEnabled)
        XCTAssertTrue(chooseWallpapers.label.contains("Выбрать обои"))
        XCTAssertTrue(app.staticTexts["Здесь пока пусто"].exists)
    }

    @MainActor
    func testPasswordsToolAndEngineSettingsAreAvailable() throws {
        let app = launchApp()
        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.waitForExistence(timeout: 10))

        tapTool("tool-link-passcode", in: app)
        XCTAssertTrue(app.staticTexts["Пароли"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["passcode-editor-import-row"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["passcode-editor-restore-button"].exists)
        XCTAssertFalse(tabBar.buttons["passcode"].exists, "Passcode themes live inside Tools, not in the main tab bar")

        goBack(in: app)
        openSettingsTab(in: app)
        let engineSection = app.segmentedControls.buttons["settings-section-engine"]
        XCTAssertTrue(engineSection.waitForExistence(timeout: 5))
        engineSection.tap()
        XCTAssertTrue(app.buttons["engine-check-connection-button"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testJournalToolProvidesCopyAndClearActions() throws {
        let app = launchApp(extraArguments: ["-saveLogs", "YES"])
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 10))

        tapTool("tool-link-journal", in: app)
        XCTAssertTrue(app.staticTexts["Журнал"].waitForExistence(timeout: 5))
        let copyButton = app.buttons["copy-log-button"]
        XCTAssertTrue(copyButton.waitForExistence(timeout: 5))
        for _ in 0..<20 where !copyButton.isEnabled {
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        XCTAssertTrue(copyButton.isEnabled, "Startup diagnostics should be copyable")
        copyButton.tap()
        let copiedMessage = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "журнал скопирован")).firstMatch
        XCTAssertTrue(copiedMessage.waitForExistence(timeout: 5), "Copying logs should append a visible confirmation")
        XCTAssertTrue(app.buttons["clear-log-button"].exists)
    }

    @MainActor
    func testResetControlAndConfirmationPreferenceAreAvailable() throws {
        let app = launchApp(extraArguments: ["-lastImportedArchiveFileName", "", "-lastImportedArchiveDisplayName", "", "-confirmReset", "YES"])
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 10))

        tapTool("tool-link-wallpapers", in: app)
        let reset = app.buttons["home-reset-button"]
        XCTAssertTrue(reset.waitForExistence(timeout: 5))
        XCTAssertTrue(reset.isEnabled)
        XCTAssertTrue(reset.label.contains("Очистить"))
        let posterBoard = app.buttons["home-posterboard-button"]
        XCTAssertTrue(posterBoard.waitForExistence(timeout: 5))
        XCTAssertTrue(posterBoard.isEnabled)
        XCTAssertTrue(posterBoard.label.contains("PosterBoard"))

        goBack(in: app)
        openSettingsTab(in: app)
        let generalTab = app.segmentedControls.buttons["settings-section-general"]
        XCTAssertTrue(generalTab.waitForExistence(timeout: 5))
        generalTab.tap()

        let confirmationSwitch = app.switches["Подтверждать очистку"]
        for _ in 0..<5 where !confirmationSwitch.isHittable {
            app.scrollViews["settings-scroll-view"].swipeUp()
        }
        XCTAssertTrue(confirmationSwitch.waitForExistence(timeout: 5))
        XCTAssertEqual(confirmationSwitch.value as? String, "1", "Reset confirmation should default to enabled")

        let aboutTab = app.segmentedControls.buttons["settings-section-about"]
        for _ in 0..<5 where !aboutTab.isHittable {
            app.scrollViews["settings-scroll-view"].swipeDown()
        }
        aboutTab.tap()
        let telegramLink = app.descendants(matching: .any).matching(identifier: "about-telegram-link").firstMatch
        for _ in 0..<10 where !telegramLink.isHittable {
            app.scrollViews["settings-scroll-view"].swipeUp()
        }
        XCTAssertTrue(telegramLink.isHittable, "The author Telegram link should be available in About settings")
    }

    @MainActor
    func testSettingsTitleStartsBelowFloatingHeaderAndBackgroundDragScrolls() throws {
        let app = launchApp()
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 10))
        openSettingsTab(in: app)

        let headerStatus = app.descendants(matching: .any).matching(identifier: "engine-connection-status").firstMatch
        let settingsPicker = app.segmentedControls["settings-section-picker"]
        let scroll = app.scrollViews["settings-scroll-view"]
        XCTAssertTrue(headerStatus.waitForExistence(timeout: 5))
        XCTAssertTrue(settingsPicker.waitForExistence(timeout: 5))
        XCTAssertGreaterThanOrEqual(settingsPicker.frame.minY, headerStatus.frame.maxY, "Settings content must start below, not underneath, the floating capsule")

        let globalClear = app.buttons["clear-all-wallpapers-button"]
        XCTAssertTrue(globalClear.waitForExistence(timeout: 5))
        for _ in 0..<8 where !globalClear.isHittable {
            let start = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.025, dy: 0.72))
            let end = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.025, dy: 0.28))
            start.press(forDuration: 0.05, thenDragTo: end)
        }
        XCTAssertTrue(globalClear.isHittable, "The lower settings action should be reachable after scrolling, or already visible on larger screens")
    }

    @MainActor
    func testAllPagesKeepTheirFirstContentBelowTheFloatingHeader() throws {
        let app = launchApp()
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 10))

        let headerStatus = app.descendants(matching: .any).matching(identifier: "engine-connection-status").firstMatch
        XCTAssertTrue(headerStatus.waitForExistence(timeout: 5))

        let toolsMarker = app.staticTexts["ИНСТРУМЕНТЫ"]
        XCTAssertTrue(toolsMarker.waitForExistence(timeout: 5))
        XCTAssertGreaterThanOrEqual(toolsMarker.frame.minY, headerStatus.frame.maxY)

        let toolPages: [(String, String)] = [
            ("tool-link-wallpapers", "КОЛЛЕКЦИЯ"),
            ("tool-link-passcode", "Пароли"),
            ("tool-link-journal", "Журнал")
        ]
        for (link, markerText) in toolPages {
            tapTool(link, in: app)
            let marker = app.staticTexts[markerText]
            XCTAssertTrue(marker.waitForExistence(timeout: 5), "\(link) should expose \(markerText)")
            XCTAssertGreaterThanOrEqual(marker.frame.minY, headerStatus.frame.maxY,
                                        "\(link) content should begin below the floating header")
            goBack(in: app)
        }

        openSettingsTab(in: app)
        let settingsMarker = app.segmentedControls["settings-section-picker"]
        XCTAssertTrue(settingsMarker.waitForExistence(timeout: 5))
        XCTAssertGreaterThanOrEqual(settingsMarker.frame.minY, headerStatus.frame.maxY)
    }

    @MainActor
    func testFullClearIsASeparateClearlyLabeledAction() throws {
        let app = launchApp()
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 10))
        openSettingsTab(in: app)

        let clearAll = app.buttons["clear-all-wallpapers-button"]
        let settingsScroll = app.scrollViews["settings-scroll-view"]
        for _ in 0..<10 where !clearAll.isHittable {
            settingsScroll.swipeUp()
        }
        XCTAssertTrue(clearAll.isHittable, "The global wipe must be discoverable in Settings")
        XCTAssertTrue(clearAll.label.contains("Удалить все обои"))
    }

    @MainActor
    func testEngineStatusIsAccessibleFromSettings() throws {
        let app = launchApp()
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 10))
        openSettingsTab(in: app)
        let engineSection = app.segmentedControls.buttons["settings-section-engine"]
        XCTAssertTrue(engineSection.waitForExistence(timeout: 5))
        engineSection.tap()
        let status = app.descendants(matching: .any).matching(identifier: "engine-connection-status").firstMatch
        XCTAssertTrue(status.waitForExistence(timeout: 5))
        XCTAssertFalse(status.label.isEmpty)
        XCTAssertTrue(app.staticTexts["engine-connection-detail"].waitForExistence(timeout: 5), "Engine diagnostics should show the last concrete response or a next step")
        XCTAssertTrue(app.buttons["engine-check-connection-button"].exists, "The engine page should expose an actionable retry")
    }

    @MainActor
    func testSettingsRemainReachableAtAccessibilityTextSize() throws {
        let app = launchApp(extraArguments: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityM"])

        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.waitForExistence(timeout: 10), "The app tab bar should appear with accessibility text enabled")

        openSettingsTab(in: app)
        let headerStatus = app.descendants(matching: .any).matching(identifier: "engine-connection-status").firstMatch
        let settingsPicker = app.segmentedControls["settings-section-picker"]
        XCTAssertTrue(headerStatus.waitForExistence(timeout: 5))
        XCTAssertTrue(settingsPicker.waitForExistence(timeout: 5))
        XCTAssertGreaterThanOrEqual(settingsPicker.frame.minY, headerStatus.frame.maxY, "Adaptive heading spacing should account for the larger floating header")
        let customizationTab = app.segmentedControls.buttons["settings-section-customization"]
        for _ in 0..<5 where !customizationTab.isHittable {
            app.scrollViews["settings-scroll-view"].swipeUp()
        }
        XCTAssertTrue(customizationTab.isHittable, "Customization section should remain reachable with accessibility text")
        customizationTab.tap()

        XCTAssertFalse(app.sliders["app-text-scale-slider"].exists, "App-specific font scaling has been removed; system Dynamic Type remains supported")
        let waveSlider = app.sliders["background-wave-intensity-slider"]
        for _ in 0..<5 where !waveSlider.isHittable {
            app.scrollViews["settings-scroll-view"].swipeUp()
        }
        XCTAssertTrue(waveSlider.isHittable, "Customization controls should remain reachable with accessibility text")
    }

    @MainActor
    func testCustomAccentPickerAndWaveControlAreAvailable() throws {
        let app = launchApp()
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 10))
        openSettingsTab(in: app)

        let customizationTab = app.segmentedControls.buttons["settings-section-customization"]
        XCTAssertTrue(customizationTab.waitForExistence(timeout: 5))
        customizationTab.tap()

        let picker = app.descendants(matching: .any)
            .matching(identifier: "custom-accent-color-picker").firstMatch
        XCTAssertTrue(picker.waitForExistence(timeout: 5), "The native custom color picker should appear")

        let waveSlider = app.sliders["background-wave-intensity-slider"]
        for _ in 0..<8 where !waveSlider.isHittable {
            app.scrollViews["settings-scroll-view"].swipeUp()
        }
        XCTAssertTrue(waveSlider.isHittable, "Wave intensity control should be reachable")
        let initialWaveIntensity = waveSlider.value as? String
        waveSlider.adjust(toNormalizedSliderPosition: 0.68)
        XCTAssertNotEqual(waveSlider.value as? String, initialWaveIntensity, "Wave intensity slider should update the background")
    }
}
