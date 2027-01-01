import XCTest

final class ScrollAndTabTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uiTestDemo"]
        app.launch()
        XCTAssertTrue(app.buttons["dock.menu"].waitForExistence(timeout: 12), "Dock menu button did not appear")
        XCTAssertGreaterThan(app.buttons["dock.menu"].frame.minY, 400, "Menu button should sit in the bottom dock")
        XCTAssertFalse(app.navigationBars.buttons["dock.menu"].exists, "Menu button must not sit in the top toolbar")
    }

    func testScrollStartsOnWarehouseTableRow() throws {
        tapDock("Склад")
        switchToTableIfNeeded()
        assertScrollStartsOnRow(context: "Warehouse table")
        revealDeleteOnFirstRow()
    }

    func testScrollStartsOnWarehouseCardRow() throws {
        tapDock("Склад")
        switchToCardsIfNeeded()
        assertScrollStartsOnRow(context: "Warehouse cards")
        revealDeleteOnFirstRow()
    }

    func testScrollStartsOnPurchasesRow() throws {
        tapDock("Закупки")
        expandFirstDateGroupIfNeeded()
        assertScrollStartsOnRow(context: "Purchases")
        revealDeleteOnFirstRow()
    }

    func testScrollStartsOnRecipesRow() throws {
        openMenu()
        tapMenuRow("Рецепты")
        switchToCardsIfNeeded()
        assertScrollStartsOnRow(context: "Recipes")
        revealDeleteOnFirstRow()
    }

    func testDateGroupCollapseKeepsHeaderInPlace() throws {
        tapDock("Производство")
        let header = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "date.group.header.")).firstMatch
        if !header.waitForExistence(timeout: 4) {
            let fallback = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "позиц")).firstMatch
            XCTAssertTrue(fallback.waitForExistence(timeout: 4), "Production date group header missing")
            fallback.tap()
            attachScreenshot("production-group-expanded")
            fallback.tap()
            attachScreenshot("production-group-collapsed")
            return
        }
        XCTAssertTrue(header.exists, "Production date group header missing")
        let before = header.frame
        attachScreenshot("production-group-expanded")
        if header.isHittable { header.tap() }
        else { header.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        let after = header.frame
        attachScreenshot("production-group-collapsed")
        XCTAssertEqual(before.minY, after.minY, accuracy: 12, "Collapsing a date group moved the header")
        XCTAssertTrue(header.exists)
        header.tap()
        XCTAssertTrue(firstRow().waitForExistence(timeout: 4), "Rows did not return after expanding the date group")
    }

    func testQuickStockEditorStaysOpenAndSavesInTableAndCards() throws {
        tapDock("Склад")
        for mode in ["table", "cards"] {
            if mode == "table" { switchToTableIfNeeded() }
            else { switchToCardsIfNeeded() }
            let pill = hittableStockPill()
            let before = pill.label
            pill.tap()
            let close = app.buttons["Закрыть"]
            XCTAssertTrue(close.waitForExistence(timeout: 4), "\(mode): quick stock editor did not open")
            XCTAssertTrue(app.buttons["Сохранить"].waitForExistence(timeout: 2) || app.staticTexts["Сохранить"].waitForExistence(timeout: 1), "\(mode): save control missing")
            let dismissed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: close)
            let stay = XCTWaiter.wait(for: [dismissed], timeout: 2)
            XCTAssertEqual(stay, .timedOut, "\(mode): quick stock editor dismissed within 2 seconds")
            XCTAssertTrue(close.exists, "\(mode): quick stock editor dismissed within 2 seconds")
            XCTAssertTrue(app.navigationBars["Склад"].exists || app.staticTexts["list.count"].exists, "\(mode): left Warehouse while the editor was open")
            let field = app.textFields.firstMatch
            XCTAssertTrue(field.waitForExistence(timeout: 3), "\(mode): quantity field missing")
            field.tap()
            field.typeText("9")
            app.buttons["Сохранить"].tap()
            XCTAssertTrue(close.waitForNonExistence(timeout: 5), "\(mode): editor did not close after save")
            XCTAssertTrue(app.buttons["dock.tab.Склад"].waitForExistence(timeout: 4), "\(mode): Warehouse tab disappeared after save")
            XCTAssertTrue(app.navigationBars["Склад"].exists || app.staticTexts["list.count"].exists, "\(mode): did not stay on Warehouse after save")
            let updated = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "9")).firstMatch
            XCTAssertTrue(updated.waitForExistence(timeout: 4) || before != pill.label, "\(mode): saved quantity did not update")
            attachScreenshot("stock-editor-\(mode)-saved")
        }
    }

    func testPurchasesDateGroupsToggleInTableAndCards() throws {
        tapDock("Закупки")
        assertDateGroupsToggle(context: "Purchases")
    }

    func testProductionDateGroupsToggleInTableAndCards() throws {
        tapDock("Производство")
        assertDateGroupsToggle(context: "Production")
    }

    func testCompactListChromeKeepsActionsReachable() throws {
        tapDock("Склад")
        XCTAssertTrue(app.textFields.firstMatch.waitForExistence(timeout: 5) || app.searchFields.firstMatch.waitForExistence(timeout: 2), "Warehouse search missing")
        XCTAssertTrue(app.buttons["view.mode.table"].waitForExistence(timeout: 4) || app.buttons["Таблица"].waitForExistence(timeout: 2))
        XCTAssertTrue(overflowControl().waitForExistence(timeout: 4), "Warehouse overflow missing")
        XCTAssertTrue(app.buttons["dock.create"].exists, "Dock plus must stay available")
        XCTAssertGreaterThan(app.buttons["dock.create"].frame.minY, 400, "Plus must sit in the bottom dock")
        overflowControl().tap()
        XCTAssertTrue(app.buttons["Массово"].waitForExistence(timeout: 3), "Массово should stay in the overflow menu")
        dismissOverflow()

        tapDock("Закупки")
        XCTAssertTrue(overflowControl().waitForExistence(timeout: 4), "Purchases overflow missing")
        if app.buttons["list.bulk"].waitForExistence(timeout: 2) {
            XCTAssertTrue(app.buttons["Принять все"].exists || app.buttons["list.bulk"].exists)
        }
        overflowControl().tap()
        XCTAssertTrue(app.buttons["Массово"].waitForExistence(timeout: 3) || app.buttons["Принять все"].waitForExistence(timeout: 2), "Purchases bulk actions missing from overflow")
        XCTAssertTrue(app.buttons["Свернуть все"].exists || app.buttons["Развернуть все"].exists, "Collapse all should stay reachable")
        dismissOverflow()

        tapDock("Производство")
        XCTAssertTrue(overflowControl().waitForExistence(timeout: 4), "Production overflow missing")
        overflowControl().tap()
        XCTAssertTrue(app.buttons["Массово"].waitForExistence(timeout: 3) || app.buttons["Выпустить готовые"].waitForExistence(timeout: 2), "Production bulk actions missing from overflow")
        XCTAssertTrue(app.buttons["Свернуть все"].exists || app.buttons["Развернуть все"].exists, "Collapse all should stay reachable")
        dismissOverflow()
        attachScreenshot("compact-chrome-production")
    }

    func testTabCycleKeepsContentAndChrome() throws {
        for cycle in 1...4 {
            tapDock("Обзор")
            assertOverviewVisible(cycle: cycle)
            tapDock("Склад")
            assertWarehouseVisible(cycle: cycle)
            tapDock("Закупки")
            assertPurchasesVisible(cycle: cycle)
            tapDock("Производство")
            assertProductionVisible(cycle: cycle)
            tapDock("Обзор")
            tapDock("Обзор")
            assertOverviewVisible(cycle: cycle)
            tapDock("Склад")
            assertWarehouseVisible(cycle: cycle)
        }

        tapDock("Склад")
        switchToCardsIfNeeded()
        let row = firstRow()
        row.swipeLeft()
        if app.buttons["swipe.delete"].waitForExistence(timeout: 2) {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.3)).tap()
        }
        let pill = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Изменить остаток")).firstMatch
        if pill.waitForExistence(timeout: 3) {
            pill.tap()
            if app.buttons["Закрыть"].waitForExistence(timeout: 2) {
                app.buttons["Закрыть"].tap()
            } else {
                app.swipeDown()
            }
        }

        if app.buttons["Закрыть"].waitForExistence(timeout: 1) {
            app.buttons["Закрыть"].tap()
        }
        tapDock("Обзор")
        assertOverviewVisible(cycle: 99)
        tapDock("Склад")
        assertWarehouseVisible(cycle: 99)
        XCTAssertTrue(app.buttons["dock.menu"].isHittable)
    }

    func testDockShrinksOnScrollAndTabsStayTappable() throws {
        tapDock("Склад")
        switchToTableIfNeeded()
        let list = scrollSurface()
        XCTAssertTrue(list.waitForExistence(timeout: 4), "Warehouse list missing")
        attachScreenshot("dock-expanded-warehouse")
        XCTAssertGreaterThan(app.buttons["dock.menu"].frame.height, 50, "Expanded dock should keep the tall capsule")
        app.buttons["dock.create"].tap()
        XCTAssertTrue(app.navigationBars["Быстрые действия"].waitForExistence(timeout: 5), "Plus sheet did not open while the dock was expanded")
        closeCreateSheet()
        XCTAssertTrue(app.buttons["dock.create"].waitForExistence(timeout: 4))
        app.buttons["dock.menu"].tap()
        XCTAssertTrue(app.navigationBars["Меню"].waitForExistence(timeout: 6), "Menu sheet did not open while the dock was expanded")
        closeMenuIfOpen()
        XCTAssertTrue(app.buttons["dock.menu"].waitForExistence(timeout: 4))
        list.swipeUp()
        list.swipeUp()
        attachScreenshot("dock-compact-warehouse")
        XCTAssertTrue(app.otherElements["dock.compact"].waitForExistence(timeout: 3) || app.buttons["dock.menu"].frame.height < 54, "Dock should shrink on scroll down")
        for title in ["Обзор", "Склад", "Закупки", "Производство"] {
            let tab = app.buttons["dock.tab.\(title)"]
            XCTAssertTrue(tab.waitForExistence(timeout: 3), "Compact dock missing tab \(title)")
            XCTAssertTrue(tab.isHittable, "Compact dock tab \(title) must stay tappable")
        }
        XCTAssertTrue(app.buttons["dock.create"].isHittable, "Plus must stay tappable while shrunk")
        XCTAssertTrue(app.buttons["dock.menu"].isHittable, "Menu must stay tappable while shrunk")
        app.buttons["dock.create"].tap()
        XCTAssertTrue(app.navigationBars["Быстрые действия"].waitForExistence(timeout: 5), "Plus sheet did not open while the dock was shrunk")
        closeCreateSheet()
        XCTAssertTrue(app.buttons["dock.create"].waitForExistence(timeout: 4))
        app.buttons["dock.menu"].tap()
        XCTAssertTrue(app.navigationBars["Меню"].waitForExistence(timeout: 6), "Menu sheet did not open while the dock was shrunk")
        closeMenuIfOpen()
        XCTAssertTrue(app.buttons["dock.tab.Закупки"].waitForExistence(timeout: 4))
        app.buttons["dock.tab.Закупки"].tap()
        XCTAssertTrue(app.navigationBars["Закупки"].waitForExistence(timeout: 5), "Tab tap in the shrunk dock did not open Purchases")
        XCTAssertTrue(app.staticTexts["list.count"].waitForExistence(timeout: 4) || app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "date.group.header.")).firstMatch.waitForExistence(timeout: 3), "Purchases content blank after compact tab tap")
        assertDockExpanded(context: "after compact tab switch")
    }

    func testRapidScrollKeepsDockConsistentOnMainTabs() throws {
        for tab in ["Склад", "Закупки", "Производство"] {
            tapDock(tab)
            if tab == "Склад" { switchToTableIfNeeded() }
            if tab != "Склад" { expandFirstDateGroupIfNeeded() }
            let list = scrollSurface()
            XCTAssertTrue(list.waitForExistence(timeout: 4), "\(tab): list missing")
            for _ in 0..<3 { list.swipeDown() }
            assertDockExpanded(context: "\(tab) at top")
            assertDockControlsHittable(context: "\(tab) at top")
            attachScreenshot("dock-\(tab)-top-full")

            for _ in 0..<5 {
                list.swipeUp(velocity: .fast)
                list.swipeDown(velocity: .fast)
            }
            list.swipeUp(velocity: .fast)
            list.swipeUp(velocity: .fast)
            assertDockShrunk(context: "\(tab) after down-scroll")
            assertDockControlsHittable(context: "\(tab) shrunk")
            attachScreenshot("dock-\(tab)-shrunk")

            app.buttons["dock.create"].tap()
            XCTAssertTrue(app.navigationBars["Быстрые действия"].waitForExistence(timeout: 5), "\(tab): plus did not open while shrunk")
            closeCreateSheet()
            XCTAssertTrue(app.buttons["dock.create"].waitForExistence(timeout: 4))
            app.buttons["dock.menu"].tap()
            XCTAssertTrue(app.navigationBars["Меню"].waitForExistence(timeout: 6), "\(tab): menu did not open while shrunk")
            closeMenuIfOpen()
            XCTAssertTrue(app.buttons["dock.menu"].waitForExistence(timeout: 4))

            list.swipeUp(velocity: .fast)
            assertDockShrunk(context: "\(tab) shrunk before tab switch")
            let destination = tab == "Склад" ? "Закупки" : tab == "Закупки" ? "Производство" : "Обзор"
            app.buttons["dock.tab.\(destination)"].tap()
            assertDestinationVisible(destination)
            assertDockExpanded(context: "\(tab) -> \(destination) reset")
        }
    }

    func testDoubleTabSwitchDuringDockAnimationKeepsContent() throws {
        tapDock("Склад")
        switchToTableIfNeeded()
        let list = scrollSurface()
        list.swipeUp()
        list.swipeUp()
        assertDockShrunk(context: "warehouse before double switch")
        app.buttons["dock.tab.Закупки"].tap()
        app.buttons["dock.tab.Производство"].tap()
        assertDestinationVisible("Производство")
        XCTAssertTrue(app.buttons["dock.menu"].isHittable)
        app.buttons["dock.tab.Обзор"].tap()
        assertDestinationVisible("Обзор")
        app.buttons["dock.tab.Склад"].tap()
        assertDestinationVisible("Склад")
        attachScreenshot("dock-double-switch-warehouse")
    }

    func testPullToRefreshDoesNotFlipDock() throws {
        tapDock("Склад")
        switchToTableIfNeeded()
        let list = scrollSurface()
        for _ in 0..<3 { list.swipeDown() }
        assertDockExpanded(context: "before pull")
        let start = list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25))
        let end = list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72))
        start.press(forDuration: 0.05, thenDragTo: end)
        assertDockExpanded(context: "after pull-to-refresh overscroll")
        assertDockControlsHittable(context: "after pull-to-refresh")
        attachScreenshot("dock-after-pull-refresh")
    }

    func testDockShrinkFrameSequence() throws {
        continueAfterFailure = true
        tapDock("Склад")
        switchToTableIfNeeded()
        let list = scrollSurface()
        XCTAssertTrue(list.waitForExistence(timeout: 4))
        for _ in 0..<2 { list.swipeDown() }
        attachScreenshot("dock-frame-00-full")
        assertDockExpanded(context: "frame sequence start")
        let start = list.coordinate(withNormalizedOffset: CGVector(dx: 0.50, dy: 0.70))
        let end = list.coordinate(withNormalizedOffset: CGVector(dx: 0.50, dy: 0.22))
        start.press(forDuration: 0.01, thenDragTo: end)
        for index in 1...6 {
            attachScreenshot(String(format: "dock-frame-%02d-shrink", index))
        }
        attachScreenshot("dock-frame-07-shrunk")
        assertDockControlsHittable(context: "frame sequence shrunk")
        for _ in 0..<3 { list.swipeDown() }
        attachScreenshot("dock-frame-08-full-again")
        assertDockExpanded(context: "frame sequence restored")
    }

    func testListChromeMarginsAreEqual() throws {
        tapDock("Склад")
        switchToTableIfNeeded()
        assertEqualChromeMargins(context: "Warehouse")
        attachScreenshot("margin-warehouse")

        tapDock("Закупки")
        expandFirstDateGroupIfNeeded()
        assertEqualChromeMargins(context: "Purchases")
        attachScreenshot("margin-purchases")

        tapDock("Производство")
        expandFirstDateGroupIfNeeded()
        assertEqualChromeMargins(context: "Production")
        attachScreenshot("margin-production")
    }

    func testSelectedFilterChipKeepsItsPill() throws {
        tapDock("Склад")
        assertSelectedChipLooksCorrect(context: "Warehouse after launch")
        attachScreenshot("chip-01-warehouse-launch")

        let list = scrollSurface()
        XCTAssertTrue(list.waitForExistence(timeout: 4))
        list.swipeUp()
        list.swipeUp()
        XCTAssertTrue(app.otherElements["filter.track"].waitForExistence(timeout: 3) || app.buttons["filter.chip.Все"].waitForExistence(timeout: 2), "Pinned warehouse chips missing after scroll")
        assertSelectedChipLooksCorrect(context: "Warehouse after chips pin")
        attachScreenshot("chip-02-warehouse-pinned")

        tapDock("Закупки")
        assertSelectedChipLooksCorrect(context: "Purchases after tab switch")
        attachScreenshot("chip-03-purchases")
        tapDock("Производство")
        assertSelectedChipLooksCorrect(context: "Production after tab switch")
        tapDock("Склад")
        assertSelectedChipLooksCorrect(context: "Warehouse after returning to the tab")
        attachScreenshot("chip-04-warehouse-return")

        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(app.buttons["dock.menu"].waitForExistence(timeout: 8), "App did not return from background")
        tapDock("Склад")
        assertSelectedChipLooksCorrect(context: "Warehouse after background and return")
        attachScreenshot("chip-05-warehouse-foreground")
        assertDockPillLooksCorrect(context: "Dock after background and return")
    }

    func testLastWarehouseRowScrollsAboveDock() throws {
        tapDock("Склад")
        switchToTableIfNeeded()
        let list = scrollSurface()
        XCTAssertTrue(list.waitForExistence(timeout: 4))
        for _ in 0..<8 { list.swipeUp() }
        let rows = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "list.row."))
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 4), "No warehouse rows after scrolling to the end")
        let dockTop = app.buttons["dock.menu"].frame.minY
        var lastVisible: XCUIElement?
        for index in 0..<rows.count {
            let row = rows.element(boundBy: index)
            if row.exists, row.frame.height > 20, row.frame.minY > 80 {
                lastVisible = row
            }
        }
        let row = try XCTUnwrap(lastVisible, "Last warehouse row missing")
        XCTAssertLessThan(row.frame.maxY, dockTop - 2, "Last warehouse row is covered by the dock")
        attachScreenshot("warehouse-last-row-above-dock")
    }

    private func assertScrollStartsOnRow(context: String) {
        let row = firstRow()
        let before = row.identifier
        let beforeY = row.frame.minY
        let start = row.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.5))
        let end = row.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: -2.4))
        start.press(forDuration: 0.05, thenDragTo: end)
        let afterRows = visibleRows()
        XCTAssertFalse(afterRows.isEmpty, "\(context): no rows after swipe")
        let moved = afterRows[0].identifier != before || abs(afterRows[0].frame.minY - beforeY) > 8 || afterRows.contains(where: { $0.frame.minY + 20 < beforeY })
        let later = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "list.row.")).element(boundBy: min(6, max(afterRows.count - 1, 0)))
        XCTAssertTrue(moved || later.isHittable, "\(context): swipe starting on a row did not scroll the list")
    }

    private func revealDeleteOnFirstRow() {
        let row = hittableRow()
        let start = row.coordinate(withNormalizedOffset: CGVector(dx: 0.88, dy: 0.5))
        let end = row.coordinate(withNormalizedOffset: CGVector(dx: 0.52, dy: 0.5))
        start.press(forDuration: 0.08, thenDragTo: end)
        if !app.buttons["swipe.delete"].waitForExistence(timeout: 1.5) {
            row.swipeLeft()
        }
        XCTAssertTrue(app.buttons["swipe.delete"].waitForExistence(timeout: 3) || app.buttons["Удалить"].waitForExistence(timeout: 2), "Horizontal swipe did not reveal Delete")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.28)).tap()
    }

    private func hittableRow() -> XCUIElement {
        let buttons = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "list.row."))
        XCTAssertTrue(buttons.firstMatch.waitForExistence(timeout: 6) || firstRow().exists, "No list row found")
        if let row = visibleHittableRow(in: buttons) { return row }
        let rows = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "list.row."))
        if let row = visibleHittableRow(in: rows) { return row }
        return firstRow()
    }

    private func visibleHittableRow(in query: XCUIElementQuery) -> XCUIElement? {
        let dockTop = app.buttons["dock.menu"].exists ? app.buttons["dock.menu"].frame.minY - 8 : 10_000
        for index in 0..<query.count {
            let row = query.element(boundBy: index)
            let frame = row.frame
            if row.exists, row.isHittable, !frame.isEmpty, frame.maxY < dockTop, frame.minY > 120, frame.height > 36 {
                return row
            }
        }
        return nil
    }

    private func dismissOverflow() {
        if app.buttons["Отмена"].waitForExistence(timeout: 1) {
            app.buttons["Отмена"].tap()
        } else {
            app.tap()
        }
    }

    private func assertOverviewVisible(cycle: Int) {
        let marker = app.staticTexts["Обзор склада"].firstMatch
        let alt = app.navigationBars["Обзор склада"]
        XCTAssertTrue(marker.waitForExistence(timeout: 5) || alt.waitForExistence(timeout: 2) || app.staticTexts["Стоимость склада"].waitForExistence(timeout: 2), "Overview blank on cycle \(cycle)")
        XCTAssertTrue(app.buttons["dock.menu"].isHittable, "Dock menu missing on Overview cycle \(cycle)")
    }

    private func assertWarehouseVisible(cycle: Int) {
        XCTAssertTrue(app.staticTexts["list.count"].waitForExistence(timeout: 5) || app.navigationBars["Склад"].waitForExistence(timeout: 2), "Warehouse blank on cycle \(cycle)")
        XCTAssertTrue(firstRow().waitForExistence(timeout: 4), "Warehouse rows missing on cycle \(cycle)")
        XCTAssertTrue(app.buttons["dock.menu"].isHittable)
    }

    private func assertPurchasesVisible(cycle: Int) {
        XCTAssertTrue(app.navigationBars["Закупки"].waitForExistence(timeout: 5) || app.staticTexts["list.count"].waitForExistence(timeout: 2), "Purchases blank on cycle \(cycle)")
        XCTAssertTrue(app.buttons["dock.menu"].isHittable)
    }

    private func assertProductionVisible(cycle: Int) {
        XCTAssertTrue(app.navigationBars["Производство"].waitForExistence(timeout: 5) || app.staticTexts["list.count"].waitForExistence(timeout: 2), "Production blank on cycle \(cycle)")
        XCTAssertTrue(app.buttons["dock.menu"].isHittable)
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

    private func firstRow() -> XCUIElement {
        expandFirstDateGroupIfNeeded()
        let rows = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "list.row."))
        if !rows.firstMatch.waitForExistence(timeout: 3) {
            revealListRows()
        }
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 6), "No list row found")
        if let visible = visibleHittableRow(in: rows) { return visible }
        return rows.firstMatch
    }

    private func revealListRows() {
        let list = app.collectionViews.firstMatch.exists ? app.collectionViews.firstMatch : (app.tables.firstMatch.exists ? app.tables.firstMatch : app.scrollViews.firstMatch)
        if list.exists {
            list.swipeUp()
        }
    }

    private func visibleRows() -> [XCUIElement] {
        let rows = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "list.row."))
        return (0..<rows.count).map { rows.element(boundBy: $0) }.filter { $0.exists }
    }

    private func hittableStockPill() -> XCUIElement {
        let pills = app.buttons.matching(identifier: "stock.pill")
        XCTAssertTrue(pills.firstMatch.waitForExistence(timeout: 5), "Stock edit pill missing")
        for index in 0..<pills.count {
            let pill = pills.element(boundBy: index)
            if pill.exists, pill.isHittable, pill.frame.minY > 140, pill.frame.maxY < app.buttons["dock.menu"].frame.minY - 8 {
                return pill
            }
        }
        return pills.firstMatch
    }

    private func assertDateGroupsToggle(context: String) {
        if app.buttons["filter.chip.Все"].waitForExistence(timeout: 4) {
            app.buttons["filter.chip.Все"].tap()
        }
        for mode in ["table", "cards"] {
            if mode == "table" { switchToTableIfNeeded() }
            else { switchToCardsIfNeeded() }
            let header = collapsedDateGroup()
            XCTAssertTrue(header.waitForExistence(timeout: 5), "\(context) \(mode): collapsed date group missing")
            XCTAssertEqual(header.value as? String, "Свёрнуто", "\(context) \(mode): expected a collapsed date group")
            let headerID = header.identifier
            header.tap()
            let opened = app.descendants(matching: .any).matching(identifier: headerID).firstMatch
            XCTAssertTrue(opened.waitForExistence(timeout: 3), "\(context) \(mode): date group header disappeared after tap")
            XCTAssertEqual(opened.value as? String, "Развёрнуто", "\(context) \(mode): tapping a collapsed date group did not open it")
            let rows = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "list.row."))
            XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 4), "\(context) \(mode): opening a date group did not show item rows")
            opened.tap()
            let closed = app.descendants(matching: .any).matching(identifier: headerID).firstMatch
            XCTAssertTrue(closed.waitForExistence(timeout: 3))
            XCTAssertEqual(closed.value as? String, "Свёрнуто", "\(context) \(mode): tapping the open date group did not collapse it")
        }
    }

    private func collapsedDateGroup() -> XCUIElement {
        let headers = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "date.group.header."))
        XCTAssertTrue(headers.firstMatch.waitForExistence(timeout: 5), "No date group header found")
        for index in 0..<headers.count {
            let header = headers.element(boundBy: index)
            if (header.value as? String) == "Свёрнуто" { return header }
        }
        return headers.firstMatch
    }

    private func assertEqualChromeMargins(context: String) {
        let screenWidth = app.windows.firstMatch.frame.width
        XCTAssertGreaterThan(screenWidth, 300, "\(context): window width missing")
        let search = app.descendants(matching: .any).matching(identifier: "search.capsule").firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5), "\(context): search capsule missing")
        let chips = app.descendants(matching: .any).matching(identifier: "filter.track").firstMatch
        XCTAssertTrue(chips.waitForExistence(timeout: 4), "\(context): filter chips missing")
        let overflow = app.buttons["list.overflow"]
        XCTAssertTrue(overflow.waitForExistence(timeout: 3), "\(context): overflow button missing")
        var frames: [(String, CGRect)] = [
            ("search", search.frame),
            ("chips", chips.frame)
        ]
        let stats = app.descendants(matching: .any).matching(identifier: "list.stats").firstMatch
        if stats.waitForExistence(timeout: 2) {
            frames.append(("summary", stats.frame))
        }
        if context == "Warehouse" {
            let card = firstRow()
            XCTAssertTrue(card.waitForExistence(timeout: 4), "\(context): list card missing")
            frames.append(("card", card.frame))
        }

        let referenceLeft = chips.frame.minX
        for (name, frame) in frames {
            let left = frame.minX
            let right = screenWidth - frame.maxX
            if name == "search" {
                XCTAssertEqual(left, referenceLeft, accuracy: 2, "\(context): search left margin \(left) != chips left margin \(referenceLeft)")
            } else {
                XCTAssertEqual(left, right, accuracy: 2, "\(context): \(name) left margin \(left) != right margin \(right)")
                XCTAssertEqual(left, referenceLeft, accuracy: 2, "\(context): \(name) left margin \(left) != chips left margin \(referenceLeft)")
            }
            XCTAssertGreaterThan(screenWidth - frame.maxX, 12, "\(context): \(name) is too close to the right edge")
        }
        XCTAssertLessThanOrEqual(overflow.frame.maxX, screenWidth - 12, "\(context): overflow button touches the right edge")
        XCTAssertEqual(screenWidth - overflow.frame.maxX, referenceLeft, accuracy: 2, "\(context): overflow right margin does not match the chips left margin")
    }

    private func assertSelectedChipLooksCorrect(context: String) {
        let track = app.descendants(matching: .any).matching(identifier: "filter.track").firstMatch
        XCTAssertTrue(track.waitForExistence(timeout: 5), "\(context): filter track missing")
        let selected = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "filter.chip.")).allElementsBoundByIndex.first(where: { $0.isSelected })
        XCTAssertNotNil(selected, "\(context): no selected filter chip")
        guard let selected else { return }
        XCTAssertGreaterThan(selected.frame.width, 44, "\(context): selected chip is too narrow")
        let pill = app.descendants(matching: .any).matching(identifier: "filter.pill").firstMatch
        XCTAssertTrue(pill.waitForExistence(timeout: 3), "\(context): selected chip pill missing")
        XCTAssertGreaterThan(pill.frame.width, 36, "\(context): selected chip pill collapsed to a sliver, width \(pill.frame.width)")
        XCTAssertGreaterThan(pill.frame.width, selected.frame.width * 0.72, "\(context): pill width \(pill.frame.width) does not cover selected chip \(selected.frame.width)")
        XCTAssertGreaterThan(pill.frame.height, 24, "\(context): selected chip pill is too short")
        assertDockPillLooksCorrect(context: context)
    }

    private func assertDockPillLooksCorrect(context: String) {
        let selectedTab = ["Обзор", "Склад", "Закупки", "Производство"]
            .map { app.buttons["dock.tab.\($0)"] }
            .first(where: { $0.exists && $0.isSelected })
        XCTAssertNotNil(selectedTab, "\(context): no selected dock tab")
        let pill = app.descendants(matching: .any).matching(identifier: "dock.pill").firstMatch
        XCTAssertTrue(pill.waitForExistence(timeout: 3), "\(context): dock selection pill missing")
        XCTAssertGreaterThan(pill.frame.width, 36, "\(context): dock pill collapsed, width \(pill.frame.width)")
        if let selectedTab {
            XCTAssertGreaterThan(pill.frame.width, selectedTab.frame.width * 0.55, "\(context): dock pill does not cover the selected tab")
        }
    }

    private func tapDock(_ title: String) {
        let tab = app.buttons["dock.tab.\(title)"]
        XCTAssertTrue(tab.waitForExistence(timeout: 4), "Missing tab \(title)")
        if tab.isHittable { tab.tap() }
        else { tab.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
    }

    private func assertDockExpanded(context: String) {
        let menu = app.buttons["dock.menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 3), "\(context): dock menu missing")
        let expanded = app.otherElements["dock.expanded"].waitForExistence(timeout: 1) || menu.frame.height >= 50
        XCTAssertTrue(expanded, "\(context): dock should be full size, menu height \(menu.frame.height)")
    }

    private func assertDockShrunk(context: String) {
        let menu = app.buttons["dock.menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 3), "\(context): dock menu missing")
        let shrunk = app.otherElements["dock.compact"].waitForExistence(timeout: 2) || menu.frame.height < 54
        XCTAssertTrue(shrunk, "\(context): dock should be shrunk, menu height \(menu.frame.height)")
    }

    private func assertDockControlsHittable(context: String) {
        for title in ["Обзор", "Склад", "Закупки", "Производство"] {
            let tab = app.buttons["dock.tab.\(title)"]
            XCTAssertTrue(tab.waitForExistence(timeout: 3), "\(context): missing tab \(title)")
            XCTAssertTrue(tab.isHittable, "\(context): tab \(title) is not hittable")
        }
        XCTAssertTrue(app.buttons["dock.create"].isHittable, "\(context): plus is not hittable")
        XCTAssertTrue(app.buttons["dock.menu"].isHittable, "\(context): menu is not hittable")
    }

    private func assertDestinationVisible(_ title: String) {
        switch title {
        case "Обзор":
            XCTAssertTrue(app.staticTexts["Обзор склада"].waitForExistence(timeout: 5) || app.navigationBars["Обзор склада"].waitForExistence(timeout: 2) || app.staticTexts["Стоимость склада"].waitForExistence(timeout: 2), "Overview blank after tab switch")
        case "Склад":
            XCTAssertTrue(app.navigationBars["Склад"].waitForExistence(timeout: 5) || app.staticTexts["list.count"].waitForExistence(timeout: 2), "Warehouse blank after tab switch")
            XCTAssertTrue(firstRow().waitForExistence(timeout: 4), "Warehouse rows missing after tab switch")
        case "Закупки":
            XCTAssertTrue(app.navigationBars["Закупки"].waitForExistence(timeout: 5) || app.staticTexts["list.count"].waitForExistence(timeout: 2), "Purchases blank after tab switch")
        case "Производство":
            XCTAssertTrue(app.navigationBars["Производство"].waitForExistence(timeout: 5) || app.staticTexts["list.count"].waitForExistence(timeout: 2), "Production blank after tab switch")
        default:
            XCTFail("Unknown destination \(title)")
        }
    }

    private func scrollSurface() -> XCUIElement {
        if app.tables.firstMatch.exists { return app.tables.firstMatch }
        if app.collectionViews.firstMatch.exists { return app.collectionViews.firstMatch }
        return app.scrollViews.firstMatch
    }

    private func openMenu() {
        XCTAssertTrue(app.buttons["dock.menu"].waitForExistence(timeout: 6))
        let menu = app.buttons["dock.menu"]
        if menu.isHittable { menu.tap() }
        else { menu.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        XCTAssertTrue(app.navigationBars["Меню"].waitForExistence(timeout: 6), "Menu sheet did not open")
    }

    private func closeMenuIfOpen() {
        let done = app.navigationBars["Меню"].buttons["Готово"]
        if done.exists { done.tap() }
    }

    private func closeCreateSheet() {
        let sheet = app.navigationBars["Быстрые действия"]
        if app.buttons["Закрыть"].waitForExistence(timeout: 2) {
            app.buttons["Закрыть"].tap()
        } else {
            app.swipeDown()
        }
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 4), "Plus sheet did not close")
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
        row.tap()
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
}
