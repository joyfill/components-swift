import XCTest
import JoyfillModel

final class PageNavigationFieldTests: JoyfillUITestsBaseClass {
    
    override func getJSONFileNameForTest() -> String {
        // Use a multi-page JSON for page navigation tests
        return "Joydocjson"
    }
    
    override func setUpWithError() throws {
        continueAfterFailure = false
        
        // Force cleanup
        forceCleanupExistingApp()
        
        // Create app instance
        self.app = XCUIApplication()
        
        // Add all standard launch arguments (from base class)
        let testIdentifier = UUID().uuidString
        app.launchArguments.append("JoyfillUITests")
        app.launchArguments.append("--test-id")
        app.launchArguments.append(testIdentifier)
        app.launchArguments.append("--test-specific-id")
        app.launchArguments.append("\(self.name)-\(testIdentifier)")
        app.launchArguments.append("--json-file")
        app.launchArguments.append(getJSONFileNameForTest())
        app.launchArguments.append("--test-name")
        app.launchArguments.append(self.name)
        app.launchArguments.append("--test-run-id")
        app.launchArguments.append(UUID().uuidString)
        
        // 🎯 ADD CUSTOM ARGUMENTS FOR PAGE TESTS
        app.launchArguments.append("--page-delete-enabled")
        app.launchArguments.append("true")
        app.launchArguments.append("--page-duplicate-enabled")
        app.launchArguments.append("true")
        
        // Disable hardware keyboard
        disableHardwareKeyboardForAllTests()
        
        // Crash prevention
        app.launchArguments.append("--safe-mode")
        app.launchArguments.append("--disable-crash-on-error")
        app.launchArguments.append("--fresh-instance")
        
        // Alert handler
        addUIInterruptionMonitor(withDescription: "System Alerts") { alert in
            for btn in ["Allow", "OK", "Continue", "Don't Allow", "Remind Me Later", "While Using the App"] {
                if alert.buttons[btn].exists {
                    alert.buttons[btn].tap()
                    return true
                }
            }
            return false
        }
        
        // Launch app
//        do {
            app.launch()
            XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15), "App did not launch")
            app.activate()
            XCTAssertTrue(waitForAppStability(timeout: 15), "App not stable")
            verifyHardwareKeyboardDisabled()
            ensureAppStability()
//        } catch {
//            print("❌ Launch failed: \(error)")
//            throw error
//        }
    }
    
    func testPageNavigation() throws {
        let pageSelectionButton = app.buttons["PageNavigationIdentifier"]
        pageSelectionButton.tap()
        
        let pageSheetSelectionButton = app.buttons.matching(identifier: "PageSelectionIdentifier")
        let secondPage = pageSheetSelectionButton.element(boundBy: 1)
        secondPage.tap()
        
        let textFields = app.textFields.allElementsBoundByIndex
        
        let firstTextField = textFields[0]
        XCTAssertTrue(firstTextField.exists, "The third text field does not exist.")
        XCTAssertEqual("", firstTextField.value as! String)
        firstTextField.tap()
        firstTextField.typeText("Hello\n")
        XCTAssertEqual("Hello", onChangeResultValue().text!)
        
        pageSelectionButton.tap()
        
        let firstPage = pageSheetSelectionButton.element(boundBy: 0)
        firstPage.tap()
    }

    func testPageSelectionDismissesKeyboardAfterRotation() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad,
                          "Page sheet keyboard inset after rotation is an iPad-only regression")

        XCUIDevice.shared.orientation = .portrait
        defer { XCUIDevice.shared.orientation = .portrait }

        let pageSelectionButton = app.buttons["PageNavigationIdentifier"]
        XCTAssertTrue(pageSelectionButton.waitForExistence(timeout: 5), "Page navigation button should exist")

        let textField = app.textFields["Text"]
        XCTAssertTrue(textField.waitForExistence(timeout: 5), "A text field should exist before opening page selection")
        textField.tap()
        XCTAssertTrue(app.keyboards.element.waitForExistence(timeout: 5), "Keyboard should be visible before rotation")

        XCUIDevice.shared.orientation = .landscapeLeft
        let rotatedPageSelectionButton = app.buttons["PageNavigationIdentifier"]
        var previousFrame = CGRect.zero
        var stableFrameCount = 0
        XCTAssertTrue(
            waitUntil(5) {
                let currentFrame = rotatedPageSelectionButton.frame
                if currentFrame == previousFrame {
                    stableFrameCount += 1
                } else {
                    previousFrame = currentFrame
                    stableFrameCount = 0
                }
                return rotatedPageSelectionButton.isHittable && stableFrameCount >= 3
            },
            "Page navigation button should be stable and hittable after rotating with the keyboard visible"
        )

        rotatedPageSelectionButton
            .coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .tap()

        let pageSheetSelectionButton = app.buttons.matching(identifier: "PageSelectionIdentifier")
        XCTAssertTrue(
            pageSheetSelectionButton.firstMatch.waitForExistence(timeout: 5),
            "Page selection sheet should open after rotating with the keyboard visible"
        )
        XCTAssertTrue(
            waitUntil(3) { !self.app.keyboards.element.exists },
            "Opening the page selection sheet should dismiss the keyboard"
        )

        let pageSelectionScrollView = app.scrollViews["PageSelectionScrollViewIdentifier"]
        XCTAssertTrue(
            pageSelectionScrollView.waitForExistence(timeout: 5),
            "Page selection sheet scroll view should exist"
        )

        let verticalScrollBar = pageSelectionScrollView
            .descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Vertical scroll bar"))
            .firstMatch
        XCTAssertTrue(
            verticalScrollBar.waitForExistence(timeout: 2),
            "Page selection sheet should expose its own vertical scroll indicator"
        )

        let initialScrollValue = verticalScrollBar.value as? String
        let start = pageSelectionScrollView.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75))
        let end = pageSelectionScrollView.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25))
        start.press(forDuration: 0.05, thenDragTo: end)

        XCTAssertTrue(
            waitUntil(5) { (verticalScrollBar.value as? String) != initialScrollValue },
            "Page selection sheet scroll indicator should update after scrolling the sheet"
        )
        XCTAssertTrue(
            waitUntil(3) { !self.app.keyboards.element.exists },
            "Keyboard should stay dismissed while scrolling the page selection sheet"
        )

        let visiblePageRows = pageSheetSelectionButton.allElementsBoundByIndex.filter {
            $0.exists && $0.frame.intersects(pageSelectionScrollView.frame)
        }
        let lastVisiblePageRowMaxY = visiblePageRows.map(\.frame.maxY).max() ?? 0
        XCTAssertLessThan(
            pageSelectionScrollView.frame.maxY - lastVisiblePageRowMaxY,
            120,
            "Page rows should extend near the bottom of the sheet after scrolling; the sheet should not keep a keyboard-sized blank gap"
        )
    }
    
    func testPageDuplicate() throws {
        let pageSelectionButton = app.buttons["PageNavigationIdentifier"]
        pageSelectionButton.tap()
        
        let pageSheetSelectionButton = app.buttons.matching(identifier: "PageSelectionIdentifier")
        let originalPageButton = pageSheetSelectionButton.element(boundBy: 2)
        originalPageButton.tap()
        
        let originalTextFields = app.textFields.allElementsBoundByIndex
        let origFirstTextField = originalTextFields[0]
        XCTAssertTrue(origFirstTextField.exists, "The first text field does not exist on the original page.")
        XCTAssertEqual("", origFirstTextField.value as! String, "Original text field should start empty.")
        
        origFirstTextField.tap()
        origFirstTextField.typeText("Hello\n")
        XCTAssertEqual("Hello", onChangeResultValue().text!, "Original page text field should contain 'Hello'.")
        
        pageSelectionButton.tap()
        duplicatePageRow(at: 2)

        let duplicatedPageButton = pageSheetSelectionButton.element(boundBy: 3)
        let pageSheetScrollView = app.scrollViews.firstMatch
        if pageSheetScrollView.exists {
            let start = pageSheetScrollView.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
            let end = pageSheetScrollView.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            start.press(forDuration: 0.03, thenDragTo: end)
        } else {
            app.swipeUp()
        }
        duplicatedPageButton.tap()
        
        let duplicatedTextFields = app.textFields.allElementsBoundByIndex
        let dupFirstTextField = duplicatedTextFields[0]
        XCTAssertTrue(dupFirstTextField.exists, "The first text field does not exist on the duplicated page.")
        XCTAssertEqual("Hello", dupFirstTextField.value as! String, "Duplicated page should initially display the same text as original.")
        
        dupFirstTextField.tap()
        dupFirstTextField.typeText(" Sir, duplicate\n")
        XCTAssertEqual("Hello Sir, duplicate", onChangeResultValue().text!, "Duplicated page text field should update to 'Hello Sir, duplicate'.")
        
        let dupSecondTextField = duplicatedTextFields[1]
        XCTAssertTrue(dupSecondTextField.exists, "The second text field does not exist on the duplicated page.")
        XCTAssertEqual("", dupSecondTextField.value as! String, "Duplicated page second field should start empty.")
        dupSecondTextField.tap()
        dupSecondTextField.typeText("The quick brown fox jumps over the lazy dog.\n")
        XCTAssertEqual("The quick brown fox jumps over the lazy dog.", onChangeResultValue().text!, "Duplicated page second field should have the new value.")
        
        pageSelectionButton.tap()
        originalPageButton.tap()
        
        let origTextFieldsAfterDuplicate = app.textFields.allElementsBoundByIndex
        let origFirstTextFieldAfter = origTextFieldsAfterDuplicate[0]
        XCTAssertTrue(origFirstTextFieldAfter.exists, "The first text field does not exist on the original page after duplication.")
        XCTAssertEqual("Hello", origFirstTextFieldAfter.value as! String, "Original page text field should remain 'Hello' after duplication.")
        
        let origSecondTextFieldAfter = origTextFieldsAfterDuplicate[1]
        XCTAssertTrue(origSecondTextFieldAfter.exists, "The second text field does not exist on the original page after duplication.")
        XCTAssertEqual("", origSecondTextFieldAfter.value as! String, "Original page second field should remain unchanged.")
    }
    
    func testDuplicatedPageConditionalLogic() {
        let pageSelectionButton = app.buttons["PageNavigationIdentifier"]
        pageSelectionButton.tap()
        
        duplicatePageRow(at: 1)

        let pageSheetSelectionButton = app.buttons.matching(identifier: "PageSelectionIdentifier")
        let originalPageButton = pageSheetSelectionButton.element(boundBy: 2)
        originalPageButton.tap()
        
        let originalTextFields = app.textFields.allElementsBoundByIndex
       
        let hideFieldOnConditionTrueTextField = originalTextFields[1]
        XCTAssertTrue(hideFieldOnConditionTrueTextField.exists, "The hideFieldOnConditionTrue text field does not exist.")
        hideFieldOnConditionTrueTextField.tap()
        hideFieldOnConditionTrueTextField.typeText("Field is Hide when condition true\n")
        XCTAssertEqual("Field is Hide when condition true", onChangeResultValue().text!)
        
        let hideFieldTitle = "Field Hide When Condition True"
        let hideFieldLabel = app.staticTexts[hideFieldTitle]
        XCTAssertTrue(hideFieldLabel.exists, "The title label does not exist or does not have the correct title.")
        
        let applyIsEqualConditionTextField = originalTextFields[2]
        XCTAssertTrue(applyIsEqualConditionTextField.exists, "The applyIsEqualCondition text field does not exist.")
        applyIsEqualConditionTextField.tap()
        applyIsEqualConditionTextField.typeText("Hello\n")
        XCTAssertEqual("Hello", onChangeResultValue().text!)
        
        let applyConditionTextFieldTitle = "Always Show Field - Page Logic - Hide when condition is true"
        let applyConditionTextFieldLabel = app.staticTexts[applyConditionTextFieldTitle]
        XCTAssertTrue(applyConditionTextFieldLabel.exists, "The title label does not exist or does not have the correct title.")
        
        let showFieldOnConditionTrueTextField = originalTextFields[1]
        XCTAssertTrue(showFieldOnConditionTrueTextField.exists, "The hideFieldOnConditionTrue text field does not exist.")
        showFieldOnConditionTrueTextField.tap()
        showFieldOnConditionTrueTextField.typeText("Field is show when condition true\n")
        XCTAssertEqual("Field is show when condition true", onChangeResultValue().text!)
        
        let showFieldTitle = "Field Show When Condition True"
        let showFieldLabel = app.staticTexts[showFieldTitle]
        XCTAssertTrue(showFieldLabel.exists, "The title label does not exist or does not have the correct title.")
    }
    
    // MARK: - Page Deletion UI Tests
    
    func testPageDeletion_deleteSecondPage() throws {
        // This test verifies that page 2 is actually deleted by checking its title is gone
        
        // 1. Open page navigation
        let pageSelectionButton = app.buttons["PageNavigationIdentifier"]
        XCTAssertTrue(pageSelectionButton.waitForExistence(timeout: 5))
        pageSelectionButton.tap()
        
        // 2. Wait for page buttons to appear
        let pageButtons = app.buttons.matching(identifier: "PageSelectionIdentifier")
        XCTAssertTrue(pageButtons.firstMatch.waitForExistence(timeout: 3), "Page buttons should appear")
        
        // 3. Small delay for all pages to render
        Thread.sleep(forTimeInterval: 0.5)
        
        // 4. Get the title of the second page before deletion
        let secondPageButton = pageButtons.element(boundBy: 1)
        XCTAssertTrue(secondPageButton.exists, "Second page should exist")
        
        // Get all text labels in the second page button to find the page name
        let secondPageTexts = secondPageButton.staticTexts.allElementsBoundByIndex
        var deletedPageTitle: String = ""
        if let pageNameLabel = secondPageTexts.first {
            deletedPageTitle = pageNameLabel.label
            print("📄 Page 2 title before deletion: '\(deletedPageTitle)'")
        }
        
        XCTAssertFalse(deletedPageTitle.isEmpty, "Should be able to read page 2 title")
        
        // 5. Count initial pages
        let initialPageCount = pageButtons.count
        print("📄 Initial page count: \(initialPageCount)")
        XCTAssertGreaterThan(initialPageCount, 1, "Need at least 2 pages for deletion test")
        
        // 6. Delete the second page via its ellipsis menu
        deletePageRow(at: 1)
        
        // 7. Handle confirmation alert
        let deleteAlertButton = app.alerts.buttons["Delete"]
        XCTAssertTrue(deleteAlertButton.waitForExistence(timeout: 3), "Delete confirmation alert should appear")
        deleteAlertButton.tap()
        
        // 8. Wait for deletion to complete
        Thread.sleep(forTimeInterval: 1)
        
        // 9. Verify page count decreased
        let updatedPageButtons = app.buttons.matching(identifier: "PageSelectionIdentifier")
        let finalPageCount = updatedPageButtons.count
        print("📄 Final page count: \(finalPageCount)")
                
        // 10. 🎯 NEW: Verify the deleted page title is no longer present
        var foundDeletedPage = false
        for i in 0..<finalPageCount {
            let pageButton = updatedPageButtons.element(boundBy: i)
            if pageButton.exists {
                let pageTexts = pageButton.staticTexts.allElementsBoundByIndex
                if let pageNameLabel = pageTexts.first {
                    let currentPageTitle = pageNameLabel.label
                    print("📄 Remaining page \(i): '\(currentPageTitle)'")
                    
                    if currentPageTitle == deletedPageTitle {
                        foundDeletedPage = true
                    }
                }
            }
        }
        
        XCTAssertFalse(foundDeletedPage, "Page with title '\(deletedPageTitle)' should not exist after deletion")
        print("✅ Confirmed: Page '\(deletedPageTitle)' was successfully deleted")
    }
    //Page navigation after delete fisrt page and last page or current page
    
    func tapOnPageNavigationButton() {
        let pageSelectionButton = app.buttons["PageNavigationIdentifier"]
        pageSelectionButton.tap()
    }
    
    func testPageDeletion_navigationAfterDelete() throws {
        // This test verifies that after deleting the current page,
        // the app navigates to another page
        
        tapOnPageNavigationButton()
        
        // Delete the first (current) page via its ellipsis menu
        deletePageRow(at: 0)

        // Confirm deletion
        let deleteButton = app.alerts.buttons["Delete"]
        if deleteButton.waitForExistence(timeout: 3) {
            deleteButton.tap()
        }
        dismissSheet()
        // The app should automatically navigate to another page after deleting the current one.
        XCTAssertEqual(app.buttons["PageNavigationIdentifier"].label, "Page 2", "Label should be Page 2")
    }
    
    func testPageDeletion_navigationAfterDeleteLastPage() throws {
        
        tapOnPageNavigationButton()
        
        app.swipeUp()
        
        let pageSheetSelectionButton = app.buttons.matching(
            NSPredicate(format: "identifier == %@ AND label == %@",
                        "PageSelectionIdentifier",
                        "Page 16")
        )
        
        pageSheetSelectionButton.element.tap()
        
        tapOnPageNavigationButton()
        // Delete the first page
        app.swipeUp()
        // Delete the seventh rendered page via its ellipsis menu
        deletePageRow(at: 6)

        // Confirm deletion
        let deleteButton = app.alerts.buttons["Delete"]
        if deleteButton.waitForExistence(timeout: 3) {
            deleteButton.tap()
        }
        dismissSheet()
        // The app should automatically navigate to another page after deleting the current one.
        XCTAssertEqual(app.buttons["PageNavigationIdentifier"].label, "Page 15", "Label should be Page 2")
    }
    
    func dismissSheet() {
        let bottomCoordinate = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
        let topCoordinate = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2))
        topCoordinate.press(forDuration: 0, thenDragTo: bottomCoordinate)
    }

    // MARK: - Ellipsis-menu + name-popup helpers

    /// Copyable pages tuck Duplicate/Rename/Delete behind an ellipsis menu; open it before tapping an item.
    @discardableResult
    private func openRowActionsMenu(_ row: XCUIElement, timeout: TimeInterval = 3) -> Bool {
        let menu = row.descendants(matching: .button).matching(identifier: "PageActionsMenuIdentifier").firstMatch
        guard menu.waitForExistence(timeout: timeout) else { return false }
        menu.tap()
        return true
    }

    /// A SwiftUI Menu item renders inside a popover collection view; prefer that scope so a menu
    /// item never collides with a same-identifier control elsewhere on screen (see the main suite).
    private func pageMenuItem(_ identifier: String, timeout: TimeInterval = 3) -> XCUIElement {
        let inCollection = app.collectionViews.buttons[identifier]
        if inCollection.waitForExistence(timeout: timeout) { return inCollection }
        return app.buttons[identifier]
    }

    /// Duplicates the page at `index` via its ellipsis menu, saving the single-mode (with-values) name popup.
    private func duplicatePageRow(at index: Int, file: StaticString = #filePath, line: UInt = #line) {
        let row = app.buttons.matching(identifier: "PageSelectionIdentifier").element(boundBy: index)
        XCTAssertTrue(row.waitForExistence(timeout: 5), "Page row \(index) should exist for duplication.", file: file, line: line)
        XCTAssertTrue(openRowActionsMenu(row), "Actions menu should open on row \(index).", file: file, line: line)
        let duplicateItem = pageMenuItem("PageDuplicateIdentifier")
        XCTAssertTrue(duplicateItem.waitForExistence(timeout: 3), "Duplicate item should appear in the menu.", file: file, line: line)
        duplicateItem.tap()
        let nameField = app.textFields["PageNameTextFieldIdentifier"]
        if nameField.waitForExistence(timeout: 2), app.keyboards.element.exists { nameField.typeText("\n") }
        let save = app.buttons["PageNameSaveIdentifier"]
        XCTAssertTrue(save.waitForExistence(timeout: 3), "Name popup Save button should appear.", file: file, line: line)
        save.tap()
    }

    /// Opens the actions menu on the page row at `index` and taps Delete (the caller handles the confirm alert).
    private func deletePageRow(at index: Int, file: StaticString = #filePath, line: UInt = #line) {
        let row = app.buttons.matching(identifier: "PageSelectionIdentifier").element(boundBy: index)
        XCTAssertTrue(row.waitForExistence(timeout: 5), "Page row \(index) should exist for deletion.", file: file, line: line)
        XCTAssertTrue(openRowActionsMenu(row), "Actions menu should open on row \(index).", file: file, line: line)
        let deleteItem = pageMenuItem("PageDeleteIdentifier")
        XCTAssertTrue(deleteItem.waitForExistence(timeout: 3), "Delete item should appear in the menu.", file: file, line: line)
        XCTAssertTrue(deleteItem.isEnabled, "Delete item should be enabled.", file: file, line: line)
        deleteItem.tap()
    }
}
