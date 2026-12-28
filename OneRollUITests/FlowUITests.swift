import XCTest

@MainActor
final class FlowUITests: XCTestCase {
    private func keep(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func launch(_ demo: String) -> XCUIApplication {
        executionTimeAllowance = 900
        let app = XCUIApplication()
        app.launchArguments = ["-demo", demo]
        app.launch()
        return app
    }

    private func capture(_ demo: String, _ button: String, _ name: String) {
        let app = launch(demo)
        XCTAssertTrue(app.buttons[button].waitForExistence(timeout: 120))
        sleep(3)
        keep(app, name)
    }

    func test01Sheet() { capture("sheet", "share-sheet", "store-01-sheet") }
    func test02Camera() { capture("camera", "shutter", "store-02-camera") }
    func test03Batch() { capture("batch", "batch-start", "store-03-batch") }
    func test04Films() { capture("films", "open-camera", "store-04-films") }
    func test05Roll() { capture("roll", "develop", "store-05-roll") }

    func test06Editor() {
        let app = launch("editor")
        XCTAssertTrue(app.images["edit-preview"].waitForExistence(timeout: 120))
        sleep(1)
        keep(app, "store-06-editor")
    }

    func test07Stats() {
        let app = launch("stats")
        XCTAssertTrue(app.buttons["settings"].waitForExistence(timeout: 120))
        let summary = app.descendants(matching: .any).matching(identifier: "statistics").firstMatch
        XCTAssertTrue(summary.waitForExistence(timeout: 30))
        sleep(1)
        keep(app, "store-07-stats")
    }

    func test08Paywall() { capture("paywall", "close-paywall", "store-08-paywall") }

    private func localized(_ language: String, _ locale: String, _ tag: String) {
        let screens = [("sheet", "share-sheet", "01-sheet"), ("camera", "shutter", "02-camera"),
                       ("batch", "batch-start", "03-batch"), ("films", "open-camera", "04-films"),
                       ("roll", "develop", "05-roll"), ("editor", "edit-preview", "06-editor"),
                       ("stats", "statistics", "07-stats"), ("paywall", "close-paywall", "08-paywall")]
        for (demo, ready, page) in screens {
            executionTimeAllowance = 900
            let app = XCUIApplication()
            app.launchArguments = ["-demo", demo, "-AppleLanguages", "(\(language))", "-AppleLocale", locale]
            app.launch()
            XCTAssertTrue(app.descendants(matching: .any).matching(identifier: ready).firstMatch.waitForExistence(timeout: 120), demo)
            sleep(3)
            keep(app, "store-\(tag)-\(page)")
            app.terminate()
        }
    }

    func testChineseScreens() { localized("zh-Hans", "zh_CN", "zh") }
    func testJapaneseScreens() { localized("ja", "ja_JP", "ja") }

    func testCaptureUsesOneFrame() {
        let app = launch("camera")
        let shutter = app.buttons["shutter"]
        XCTAssertTrue(shutter.waitForExistence(timeout: 120))
        let counter = app.buttons["counter"]
        XCTAssertEqual(counter.value as? String, "22 / 36")
        shutter.tap()
        let updated = NSPredicate(format: "value == %@", "21 / 36")
        let change = XCTNSPredicateExpectation(predicate: updated, object: counter)
        XCTAssertEqual(XCTWaiter.wait(for: [change], timeout: 60), .completed)
    }

    func testAlbumOpensEditor() {
        let app = launch("stats")
        let album = app.buttons["album"]
        XCTAssertTrue(album.waitForExistence(timeout: 120))
        if !album.isHittable { app.swipeUp() }
        album.tap()
        let photo = app.buttons.matching(identifier: "album-photo").firstMatch
        XCTAssertTrue(photo.waitForExistence(timeout: 30))
        photo.tap()
        XCTAssertTrue(app.images["edit-preview"].waitForExistence(timeout: 60))
    }

    func testEarlyDevelopment() {
        let app = launch("roll")
        let button = app.buttons["develop"]
        XCTAssertTrue(button.waitForExistence(timeout: 120))
        button.tap()
        XCTAssertTrue(app.buttons["share-sheet"].waitForExistence(timeout: 90))
    }

    func testProGateCanClose() {
        let app = launch("films")
        let locked = app.buttons["film-4"]
        XCTAssertTrue(app.buttons["open-camera"].waitForExistence(timeout: 120))
        for _ in 0..<3 {
            if locked.exists && locked.isHittable { break }
            let top = app.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.46))
            let bottom = app.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.78))
            bottom.press(forDuration: 0.1, thenDragTo: top)
        }
        XCTAssertTrue(locked.isHittable)
        locked.tap()
        let close = app.buttons["close-paywall"]
        XCTAssertTrue(close.waitForExistence(timeout: 20))
        close.tap()
        XCTAssertTrue(locked.waitForExistence(timeout: 10))
    }
}
