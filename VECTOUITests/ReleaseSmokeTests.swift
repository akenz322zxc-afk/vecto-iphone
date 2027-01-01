import XCTest

final class ReleaseSmokeTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uiTestDemo"]
        app.launch()
        XCTAssertTrue(app.buttons["dock.menu"].waitForExistence(timeout: 12), "Dock did not appear")
    }

    func testReleaseSmokeCovers153Fixes() throws {
        tapDock("Склад")
        switchToTableIfNeeded()
        assertDockExpanded()
        attachScreenshot("smoke-dock-expanded")

        let list = scrollSurface()
        XCTAssertTrue(list.waitForExistence(timeout: 4), "Warehouse list missing")
        list.swipeUp()
        list.swipeUp()
        assertDockShrunk()
        for title in ["Обзор", "Склад", "Закупки", "Производство"] {
            XCTAssertTrue(app.buttons["dock.tab.\(title)"].isHittable, "Shrunk dock tab \(title) is not tappable")
        }
        attachScreenshot("smoke-dock-shrunk")
        list.swipeDown()
        list.swipeDown()
        assertDockExpanded()

        assertSelectedAllChip()
        attachScreenshot("smoke-chip-all")

        assertEqualMargins()
        attachScreenshot("smoke-margins")

        let pill = hittableStockPill()
        pill.tap()
        let close = app.buttons["Закрыть"]
        XCTAssertTrue(close.waitForExistence(timeout: 4), "Quick stock editor did not open")
        let dismissed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: close)
        let stay = XCTWaiter.wait(for: [dismissed], timeout: 2)
        XCTAssertEqual(stay, .timedOut, "Quick stock editor closed the screen")
        XCTAssertTrue(close.exists, "Quick stock editor disappeared")
        XCTAssertTrue(app.buttons["dock.tab.Склад"].exists, "Warehouse tab disappeared while the editor was open")
        attachScreenshot("smoke-stock-editor")
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 4), "Quick stock editor did not close")
        XCTAssertTrue(app.staticTexts["list.count"].waitForExistence(timeout: 4), "Warehouse did not stay open after the editor")

        tapDock("Закупки")
        toggleDateGroup(context: "Purchases", collapsedShot: "smoke-purchases-collapsed", expandedShot: "smoke-purchases-expanded")

        tapDock("Производство")
        toggleDateGroup(context: "Production", collapsedShot: "smoke-production-collapsed", expandedShot: "smoke-production-expanded")

        let menu = app.buttons["dock.menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 4))
        menu.tap()
        XCTAssertTrue(app.navigationBars["Меню"].waitForExistence(timeout: 6), "Menu did not open")
        XCTAssertTrue(app.staticTexts["Операции"].waitForExistence(timeout: 3) || app.buttons["menu.row.Склад"].waitForExistence(timeout: 2), "Menu opened without content")
        attachScreenshot("smoke-menu")
        let done = app.navigationBars["Меню"].buttons["Готово"]
        XCTAssertTrue(done.waitForExistence(timeout: 3), "Menu Done button missing")
        done.tap()
        XCTAssertTrue(app.buttons["dock.menu"].waitForExistence(timeout: 4), "Menu did not close")
    }

    private func assertDockExpanded() {
        let menu = app.buttons["dock.menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 3))
        XCTAssertTrue(app.otherElements["dock.expanded"].waitForExistence(timeout: 2) || menu.frame.height >= 50, "Dock should be expanded, height \(menu.frame.height)")
    }

    private func assertDockShrunk() {
        let menu = app.buttons["dock.menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 3))
        XCTAssertTrue(app.otherElements["dock.compact"].waitForExistence(timeout: 3) || menu.frame.height < 54, "Dock should shrink on scroll, height \(menu.frame.height)")
    }

    private func assertSelectedAllChip() {
        let chip = app.buttons["filter.chip.Все"]
        XCTAssertTrue(chip.waitForExistence(timeout: 4), "Все chip missing")
        XCTAssertTrue(chip.isSelected, "Все should be selected")
        XCTAssertGreaterThan(chip.frame.width, 44, "Selected Все chip is too narrow")
        let pill = app.descendants(matching: .any).matching(identifier: "filter.pill").firstMatch
        XCTAssertTrue(pill.waitForExistence(timeout: 3), "Selected chip pill missing")
        XCTAssertGreaterThan(pill.frame.width, 36, "Selected chip pill collapsed, width \(pill.frame.width)")
        XCTAssertGreaterThan(pill.frame.width, chip.frame.width * 0.72, "Pill does not cover Все")
        XCTAssertGreaterThan(pill.frame.height, 24, "Selected chip pill is too short")
    }

    private func assertEqualMargins() {
        let screenWidth = app.windows.firstMatch.frame.width
        let search = app.descendants(matching: .any).matching(identifier: "search.capsule").firstMatch
        let overflow = app.buttons["list.overflow"]
        let stats = app.descendants(matching: .any).matching(identifier: "list.stats").firstMatch
        let chips = app.descendants(matching: .any).matching(identifier: "filter.track").firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 4), "Search capsule missing")
        XCTAssertTrue(overflow.waitForExistence(timeout: 3), "Overflow button missing")
        XCTAssertTrue(stats.waitForExistence(timeout: 3), "Summary strip missing")
        XCTAssertTrue(chips.waitForExistence(timeout: 3), "Filter chips missing")
        let controlLeft = search.frame.minX
        let controlRight = screenWidth - overflow.frame.maxX
        XCTAssertEqual(controlLeft, controlRight, accuracy: 2, "Control row left margin \(controlLeft) != right margin \(controlRight)")
        XCTAssertEqual(stats.frame.minX, controlRight, accuracy: 2, "Summary left margin \(stats.frame.minX) != control right margin \(controlRight)")
        XCTAssertEqual(screenWidth - stats.frame.maxX, controlLeft, accuracy: 2, "Summary right margin does not match the search capsule left margin")
        XCTAssertEqual(chips.frame.minX, screenWidth - chips.frame.maxX, accuracy: 2, "Filter chips are not centered")
        XCTAssertGreaterThan(controlRight, 12, "Controls are too close to the right edge")
    }

    private func toggleDateGroup(context: String, collapsedShot: String, expandedShot: String) {
        if app.buttons["filter.chip.Все"].waitForExistence(timeout: 3) {
            app.buttons["filter.chip.Все"].tap()
        }
        let headers = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "date.group.header."))
        XCTAssertTrue(headers.firstMatch.waitForExistence(timeout: 5), "\(context): date group missing")
        var header = headers.firstMatch
        for index in 0..<headers.count {
            let candidate = headers.element(boundBy: index)
            if (candidate.value as? String) == "Свёрнуто" {
                header = candidate
                break
            }
        }
        XCTAssertEqual(header.value as? String, "Свёрнуто", "\(context): expected a collapsed date group")
        attachScreenshot(collapsedShot)
        let headerID = header.identifier
        if header.isHittable { header.tap() }
        else { header.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        let opened = app.descendants(matching: .any).matching(identifier: headerID).firstMatch
        XCTAssertTrue(opened.waitForExistence(timeout: 3), "\(context): date group header disappeared")
        XCTAssertEqual(opened.value as? String, "Развёрнуто", "\(context): date group did not open")
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "list.row.")).firstMatch.waitForExistence(timeout: 4), "\(context): opened group showed no rows")
        attachScreenshot(expandedShot)
        opened.tap()
        let closed = app.descendants(matching: .any).matching(identifier: headerID).firstMatch
        XCTAssertTrue(closed.waitForExistence(timeout: 3))
        XCTAssertEqual(closed.value as? String, "Свёрнуто", "\(context): date group did not close")
    }

    private func tapDock(_ title: String) {
        let tab = app.buttons["dock.tab.\(title)"]
        XCTAssertTrue(tab.waitForExistence(timeout: 4), "Missing tab \(title)")
        if tab.isHittable { tab.tap() }
        else { tab.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
    }

    private func switchToTableIfNeeded() {
        let table = app.buttons["view.mode.table"].firstMatch
        if table.waitForExistence(timeout: 3) { table.tap() }
    }

    private func scrollSurface() -> XCUIElement {
        if app.collectionViews.firstMatch.exists { return app.collectionViews.firstMatch }
        if app.tables.firstMatch.exists { return app.tables.firstMatch }
        return app.scrollViews.firstMatch
    }

    private func hittableStockPill() -> XCUIElement {
        let pills = app.buttons.matching(identifier: "stock.pill")
        XCTAssertTrue(pills.firstMatch.waitForExistence(timeout: 5), "Stock edit pill missing")
        for index in 0..<pills.count {
            let pill = pills.element(boundBy: index)
            if pill.exists, pill.isHittable, pill.frame.minY > 140 {
                return pill
            }
        }
        return pills.firstMatch
    }

    private func attachScreenshot(_ name: String) {
        let shot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
