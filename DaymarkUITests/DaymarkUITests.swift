import XCTest

final class DaymarkUITests: XCTestCase {
    @MainActor
    private func scrollEditor(_ app: XCUIApplication, to element: XCUIElement) {
        let save = app.buttons["editor.save"].firstMatch
        for _ in 0..<6 {
            let limit = save.exists ? save.frame.minY - 12 : app.frame.maxY - 115
            if element.exists && element.isHittable && element.frame.midY < limit { return }
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.42, dy: 0.64))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.42, dy: 0.39))
            start.press(forDuration: 0.1, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.1)
        }
    }

    @MainActor
    private func scrollDetail(_ app: XCUIApplication, to element: XCUIElement) {
        for _ in 0..<5 {
            if element.exists && element.isHittable && element.frame.midY < app.frame.height - 110 { return }
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.74, dy: 0.74))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.74, dy: 0.46))
            start.press(forDuration: 0.1, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.1)
        }
    }

    @MainActor
    func testLockedLaunchAndRetry() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-daymarkUITest", "-daymarkGallery", "-appLocked", "-denyAuthentication"]
        app.launch()
        XCTAssertTrue(app.buttons["access.unlock"].firstMatch.waitForExistence(timeout: 20))
        XCTAssertFalse(app.buttons["timeline.event"].firstMatch.exists)
        XCTAssertFalse(app.buttons["dock.home"].firstMatch.exists)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "14 App lock"
        shot.lifetime = .keepAlways
        add(shot)
        app.terminate()
        app.launchArguments = ["-daymarkUITest", "-daymarkGallery", "-appLocked", "-oneAuthentication"]
        app.launch()
        XCTAssertTrue(app.buttons["timeline.event"].firstMatch.waitForExistence(timeout: 20))
        XCTAssertFalse(app.buttons["access.unlock"].firstMatch.exists)
        // A second prompt is denied in this test. An ordinary trip to the
        // Home Screen must therefore return directly to the timeline.
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(app.buttons["timeline.event"].firstMatch.waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["access.unlock"].firstMatch.exists)
    }

    @MainActor
    func testFramePhotoAndMemoryControls() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-daymarkUITest", "-daymarkGallery"]
        app.launch()
        let card = app.buttons.matching(NSPredicate(format: "identifier == 'timeline.event' AND label BEGINSWITH 'Japan Autumn Trip'")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 20))
        card.tap()
        let edit = app.buttons["detail.edit"].firstMatch
        XCTAssertTrue(edit.waitForExistence(timeout: 12))
        edit.tap()
        XCTAssertTrue(app.textFields["editor.title"].firstMatch.waitForExistence(timeout: 12))
        XCTAssertFalse(app.switches["Business Days Only"].exists)
        let frame = app.buttons["editor.frame"].firstMatch
        scrollEditor(app, to: frame)
        XCTAssertTrue(frame.isHittable)
        frame.tap()
        let zoom = app.buttons["crop.zoomIn"].firstMatch
        XCTAssertTrue(zoom.waitForExistence(timeout: 15))
        zoom.tap()
        let crop = XCTAttachment(screenshot: app.screenshot())
        crop.name = "18 Frame photo"
        crop.lifetime = .keepAlways
        add(crop)
        app.buttons["crop.done"].firstMatch.tap()
        let save = app.buttons["editor.save"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 15))
        save.tap()
        XCTAssertTrue(edit.waitForExistence(timeout: 12))
        let memory = app.buttons["memory.add"].firstMatch
        scrollDetail(app, to: memory)
        XCTAssertTrue(memory.isHittable)
        memory.tap()
        XCTAssertTrue(app.buttons["memory.photo"].firstMatch.waitForExistence(timeout: 12))
        XCTAssertTrue(app.buttons["memory.video"].firstMatch.exists)
        XCTAssertFalse(app.buttons["memory.save"].firstMatch.isEnabled)
        let media = XCTAttachment(screenshot: app.screenshot())
        media.name = "19 Memory attachments"
        media.lifetime = .keepAlways
        add(media)
    }

    @MainActor
    func testMovePinAndViewMapOptions() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-daymarkUITest", "-daymarkGallery"]
        app.launch()
        let trip = app.buttons.matching(NSPredicate(format: "identifier == 'timeline.event' AND label BEGINSWITH 'Japan Autumn Trip'")).firstMatch
        XCTAssertTrue(trip.waitForExistence(timeout: 20))
        trip.tap()
        let edit = app.buttons["detail.edit"].firstMatch
        XCTAssertTrue(edit.waitForExistence(timeout: 15))
        edit.tap()
        let picker = app.buttons["editor.map"].firstMatch
        XCTAssertTrue(app.textFields["editor.title"].firstMatch.waitForExistence(timeout: 15))
        scrollEditor(app, to: picker)
        XCTAssertTrue(picker.isHittable)
        picker.tap()
        let coordinate = app.staticTexts["map.coordinates"].firstMatch
        XCTAssertTrue(coordinate.waitForExistence(timeout: 18))
        let original = coordinate.label
        let address = app.buttons["map.address"].firstMatch
        XCTAssertTrue(address.waitForExistence(timeout: 10))
        XCTAssertTrue(address.label.contains("Tokyo"))
        // Tapping a new pin does not depend on network or GPS authorization.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.34, dy: 0.43)).tap()
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@", original), object: coordinate)
        wait(for: [changed], timeout: 15)
        let mapShot = XCTAttachment(screenshot: app.screenshot())
        mapShot.name = "12 Choose location"
        mapShot.lifetime = .keepAlways
        add(mapShot)
        address.tap()
        let field = app.textFields["map.search"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 15))
        field.tap()
        field.typeText("uenopark")
        let result = app.buttons["map.result"].firstMatch
        if !result.waitForExistence(timeout: 6) {
            if app.buttons["Clear search"].firstMatch.exists { app.buttons["Clear search"].firstMatch.tap() }
            field.tap()
            field.typeText("uenopark")
        }
        XCTAssertTrue(result.waitForExistence(timeout: 12))
        result.tap()
        let use = app.buttons["map.save"].firstMatch
        XCTAssertTrue(address.waitForExistence(timeout: 10))
        XCTAssertTrue(address.label.contains("Taito"))
        XCTAssertTrue(use.isEnabled)
        use.tap()
        let save = app.buttons["editor.save"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 12))
        save.tap()
        let directions = app.buttons["map.directions"].firstMatch
        XCTAssertTrue(directions.waitForExistence(timeout: 18))
        scrollDetail(app, to: directions)
        XCTAssertTrue(app.buttons["map.view"].firstMatch.exists)
        XCTAssertTrue(app.staticTexts["Ueno Park"].firstMatch.exists)
        directions.tap()
        for provider in ["Apple Maps", "Google Maps", "Waze"] {
            XCTAssertTrue(app.buttons["Directions in \(provider)"].firstMatch.waitForExistence(timeout: 10))
            XCTAssertFalse(app.buttons["View in \(provider)"].firstMatch.exists)
        }
        let options = XCTAttachment(screenshot: app.screenshot())
        options.name = "13 Map and directions options"
        options.lifetime = .keepAlways
        add(options)
    }

    @MainActor
    func testCalendarAndPhotoCard() {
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
        XCTAssertTrue(app.buttons["timeline.event"].firstMatch.waitForExistence(timeout: 15))
        capture("08 Dark bar")
        app.segmentedControls.buttons["Memories"].firstMatch.tap()
        let prior = app.buttons.matching(NSPredicate(format: "identifier == 'timeline.event' AND label BEGINSWITH 'Winter concert'")).firstMatch
        XCTAssertTrue(prior.waitForExistence(timeout: 15))
        capture("07 Memories")
        app.segmentedControls.buttons["Upcoming"].firstMatch.tap()
        app.buttons["timeline.layout"].firstMatch.tap()
        let collage = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Collage'")).firstMatch
        if !collage.waitForExistence(timeout: 2), app.buttons["Layout"].exists { app.buttons["Layout"].tap() }
        XCTAssertTrue(collage.waitForExistence(timeout: 8))
        collage.tap()
        let hero = app.buttons.matching(NSPredicate(format: "identifier == 'timeline.event' AND label BEGINSWITH 'Japan Autumn Trip'")).firstMatch
        XCTAssertTrue(hero.waitForExistence(timeout: 10))
        capture("09 Dark collage with photo")
        hero.tap()
        XCTAssertTrue(app.staticTexts["detail.title"].firstMatch.waitForExistence(timeout: 10))
        capture("10 Trip detail")
        app.buttons["dock.calendar"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Calendar"].firstMatch.waitForExistence(timeout: 10))
        let next = app.buttons["calendar.next"].firstMatch
        XCTAssertTrue(next.waitForExistence(timeout: 12))
        // At least one of the next two months contains the 42-day trip.
        next.tap()
        var marked = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'calendar.marked.'")).firstMatch
        if !marked.waitForExistence(timeout: 3) {
            next.tap()
            marked = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'calendar.marked.'")).firstMatch
        }
        XCTAssertTrue(marked.waitForExistence(timeout: 10))
        marked.tap()
        XCTAssertTrue(app.buttons["calendar.countdown"].firstMatch.waitForExistence(timeout: 12))
        capture("11 Calendar")
    }

    @MainActor
    func testCreateChangeLayoutAndConfirmDelete() {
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
        let edit = app.buttons["detail.edit"].firstMatch
        require(edit)
        XCTAssertFalse(app.buttons["detail.delete"].exists)
        XCTAssertFalse(app.buttons["Celebrate"].exists)
        XCTAssertFalse(app.buttons["Archive"].exists)
        XCTAssertFalse(app.staticTexts["CarPlay Preview"].exists)
        capture("06 Event detail")
        edit.tap()
        let trash = app.buttons["editor.delete"].firstMatch
        require(trash)
        trash.tap()
        let cancel = app.alerts.buttons["Cancel"].firstMatch
        require(cancel)
        capture("15 Confirm deletion")
        cancel.tap()
        require(trash)
        trash.tap()
        let confirm = app.alerts.buttons.matching(NSPredicate(format: "identifier == 'editor.confirmDelete' OR label == 'Delete Countdown'")).firstMatch
        require(confirm)
        confirm.tap()
        require(card("Product Launch"))
        let removed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: card(trip))
        wait(for: [removed], timeout: 15)
        require(app.buttons["dock.settings"].firstMatch)
        app.buttons["dock.settings"].firstMatch.tap()
        require(app.navigationBars["Settings"].firstMatch)
        XCTAssertFalse(app.staticTexts["Navigation"].exists)
        capture("16 Settings")
        app.buttons["dock.import"].firstMatch.tap()
        require(app.navigationBars["Import"].firstMatch)
        XCTAssertFalse(app.staticTexts["Try an example"].exists)
        capture("17 Import")
    }
}
