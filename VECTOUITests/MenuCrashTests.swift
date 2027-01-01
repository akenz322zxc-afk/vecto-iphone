import XCTest

final class MenuCrashTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uiTestDemo"]
        app.launch()
        XCTAssertTrue(app.buttons["dock.menu"].waitForExistence(timeout: 12), "Dock menu button did not appear")
        XCTAssertTrue(app.buttons["dock.create"].waitForExistence(timeout: 4), "Dock plus button did not appear")
        XCTAssertGreaterThan(app.buttons["dock.menu"].frame.minY, 400, "Menu button should sit in the bottom dock")
        XCTAssertFalse(app.navigationBars.buttons["dock.menu"].exists, "Menu button must not sit in the top toolbar")
        XCTAssertFalse(app.navigationBars.buttons["dock.create"].exists, "Plus button must not sit in the top toolbar")
    }

    func testMenuSheetMemoryLayoutStaysSmall() throws {
        assertMenuSheetLayoutIsSmall()
        openMenu()
        XCTAssertTrue(app.navigationBars["Меню"].exists)
        closeMenu()
    }

    func testMenuOpensWithoutCrashAndDockStaysStable() throws {
        attachScreenshot("01-overview-dock")
        if app.scrollViews.firstMatch.exists {
            app.scrollViews.firstMatch.swipeUp()
            attachScreenshot("01b-overview-dock-glass")
            app.scrollViews.firstMatch.swipeDown()
        }

        for cycle in 1...3 {
            openMenu()
            attachScreenshot("02-menu-open-\(cycle)")
            scrollMenuList()
            tapMenuRow("Склад")
            XCTAssertTrue(app.buttons["dock.menu"].waitForExistence(timeout: 6))
            openMenu()
            tapMenuRow("Закупки")
            XCTAssertTrue(app.buttons["dock.menu"].waitForExistence(timeout: 6))
            openMenu()
            closeMenu()
        }

        for tab in ["Обзор", "Склад", "Закупки", "Производство"] {
            tapDock(tab)
            XCTAssertTrue(app.buttons["dock.menu"].waitForExistence(timeout: 4))
        }

        tapDock("Склад")
        switchToCardsIfNeeded()
        attachScreenshot("03-warehouse-cards")
        switchToTableIfNeeded()
        attachScreenshot("04-warehouse-table")
        for _ in 0..<6 {
            if app.buttons["view.mode.cards"].firstMatch.exists { app.buttons["view.mode.cards"].firstMatch.tap() }
            if app.buttons["view.mode.table"].firstMatch.exists { app.buttons["view.mode.table"].firstMatch.tap() }
        }
        attachScreenshot("04b-warehouse-toggle")
        assertDockPillStableWhileScrolling(page: "Warehouse")

        tapDock("Закупки")
        attachScreenshot("05-purchases")
        assertDockPillStableWhileScrolling(page: "Purchases")

        tapDock("Производство")
        attachScreenshot("07-production")
        openFirstProductionTask()
        if app.navigationBars["Выпуск"].waitForExistence(timeout: 4) {
            attachScreenshot("08-release-normal")
            if app.switches["Выпустить часть"].waitForExistence(timeout: 2) {
                app.switches["Выпустить часть"].tap()
            } else if app.buttons["release.partial"].exists {
                app.buttons["release.partial"].tap()
            }
            if app.scrollViews.firstMatch.exists { app.scrollViews.firstMatch.swipeUp() }
            attachScreenshot("09-release-partial")
            if app.buttons["release.save"].waitForExistence(timeout: 2) {
                app.buttons["release.save"].tap()
                _ = app.staticTexts["Выпускаем"].waitForExistence(timeout: 1)
                    || app.activityIndicators.firstMatch.waitForExistence(timeout: 2)
                attachScreenshot("09b-release-saving")
                dismissReleaseSheet()
            } else {
                app.buttons["Отмена"].tap()
            }
        }

        restoreChrome()
        tapDock("Обзор")
        attachScreenshot("06-overview-after")
        XCTAssertTrue(app.buttons["dock.menu"].exists)
    }

    func testMenuSurvivesSparseServerShapedWorkspace() throws {
        app.terminate()
        app.launchArguments = ["-uiTestSparse"]
        app.launch()
        XCTAssertTrue(app.buttons["dock.menu"].waitForExistence(timeout: 12), "Sparse workspace did not reach the dock")
        openMenu()
        attachScreenshot("sparse-menu")
        scrollMenuList()
        tapMenuRow("Склад")
        XCTAssertTrue(app.buttons["dock.menu"].waitForExistence(timeout: 6), "Sparse warehouse crashed")
        openMenu()
        tapMenuRow("Рецепты")
        XCTAssertTrue(app.buttons["dock.menu"].waitForExistence(timeout: 6), "Sparse recipes crashed")
        openMenu()
        tapMenuRow("Контрагенты")
        XCTAssertTrue(app.buttons["dock.menu"].waitForExistence(timeout: 6), "Sparse partners crashed")
        openMenu()
        closeMenu()
        XCTAssertTrue(app.buttons["dock.menu"].exists)
    }

    func testScreenshotTour() throws {
        continueAfterFailure = true
        attachScreenshot("tour-01-overview")
        if app.scrollViews.firstMatch.exists {
            app.scrollViews.firstMatch.swipeUp()
            attachScreenshot("tour-01b-overview-scrolled-glass")
            app.scrollViews.firstMatch.swipeDown()
        }
        tapDock("Склад")
        XCTAssertTrue(app.navigationBars["Склад"].waitForExistence(timeout: 5), "Warehouse tab did not open")
        switchToTableIfNeeded()
        XCTAssertTrue(overflowControl().waitForExistence(timeout: 4), "Warehouse overflow menu missing")
        XCTAssertFalse(app.buttons["Добавить"].exists, "Warehouse should not repeat the toolbar Add button")
        attachScreenshot("tour-02-warehouse-table")
        let warehouseList = scrollSurface()
        if warehouseList.exists {
            warehouseList.swipeUp()
            warehouseList.swipeUp()
            attachScreenshot("tour-02b-warehouse-scrolled-status")
            XCTAssertTrue(app.staticTexts["warehouse.columns"].waitForExistence(timeout: 3) || app.otherElements["warehouse.columns"].waitForExistence(timeout: 1), "Warehouse column header should stay visible while scrolling")
            assertAllDockTabsVisible(context: "Warehouse scrolled")
            XCTAssertTrue(app.buttons["dock.create"].isHittable, "Plus must stay tappable while the dock is shrunk")
            XCTAssertTrue(app.buttons["dock.menu"].isHittable, "Menu must stay tappable while the dock is shrunk")
            warehouseList.swipeDown()
            warehouseList.swipeDown()
        }
        openCreateSheet()
        attachScreenshot("tour-02c-plus-sheet")
        dismissCreateSheet()
        switchToCardsIfNeeded()
        attachScreenshot("tour-03-warehouse-cards")
        tapDock("Закупки")
        XCTAssertTrue(app.navigationBars["Закупки"].waitForExistence(timeout: 5), "Purchases tab did not open")
        XCTAssertTrue(overflowControl().waitForExistence(timeout: 4), "Purchases overflow menu missing")
        XCTAssertFalse(app.buttons["Добавить"].exists, "Purchases should not repeat the toolbar Add button")
        if app.buttons["filter.chip.Все"].waitForExistence(timeout: 3) { app.buttons["filter.chip.Все"].tap() }
        switchToTableIfNeeded()
        attachScreenshot("tour-04-purchases")
        attachScreenshot("group-purchases-all-collapsed")
        let collapsedPurchase = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "date.group.header.")).allElementsBoundByIndex.first(where: { ($0.value as? String) == "Свёрнуто" })
        if let collapsedPurchase {
            collapsedPurchase.tap()
            attachScreenshot("group-purchases-expanded")
        }
        let header = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "date.group.header.")).firstMatch
        let purchaseRow = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "list.row.")).firstMatch
        if !purchaseRow.waitForExistence(timeout: 2), header.waitForExistence(timeout: 2) {
            header.tap()
        }
        if purchaseRow.waitForExistence(timeout: 3) {
            let start = purchaseRow.coordinate(withNormalizedOffset: CGVector(dx: 0.88, dy: 0.5))
            let end = purchaseRow.coordinate(withNormalizedOffset: CGVector(dx: 0.52, dy: 0.5))
            start.press(forDuration: 0.08, thenDragTo: end)
            attachScreenshot("tour-04b-purchases-swipe-delete")
            closeOpenSwipe(on: purchaseRow)
        }
        dismissCoveringSheet()
        tapDock("Производство")
        XCTAssertTrue(app.navigationBars["Производство"].waitForExistence(timeout: 5), "Production tab did not open")
        XCTAssertTrue(overflowControl().waitForExistence(timeout: 4), "Production overflow menu missing")
        XCTAssertFalse(app.buttons["Добавить"].exists, "Production should not repeat the toolbar Add button")
        if app.buttons["filter.chip.Все"].waitForExistence(timeout: 3) { app.buttons["filter.chip.Все"].tap() }
        attachScreenshot("group-production-all")
        if app.buttons["filter.chip.В работе"].waitForExistence(timeout: 2) { app.buttons["filter.chip.В работе"].tap() }
        attachScreenshot("group-production-open")
        attachScreenshot("tour-05-production")
        if openFirstProductionTask() {
            if app.buttons["release.save"].waitForExistence(timeout: 3) {
                app.buttons["release.save"].tap()
                _ = app.activityIndicators.firstMatch.waitForExistence(timeout: 2)
                attachScreenshot("tour-05c-release-saving")
                dismissReleaseSheet()
            } else if app.buttons["Отмена"].exists {
                app.buttons["Отмена"].tap()
            }
        }
        restoreChrome()
        let list = scrollSurface()
        if list.exists { list.swipeDown() }
        let group = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "date.group.header.")).firstMatch
        if group.waitForExistence(timeout: 3) {
            if group.isHittable {
                group.tap()
            } else {
                group.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            }
            attachScreenshot("tour-05b-production-collapsed")
            if group.exists {
                if group.isHittable { group.tap() }
                else { group.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
            }
        }
        openMenu()
        attachScreenshot("tour-06-menu")
        tapMenuRow("Рецепты")
        switchToCardsIfNeeded()
        XCTAssertTrue(overflowControl().waitForExistence(timeout: 4), "Recipes overflow menu missing")
        attachScreenshot("tour-08-recipes")
        openMenu()
        tapMenuRow("Продажи")
        XCTAssertTrue(overflowControl().waitForExistence(timeout: 4), "Sales overflow menu missing")
        attachScreenshot("tour-07-sales")
        openMenu()
        tapMenuRow("Контрагенты")
        switchToCardsIfNeeded()
        attachScreenshot("tour-09-partners")
        openMenu()
        tapMenuRow("Заказы")
        attachScreenshot("tour-10-orders")
        popToDock()
        tapDock("Обзор")
        attachScreenshot("tour-01c-overview-after")
        openMenu()
        tapMenuRow("Настройки склада")
        attachScreenshot("tour-11-settings")
        popToDock()
    }

    private func openMenu() {
        if app.navigationBars["Меню"].exists { return }
        restoreChrome()
        let menu = app.buttons["dock.menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 6))
        if menu.isHittable {
            menu.tap()
        } else {
            menu.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        if !app.navigationBars["Меню"].waitForExistence(timeout: 3) {
            restoreChrome()
            if menu.isHittable { menu.tap() }
            else { menu.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        }
        XCTAssertTrue(app.navigationBars["Меню"].waitForExistence(timeout: 6), "Menu sheet did not open")
        XCTAssertTrue(app.navigationBars["Меню"].buttons["Готово"].exists || app.staticTexts["Операции"].waitForExistence(timeout: 2))
    }

    private func dismissNotice(timeout: TimeInterval = 0) {
        let ok = app.buttons["Понятно"]
        let present = timeout > 0 ? ok.waitForExistence(timeout: timeout) : ok.exists
        if present {
            ok.tap()
            _ = ok.waitForNonExistence(timeout: 3)
        }
    }

    private func dismissReleaseSheet() {
        let sheet = app.navigationBars["Выпуск"]
        let hadSheet = sheet.exists
        if hadSheet {
            _ = sheet.waitForNonExistence(timeout: 12)
            if app.navigationBars["Выпуск"].exists, app.buttons["release.save"].exists, !app.buttons["release.save"].isEnabled {
                _ = sheet.waitForNonExistence(timeout: 8)
            }
            if app.navigationBars["Выпуск"].exists, app.buttons["Отмена"].exists, app.buttons["Отмена"].isEnabled {
                app.buttons["Отмена"].tap()
                _ = sheet.waitForNonExistence(timeout: 4)
            }
        }
        dismissNotice(timeout: hadSheet ? 3 : 0)
        _ = app.buttons["dock.menu"].waitForExistence(timeout: 6)
    }

    private func restoreChrome() {
        dismissReleaseSheet()
        dismissNotice()
        dismissCoveringSheet()
        let list = scrollSurface()
        if list.exists { list.swipeDown() }
        let menu = app.buttons["dock.menu"]
        if menu.waitForExistence(timeout: 3), !menu.isHittable, list.exists {
            list.swipeDown()
        }
    }

    private func closeOpenSwipe(on row: XCUIElement) {
        let delete = app.buttons["Удалить"]
        let accept = app.buttons["Принять"]
        guard delete.exists || accept.exists || app.buttons["swipe.delete"].exists else { return }
        if row.exists {
            let start = row.coordinate(withNormalizedOffset: CGVector(dx: 0.28, dy: 0.5))
            let end = row.coordinate(withNormalizedOffset: CGVector(dx: 0.86, dy: 0.5))
            start.press(forDuration: 0.05, thenDragTo: end)
        }
        if delete.exists || accept.exists {
            row.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5)).tap()
        }
        _ = delete.waitForNonExistence(timeout: 2)
    }

    private func dismissCoveringSheet() {
        let bulk = app.navigationBars["Закупка списком"]
        let release = app.navigationBars["Выпуск"]
        guard bulk.exists || (app.buttons["Отмена"].exists && !app.buttons["dock.menu"].isHittable && !release.exists) else { return }
        if app.buttons["Отмена"].exists {
            app.buttons["Отмена"].tap()
            _ = bulk.waitForNonExistence(timeout: 3)
        }
    }

    private func closeMenu() {
        let done = app.navigationBars["Меню"].buttons["Готово"]
        if done.waitForExistence(timeout: 3) {
            done.tap()
        } else {
            app.swipeDown()
        }
        XCTAssertTrue(app.buttons["dock.menu"].waitForExistence(timeout: 6), "App crashed or Menu did not close")
        XCTAssertFalse(app.navigationBars["Меню"].exists)
    }

    private func scrollMenuList() {
        let list = app.collectionViews.firstMatch.exists ? app.collectionViews.firstMatch : app.tables.firstMatch
        if list.exists {
            list.swipeUp()
            list.swipeDown()
        }
    }

    private func popToDock() {
        for _ in 0..<3 {
            if app.buttons["dock.menu"].exists && app.buttons["dock.menu"].isHittable { return }
            if app.navigationBars.buttons.element(boundBy: 0).exists {
                app.navigationBars.buttons.element(boundBy: 0).tap()
            } else {
                app.swipeRight()
            }
        }
        XCTAssertTrue(app.buttons["dock.menu"].waitForExistence(timeout: 4), "Dock did not return after leaving a pushed page")
    }

    private func tapDock(_ title: String) {
        dismissCoveringSheet()
        let identified = app.buttons["dock.tab.\(title)"]
        XCTAssertTrue(identified.waitForExistence(timeout: 4), "Missing dock tab \(title)")
        if identified.isHittable { identified.tap() }
        else { identified.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
    }

    private func assertAllDockTabsVisible(context: String) {
        for title in ["Обзор", "Склад", "Закупки", "Производство"] {
            let tab = app.buttons["dock.tab.\(title)"]
            XCTAssertTrue(tab.waitForExistence(timeout: 3), "\(context): missing tab \(title)")
            XCTAssertTrue(tab.isHittable, "\(context): tab \(title) is not tappable")
        }
    }

    private func openCreateSheet() {
        let plus = app.buttons["dock.create"]
        XCTAssertTrue(plus.waitForExistence(timeout: 4), "Plus button missing")
        if plus.isHittable { plus.tap() }
        else { plus.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        XCTAssertTrue(app.navigationBars["Быстрые действия"].waitForExistence(timeout: 5), "Plus action sheet did not open")
    }

    private func dismissCreateSheet() {
        let sheet = app.navigationBars["Быстрые действия"]
        if app.buttons["Закрыть"].waitForExistence(timeout: 2) {
            app.buttons["Закрыть"].tap()
        } else if sheet.buttons["Готово"].exists {
            sheet.buttons["Готово"].tap()
        } else {
            app.swipeDown()
        }
        if sheet.exists {
            let start = sheet.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95))
            start.press(forDuration: 0.05, thenDragTo: end)
        }
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 4), "Plus sheet did not close")
        _ = app.buttons["dock.create"].waitForExistence(timeout: 4)
    }

    private func tapMenuRow(_ title: String) {
        let row = app.buttons["menu.row.\(title)"]
        if !row.waitForExistence(timeout: 2) {
            let list = app.collectionViews.firstMatch.exists ? app.collectionViews.firstMatch : app.tables.firstMatch
            for _ in 0..<5 where !row.exists {
                if list.exists { list.swipeUp() }
            }
        }
        XCTAssertTrue(row.waitForExistence(timeout: 3), "Menu row \(title) missing")
        if row.isHittable {
            row.tap()
        } else {
            row.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        _ = app.buttons["dock.menu"].waitForExistence(timeout: 6)
    }

    private func switchToCardsIfNeeded() {
        let cards = app.buttons["view.mode.cards"].firstMatch
        if cards.waitForExistence(timeout: 3) { cards.tap() }
        else if app.buttons["Карточки"].firstMatch.waitForExistence(timeout: 1) { app.buttons["Карточки"].firstMatch.tap() }
    }

    private func switchToTableIfNeeded() {
        let table = app.buttons["view.mode.table"].firstMatch
        if table.waitForExistence(timeout: 3) { table.tap() }
        else if app.buttons["Таблица"].firstMatch.waitForExistence(timeout: 1) { app.buttons["Таблица"].firstMatch.tap() }
    }

    private func assertDockPillStableWhileScrolling(page: String) {
        let menu = app.buttons["dock.menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 4), "\(page): menu button missing")
        let list = scrollSurface()
        XCTAssertTrue(list.waitForExistence(timeout: 4), "\(page): list missing")
        list.swipeUp()
        list.swipeUp()
        list.swipeDown()
        list.swipeDown()
        XCTAssertTrue(menu.waitForExistence(timeout: 3), "\(page): menu missing after scroll")
        XCTAssertTrue(menu.isHittable, "\(page): menu not hittable after scroll")
    }

    @discardableResult
    private func openFirstProductionTask() -> Bool {
        let rows = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "list.row.production-"))
        let list = scrollSurface()
        if list.exists { list.swipeUp() }
        for _ in 0..<4 {
            for index in 0..<rows.count {
                let row = rows.element(boundBy: index)
                guard row.exists else { continue }
                if row.isHittable {
                    row.tap()
                } else if row.frame.minY > 180, row.frame.minY < 620 {
                    row.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5)).tap()
                } else {
                    continue
                }
                if app.navigationBars["Выпуск"].waitForExistence(timeout: 3) || app.buttons["release.save"].waitForExistence(timeout: 2) {
                    return true
                }
            }
            if list.exists { list.swipeUp() }
        }
        return false
    }

    private func assertMenuSheetLayoutIsSmall() {
        let probe = app.staticTexts["view.sizes"]
        XCTAssertTrue(probe.waitForExistence(timeout: 6), "View size probe missing")
        let report = probe.label
        XCTAssertFalse(report.isEmpty, "View size probe was empty")
        print("VIEW_SIZE_PROBE \(report)")
        guard let range = report.range(of: "MenuSheet ") else {
            XCTFail("MenuSheet size missing from \(report)")
            return
        }
        let tail = report[range.upperBound...]
        let digits = tail.prefix { $0.isNumber }
        let size = Int(digits) ?? .max
        XCTAssertLessThan(size, 512, "MenuSheet MemoryLayout \(size) exceeds 512 bytes. \(report)")
        if let bodyRange = report.range(of: "MenuSheet.body ") {
            let bodyTail = report[bodyRange.upperBound...]
            let bodySize = Int(bodyTail.prefix { $0.isNumber }) ?? .max
            XCTAssertLessThan(bodySize, 512, "MenuSheet.body MemoryLayout \(bodySize) exceeds 512 bytes. \(report)")
        }
    }

    private func scrollSurface() -> XCUIElement {
        if app.tables.firstMatch.exists { return app.tables.firstMatch }
        if app.collectionViews.firstMatch.exists { return app.collectionViews.firstMatch }
        return app.scrollViews.firstMatch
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
