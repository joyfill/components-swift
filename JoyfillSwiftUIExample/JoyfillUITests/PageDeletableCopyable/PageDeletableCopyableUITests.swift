//
//  PageDeletableCopyableUITests.swift
//  JoyfillExample
//
//  Created by Vivek on 30/03/26.
//

import XCTest

final class PageDeletableCopyableUITests: JoyfillUITestsBaseClass {
    private struct ExpectedPageBehavior {
        let name: String
        let isDeletable: Bool
        let hasWithValuesCopy: Bool
        let hasWithoutValuesCopy: Bool
        let canDuplicate: Bool
    }

    private func loadExpectedPageBehaviorFromJSON() throws -> [ExpectedPageBehavior] {
        let fileName = getJSONFileNameForTest()
        let bundle = Bundle(for: type(of: self))

        guard let url = bundle.url(forResource: fileName, withExtension: "json") else {
            throw NSError(
                domain: "PageDeletableCopyableUITests",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Could not find \(fileName).json in UI test bundle resources."]
            )
        }

        let data = try Data(contentsOf: url)
        guard let root = try JSONSerialization.jsonObject(with: data, options: []) as? [String: Any],
              let files = root["files"] as? [[String: Any]],
              let firstFile = files.first,
              let pages = firstFile["pages"] as? [[String: Any]] else {
            throw NSError(
                domain: "PageDeletableCopyableUITests",
                code: 2,
                userInfo: [NSLocalizedDescriptionKey: "Unexpected JSON shape. Expected files[0].pages."]
            )
        }

        return pages.enumerated().map { index, page in
            let name = page["name"] as? String ?? "Page \(index + 1)"
            let isDeletable = page["deletable"] as? Bool ?? true
            let copyable = (page["copyable"] as? [Any])?.compactMap { $0 as? String } ?? ["with-values"]
            let hasWithValuesCopy = copyable.contains("with-values")
            let hasWithoutValuesCopy = copyable.contains("without-values")
            let canDuplicate = hasWithValuesCopy || hasWithoutValuesCopy
            return ExpectedPageBehavior(
                name: name,
                isDeletable: isDeletable,
                hasWithValuesCopy: hasWithValuesCopy,
                hasWithoutValuesCopy: hasWithoutValuesCopy,
                canDuplicate: canDuplicate
            )
        }
    }

    private func loadExpectedPagesOrFail(file: StaticString = #filePath, line: UInt = #line) -> [ExpectedPageBehavior]? {
        do {
            return try loadExpectedPageBehaviorFromJSON()
        } catch {
            XCTFail("Failed to load expected page behavior from JSON: \(error.localizedDescription)", file: file, line: line)
            return nil
        }
    }

    private func openPageNavigationSheet() {
        let pageNavigationButton = app.buttons["PageNavigationIdentifier"]
        XCTAssertTrue(pageNavigationButton.waitForExistence(timeout: 5), "Page navigation button should exist.")
        pageNavigationButton.tap()
    }

    private func waitForPageRowsInSheet(timeout: TimeInterval) -> Bool {
        let pageRows = app.buttons.matching(identifier: "PageSelectionIdentifier")
        if pageRows.firstMatch.waitForExistence(timeout: timeout) {
            return true
        }

        // Retry opening the sheet once in case the first tap didn't present it.
        let pageNavigationButton = app.buttons["PageNavigationIdentifier"]
        if pageNavigationButton.exists && pageNavigationButton.isHittable {
            pageNavigationButton.tap()
        }

        return pageRows.firstMatch.waitForExistence(timeout: timeout)
    }

    private func visibleRows(from pageRows: XCUIElementQuery) -> [XCUIElement] {
        return pageRows.allElementsBoundByIndex.filter { $0.exists }
    }

    private func rowContainsPageName(_ row: XCUIElement, pageName: String) -> Bool {
        return row.label.contains(pageName) || row.staticTexts[pageName].exists
    }

    private func swipeUpInPageSheetOrFallback() {
        let scrollView = app.scrollViews.firstMatch
        if scrollView.exists && scrollView.isHittable {
            let start = scrollView.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.82))
            let end = scrollView.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.62))
            start.press(forDuration: 0.01, thenDragTo: end)
            return
        }

        app.swipeUp()
    }

    private func currentTestSelector(from name: String) -> String {
        let trimmed = name.hasSuffix("]") ? String(name.dropLast()) : name
        return trimmed.split(separator: " ").last.map(String.init) ?? name
    }

    private var usesReadonlyMode: Bool {
        let selector = currentTestSelector(from: self.name)
        return selector == "testReadonlyModeHidesDeleteAndDuplicateControlsEvenWhenEnabled"
    }

    private func firstTextFieldOrFail(requireHittable: Bool = false, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement? {
        let firstTextField = app.textFields.firstMatch
        XCTAssertTrue(firstTextField.waitForExistence(timeout: 5), "Expected at least one text field on the selected page.", file: file, line: line)
        guard firstTextField.exists else { return nil }

        if requireHittable {
            XCTAssertTrue(
                waitUntil(5) { firstTextField.exists && firstTextField.isHittable },
                "Expected first text field to become hittable before editing.",
                file: file,
                line: line
            )
            guard firstTextField.isHittable else { return nil }
        }

        return firstTextField
    }

    private func setFirstTextFieldValue(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        guard let firstTextField = firstTextFieldOrFail(requireHittable: true, file: file, line: line) else { return }

        // Clearing can be flaky in UI tests; retry until we reliably set the exact value.
        for _ in 0..<3 {
            firstTextField.tap()
            firstTextField.clearTextReliably()
            firstTextField.typeText("\(text)\n")

            resignFirstTextFieldFocus()

            if let current = firstTextField.value as? String,
               current.trimmingCharacters(in: .whitespacesAndNewlines) == text {
                return
            }
        }

        let actualValue = (firstTextField.value as? String) ?? "<nil>"
        XCTFail(
            "Failed to set first text field to '\(text)'. Actual value: '\(actualValue)'",
            file: file,
            line: line
        )
    }

    private func resignFirstTextFieldFocus() {
        let siblingField = app.textFields.element(boundBy: 1)
        if siblingField.exists && siblingField.isHittable {
            siblingField.tap()
            return
        }
        app.dismissKeyboardIfVisible()
    }

    private func firstTextFieldValue(file: StaticString = #filePath, line: UInt = #line) -> String? {
        guard let firstTextField = firstTextFieldOrFail(file: file, line: line) else { return nil }
        guard let value = firstTextField.value as? String else {
            XCTFail("Expected first text field to contain a string value.", file: file, line: line)
            return nil
        }
        return value
    }

    private func assertFieldTextVisible(_ expectedText: String, file: StaticString = #filePath, line: UInt = #line) {
        let textFieldPredicate = NSPredicate(format: "value == %@", expectedText)
        let matchingTextField = app.textFields.matching(textFieldPredicate).firstMatch
        if matchingTextField.waitForExistence(timeout: 2) {
            return
        }

        let staticText = app.staticTexts[expectedText]
        if staticText.waitForExistence(timeout: 2) {
            return
        }

        app.swipeUp()
        if matchingTextField.waitForExistence(timeout: 1) || staticText.waitForExistence(timeout: 1) {
            return
        }

        XCTFail("Expected to find text '\(expectedText)' in duplicated page, but it was not visible.", file: file, line: line)
    }

    private func assertStaticTextOccurrences(_ text: String, minimumCount: Int, file: StaticString = #filePath, line: UInt = #line) {
        func visibleCount() -> Int {
            app.staticTexts.matching(NSPredicate(format: "label == %@", text)).allElementsBoundByIndex.filter { $0.exists }.count
        }

        if waitUntil(2, condition: { visibleCount() >= minimumCount }) {
            return
        }

        app.swipeUp()
        if waitUntil(2, condition: { visibleCount() >= minimumCount }) {
            return
        }

        let actualCount = visibleCount()
        XCTFail(
            "Expected at least \(minimumCount) visible static texts with value '\(text)', found \(actualCount).",
            file: file,
            line: line
        )
    }

    private func findRow(named pageName: String, in pageRows: XCUIElementQuery, maxScrolls: Int) -> XCUIElement? {
        for _ in 0..<maxScrolls {
            let rows = visibleRows(from: pageRows)
            if let match = rows.first(where: { rowContainsPageName($0, pageName: pageName) }) {
                return match
            }
            swipeUpInPageSheetOrFallback()
        }
        return nil
    }

    private func currentPageCount() -> Int? {
        let countLabel = app.staticTexts["PageCountIdentifier"]
        guard countLabel.exists else { return nil }
        if let value = countLabel.value as? String,
           let count = Int(value.trimmingCharacters(in: .whitespacesAndNewlines)) {
            return count
        }
        let digits = countLabel.label.prefix { $0.isNumber }
        return Int(digits)
    }

    private func pageCountFromSheetOrFail(file: StaticString = #filePath, line: UInt = #line) -> Int? {
        let countLabel = app.staticTexts["PageCountIdentifier"]
        guard countLabel.waitForExistence(timeout: 5) else {
            XCTFail("Page count identifier should exist in the page sheet.", file: file, line: line)
            return nil
        }
        guard let count = currentPageCount() else {
            XCTFail(
                "Page count identifier should expose an integer count. value=\(String(describing: countLabel.value)) label=\(countLabel.label)",
                file: file,
                line: line
            )
            return nil
        }
        return count
    }

    private func selectPage(named pageName: String, maxScrolls: Int, file: StaticString = #filePath, line: UInt = #line) {
        for _ in 0..<3 {
            openPageNavigationSheet()
            XCTAssertTrue(waitForPageRowsInSheet(timeout: 8), "Page rows should appear in the page sheet.", file: file, line: line)
            let pageRows = app.buttons.matching(identifier: "PageSelectionIdentifier")
            guard findRow(named: pageName, in: pageRows, maxScrolls: maxScrolls) != nil else {
                XCTFail("Could not find page row '\(pageName)'.", file: file, line: line)
                return
            }
            tapPageRow(named: pageName, in: pageRows, maxScrolls: maxScrolls)

            if waitUntil(5, condition: { self.currentPageName() == pageName }) {
                return
            }
        }

        XCTFail(
            "Failed to land on page '\(pageName)'. Current page: '\(currentPageName() ?? "<unknown>")'.",
            file: file,
            line: line
        )
    }
    
    private func tapPageRow(named pageName: String, in pageRows: XCUIElementQuery, maxScrolls: Int) {
        for _ in 0..<maxScrolls {
            let rows = visibleRows(from: pageRows)
            guard let idx = rows.firstIndex(where: { rowContainsPageName($0, pageName: pageName) && $0.isHittable }) else {
                swipeUpInPageSheetOrFallback()
                continue
            }

            let hasHittableRowBelow = (idx + 1 < rows.count) && rows[idx + 1].isHittable
            if !hasHittableRowBelow {
                swipeUpInPageSheetOrFallback()
                continue
            }

            rows[idx].tap()
            return
        }

        if let row = findRow(named: pageName, in: pageRows, maxScrolls: maxScrolls) {
            row.tap()
        }
    }

    private func currentPageName() -> String? {
        let navButton = app.buttons["PageNavigationIdentifier"]
        guard navButton.exists else { return nil }
        let label = navButton.label.trimmingCharacters(in: .whitespacesAndNewlines)
        return label.isEmpty ? nil : label
    }

    private func rowFollowing(pageName: String, in pageRows: XCUIElementQuery, maxScrolls: Int) -> XCUIElement? {
        for _ in 0..<maxScrolls {
            let rows = visibleRows(from: pageRows)
            if let idx = rows.firstIndex(where: { rowContainsPageName($0, pageName: pageName) }) {
                if idx + 1 < rows.count {
                    return rows[idx + 1]
                }
                // Source is the last rendered row; scroll to render the following row.
            }
            swipeUpInPageSheetOrFallback()
        }
        return nil
    }

    private func tapDeleteCancelButtonOrFail(file: StaticString = #filePath, line: UInt = #line) {
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 3), "Delete confirmation should appear.", file: file, line: line)

        let cancelCandidates = ["Cancel", "Keep", "No", "Don't Delete"]
        for title in cancelCandidates where alert.buttons[title].exists {
            alert.buttons[title].tap()
            return
        }

        XCTFail("Could not find a cancel-style button on delete confirmation.", file: file, line: line)
    }

    // MARK: - Ellipsis-menu + name-popup helpers

    /// Copyable pages tuck Rename/Duplicate/Delete behind an ellipsis menu; open it before tapping an item.
    /// Returns false when the row has no menu (a non-copyable page shows a direct delete icon instead).
    @discardableResult
    private func openRowActionsMenu(_ row: XCUIElement, timeout: TimeInterval = 3) -> Bool {
        let menu = row.descendants(matching: .button).matching(identifier: "PageActionsMenuIdentifier").firstMatch
        guard menu.waitForExistence(timeout: timeout) else { return false }
        menu.tap()
        return true
    }

    /// A SwiftUI Menu item renders inside a popover collection view. Prefer that scope so a menu
    /// item (e.g. Delete) never collides with a same-identifier control elsewhere on screen — on
    /// iPad the whole page list is visible, so a non-copyable page's direct Delete button coexists
    /// with an open menu's Delete item, and an unscoped `app.buttons[id]` matches both.
    private func menuItemButton(_ identifier: String, timeout: TimeInterval = 3) -> XCUIElement {
        let inCollection = app.collectionViews.buttons[identifier]
        if inCollection.waitForExistence(timeout: timeout) { return inCollection }
        return app.buttons[identifier]
    }

    /// Opens the row's actions menu and taps Duplicate, landing on the name popup.
    private func tapRowDuplicate(_ row: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(openRowActionsMenu(row), "Actions menu should open for a copyable page.", file: file, line: line)
        let duplicateItem = menuItemButton("PageDuplicateIdentifier")
        XCTAssertTrue(duplicateItem.waitForExistence(timeout: 3), "Duplicate item should appear in the menu.", file: file, line: line)
        duplicateItem.tap()
    }

    /// Deletes a page. A copyable page deletes through its ellipsis menu; a non-copyable deletable
    /// page shows a single direct delete button in the page list. The caller passes `copyable` from
    /// the fixture rather than probing the row's subtree: on iPad the whole page list is on-screen
    /// at once, and a descendant query on a row without its own menu can bleed into an adjacent
    /// row's menu — which would silently delete the wrong page.
    private func tapRowDelete(_ row: XCUIElement, copyable: Bool, file: StaticString = #filePath, line: UInt = #line) {
        if copyable {
            XCTAssertTrue(openRowActionsMenu(row), "Actions menu should open for a copyable page.", file: file, line: line)
            let deleteItem = menuItemButton("PageDeleteIdentifier")
            XCTAssertTrue(deleteItem.waitForExistence(timeout: 3), "Delete item should appear in the menu.", file: file, line: line)
            deleteItem.tap()
            return
        }
        // Scope to the page-list scroll view: only a non-copyable deletable page renders a direct
        // delete button there (a copyable page's delete lives in a popover), so this is unambiguous.
        let direct = app.scrollViews["PageSelectionScrollViewIdentifier"].buttons["PageDeleteIdentifier"]
        XCTAssertTrue(direct.waitForExistence(timeout: 3), "Direct delete button should exist in the page list.", file: file, line: line)
        direct.tap()
    }

    /// The name popup auto-focuses its field; dismiss the keyboard so the save buttons are hittable on any device.
    private func dismissPopupKeyboardIfNeeded() {
        let nameField = app.textFields["PageNameTextFieldIdentifier"]
        if nameField.waitForExistence(timeout: 2), app.keyboards.element.exists {
            nameField.typeText("\n")
        }
    }

    /// Taps the name popup's save button for the requested copy mode (name stays prefilled with the source name).
    private func chooseDuplicateModeOrFail(_ modeButtonTitle: String, file: StaticString = #filePath, line: UInt = #line) {
        dismissPopupKeyboardIfNeeded()
        let identifier = (modeButtonTitle == "With Values")
            ? "PageNameSaveWithValuesIdentifier"
            : "PageNameSaveWithoutValuesIdentifier"
        let saveButton = app.buttons[identifier]
        XCTAssertTrue(saveButton.waitForExistence(timeout: 3), "Name popup '\(modeButtonTitle)' button should appear.", file: file, line: line)
        saveButton.tap()
    }

    override func getJSONFileNameForTest() -> String {
        return "PageDeletableCopyable"
    }

    override func getGotoLaunchArguments() -> [(String, String?)] {
        // Reuse base setup; this suite only needs additional page-control launch flags.
        var args: [(String, String?)] = [
            ("--page-delete-enabled", "true"),
            ("--page-duplicate-enabled", "true"),
        ]

        // Verify readonly behavior even when page controls are explicitly enabled.
        if usesReadonlyMode {
            args.append(("--mode", "readonly"))
        }

        return args
    }

    func testCheckPageDeletableCopyableMatchesJSON() {
        guard let expectedPages = loadExpectedPagesOrFail() else { return }

        XCTAssertFalse(expectedPages.isEmpty, "Expected at least one page in the JSON fixture.")

        openPageNavigationSheet()

        let pageRows = app.buttons.matching(identifier: "PageSelectionIdentifier")
        XCTAssertTrue(waitForPageRowsInSheet(timeout: 8), "Page rows should appear in the page sheet.")
        var actualByName: [String: (hasMenu: Bool, hasDirectDelete: Bool)] = [:]

        for _ in 0..<(expectedPages.count * 8) {
            let rows = visibleRows(from: pageRows)

            for row in rows {
                guard let matchingPageName = expectedPages.first(where: { rowContainsPageName(row, pageName: $0.name) })?.name else {
                    continue
                }

                // Copyable pages expose an ellipsis menu (holding Duplicate/Rename/Delete); a non-copyable
                // but deletable page exposes a direct delete icon instead. Assert the row-level control per rule.
                let hasMenu = row.descendants(matching: .button).matching(identifier: "PageActionsMenuIdentifier").count > 0
                let hasDirectDelete = row.descendants(matching: .button).matching(identifier: "PageDeleteIdentifier").count > 0
                actualByName[matchingPageName] = (hasMenu, hasDirectDelete)
            }

            if actualByName.count == expectedPages.count {
                break
            }

            swipeUpInPageSheetOrFallback()
        }

        let missingPages = expectedPages.map(\.name).filter { actualByName[$0] == nil }
        XCTAssertTrue(missingPages.isEmpty, "Some pages were not found in page sheet: \(missingPages)")

        for expected in expectedPages {
            guard let actual = actualByName[expected.name] else { continue }
            // Rule 1: copyable → ellipsis menu. Rule 2: not copyable but deletable → direct delete icon.
            XCTAssertEqual(actual.hasMenu, expected.canDuplicate, "Actions menu presence mismatch for \(expected.name)")
            XCTAssertEqual(actual.hasDirectDelete, expected.isDeletable && !expected.canDuplicate, "Direct delete icon mismatch for \(expected.name)")
        }
    }

    func testDeletePageRemovesItFromPageSheet() {
        guard let expectedPages = loadExpectedPagesOrFail() else { return }

        guard let pageToDelete = expectedPages.first(where: { $0.isDeletable }) else {
            XCTFail("Need at least one deletable page in fixture.")
            return
        }

        openPageNavigationSheet()
        XCTAssertTrue(waitForPageRowsInSheet(timeout: 8), "Page rows should appear in the page sheet.")

        let pageRows = app.buttons.matching(identifier: "PageSelectionIdentifier")
        var rowToDelete: XCUIElement?
        for _ in 0..<(expectedPages.count * 8) {
            let rows = visibleRows(from: pageRows)
            if let matched = rows.first(where: { rowContainsPageName($0, pageName: pageToDelete.name) }) {
                rowToDelete = matched
                break
            }

            swipeUpInPageSheetOrFallback()
        }

        guard let rowToDelete else {
            XCTFail("Could not find deletable page row '\(pageToDelete.name)'.")
            return
        }

        tapRowDelete(rowToDelete, copyable: pageToDelete.canDuplicate)

        let confirmDeleteButton = app.alerts.buttons["Delete"]
        XCTAssertTrue(confirmDeleteButton.waitForExistence(timeout: 3), "Delete confirmation should appear.")
        confirmDeleteButton.tap()

        let closeSheetButton = app.buttons["ClosePageSelectionSheetIdentifier"]
        if closeSheetButton.waitForExistence(timeout: 2) {
            closeSheetButton.tap()
        }

        openPageNavigationSheet()
        XCTAssertTrue(waitForPageRowsInSheet(timeout: 8), "Page rows should appear after deletion.")

        let refreshedPageRows = app.buttons.matching(identifier: "PageSelectionIdentifier")
        let remainingExpectedPageNames = Set(expectedPages.map(\.name).filter { $0 != pageToDelete.name })
        var foundRemainingPageNames = Set<String>()

        for _ in 0..<(expectedPages.count * 8) {
            let rows = visibleRows(from: refreshedPageRows)

            for row in rows {
                if rowContainsPageName(row, pageName: pageToDelete.name) {
                    XCTFail("Deleted page '\(pageToDelete.name)' should not appear in page sheet.")
                    return
                }

                for pageName in remainingExpectedPageNames where rowContainsPageName(row, pageName: pageName) {
                    foundRemainingPageNames.insert(pageName)
                }
            }

            if foundRemainingPageNames == remainingExpectedPageNames {
                break
            }

            swipeUpInPageSheetOrFallback()
        }

        let missingRemainingPages = remainingExpectedPageNames.subtracting(foundRemainingPageNames)
        XCTAssertTrue(missingRemainingPages.isEmpty, "Missing expected pages after deletion: \(Array(missingRemainingPages))")
    }

    func testDuplicateWithValuesCopiesFieldData() {
        guard let expectedPages = loadExpectedPagesOrFail() else { return }
        XCTAssertTrue(expectedPages.contains(where: { $0.name == "Page 4" }), "Page 4 is required for this test.")
        let sourcePageName = "Page 4"
        let maxScrolls = expectedPages.count * 8

        // Land on Page 4 and give it a unique value.
        selectPage(named: sourcePageName, maxScrolls: maxScrolls)
        let uniqueValue = "with-values-copy-\(UUID().uuidString.prefix(8))"
        setFirstTextFieldValue(uniqueValue)
        XCTAssertEqual(firstTextFieldValue(), uniqueValue, "Page 4 should keep the edited value before duplication.")

        openPageNavigationSheet()
        XCTAssertTrue(waitForPageRowsInSheet(timeout: 8), "Page rows should appear for duplication.")
        let pageRows = app.buttons.matching(identifier: "PageSelectionIdentifier")
        guard let initialCount = pageCountFromSheetOrFail() else { return }

        guard let sourceRow = findRow(named: sourcePageName, in: pageRows, maxScrolls: maxScrolls) else {
            XCTFail("Page 4 row should exist for duplication.")
            return
        }
        tapRowDuplicate(sourceRow)
        chooseDuplicateModeOrFail("With Values")

        XCTAssertTrue(waitUntil(5) { self.currentPageCount() == initialCount + 1 }, "Page count should increase by 1 after duplication.")

        guard let duplicatedRow = rowFollowing(pageName: sourcePageName, in: pageRows, maxScrolls: maxScrolls) else {
            XCTFail("Duplicated row should appear immediately after Page 4.")
            return
        }
        duplicatedRow.tap()

        XCTAssertEqual(firstTextFieldValue(), uniqueValue, "With-values duplicate should preserve Page 4 field value.")
    }

    func testDuplicateWithoutValuesResetsFieldData() {
        guard let expectedPages = loadExpectedPagesOrFail() else { return }
        XCTAssertTrue(expectedPages.contains(where: { $0.name == "Page 4" }), "Page 4 is required for this test.")
        let sourcePageName = "Page 4"
        let maxScrolls = expectedPages.count * 8

        selectPage(named: sourcePageName, maxScrolls: maxScrolls)
        let uniqueValue = "without-values-source-\(UUID().uuidString.prefix(8))"
        setFirstTextFieldValue(uniqueValue)
        XCTAssertEqual(firstTextFieldValue(), uniqueValue, "Page 4 should keep the edited value before duplication.")

        openPageNavigationSheet()
        XCTAssertTrue(waitForPageRowsInSheet(timeout: 8), "Page rows should appear for duplication.")
        let pageRows = app.buttons.matching(identifier: "PageSelectionIdentifier")
        guard let initialCount = pageCountFromSheetOrFail() else { return }

        guard let sourceRow = findRow(named: sourcePageName, in: pageRows, maxScrolls: maxScrolls) else {
            XCTFail("Page 4 row should exist for duplication.")
            return
        }
        tapRowDuplicate(sourceRow)
        chooseDuplicateModeOrFail("Without Values")

        XCTAssertTrue(waitUntil(5) { self.currentPageCount() == initialCount + 1 }, "Page count should increase by 1 after duplication.")

        guard let duplicatedRow = rowFollowing(pageName: sourcePageName, in: pageRows, maxScrolls: maxScrolls) else {
            XCTFail("Duplicated row should appear immediately after Page 4.")
            return
        }
        duplicatedRow.tap()

        guard let duplicatedValue = firstTextFieldValue() else { return }
        XCTAssertTrue(
            duplicatedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            "Without-values duplicate should clear the editable text field. Actual duplicated value: '\(duplicatedValue)'"
        )
    }

    func testDuplicateWithoutValuesPreservesReadonlyAndBlockValues() {
        guard let expectedPages = loadExpectedPagesOrFail() else { return }
        XCTAssertTrue(expectedPages.contains(where: { $0.name == "Page 4" }), "Page 4 is required for this test.")
        let sourcePageName = "Page 4"
        let maxScrolls = expectedPages.count * 8

        selectPage(named: sourcePageName, maxScrolls: maxScrolls)
        let uniqueValue = "without-values-preserve-\(UUID().uuidString.prefix(8))"
        setFirstTextFieldValue(uniqueValue)
        XCTAssertEqual(firstTextFieldValue(), uniqueValue, "Page 4 should keep the edited value before duplication.")

        openPageNavigationSheet()
        XCTAssertTrue(waitForPageRowsInSheet(timeout: 8), "Page rows should appear for duplication.")
        let pageRows = app.buttons.matching(identifier: "PageSelectionIdentifier")
        guard let initialCount = pageCountFromSheetOrFail() else { return }

        guard let sourceRow = findRow(named: sourcePageName, in: pageRows, maxScrolls: maxScrolls) else {
            XCTFail("Page 4 row should exist for duplication.")
            return
        }
        tapRowDuplicate(sourceRow)
        chooseDuplicateModeOrFail("Without Values")

        XCTAssertTrue(waitUntil(5) { self.currentPageCount() == initialCount + 1 }, "Page count should increase by 1 after duplication.")

        guard let duplicatedRow = rowFollowing(pageName: sourcePageName, in: pageRows, maxScrolls: maxScrolls) else {
            XCTFail("Duplicated row should appear immediately after Page 4.")
            return
        }
        duplicatedRow.tap()

        assertFieldTextVisible("Readonly fixture value")
        assertStaticTextOccurrences("Page 4", minimumCount: 2)
    }

    func testDuplicateCancelKeepsPageUnchanged() {
        guard let expectedPages = loadExpectedPagesOrFail() else { return }
        guard let sourceIndex = expectedPages.firstIndex(where: { $0.name == "Page 4" }) else {
            XCTFail("Page 4 is required for this test.")
            return
        }
        let sourcePageName = "Page 4"
        let maxScrolls = expectedPages.count * 8

        openPageNavigationSheet()
        XCTAssertTrue(waitForPageRowsInSheet(timeout: 8), "Page rows should appear in the page sheet.")
        let pageRows = app.buttons.matching(identifier: "PageSelectionIdentifier")
        guard let initialCount = pageCountFromSheetOrFail() else { return }

        guard let sourceRow = findRow(named: sourcePageName, in: pageRows, maxScrolls: maxScrolls) else {
            XCTFail("Page 4 row should exist for duplication.")
            return
        }
        tapRowDuplicate(sourceRow)

        let cancelButton = app.buttons["PageNameCancelIdentifier"]
        XCTAssertTrue(cancelButton.waitForExistence(timeout: 3), "Duplicate name popup should appear with a Cancel button.")
        cancelButton.tap()

        XCTAssertTrue(waitUntil(3) { !self.app.buttons["PageNameCancelIdentifier"].exists }, "Duplicate name popup should dismiss after tapping cancel.")
        XCTAssertEqual(pageCountFromSheetOrFail(), initialCount, "Page count should remain unchanged after canceling duplication.")
        XCTAssertTrue(
            findRow(named: sourcePageName, in: pageRows, maxScrolls: maxScrolls) != nil,
            "Page 4 should still exist after canceling duplication."
        )

        // No duplicate was inserted, so the original neighbor should still follow Page 4.
        if sourceIndex + 1 < expectedPages.count {
            let expectedNextName = expectedPages[sourceIndex + 1].name
            if let nextRow = rowFollowing(pageName: sourcePageName, in: pageRows, maxScrolls: maxScrolls) {
                XCTAssertTrue(
                    rowContainsPageName(nextRow, pageName: expectedNextName),
                    "Page order should remain unchanged after canceling duplication (\(expectedNextName) should follow Page 4)."
                )
            }
        }
    }

    func testDeleteCancelKeepsPage() {
        guard let expectedPages = loadExpectedPagesOrFail() else { return }
        guard let pageToDelete = expectedPages.first(where: { $0.isDeletable }) else {
            XCTFail("Need at least one deletable page in fixture.")
            return
        }

        openPageNavigationSheet()
        XCTAssertTrue(waitForPageRowsInSheet(timeout: 8), "Page rows should appear in the page sheet.")
        let pageRows = app.buttons.matching(identifier: "PageSelectionIdentifier")
        let initialCount = pageRows.count

        guard let targetRow = findRow(named: pageToDelete.name, in: pageRows, maxScrolls: expectedPages.count * 8) else {
            XCTFail("Could not find deletable page row '\(pageToDelete.name)'.")
            return
        }

        tapRowDelete(targetRow, copyable: pageToDelete.canDuplicate)

        tapDeleteCancelButtonOrFail()
        XCTAssertTrue(waitUntil(3) { !self.app.alerts.firstMatch.exists }, "Delete confirmation should dismiss after cancel.")
        XCTAssertEqual(pageRows.count, initialCount, "Page count should remain unchanged after canceling deletion.")

        let closeSheetButton = app.buttons["ClosePageSelectionSheetIdentifier"]
        if closeSheetButton.waitForExistence(timeout: 2) {
            closeSheetButton.tap()
        }

        openPageNavigationSheet()
        XCTAssertTrue(waitForPageRowsInSheet(timeout: 8), "Page rows should appear after canceling deletion.")
        let refreshedRows = app.buttons.matching(identifier: "PageSelectionIdentifier")
        let rowStillExists = findRow(named: pageToDelete.name, in: refreshedRows, maxScrolls: expectedPages.count * 8) != nil
        XCTAssertTrue(rowStillExists, "Page '\(pageToDelete.name)' should still exist after canceling deletion.")
    }

    func testReadonlyModeHidesDeleteAndDuplicateControlsEvenWhenEnabled() {
        openPageNavigationSheet()
        XCTAssertTrue(waitForPageRowsInSheet(timeout: 8), "Page rows should appear in readonly mode.")

        let pageRows = app.buttons.matching(identifier: "PageSelectionIdentifier")
        XCTAssertTrue(pageRows.count > 0, "Readonly mode should still allow page navigation rows to appear.")

        let actionsMenus = app.buttons.matching(identifier: "PageActionsMenuIdentifier")
        let duplicateButtons = app.buttons.matching(identifier: "PageDuplicateIdentifier")
        let deleteButtons = app.buttons.matching(identifier: "PageDeleteIdentifier")
        XCTAssertEqual(actionsMenus.count, 0, "Actions menu should be hidden in readonly mode.")
        XCTAssertEqual(duplicateButtons.count, 0, "Duplicate controls should be hidden in readonly mode.")
        XCTAssertEqual(deleteButtons.count, 0, "Delete controls should be hidden in readonly mode.")
    }

    func testRenamePageUpdatesNameInPageSheet() {
        guard let expectedPages = loadExpectedPagesOrFail() else { return }
        // Page 2 is copyable (so it exposes the ellipsis menu that holds Rename).
        let sourcePageName = "Page 2"
        XCTAssertTrue(expectedPages.contains(where: { $0.name == sourcePageName }), "\(sourcePageName) is required for this test.")
        let maxScrolls = expectedPages.count * 8

        openPageNavigationSheet()
        XCTAssertTrue(waitForPageRowsInSheet(timeout: 8), "Page rows should appear in the page sheet.")
        let pageRows = app.buttons.matching(identifier: "PageSelectionIdentifier")

        guard let sourceRow = findRow(named: sourcePageName, in: pageRows, maxScrolls: maxScrolls) else {
            XCTFail("\(sourcePageName) row should exist for rename.")
            return
        }

        XCTAssertTrue(openRowActionsMenu(sourceRow), "Actions menu should open for a copyable page.")
        let renameItem = menuItemButton("PageRenameIdentifier")
        XCTAssertTrue(renameItem.waitForExistence(timeout: 3), "Rename item should appear in the menu.")
        renameItem.tap()

        let nameField = app.textFields["PageNameTextFieldIdentifier"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 3), "Rename name field should appear, prefilled with the current name.")
        let newName = "Renamed \(UUID().uuidString.prefix(6))"
        nameField.tap()
        nameField.clearTextReliably()
        nameField.typeText(newName)

        let saveButton = app.buttons["PageNameSaveIdentifier"]
        XCTAssertTrue(saveButton.waitForExistence(timeout: 3), "Rename popup should expose a Save button.")
        if !saveButton.isHittable { nameField.typeText("\n") }
        saveButton.tap()

        XCTAssertTrue(
            waitUntil(5) { self.findRow(named: newName, in: pageRows, maxScrolls: maxScrolls) != nil },
            "Renamed page should appear with its new name in the page sheet."
        )
        XCTAssertTrue(
            findRow(named: sourcePageName, in: pageRows, maxScrolls: maxScrolls) == nil,
            "The old page name should no longer appear after renaming."
        )
    }
}
