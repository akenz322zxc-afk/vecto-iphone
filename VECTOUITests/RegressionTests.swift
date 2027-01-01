import XCTest

final class RegressionTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uiTestDemo"]
        app.launch()
        XCTAssertTrue(app.buttons["dock.menu"].waitForExistence(timeout: 12), "Dock did not appear")
    }

    func testEveryMenuDestinationOpensAndCloses() throws {
        let jumps: [(String, String)] = [
            ("Продажи", "Продажи"),
            ("Закупки", "Закупки"),
            ("Производство", "Производство"),
            ("Склад", "Склад"),
            ("Продукция", "Продукция"),
            ("Рецепты", "Рецепты"),
            ("Контрагенты", "Контрагенты")
        ]
        for (row, title) in jumps {
            openMenu()
            tapMenuRow(row)
            XCTAssertTrue(screenLoaded(title), "\(row) did not load")
            XCTAssertTrue(app.buttons["dock.menu"].waitForExistence(timeout: 4), "\(row) did not return to the dock")
            attachScreenshot("regress-menu-\(row)")
        }

        let links: [(String, String)] = [
            ("Касса", "Касса"),
            ("Заказы", "Заказы"),
            ("Движение", "Движение"),
            ("Чат", "Чат"),
            ("Задачи", "Задачи"),
            ("Календарь", "Календарь"),
            ("Сотрудники", "Сотрудники"),
            ("Отчёты", "Отчёты"),
            ("История кассы", "История кассы"),
            ("Настройки склада", "Настройки"),
            ("Профиль", "Мой профиль")
        ]
        for (row, marker) in links {
            openMenu()
            tapMenuRow(row)
            XCTAssertTrue(screenLoaded(marker), "\(row) did not load")
            attachScreenshot("regress-menu-\(row)")
            closePushedScreen()
            XCTAssertTrue(app.navigationBars["Меню"].waitForExistence(timeout: 4), "\(row) did not close back to Menu")
            closeMenu()
            XCTAssertTrue(app.buttons["dock.menu"].waitForExistence(timeout: 4), "Dock missing after closing \(row)")
        }
    }

    func testSearchFiltersWarehouseAndPurchases() throws {
        tapDock("Склад")
        let warehouseSearch = app.textFields.firstMatch
        XCTAssertTrue(warehouseSearch.waitForExistence(timeout: 5), "Warehouse search missing")
        let before = listCount()
        warehouseSearch.tap()
        warehouseSearch.typeText("Сахар")
        XCTAssertTrue(app.staticTexts["Сахар"].waitForExistence(timeout: 4), "Warehouse search did not show Сахар")
        XCTAssertFalse(app.staticTexts["Мука пшеничная"].exists, "Warehouse search still shows an unmatched material")
        let after = listCount()
        XCTAssertGreaterThan(before, after, "Warehouse search did not reduce the result count")
        attachScreenshot("regress-search-warehouse")
        dismissKeyboard()

        tapDock("Закупки")
        if app.buttons["filter.chip.Все"].waitForExistence(timeout: 3) { app.buttons["filter.chip.Все"].tap() }
        let purchaseSearch = app.textFields.firstMatch
        XCTAssertTrue(purchaseSearch.waitForExistence(timeout: 5), "Purchases search missing")
        let purchaseBefore = listCount()
        purchaseSearch.tap()
        purchaseSearch.typeText("Сахар")
        XCTAssertTrue(app.staticTexts["list.count"].waitForExistence(timeout: 4))
        let purchaseAfter = listCount()
        XCTAssertGreaterThan(purchaseBefore, 0)
        XCTAssertLessThan(purchaseAfter, purchaseBefore, "Purchases search did not reduce the result count")
        XCTAssertTrue(app.staticTexts["Сахар"].waitForExistence(timeout: 4) || purchaseAfter > 0, "Purchases search showed no matching rows")
        attachScreenshot("regress-search-purchases")
    }

    func testAcceptPurchaseUpdatesStatusAndStock() throws {
        tapDock("Склад")
        switchToTableIfNeeded()
        search("Мука пшеничная")
        let before = stockPillLabel()
        XCTAssertTrue(before.contains("0"), "Expected Мука пшеничная to start at 0, got \(before)")

        dismissKeyboard()
        tapDock("Закупки")
        if app.buttons["filter.chip.В пути"].waitForExistence(timeout: 4) { app.buttons["filter.chip.В пути"].tap() }
        search("Мука пшеничная")
        dismissKeyboard()
        expandFirstDateGroupIfNeeded()
        let row = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "list.row.purchase-")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "Waiting purchase row missing")
        let purchaseID = row.identifier
        if row.isHittable { row.tap() }
        else { row.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5)).tap() }
        XCTAssertTrue(app.staticTexts["Принять на склад?"].waitForExistence(timeout: 4), "Receive confirmation did not appear")
        let confirm = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Принять ")).firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 3), "Receive confirm button missing")
        confirm.tap()
        if app.buttons["Понятно"].waitForExistence(timeout: 2) { app.buttons["Понятно"].tap() }

        if app.buttons["filter.chip.Принято"].waitForExistence(timeout: 3) { app.buttons["filter.chip.Принято"].tap() }
        expandFirstDateGroupIfNeeded()
        search("Мука пшеничная")
        dismissKeyboard()
        expandFirstDateGroupIfNeeded()
        let accepted = app.descendants(matching: .any).matching(identifier: purchaseID).firstMatch
        XCTAssertTrue(accepted.waitForExistence(timeout: 5), "Accepted purchase is missing from Принято")
        XCTAssertTrue(app.staticTexts["Принято"].waitForExistence(timeout: 3), "Accepted purchase does not show Принято")
        attachScreenshot("regress-purchase-accepted")

        tapDock("Склад")
        search("Мука пшеничная")
        let after = stockPillLabel()
        XCTAssertTrue(after.contains("10"), "Stock did not increase after receive, pill is \(after)")
        attachScreenshot("regress-stock-after-receive")
    }

    func testReleaseToastAppearsAndHides() throws {
        tapDock("Производство")
        if app.buttons["filter.chip.В работе"].waitForExistence(timeout: 4) { app.buttons["filter.chip.В работе"].tap() }
        expandFirstDateGroupIfNeeded()
        let row = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "list.row.production-")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "Pending production row missing")
        if row.isHittable { row.tap() }
        else { row.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5)).tap() }
        XCTAssertTrue(app.buttons["release.save"].waitForExistence(timeout: 5), "Release sheet did not open")
        app.buttons["release.save"].tap()
        let toast = app.descendants(matching: .any).matching(identifier: "release.toast").firstMatch
        XCTAssertTrue(toast.waitForExistence(timeout: 8), "Release toast did not appear")
        attachScreenshot("regress-release-toast")
        XCTAssertTrue(toast.waitForNonExistence(timeout: 5), "Release toast did not auto-hide")
        XCTAssertTrue(app.buttons["dock.tab.Производство"].waitForExistence(timeout: 4), "Production tab missing after release")
    }

    private func screenLoaded(_ marker: String) -> Bool {
        app.navigationBars[marker].waitForExistence(timeout: 5)
            || app.staticTexts[marker].waitForExistence(timeout: 2)
            || app.otherElements[marker].waitForExistence(timeout: 1)
    }

    private func openMenu() {
        if app.navigationBars["Меню"].exists { return }
        dismissKeyboard()
        let menu = app.buttons["dock.menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 6))
        if menu.isHittable { menu.tap() }
        else { menu.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        if !app.navigationBars["Меню"].waitForExistence(timeout: 4) {
            menu.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        XCTAssertTrue(app.navigationBars["Меню"].waitForExistence(timeout: 6), "Menu did not open")
    }

    private func dismissKeyboard() {
        if app.keyboards.firstMatch.exists {
            if app.buttons["Готово"].firstMatch.exists { app.buttons["Готово"].firstMatch.tap() }
            else { app.swipeDown() }
        }
        _ = app.keyboards.firstMatch.waitForNonExistence(timeout: 2)
    }

    private func closeMenu() {
        let done = app.navigationBars["Меню"].buttons["Готово"]
        if done.waitForExistence(timeout: 3) { done.tap() }
        else { app.swipeDown() }
        _ = app.buttons["dock.menu"].waitForExistence(timeout: 4)
    }

    private func tapMenuRow(_ title: String) {
        let row = app.buttons["menu.row.\(title)"]
        if !row.waitForExistence(timeout: 2) {
            let list = app.collectionViews.firstMatch.exists ? app.collectionViews.firstMatch : app.tables.firstMatch
            for _ in 0..<6 where !row.exists || !row.isHittable {
                if list.exists { list.swipeUp() }
            }
        }
        XCTAssertTrue(row.waitForExistence(timeout: 3), "Menu row \(title) missing")
        if row.isHittable { row.tap() }
        else { row.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
    }

    private func closePushedScreen() {
        let back = app.navigationBars.buttons["Меню"]
        if back.waitForExistence(timeout: 3) {
            back.tap()
            return
        }
        let front = app.navigationBars.allElementsBoundByIndex.last
        if let front, front.buttons.element(boundBy: 0).exists {
            front.buttons.element(boundBy: 0).tap()
        } else {
            app.swipeRight()
        }
    }

    private func tapDock(_ title: String) {
        let tab = app.buttons["dock.tab.\(title)"]
        XCTAssertTrue(tab.waitForExistence(timeout: 4), "Missing tab \(title)")
        if tab.isHittable { tab.tap() }
        else { tab.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
    }

    private func switchToTableIfNeeded() {
        if app.buttons["view.mode.table"].waitForExistence(timeout: 3) { app.buttons["view.mode.table"].tap() }
        else if app.buttons["Таблица"].waitForExistence(timeout: 1) { app.buttons["Таблица"].tap() }
    }

    private func search(_ text: String) {
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 4), "Search field missing")
        field.tap()
        if let value = field.value as? String, !value.isEmpty, value != field.placeholderValue {
            field.press(forDuration: 1.0)
            if app.menuItems["Select All"].waitForExistence(timeout: 1) { app.menuItems["Select All"].tap() }
            else if app.menuItems["Выбрать все"].exists { app.menuItems["Выбрать все"].tap() }
        }
        field.typeText(text)
    }

    private func listCount() -> Int {
        let labeled = app.staticTexts["list.count"]
        XCTAssertTrue(labeled.waitForExistence(timeout: 4), "list.count missing")
        return Int(labeled.label) ?? -1
    }

    private func stockPillLabel() -> String {
        let pill = app.buttons["stock.pill"]
        XCTAssertTrue(pill.waitForExistence(timeout: 4), "Stock pill missing")
        return pill.label
    }

    private func expandFirstDateGroupIfNeeded() {
        if app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "list.row.")).firstMatch.waitForExistence(timeout: 2) {
            return
        }
        let header = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "date.group.header.")).firstMatch
        if header.waitForExistence(timeout: 2) { header.tap() }
    }

    private func attachScreenshot(_ name: String) {
        let shot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
