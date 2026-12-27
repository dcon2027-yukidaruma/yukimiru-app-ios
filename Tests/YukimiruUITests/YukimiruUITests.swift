import XCTest

@MainActor
final class YukimiruUITests: XCTestCase {
    func testFirstLaunchWelcomeAppearsOnlyOnce() {
        let app = launch()
        let continueButton = app.buttons["welcome.continue"]
        XCTAssertTrue(continueButton.waitForExistence(timeout: 8))
        XCTAssertEqual(continueButton.label, "続ける")
        XCTAssertTrue(app.staticTexts["ユキミルへようこそ"].exists)
        capture("First launch welcome")
        continueButton.tap()
        XCTAssertTrue(app.staticTexts["屋根雪のようす"].waitForExistence(timeout: 5))

        app.terminate()
        app.launch()
        XCTAssertTrue(app.staticTexts["屋根雪のようす"].waitForExistence(timeout: 8))
        XCTAssertFalse(continueButton.exists)
        XCTAssertFalse(app.buttons["使い方"].exists)
        XCTAssertFalse(app.navigationBars.firstMatch.isHittable)
    }

    func testSourceSwipeAndSampleForecast() {
        let app = launchAndDismissGuide()
        let measured = app.buttons["実測"]
        let demo = app.buttons["デモ・再生"]
        XCTAssertTrue(measured.isSelected)
        XCTAssertTrue(weather("気温、-5.4度", in: app).waitForExistence(timeout: 8))
        XCTAssertTrue(text(startingWith: "積雪深、未校正", in: app).exists)
        app.staticTexts["屋根雪のようす"].swipeRight()
        XCTAssertTrue(demo.isSelected)
        let roof = app.descendants(matching: .any)["roof.scene"].firstMatch
        XCTAssertTrue(roof.waitForExistence(timeout: 8))
        XCTAssertEqual(roof.value as? String, "積雪深 48 センチメートル")
        for control in ["zoomIn", "zoomOut", "reset", "rotate"] {
            XCTAssertFalse(app.buttons["roof.camera.\(control)"].exists)
        }
        let sampleWeather = app.staticTexts["overview.weather"]
        let snowDepth = text(startingWith: "積雪深、", in: app)
        XCTAssertTrue(sampleWeather.exists && snowDepth.exists)
        XCTAssertLessThan(sampleWeather.frame.midX, snowDepth.frame.midX)
        capture("Overview on iPhone")

        let overview = app.scrollViews["overview.scroll"]
        let hourlyChart = app.staticTexts["3時間ごとの予想降雪量（cm）"]
        reveal(hourlyChart, in: overview)
        let sevenDays = app.buttons["7日間"]
        reveal(sevenDays, in: overview, towardTop: true)
        sevenDays.tap()
        XCTAssertTrue(sevenDays.isSelected)
        XCTAssertTrue(app.staticTexts["日付"].waitForExistence(timeout: 5))

        XCTAssertTrue(app.staticTexts["新潟県長岡市周辺"].exists)
        XCTAssertFalse(app.buttons["気象データの出典"].exists)

        let measuredTabCenter = measured.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let demoTabCenter = demo.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        measuredTabCenter.press(forDuration: 0.05, thenDragTo: demoTabCenter)
        XCTAssertTrue(measured.isSelected)
        XCTAssertTrue(weather("気温、-5.4度", in: app).waitForExistence(timeout: 8))

        app.tabBars.buttons["設定"].tap()
        XCTAssertTrue(app.staticTexts["積雪深の設定"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["Open-Meteo"].firstMatch.exists)
    }

    func testHistoryFiltersAndPagesKeepSampleSourceAcrossTabs() {
        let appearance = XCUIDevice.shared.appearance
        XCUIDevice.shared.appearance = .dark
        defer { XCUIDevice.shared.appearance = appearance }
        let app = launchAndDismissGuide()
        app.buttons["デモ・再生"].tap()
        app.tabBars.buttons["履歴"].tap()
        XCTAssertTrue(app.staticTexts["計測の履歴"].waitForExistence(timeout: 8))
        let mode = app.buttons["表示データ"]
        XCTAssertEqual(mode.value as? String, "サンプルデータ")

        app.buttons["グラフの項目"].tap()
        tapMenuItem("気温・湿度 / 湿度", in: app)
        XCTAssertEqual(app.buttons["グラフの項目"].value as? String, "気温・湿度 / 湿度")

        let history = app.scrollViews["history.scroll"]
        let start = app.buttons["開始日"]
        reveal(start, in: history)
        start.tap()
        XCTAssertTrue(start.isSelected)
        XCTAssertFalse(app.navigationBars["開始日"].exists)

        let end = app.buttons["終了日"]
        reveal(end, in: history)
        end.tap()
        XCTAssertTrue(end.isSelected)
        let applyDate = history.buttons["history.date.apply"]
        reveal(applyDate, in: history)
        XCTAssertEqual(history.buttons.matching(identifier: "history.date.apply").count, 1)
        applyDate.tap()
        XCTAssertEqual(start.value as? String, "指定なし")
        XCTAssertNotEqual(end.value as? String, "指定なし")
        XCTAssertFalse(applyDate.exists)

        let clearDates = app.buttons["期間を解除"]
        reveal(clearDates, in: history)
        clearDates.tap()
        XCTAssertEqual(end.value as? String, "指定なし")

        let next = app.buttons["次へ"]
        reveal(next, in: history)
        next.tap()
        let count = app.staticTexts["26–49 / 49件"]
        reveal(count, in: history)
        XCTAssertTrue(count.isHittable)

        // Paging returns to the section heading, while revealing the count scrolls back to the footer.
        let filter = app.buttons["取得状態"]
        reveal(filter, in: history, towardTop: true)
        XCTAssertEqual(filter.value as? String, "すべて")
        XCTAssertLessThanOrEqual(filter.frame.height, 45, "The default status should fit on a single line")
        capture("History status - all")
        filter.tap()
        tapMenuItem("取得エラー", in: app)
        XCTAssertTrue(app.staticTexts["該当する記録がありません。"].waitForExistence(timeout: 8))
        XCTAssertEqual(filter.value as? String, "取得エラー")
        XCTAssertLessThanOrEqual(filter.frame.height, 45, "The longer status should fit on a single line")
        reveal(filter, in: history, towardTop: true)
        capture("History status - read error")

        mode.tap()
        tapMenuItem("再生データ", in: app)
        app.tabBars.buttons["概要"].tap()
        XCTAssertEqual(app.buttons["表示データ"].value as? String, "再生データ")
        XCTAssertTrue(weather("気温、-3.2度", in: app).waitForExistence(timeout: 8))
        app.staticTexts["屋根雪のようす"].swipeLeft()
        XCTAssertTrue(app.buttons["実測"].isSelected)
        XCTAssertTrue(weather("気温、-5.4度", in: app).waitForExistence(timeout: 8))
    }

    func testSettingsSaveAndRestoreMeasuredReferenceDistance() {
        let appearance = XCUIDevice.shared.appearance
        XCUIDevice.shared.appearance = .dark
        defer { XCUIDevice.shared.appearance = appearance }
        let app = launchAndDismissGuide()
        app.tabBars.buttons["設定"].tap()
        let field = app.textFields["settings.roof.measured.distance"]
        let settings = app.scrollViews["settings.scroll"]
        reveal(field, in: settings)
        field.tap()
        field.typeText("150")
        let keyboardDone = app.buttons["完了"]
        XCTAssertTrue(keyboardDone.waitForExistence(timeout: 5))
        keyboardDone.tap()

        let save = app.buttons["settings.roof.measured.save"]
        reveal(save, in: settings)
        capture("Settings save button - dark")
        save.tap()
        XCTAssertTrue(text(startingWith: "センサーの向き（鉛直下向き）と基準距離を確認し", in: app).waitForExistence(timeout: 5))

        let confirmation = app.buttons["settings.roof.measured.confirmation"]
        reveal(confirmation, in: settings, towardTop: true)
        confirmation.tap()
        XCTAssertEqual(confirmation.value as? String, "確認済み")
        reveal(save, in: settings)
        save.tap()
        XCTAssertTrue(app.staticTexts["設定を保存しました。次回計測から反映します。"].waitForExistence(timeout: 5))

        app.terminate()
        app.launch()
        let settingsTab = app.tabBars.buttons["設定"]
        XCTAssertTrue(settingsTab.waitForExistence(timeout: 8))
        settingsTab.tap()
        reveal(field, in: settings)
        XCTAssertEqual(field.value as? String, "150")
    }

    private func launch() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["YUKIMIRU_UI_TEST_SESSION"] = UUID().uuidString
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launch()
        return app
    }

    private func launchAndDismissGuide() -> XCUIApplication {
        let app = launch()
        let continueButton = app.buttons["welcome.continue"]
        XCTAssertTrue(continueButton.waitForExistence(timeout: 8))
        continueButton.tap()
        XCTAssertTrue(app.buttons["実測"].waitForExistence(timeout: 5))
        return app
    }

    private func text(startingWith prefix: String, in app: XCUIApplication) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
    }

    private func weather(_ label: String, in app: XCUIApplication) -> XCUIElement {
        app.staticTexts.matching(identifier: "overview.weather")
            .matching(NSPredicate(format: "label == %@", label)).firstMatch
    }

    private func tapMenuItem(_ title: String, in app: XCUIApplication) {
        let item = app.descendants(matching: .any)[title].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 5))
        item.tap()
    }

    private func capture(_ title: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = title
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func reveal(
        _ element: XCUIElement, in scroll: XCUIElement, towardTop: Bool = false,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertTrue(scroll.waitForExistence(timeout: 8), file: file, line: line)
        for _ in 0..<8 {
            if element.isHittable { return }
            // Keep the drag at the scroll margin so the roof's gesture recognizers do not claim it.
            let start = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: towardTop ? 0.23 : 0.82))
            let end = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: towardTop ? 0.82 : 0.23))
            start.press(forDuration: 0.01, thenDragTo: end)
        }
        XCTAssertTrue(element.isHittable, "Could not reveal \(element)", file: file, line: line)
    }
}
