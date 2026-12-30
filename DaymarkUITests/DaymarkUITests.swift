import XCTest

final class DaymarkUITests: XCTestCase {
    @MainActor
    func testCreateChangeLayoutAndArchive() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-daymarkUITest"]
        app.launch()

        func require(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertTrue(element.waitForExistence(timeout: 10), "Missing \(element)", file: file, line: line)
        }

        func capture(_ name: String) {
            let attachment = XCTAttachment(screenshot: app.screenshot())
            attachment.name = name
            attachment.lifetime = .keepAlways
            add(attachment)
        }

        func card(_ title: String) -> XCUIElement {
            let predicate = NSPredicate(format: "identifier == 'timeline.event' AND label BEGINSWITH[c] %@", title)
            return app.buttons.matching(predicate).firstMatch
        }

        func menu(_ layout: String) -> XCUIElement {
            let predicate = NSPredicate(format: "identifier == 'timeline.layout' AND label CONTAINS %@", layout)
            return app.buttons.matching(predicate).firstMatch
        }

        let addButton = app.buttons["dock.add"].firstMatch
        let trip = "Japan Autumn Trip"
        require(addButton)
        require(menu("Bar"))
        capture("01 Empty timeline")

        // Real editor commits exercise SwiftData observation and both columns of the grid.
        for title in [trip, "Product Launch", "Weekend Getaway"] {
            addButton.tap()
            let field = app.textFields["editor.title"].firstMatch
            require(field)
            if title == trip { capture("02 New countdown") }
            field.tap()
            field.typeText(title)
            let save = app.buttons["editor.save"].firstMatch
            require(save)
            XCTAssertTrue(save.isEnabled)
            save.tap()
            require(card(title))
        }
        capture("03 Bar")

        for layout in ["Collage", "Grid"] {
            app.buttons["timeline.layout"].firstMatch.tap()
            // A menu item may be exposed as a button or a menu item across OS releases.
            let option = app.descendants(matching: .any)
                .matching(NSPredicate(format: "label == %@", layout)).firstMatch
            if !option.waitForExistence(timeout: 2), app.buttons["Layout"].exists {
                app.buttons["Layout"].tap()
            }
            require(option)
            option.tap()
            require(menu(layout))
            require(card(trip))
            capture(layout == "Collage" ? "04 Collage" : "05 Grid")
        }

        card(trip).tap()
        let heading = app.staticTexts["detail.title"].firstMatch
        require(heading)
        XCTAssertTrue(heading.label.localizedCaseInsensitiveContains(trip))
        let archive = app.buttons["detail.archive"].firstMatch
        require(archive)
        capture("06 Event detail")
        archive.tap()

        // The same assertions work on a compact stack and with the iPad sidebar visible.
        require(card("Product Launch"))
        let removed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: card(trip))
        wait(for: [removed], timeout: 10)
        let memories = app.segmentedControls.buttons["Memories"].firstMatch
        require(memories)
        memories.tap()
        require(card(trip))
        capture("07 Memories")
        card(trip).tap()
        require(app.buttons["detail.restore"].firstMatch)
    }
}
