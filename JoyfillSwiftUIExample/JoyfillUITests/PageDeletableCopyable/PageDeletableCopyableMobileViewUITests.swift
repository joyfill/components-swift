//
//  PageDeletableCopyableMobileViewUITests.swift
//  JoyfillExample
//

import XCTest

final class PageDeletableCopyableMobileViewUITests: JoyfillUITestsBaseClass {
    override func getJSONFileNameForTest() -> String {
        return "PageDeletableCopyableMobileView"
    }

    override func getGotoLaunchArguments() -> [(String, String?)] {
        return [
            ("--page-delete-enabled", "true"),
            ("--page-duplicate-enabled", "true"),
        ]
    }

    private func openPageNavigationSheet() {
        let pageNavigationButton = app.buttons["PageNavigationIdentifier"]
        XCTAssertTrue(pageNavigationButton.waitForExistence(timeout: 5), "Page navigation button should exist.")
        pageNavigationButton.tap()
    }

    // MARK: - Ellipsis-menu + name-popup helpers

    /// Copyable pages tuck Rename/Duplicate/Delete behind an ellipsis menu; open it before tapping an item.
    @discardableResult
    private func openRowActionsMenu(_ row: XCUIElement, timeout: TimeInterval = 3) -> Bool {
        let menu = row.descendants(matching: .button).matching(identifier: "PageActionsMenuIdentifier").firstMatch
        guard menu.waitForExistence(timeout: timeout) else { return false }
        menu.tap()
        return true
    }

    /// A SwiftUI Menu item renders inside a popover collection view; prefer that scope so a menu
    /// item never collides with a same-identifier control elsewhere on screen (see the main suite).
    private func menuItemButton(_ identifier: String, timeout: TimeInterval = 3) -> XCUIElement {
        let inCollection = app.collectionViews.buttons[identifier]
        if inCollection.waitForExistence(timeout: timeout) { return inCollection }
        return app.buttons[identifier]
    }

    /// Opens the row's actions menu and taps Duplicate, landing on the name popup.
    private func openMenuAndTapDuplicate(_ row: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(openRowActionsMenu(row), "Actions menu should open for a copyable page.", file: file, line: line)
        let duplicateItem = menuItemButton("PageDuplicateIdentifier")
        XCTAssertTrue(duplicateItem.waitForExistence(timeout: 3), "Duplicate item should appear in the menu.", file: file, line: line)
        duplicateItem.tap()
    }

    /// Deletes via the menu (copyable page) or the direct icon (non-copyable, deletable page).
    private func tapRowDelete(_ row: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        if openRowActionsMenu(row, timeout: 1) {
            let deleteItem = menuItemButton("PageDeleteIdentifier")
            XCTAssertTrue(deleteItem.waitForExistence(timeout: 3), "Delete item should appear in the menu.", file: file, line: line)
            deleteItem.tap()
            return
        }
        let direct = row.descendants(matching: .button).matching(identifier: "PageDeleteIdentifier").firstMatch
        XCTAssertTrue(direct.waitForExistence(timeout: 2), "Delete button should exist on the row.", file: file, line: line)
        direct.tap()
    }

    private func dismissPopupKeyboardIfNeeded() {
        let nameField = app.textFields["PageNameTextFieldIdentifier"]
        if nameField.waitForExistence(timeout: 2), app.keyboards.element.exists {
            nameField.typeText("\n")
        }
    }

    /// Confirms the name popup for a single-mode (with-values only) copy: asserts it offers one Save
    /// (not the both-modes choice) and taps it.
    private func confirmSingleModeSaveOrFail(file: StaticString = #filePath, line: UInt = #line) {
        dismissPopupKeyboardIfNeeded()
        XCTAssertFalse(app.buttons["PageNameSaveWithValuesIdentifier"].exists,
                       "Copy of a with-values-only page must not offer the both-modes choice.", file: file, line: line)
        let save = app.buttons["PageNameSaveIdentifier"]
        XCTAssertTrue(save.waitForExistence(timeout: 3), "Single-mode copy popup should expose one Save button.", file: file, line: line)
        save.tap()
    }

    /// Returns the mobile-view page row and its index within the current page-row query.
    /// The fixture's mobile-view page is intentionally restrictive (deletable=false,
    /// copyable=[with-values]) so the copy keeps that copyable and still becomes deletable.
    private func mobileViewPageRowOrFail(file: StaticString = #filePath, line: UInt = #line) -> (row: XCUIElement, index: Int)? {
        let pageRows = app.buttons.matching(identifier: "PageSelectionIdentifier")
        XCTAssertTrue(pageRows.firstMatch.waitForExistence(timeout: 8), "Page rows should appear in the sheet.", file: file, line: line)

        let rows = pageRows.allElementsBoundByIndex
        guard let idx = rows.firstIndex(where: { $0.label.contains("Mobile View Page") || $0.staticTexts["Mobile View Page"].exists }) else {
            XCTFail("Mobile-view page row should be visible — confirms mobile view is active.", file: file, line: line)
            return nil
        }
        return (rows[idx], idx)
    }

    /// Confirms that after duplicating the mobile-view page, the new page is deletable
    /// and keeps the source `copyable=[with-values]` (single-mode popup, no both-modes choice).
    /// The source page stays non-deletable.
    func testDuplicateInMobileViewKeepsCopyableAndForcesDeletable() {
        openPageNavigationSheet()
        guard let original = mobileViewPageRowOrFail() else { return }

        let pageRows = app.buttons.matching(identifier: "PageSelectionIdentifier")
        let initialCount = pageRows.count

        // Source page is restrictive in the fixture (deletable=false): no delete control should be visible on it.
        let originalDeleteBefore = original.row.descendants(matching: .button).matching(identifier: "PageDeleteIdentifier")
        XCTAssertEqual(originalDeleteBefore.count, 0,
                       "Source mobile-view page is restrictive (deletable=false) — no delete control expected before duplication.")

        // 1. Duplicate the source via its ellipsis menu. copyable=[with-values] → single-mode name popup.
        openMenuAndTapDuplicate(original.row)
        confirmSingleModeSaveOrFail()

        XCTAssertTrue(waitUntil(5) { pageRows.count == initialCount + 1 },
                      "Page count should increase by 1 after duplication.")

        // 2. Locate the duplicated row (inserted at originalIdx + 1).
        let duplicatedRow = pageRows.element(boundBy: original.index + 1)
        XCTAssertTrue(duplicatedRow.waitForExistence(timeout: 3), "Duplicated row should appear right after the original.")

        // 3. Duplicated page is copyable + now deletable → it exposes the ellipsis menu.
        let dupMenu = duplicatedRow.descendants(matching: .button).matching(identifier: "PageActionsMenuIdentifier")
        XCTAssertGreaterThan(dupMenu.count, 0,
                             "Duplicated page should expose the actions menu (copyable + deletable forced true).")

        // 4. Open the duplicated page's menu: it must offer Delete (deletable reset) and Duplicate.
        XCTAssertTrue(openRowActionsMenu(duplicatedRow), "Duplicated page's actions menu should open.")
        XCTAssertTrue(menuItemButton("PageDeleteIdentifier").waitForExistence(timeout: 3),
                      "Duplicated page must offer Delete (deletable forced to true).")
        let dupDuplicate = menuItemButton("PageDuplicateIdentifier")
        XCTAssertTrue(dupDuplicate.exists, "Duplicated page must offer Duplicate (with-values is still allowed).")
        dupDuplicate.tap()

        // 5. The copy keeps copyable=[with-values] only → single-mode popup, no both-modes choice.
        confirmSingleModeSaveOrFail()
        XCTAssertTrue(waitUntil(5) { pageRows.count == initialCount + 2 },
                      "Second duplicate should apply with-values directly and add another page.")

        // 6. Inverse assertion: the source page must NOT have been mutated in place — still no delete control.
        let originalRowAfter = pageRows.element(boundBy: original.index)
        let originalDeleteAfter = originalRowAfter.descendants(matching: .button).matching(identifier: "PageDeleteIdentifier")
        XCTAssertEqual(originalDeleteAfter.count, 0,
                       "Source page's deletable=false must be preserved after duplication.")
    }

    /// Duplicates the mobile-view page, then deletes the duplicate and confirms it is removed.
    /// Exercises the deletable reset: without it, the duplicate would inherit deletable=false.
    func testDeleteDuplicatedPageInMobileViewRemovesIt() {
        openPageNavigationSheet()
        guard let original = mobileViewPageRowOrFail() else { return }

        let pageRows = app.buttons.matching(identifier: "PageSelectionIdentifier")
        let initialCount = pageRows.count

        openMenuAndTapDuplicate(original.row)
        confirmSingleModeSaveOrFail()

        XCTAssertTrue(waitUntil(5) { pageRows.count == initialCount + 1 },
                      "Page count should increase by 1 after duplication.")

        let duplicatedRow = pageRows.element(boundBy: original.index + 1)
        XCTAssertTrue(duplicatedRow.waitForExistence(timeout: 3), "Duplicated row should appear right after the original.")

        // Delete the duplicate via its menu (it is copyable + deletable).
        tapRowDelete(duplicatedRow)

        let confirmDelete = app.alerts.buttons["Delete"]
        XCTAssertTrue(confirmDelete.waitForExistence(timeout: 3), "Delete confirmation dialog should appear.")
        confirmDelete.tap()

        XCTAssertTrue(waitUntil(5) { pageRows.count == initialCount },
                      "Page count should return to \(initialCount) after deleting the duplicate.")
    }
}
