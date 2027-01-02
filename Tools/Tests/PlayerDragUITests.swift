import XCTest

@MainActor
final class PlayerDragUITests: XCTestCase {
    func testDiagonalSeekKeepsPlayerPresented() throws {
        continueAfterFailure = false
        let bundle = try XCTUnwrap(ProcessInfo.processInfo.environment["MELOX_PREVIEW_BUNDLE_ID"])
        let app = XCUIApplication(bundleIdentifier: bundle)
        app.launchEnvironment["MELOX_UI_PREVIEW"] = "1"
        app.launchEnvironment["MELOX_DRAG_UI"] = "1"
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()

        let track = app.descendants(matching: .any)["MeowX.seek"].firstMatch
        XCTAssertTrue(track.waitForExistence(timeout: 25), "The full-screen player did not open")
        XCTAssertTrue(track.wait(for: \.isHittable, toEqual: true, timeout: 5))
        // Let the zoom transition settle before measuring the track's screen position.
        Thread.sleep(forTimeInterval: 0.8)
        try assertPosition(track, near: 0)
        capture("seek-start")

        let distantSeek = track.coordinate(withNormalizedOffset: CGVector(dx: 0.86, dy: 0.5))
        distantSeek.tap()
        try assertPosition(track, near: 0)
        distantSeek.press(forDuration: 0.6)
        try assertPosition(track, near: 0)
        drag(track, from: 0.20, to: 0.75, vertical: 30, name: "seek-forward")
        try assertPosition(track, near: 0.55)
        drag(track, from: 0.75, to: 0.35, vertical: -30, name: "seek-backward")
        try assertPosition(track, near: 0.15)

        let volume = app.descendants(matching: .any)["MeowX.volume"].firstMatch
        XCTAssertTrue(volume.exists && volume.isHittable)
        try assertVolume(volume, percent: 50)
        let distant = volume.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5))
        distant.press(forDuration: 0.8)
        try assertVolume(volume, percent: 50)
        distant.tap()
        try assertVolume(volume, percent: 50)
        drag(volume, from: 0.8, to: 0.6, vertical: 0, name: "volume-relative")
        try assertVolume(volume, percent: 30)
        drag(volume, from: 0.25, to: 0.45, vertical: 0, name: "volume-reverse")
        try assertVolume(volume, percent: 50)
        drag(volume, from: 0.5, to: 0.25, vertical: 30, name: "volume-quarter")
        try assertVolume(volume, percent: 25)
        XCTAssertTrue(track.exists && track.isHittable)
        try assertPosition(track, near: 0.15)
    }

    func testTranslationTapAndSlide() throws {
        continueAfterFailure = false
        let bundle = try XCTUnwrap(ProcessInfo.processInfo.environment["MELOX_PREVIEW_BUNDLE_ID"])
        let app = XCUIApplication(bundleIdentifier: bundle)
        app.launchEnvironment["MELOX_UI_PREVIEW"] = "1"
        app.launchEnvironment["MELOX_LANGUAGE_UI"] = "1"
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let button = app.buttons["lyrics.language"].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 25))
        XCTAssertTrue(button.wait(for: \.isHittable, toEqual: true, timeout: 5))
        Thread.sleep(forTimeInterval: 1.0)
        let initial = try XCTUnwrap(button.value as? String)
        let origin = app.coordinate(withNormalizedOffset: .zero)
        let frame = button.frame
        let point = origin.withOffset(CGVector(dx: frame.midX, dy: frame.midY))
        point.tap()
        let show = app.descendants(matching: .any)["显示翻译"].firstMatch
        XCTAssertTrue(show.waitForExistence(timeout: 8))
        let row = show.frame
        let target = origin.withOffset(CGVector(dx: row.midX, dy: row.midY))
        target.tap()
        Thread.sleep(forTimeInterval: 1)
        XCTAssertFalse(show.exists)
        XCTAssertTrue(button.isHittable)
        let enabled = try XCTUnwrap(button.value as? String)
        XCTAssertTrue(enabled.contains("翻译") && enabled != initial)
        capture("translation-tap-on")

        // The native menu keeps the translation action in the same row.
        point.press(forDuration: 1.25, thenDragTo: target, withVelocity: .slow, thenHoldForDuration: 0.65)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertTrue(button.isHittable)
        XCTAssertEqual(button.value as? String, initial)
        XCTAssertFalse(app.descendants(matching: .any)["隐藏翻译"].firstMatch.exists)
        capture("translation-slide-off")
    }

    func testPlaylistSearchCollapsesWhileScrolling() throws {
        try checkScrolling(page: "playlist", firstID: 83)
    }

    func testFavoritesSearchCollapsesWhileScrolling() throws {
        try checkScrolling(page: "favorites", firstID: 2_500_000_000)
    }

    private func checkScrolling(page: String, firstID: Int) throws {
        continueAfterFailure = false
        let bundle = try XCTUnwrap(ProcessInfo.processInfo.environment["MELOX_PREVIEW_BUNDLE_ID"])
        let app = XCUIApplication(bundleIdentifier: bundle)
        app.launchEnvironment["MELOX_UI_PREVIEW"] = "1"
        app.launchEnvironment["MELOX_PLAYLIST_UI"] = page
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let song = app.buttons["collection-track-\(firstID)"].firstMatch
        let expanded = app.buttons["mini-player-expanded"].firstMatch
        let inline = app.buttons["mini-player-inline"].firstMatch
        let search = app.searchFields.firstMatch
        XCTAssertTrue(song.waitForExistence(timeout: 25))
        Thread.sleep(forTimeInterval: 0.8)
        capture("\(page)-search-initial")
        XCTAssertTrue(expanded.waitForExistence(timeout: 5) && expanded.isHittable)

        if page == "favorites" {
            XCTAssertFalse(search.exists && search.isHittable, "Opening favorites should show the cover first")
        }

        func revealSearch() {
            for _ in 0..<8 {
                if search.exists && search.isHittable { break }
                app.swipeDown()
                Thread.sleep(forTimeInterval: 0.8)
            }
            XCTAssertTrue(search.exists && search.isHittable, "Search should reappear at the top")
            XCTAssertFalse(app.keyboards.firstMatch.exists, "Scrolling should not start editing")
        }

        revealSearch()
        capture("\(page)-search-visible")
        let startingY = song.frame.midY
        app.swipeUp()
        Thread.sleep(forTimeInterval: 0.9)
        capture("\(page)-search-collapsed")
        XCTAssertTrue(!song.exists || song.frame.midY < startingY - 44, "The list did not scroll")
        XCTAssertFalse(search.exists && search.isHittable, "Search remained pinned above the tracks")
        XCTAssertTrue(inline.waitForExistence(timeout: 5) && inline.isHittable, "Player did not minimize with the tab bar")

        // Reverse direction briefly, staying well away from the top of the long list.
        let finger = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.36))
        finger.press(forDuration: 0.05, thenDragTo: finger.withOffset(CGVector(dx: 0, dy: 100)),
                     withVelocity: .slow, thenHoldForDuration: 0.3)
        capture("\(page)-search-middle")
        XCTAssertFalse(search.exists && search.isHittable, "Reversing in the middle revealed search")
        revealSearch()
        capture("\(page)-search-restored")
        XCTAssertTrue(expanded.waitForExistence(timeout: 5) && expanded.isHittable)
        XCTAssertTrue(song.exists && song.isHittable)
    }

    private func drag(_ track: XCUIElement, from start: CGFloat, to end: CGFloat, vertical: CGFloat, name: String) {
        let original = track.frame
        XCTAssertGreaterThan(original.width, 150)
        let finger = track.coordinate(withNormalizedOffset: CGVector(dx: start, dy: 0.5))
        let destination = finger.withOffset(CGVector(dx: original.width * (end - start), dy: vertical))
        finger.press(forDuration: 0.05, thenDragTo: destination)
        // Check the committed values after release and verify the cover remains open.
        Thread.sleep(forTimeInterval: 0.6)
        capture(name)
        XCTAssertTrue(track.exists && track.isHittable, "A drag dismissed the player")
        XCTAssertEqual(track.frame.midY, original.midY, accuracy: 2)
        XCTAssertEqual(track.frame.width, original.width, accuracy: 2)
    }

    private func assertVolume(_ track: XCUIElement, percent: Double) throws {
        let value = try XCTUnwrap(track.value as? String)
        let digits = try XCTUnwrap(value.split(whereSeparator: { !$0.isNumber }).first)
        XCTAssertEqual(try XCTUnwrap(Double(digits)), percent, accuracy: 3, value)
        print("Measured independent volume: \(value)")
    }

    private func assertPosition(_ track: XCUIElement, near fraction: Double) throws {
        // The paused 90-second fixture exposes elapsed and total time as m:ss in both locales.
        let value = try XCTUnwrap(track.value as? String)
        let fields = value.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        XCTAssertEqual(fields.count, 4, value)
        guard fields.count == 4 else { return }
        XCTAssertEqual(60 * fields[2] + fields[3], 90, value)
        XCTAssertEqual(Double(60 * fields[0] + fields[1]), 90 * fraction, accuracy: 3, value)
        print("Measured seek time at \(fraction) of track: \(value)")
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
