import XCTest

final class SwipeListTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uiTestDemo"]
        app.launch()
        XCTAssertTrue(app.navigationBars.buttons["dock.menu"].waitForExistence(timeout: 12), "Toolbar menu button did not appear")
    }

    func testWarehouseSwipeDeleteCancelAndRemoveOnce() throws {
        tapDock("Склад")
        XCTAssertTrue(app.staticTexts["list.count"].waitForExistence(timeout: 6) || app.staticTexts["Найдено"].waitForExistence(timeout: 4))
        XCTAssertTrue(overflowControl().waitForExistence(timeout: 4), "Warehouse overflow missing")
        let before = listCount()
        XCTAssertGreaterThan(before, 1)

        let row = firstSwipeRow()
        revealDelete(on: row)
        attachScreenshot("swipe-warehouse-delete")
        XCTAssertTrue(deleteButton().waitForExistence(timeout: 3), "Warehouse Delete action did not appear")

        cancelSwipe(on: row)
        XCTAssertEqual(listCount(), before, "Cancel must keep the warehouse row")

        revealDelete(on: firstSwipeRow())
        XCTAssertTrue(deleteButton().waitForExistence(timeout: 3))
        tapDelete()
        confirmDelete()
        XCTAssertTrue(waitForCount(before - 1), "Warehouse count should drop by 1, was \(listCount()) from \(before)")
        XCTAssertEqual(listCount(), before - 1)
        XCTAssertEqual(visibleRowIDs().count, Set(visibleRowIDs()).count, "Warehouse list showed a duplicate row")
    }

    func testPurchasesSwipeDeleteCancelAndRemoveOnce() throws {
        tapDock("Закупки")
        XCTAssertTrue(app.staticTexts["list.count"].waitForExistence(timeout: 6) || app.staticTexts["Найдено"].waitForExistence(timeout: 4))
        XCTAssertTrue(overflowControl().waitForExistence(timeout: 4), "Purchases overflow missing")
        expandFirstDateGroupIfNeeded()
        let before = listCount()
        XCTAssertGreaterThan(before, 1)

        let row = firstSwipeRow()
        revealDelete(on: row)
        attachScreenshot("swipe-purchases-delete")
        XCTAssertTrue(deleteButton().waitForExistence(timeout: 3), "Purchases Delete action did not appear")

        cancelSwipe(on: row)
        XCTAssertEqual(listCount(), before, "Cancel must keep the purchase row")

        revealDelete(on: firstSwipeRow())
        XCTAssertTrue(deleteButton().waitForExistence(timeout: 3))
        tapDelete()
        confirmDelete()
        XCTAssertTrue(waitForCount(before - 1), "Purchases count should drop by 1, was \(listCount()) from \(before)")
        XCTAssertEqual(listCount(), before - 1)
        XCTAssertEqual(visibleRowIDs().count, Set(visibleRowIDs()).count, "Purchases list showed a duplicate row")
    }

    private func tapDock(_ title: String) {
        let mapped = title == "Производство" ? "Выпуск" : title
        let identified = app.buttons["dock.tab.\(title)"]
        if identified.waitForExistence(timeout: 1) {
            identified.tap()
            return
        }
        let tab = app.tabBars.buttons[mapped]
        if tab.waitForExistence(timeout: 4) {
            if tab.isHittable { tab.tap() }
            else { tab.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
            return
        }
        XCTAssertTrue(app.tabBars.buttons[title].waitForExistence(timeout: 4), "Missing dock tab \(title)")
        app.tabBars.buttons[title].tap()
    }

    private func listCount() -> Int {
        let labeled = app.staticTexts["list.count"]
        if labeled.waitForExistence(timeout: 3), let value = Int(labeled.label) {
            return value
        }
        let texts = app.staticTexts.allElementsBoundByIndex
        for index in 0..<min(texts.count, 40) {
            let label = texts[index].label
            if let value = Int(label), value > 0 { return value }
        }
        return -1
    }

    private func waitForCount(_ expected: Int) -> Bool {
        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline {
            if listCount() == expected { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.15))
        }
        return listCount() == expected
    }

    private func firstSwipeRow() -> XCUIElement {
        expandFirstDateGroupIfNeeded()
        let rows = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "list.row."))
        if !rows.firstMatch.waitForExistence(timeout: 3) {
            let list = app.collectionViews.firstMatch.exists ? app.collectionViews.firstMatch : app.tables.firstMatch
            if list.exists { list.swipeUp() }
        }
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 6), "No swipeable list row found")
        let dockTop = app.tabBars.firstMatch.exists ? app.tabBars.firstMatch.frame.minY - 8 : 10_000
        let buttons = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "list.row."))
        for query in [buttons, rows] {
            for index in 0..<query.count {
                let row = query.element(boundBy: index)
                let frame = row.frame
                if row.exists, row.isHittable, !frame.isEmpty, frame.minY > 120, frame.maxY < dockTop, frame.height > 36 {
                    return row
                }
            }
        }
        return rows.firstMatch
    }

    private func visibleRowIDs() -> [String] {
        let rows = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "list.row."))
        return (0..<rows.count).compactMap { index in
            let id = rows.element(boundBy: index).identifier
            return id.isEmpty ? nil : id
        }
    }

    private func revealDelete(on row: XCUIElement) {
        XCTAssertTrue(row.waitForExistence(timeout: 4))
        let start = row.coordinate(withNormalizedOffset: CGVector(dx: 0.88, dy: 0.5))
        let end = row.coordinate(withNormalizedOffset: CGVector(dx: 0.52, dy: 0.5))
        start.press(forDuration: 0.08, thenDragTo: end)
        if !deleteButton().waitForExistence(timeout: 1.5) {
            row.swipeLeft()
        }
    }

    private func cancelSwipe(on row: XCUIElement) {
        if deleteButton().exists {
            let start = row.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.5))
            let end = row.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5))
            start.press(forDuration: 0.05, thenDragTo: end)
        }
        if deleteButton().exists {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.42)).tap()
        }
        _ = deleteButton().waitForNonExistence(timeout: 2)
    }

    private func tapDelete() {
        let button = deleteButton()
        XCTAssertTrue(button.waitForExistence(timeout: 3))
        if button.isHittable {
            button.tap()
        } else {
            button.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
    }

    private func deleteButton() -> XCUIElement {
        let matches = app.buttons.matching(identifier: "swipe.delete")
        let hittable = matches.allElementsBoundByIndex.first(where: { $0.exists && $0.isHittable })
        return hittable ?? matches.firstMatch
    }

    private func confirmDelete() {
        let dialog = app.buttons["dialog.delete"].firstMatch
        if dialog.waitForExistence(timeout: 4) {
            dialog.tap()
            return
        }
        XCTAssertTrue(app.staticTexts["Удалить запись?"].waitForExistence(timeout: 2), "Delete confirmation did not appear")
        let matches = app.buttons.matching(NSPredicate(format: "label == %@", "Удалить"))
        for index in 0..<matches.count {
            let button = matches.element(boundBy: index)
            if !button.identifier.hasPrefix("swipe."), button.isHittable {
                button.tap()
                return
            }
        }
        XCTFail("Delete confirmation button missing")
    }

    private func expandFirstDateGroupIfNeeded() {
        if app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "list.row.")).firstMatch.waitForExistence(timeout: 2) {
            return
        }
        let header = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "date.group.header.")).firstMatch
        if header.waitForExistence(timeout: 2) {
            header.tap()
            return
        }
        let group = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "позиц")).firstMatch
        if group.waitForExistence(timeout: 2) { group.tap() }
    }

    private func overflowControl() -> XCUIElement {
        let identified = app.descendants(matching: .any).matching(identifier: "list.overflow").firstMatch
        if identified.waitForExistence(timeout: 2) { return identified }
        return app.buttons["Ещё действия"]
    }

    private func attachScreenshot(_ name: String) {
        let shot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
