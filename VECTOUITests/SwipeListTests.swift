import XCTest

final class SwipeListTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uiTestDemo"]
        app.launch()
        XCTAssertTrue(app.buttons["dock.menu"].waitForExistence(timeout: 12), "Dock menu button did not appear")
    }

    func testWarehouseSwipeDeleteCancelAndRemoveOnce() throws {
        tapDock("Склад")
        XCTAssertTrue(app.staticTexts["list.count"].waitForExistence(timeout: 6) || app.staticTexts["Найдено"].waitForExistence(timeout: 4))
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
        deleteButton().tap()
        confirmDelete()
        XCTAssertTrue(waitForCount(before - 1), "Warehouse count should drop by 1, was \(listCount()) from \(before)")
        XCTAssertEqual(listCount(), before - 1)
        XCTAssertEqual(visibleRowIDs().count, Set(visibleRowIDs()).count, "Warehouse list showed a duplicate row")
    }

    func testPurchasesSwipeDeleteCancelAndRemoveOnce() throws {
        tapDock("Закупки")
        XCTAssertTrue(app.staticTexts["list.count"].waitForExistence(timeout: 6) || app.staticTexts["Найдено"].waitForExistence(timeout: 4))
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
        deleteButton().tap()
        confirmDelete()
        XCTAssertTrue(waitForCount(before - 1), "Purchases count should drop by 1, was \(listCount()) from \(before)")
        XCTAssertEqual(listCount(), before - 1)
        XCTAssertEqual(visibleRowIDs().count, Set(visibleRowIDs()).count, "Purchases list showed a duplicate row")
    }

    private func tapDock(_ title: String) {
        let button = app.buttons["dock.tab.\(title)"]
        XCTAssertTrue(button.waitForExistence(timeout: 4), "Missing dock tab \(title)")
        button.tap()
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
        let rows = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "list.row."))
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 6), "No swipeable list row found")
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
            row.tap()
        }
        _ = deleteButton().waitForNonExistence(timeout: 2)
    }

    private func deleteButton() -> XCUIElement {
        let matches = app.buttons.matching(identifier: "swipe.delete")
        let hittable = matches.allElementsBoundByIndex.first(where: { $0.exists && $0.isHittable })
        return hittable ?? matches.firstMatch
    }

    private func confirmDelete() {
        let dialogDelete = app.buttons["Удалить"]
        if dialogDelete.waitForExistence(timeout: 3) {
            dialogDelete.tap()
        }
    }

    private func expandFirstDateGroupIfNeeded() {
        if app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "list.row.")).firstMatch.waitForExistence(timeout: 2) {
            return
        }
        let group = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "позиц")).firstMatch
        if group.waitForExistence(timeout: 2) { group.tap() }
    }

    private func attachScreenshot(_ name: String) {
        let shot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
