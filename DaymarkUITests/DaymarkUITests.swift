import XCTest

final class DaymarkUITests: XCTestCase {
    @MainActor
    func testLockedContentAndPhotoCard() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-daymarkUITest", "-daymarkGallery"]
        app.launch()

        func capture(_ name: String) {
            let attachment = XCTAttachment(screenshot: app.screenshot())
            attachment.name = name
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        func verifyPrivateTextHidden() {
            let personal = NSPredicate(format: "label CONTAINS[c] 'Confidential meeting' OR label CONTAINS[c] 'Hidden address'")
            XCTAssertFalse(app.descendants(matching: .any).matching(personal).firstMatch.exists)
        }

        let locked = app.buttons["timeline.locked"].firstMatch
        XCTAssertTrue(locked.waitForExistence(timeout: 12))
        verifyPrivateTextHidden()
        capture("08 Dark bar and locked card")
        app.buttons["timeline.layout"].firstMatch.tap()
        let collage = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Collage'")).firstMatch
        if !collage.waitForExistence(timeout: 2), app.buttons["Layout"].exists { app.buttons["Layout"].tap() }
        XCTAssertTrue(collage.waitForExistence(timeout: 8))
        collage.tap()
        let hero = app.buttons.matching(NSPredicate(format: "identifier == 'timeline.event' AND label BEGINSWITH 'Japan Autumn Trip'")).firstMatch
        XCTAssertTrue(hero.waitForExistence(timeout: 10))
        verifyPrivateTextHidden()
        capture("09 Dark collage with photo")
        hero.tap()
        XCTAssertTrue(app.staticTexts["detail.title"].firstMatch.waitForExistence(timeout: 10))
        capture("10 Trip detail")
        app.buttons["dock.calendar"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Calendar"].firstMatch.waitForExistence(timeout: 10))
        verifyPrivateTextHidden()
        capture("11 Calendar")
    }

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

        func enter(_ title: String, in field: XCUIElement) {
            let complete = NSPredicate(format: "value == %@", title)
            field.tap()
            field.typeText(title)
            // A newly launched simulator's keyboard can briefly drop input.
            // Never submit until the text field actually contains the title.
            for _ in 0..<2 {
                let expectation = XCTNSPredicateExpectation(predicate: complete, object: field)
                if XCTWaiter.wait(for: [expectation], timeout: 5) == .completed { return }
                let current = field.value as? String ?? ""
                field.tap()
                if title.hasPrefix(current) {
                    field.typeText(String(title.dropFirst(current.count)))
                } else {
                    field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count))
                    field.typeText(title)
                }
            }
            XCTAssertEqual(field.value as? String, title)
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
            enter(title, in: field)
            let save = app.buttons["editor.save"].firstMatch
            require(save)
            XCTAssertTrue(save.isEnabled)
            save.tap()
            require(card(title))
        }
        capture("03 Bar")

        for layout in ["Collage", "Grid"] {
            app.buttons["timeline.layout"].firstMatch.tap()
            // The system picker labels the grid action "Large Grid" on iOS 27.
            // The resulting selection is still validated against the app's layout.
            let option = app.descendants(matching: .any)
                .matching(NSPredicate(format: "identifier == %@ OR label == %@ OR label == %@",
                                      "layout.\(layout)", layout, layout == "Grid" ? "Large Grid" : layout))
                .firstMatch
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
