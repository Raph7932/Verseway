import XCTest
import UIKit

@MainActor final class VersewayUITests: XCTestCase {
    var app: XCUIApplication!
    var pad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func start(_ extra: [String] = ["-visualCheck"]) {
        app = XCUIApplication()
        app.launchArguments = extra + ["-AppleLanguages", "(en)", "-AppleLocale", "en_AU", "-guidance", "NO"]
        app.launch()
    }

    func tap(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        let button = app.buttons[id].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 6), "Missing \(id) on \(app.debugDescription.prefix(4500))", file: file, line: line)
        button.tap()
    }

    func shot(_ name: String, wait: Double = 1.2) {
        Thread.sleep(forTimeInterval: wait)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = (pad ? "iPad" : "iPhone") + "-" + name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testDrive() {
        start()
        XCTAssertTrue(app.buttons["home-go"].waitForExistence(timeout: 10))
        shot("01-Route")
        tap("river-preview")
        shot("02-Scenic")
        tap("home-go")
        shot("03-Guidance")
        tap("next")
        shot("04-Skip")
        XCTAssertTrue(app.buttons["expand"].label.contains("Slow Traffic"))
        tap("expand")
        shot("05-Player")
        tap("detour")
        shot("06-Detour", wait: 3.2)
        tap("recenter")
        XCTAssertTrue(app.buttons["overview"].waitForExistence(timeout: 5))
        tap("endTrip")
        app.buttons["End trip"].firstMatch.tap()
        shot("07-Places")
        tap("fav0")
        XCTAssertTrue(app.buttons["home-go"].waitForExistence(timeout: 5))
    }

    func testStreetMap() {
        start()
        tap("history")
        shot("08-History")
        tap("myStreets")
        shot("09-Memories")
        tap("closePanel")
        tap("Close My streets")
        tap("music")
        shot("10-Mixes")
        tap("closePanel")
        tap("places")
        shot("11-Search")
        tap("chooseStart")
        shot("20-PickStart")
        XCTAssertTrue(app.buttons["cancelStart"].waitForExistence(timeout: 6), String(app.debugDescription.prefix(6000)))
        tap("place-Sydney Town Hall")
        shot("19-StartingPoint")
        XCTAssertTrue(app.buttons["chooseStart"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.buttons["chooseStart"].label.contains("Sydney Town Hall"), app.buttons["chooseStart"].label)
    }

    func testMemoryPlayback() {
        start()
        tap("history")
        tap("myStreets")
        tap("memory-King’s Road")
        XCTAssertTrue(app.buttons["recall"].waitForExistence(timeout: 6))
        shot("17-Replay")
        tap("recall")
        XCTAssertEqual(app.buttons["recall"].label, "Pause memory")
        tap("recall")
        XCTAssertEqual(app.buttons["recall"].label, "Play memory")
        tap("backFromStreets")
        XCTAssertTrue(app.buttons["home-go"].waitForExistence(timeout: 5))
    }

    func testSongBoundary() {
        start()
        tap("routeDetails")
        tap("endpoint0")
        XCTAssertTrue(app.buttons["Play from here"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.staticTexts["Left on Rose"].exists)
        shot("18-Boundary")
        tap("Play from here")
        XCTAssertTrue(app.buttons["home-go"].waitForExistence(timeout: 5))
    }

    func testArrival() {
        start(["-nearArrival"])
        tap("home-go")
        XCTAssertTrue(app.buttons["stay"].waitForExistence(timeout: 12))
        XCTAssertTrue(app.staticTexts["You are home"].exists)
        shot("12-Arrival", wait: 0.5)
        tap("stay")
        XCTAssertFalse(app.buttons["stay"].exists)
        XCTAssertTrue(app.buttons["fav0"].waitForExistence(timeout: 30))
    }

    func testContinuousDrive() {
        // No frozen clock or time jumps. Wait for the actual AVAudioPlayer delegate at each boundary.
        start([])
        tap("home-go")
        for name in ["Left on Rose", "Slow Traffic", "Blue Umbrella", "Last Train"] {
            let current = app.buttons.matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@", "expand", name)).firstMatch
            XCTAssertTrue(current.waitForExistence(timeout: 34), "Did not hear the queue advance to \(name)")
        }
        XCTAssertTrue(app.staticTexts["You are home"].waitForExistence(timeout: 34))
        XCTAssertTrue(app.staticTexts["Last Train"].exists)
        let done = app.buttons.matching(NSPredicate(format: "identifier == %@ AND label == %@", "stopMusic", "Done")).firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 22), "The last track should finish at the destination")
        tap("stopMusic")
        XCTAssertTrue(app.buttons["fav0"].waitForExistence(timeout: 8))
    }

    func testMotion() {
        start([])
        tap("home-go")
        shot("13-Moving", wait: 2.2)
        XCTAssertTrue(app.buttons["toggle"].exists)
        tap("toggle")
        XCTAssertEqual(app.buttons["toggle"].label, "Play music")
        tap("toggle")
        XCTAssertEqual(app.buttons["toggle"].label, "Pause music")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45))
            .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.83, dy: 0.48)))
        shot("14-Pan")
        tap("recenter")
    }

    func testLandscape() {
        start()
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        shot("15-Landscape", wait: 2)
        tap("home-go")
        shot("16-WideTrip")
    }
}
