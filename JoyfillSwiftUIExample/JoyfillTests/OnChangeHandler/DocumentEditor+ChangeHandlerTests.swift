//
//  DocumentEditor+ChangeHandlerTests.swift
//  JoyfillTests
//
//  Created by Vivek on 21/01/25.
//

import XCTest
import Foundation
import SwiftUI
import JoyfillModel
import Joyfill

final class DocumentEditorChangeHandlerTests: XCTestCase {
    let fileID = "66a0fdb2acd89d30121053b9"
    let pageID = "66aa286569ad25c65517385e"
    let collectionFieldID = "67ddc52d35de157f6d7ebb63"
    
    func documentEditor(document: JoyDoc) -> DocumentEditor {
        DocumentEditor(document: document, config: DocumentEditorConfig(validateSchema: false, display: DisplayConfig(enableRowDuplicates: true)))
    }
    // Delete Row tests
    func testDeleteRow() {
        let tableFieldID = "67612793c4e6a5e6a05e64a3"
        //RowIds
        _ = [
            "676127938056dcd158942bad",
            "67612793f70928da78973744",
            "67612793a6cd1f9d39c8433b",
            "67612793a6cd1f9d39c8433c",// deleted
            "67612793a6cd1f9d39c8433d"
        ]
        // 5 total rows , 1 deleted by default
                
        let document = JoyDoc()
            .setDocument()
            .setFile()
            .setMobileView()
            .setPageFieldInMobileView()
            .setPageField()
            .setRequiredTableField(hideColumn: false, isTableRequired: false, isColumnRequired: false, areCellsEmpty: false, isZeroRows: false, isColumnsZero: false, isRowOrderNil: false)
            .setTableFieldPosition(hideColumn: false)
        
        let documentEditor = documentEditor(document: document)
        _ = documentEditor.deleteRows(rowIDs: ["67612793a6cd1f9d39c8433d","67612793a6cd1f9d39c8433b"], fieldIdentifier: FieldIdentifier(fieldID: tableFieldID, pageID: pageID, fileID: fileID))
        let field = documentEditor.field(fieldID: tableFieldID)
        
        XCTAssertEqual(field?.value?.valueElements?.filter({ row in
            !(row.deleted ?? true)
        }).count, 2)
        //2 rows should left
    }
    
    // Pass row id empty in parameter
    func testDeleteRowIdEmpty() {
        let tableFieldID = "67612793c4e6a5e6a05e64a3"
        //RowIds
        _ = [
            "676127938056dcd158942bad",
            "67612793f70928da78973744",
            "67612793a6cd1f9d39c8433b",
            "67612793a6cd1f9d39c8433c",// deleted
            "67612793a6cd1f9d39c8433d"
        ]
        // 5 total rows , 1 deleted by default
                
        let document = JoyDoc()
            .setDocument()
            .setFile()
            .setMobileView()
            .setPageFieldInMobileView()
            .setPageField()
            .setRequiredTableField(hideColumn: false, isTableRequired: false, isColumnRequired: false, areCellsEmpty: false, isZeroRows: false, isColumnsZero: false, isRowOrderNil: false)
            .setTableFieldPosition(hideColumn: false)
        
        let documentEditor = documentEditor(document: document)
        // Pass row id empty
        _ = documentEditor.deleteRows(rowIDs: [], fieldIdentifier: FieldIdentifier(fieldID: tableFieldID, pageID: pageID, fileID: fileID))
        let field = documentEditor.field(fieldID: tableFieldID)
        
        XCTAssertEqual(field?.value?.valueElements?.filter({ row in
            !(row.deleted ?? true)
        }).count, 4)
        //4 rows should left - No row deleted
    }
    
    // Pass Different row id in parameter - diff from rowmodel
    func testDeleteDifferentRowId() {
        let tableFieldID = "67612793c4e6a5e6a05e64a3"
        //RowIds
        _ = [
            "676127938056dcd158942bad",
            "67612793f70928da78973744",
            "67612793a6cd1f9d39c8433b",
            "67612793a6cd1f9d39c8433c",// deleted
            "67612793a6cd1f9d39c8433d"
        ]
        // 5 total rows , 1 deleted by default
                
        let document = JoyDoc()
            .setDocument()
            .setFile()
            .setMobileView()
            .setPageFieldInMobileView()
            .setPageField()
            .setRequiredTableField(hideColumn: false, isTableRequired: false, isColumnRequired: false, areCellsEmpty: false, isZeroRows: false, isColumnsZero: false, isRowOrderNil: false)
            .setTableFieldPosition(hideColumn: false)
        
        let documentEditor = documentEditor(document: document)
        // Pass row id empty
        _ = documentEditor.deleteRows(rowIDs: ["ID"], fieldIdentifier: FieldIdentifier(fieldID: tableFieldID, pageID: pageID, fileID: fileID))
        let field = documentEditor.field(fieldID: tableFieldID)
        
        XCTAssertEqual(field?.value?.valueElements?.filter({ row in
            !(row.deleted ?? true)
        }).count, 4)
        //4 rows should left - No row deleted
    }
    
    // Set Roworder to nil - set true to isRowOrderNil
    func testDeleteRowOrderToNil() {
        let tableFieldID = "67612793c4e6a5e6a05e64a3"
        //RowIds
        _ = [
            "676127938056dcd158942bad",
            "67612793f70928da78973744",
            "67612793a6cd1f9d39c8433b",
            "67612793a6cd1f9d39c8433c",// deleted
            "67612793a6cd1f9d39c8433d"
        ]
        // 5 total rows , 1 deleted by default
                
        let document = JoyDoc()
            .setDocument()
            .setFile()
            .setMobileView()
            .setPageFieldInMobileView()
            .setPageField()
            .setRequiredTableField(hideColumn: false, isTableRequired: false, isColumnRequired: false, areCellsEmpty: false, isZeroRows: false, isColumnsZero: false, isRowOrderNil: true)
            .setTableFieldPosition(hideColumn: false)
        
        let documentEditor = documentEditor(document: document)
        _ = documentEditor.deleteRows(rowIDs: ["67612793a6cd1f9d39c8433d"], fieldIdentifier: FieldIdentifier(fieldID: tableFieldID, pageID: pageID, fileID: fileID))
        let field = documentEditor.field(fieldID: tableFieldID)
        
        //4 rows should left - No row deleted
        XCTAssertEqual(field?.value?.valueElements?.filter({ row in
            !(row.deleted ?? true)
        }).count, 4)
        
        XCTAssertEqual(field?.rowOrder?.count, nil)
    }
    
    // Set value to nil - set true to isZeroRows
    func testSetDeleteValueToNil() {
        let tableFieldID = "67612793c4e6a5e6a05e64a3"
        //RowIds
        _ = [
            "676127938056dcd158942bad",
            "67612793f70928da78973744",
            "67612793a6cd1f9d39c8433b",
            "67612793a6cd1f9d39c8433c",// deleted
            "67612793a6cd1f9d39c8433d"
        ]
        // 5 total rows , 1 deleted by default
                
        let document = JoyDoc()
            .setDocument()
            .setFile()
            .setMobileView()
            .setPageFieldInMobileView()
            .setPageField()
            .setRequiredTableField(hideColumn: false, isTableRequired: false, isColumnRequired: false, areCellsEmpty: false, isZeroRows: true, isColumnsZero: false, isRowOrderNil: false)
            .setTableFieldPosition(hideColumn: false)
        
        let documentEditor = documentEditor(document: document)
        _ = documentEditor.deleteRows(rowIDs: ["67612793a6cd1f9d39c8433b"], fieldIdentifier: FieldIdentifier(fieldID: tableFieldID, pageID: pageID, fileID: fileID))
        let field = documentEditor.field(fieldID: tableFieldID)
        
        XCTAssertEqual(field?.value?.valueElements?.count, nil)
    }
    
    // Duplicate row tests
    func testDuplicateRow() {
        let tableFieldID = "67612793c4e6a5e6a05e64a3"
        //5 RowIds
        _ = [
            "676127938056dcd158942bad",
            "67612793f70928da78973744",
            "67612793a6cd1f9d39c8433b",
            "67612793a6cd1f9d39c8433c",// deleted
            "67612793a6cd1f9d39c8433d"
        ]
        // 5 total rows , 1 deleted by default
                
        let document = JoyDoc()
            .setDocument()
            .setFile()
            .setMobileView()
            .setPageFieldInMobileView()
            .setPageField()
            .setRequiredTableField(hideColumn: false, isTableRequired: false, isColumnRequired: false, areCellsEmpty: false, isZeroRows: false, isColumnsZero: false, isRowOrderNil: false)
            .setTableFieldPosition(hideColumn: false)
        
        let documentEditor = documentEditor(document: document)
        _ = documentEditor.duplicateRows(rowIDs: ["67612793a6cd1f9d39c8433d"], fieldIdentifier: FieldIdentifier(fieldID: tableFieldID, pageID: pageID, fileID: fileID))
        let field = documentEditor.field(fieldID: tableFieldID)
        
        // Row order count now 6 , +1 after duplicate
        XCTAssertEqual(field?.rowOrder?.count, 6)
        
        // Check new duplicate row id is nil or not
        let duplicatedRowID = field?.rowOrder?[5]
        XCTAssertNotNil(duplicatedRowID)
    }
    
    // When enableRowDuplicates is false, duplicateRows must no-op: no new rows, document untouched, no onChange.
    func testDuplicateRowDisabledIsNoOp() {
        let tableFieldID = "67612793c4e6a5e6a05e64a3"

        let document = JoyDoc()
            .setDocument()
            .setFile()
            .setMobileView()
            .setPageFieldInMobileView()
            .setPageField()
            .setRequiredTableField(hideColumn: false, isTableRequired: false, isColumnRequired: false, areCellsEmpty: false, isZeroRows: false, isColumnsZero: false, isRowOrderNil: false)
            .setTableFieldPosition(hideColumn: false)

        var captured: [Change] = []
        let events = CaptureChangeHandler { changes, _ in captured.append(contentsOf: changes) }
        let documentEditor = DocumentEditor(document: document, config: DocumentEditorConfig(events: events, validateSchema: false, display: DisplayConfig(enableRowDuplicates: false)))

        let initialRowOrder = documentEditor.field(fieldID: tableFieldID)?.rowOrder
        let initialElements = documentEditor.field(fieldID: tableFieldID)?.valueToValueElements

        let result = documentEditor.duplicateRows(rowIDs: ["67612793a6cd1f9d39c8433d"], fieldIdentifier: FieldIdentifier(fieldID: tableFieldID, pageID: pageID, fileID: fileID))

        XCTAssertTrue(result.0.isEmpty, "No changes should be returned when duplication is disabled")
        XCTAssertEqual(result.1, initialElements, "Disabled duplication must return the field's current elements unchanged, not an empty list")
        XCTAssertEqual(documentEditor.field(fieldID: tableFieldID)?.rowOrder, initialRowOrder, "rowOrder must be untouched when duplication is disabled")
        XCTAssertEqual(documentEditor.field(fieldID: tableFieldID)?.valueToValueElements, initialElements, "Field elements must be untouched when duplication is disabled")
        XCTAssertEqual(events.onChangeCallCount, 0, "onChange must not fire when duplication is disabled")
    }

    // Set value to nil - set true to isZeroRows
    func testSetDuplicateValueToNil() {
        let tableFieldID = "67612793c4e6a5e6a05e64a3"
        //5 RowIds
        _ = [
            "676127938056dcd158942bad",
            "67612793f70928da78973744",
            "67612793a6cd1f9d39c8433b",
            "67612793a6cd1f9d39c8433c",// deleted
            "67612793a6cd1f9d39c8433d"
        ]
        // 5 total rows , 1 deleted by default
                
        let document = JoyDoc()
            .setDocument()
            .setFile()
            .setMobileView()
            .setPageFieldInMobileView()
            .setPageField()
            .setRequiredTableField(hideColumn: false, isTableRequired: false, isColumnRequired: false, areCellsEmpty: false, isZeroRows: true, isColumnsZero: false, isRowOrderNil: false)
            .setTableFieldPosition(hideColumn: false)
        
        let documentEditor = documentEditor(document: document)
        _ = documentEditor.duplicateRows(rowIDs: ["67612793a6cd1f9d39c8433d"], fieldIdentifier: FieldIdentifier(fieldID: tableFieldID, pageID: pageID, fileID: fileID))
        let field = documentEditor.field(fieldID: tableFieldID)
        
        XCTAssertEqual(field?.value?.valueElements?.count, nil)
        // Row order count remain same
        XCTAssertEqual(field?.rowOrder?.count, 5)
    }
    
    // Set Roworder to nil - set true to isRowOrderNil
    func testSetDuplicateRowOrderToNil() {
        let tableFieldID = "67612793c4e6a5e6a05e64a3"
        //5 RowIds
        _ = [
            "676127938056dcd158942bad",
            "67612793f70928da78973744",
            "67612793a6cd1f9d39c8433b",
            "67612793a6cd1f9d39c8433c",// deleted
            "67612793a6cd1f9d39c8433d"
        ]
        // 5 total rows , 1 deleted by default
                
        let document = JoyDoc()
            .setDocument()
            .setFile()
            .setMobileView()
            .setPageFieldInMobileView()
            .setPageField()
            .setRequiredTableField(hideColumn: false, isTableRequired: false, isColumnRequired: false, areCellsEmpty: false, isZeroRows: false, isColumnsZero: false, isRowOrderNil: true)
            .setTableFieldPosition(hideColumn: false)
        
        let documentEditor = documentEditor(document: document)
        _ = documentEditor.duplicateRows(rowIDs: ["67612793a6cd1f9d39c8433d"], fieldIdentifier: FieldIdentifier(fieldID: tableFieldID, pageID: pageID, fileID: fileID))
        let field = documentEditor.field(fieldID: tableFieldID)
        
        XCTAssertEqual(field?.rowOrder?.count, nil)
    }
    
    // Pass different row id - when row id not match for duplicate
    func testPassDifferentDuplicateRowId() {
        let tableFieldID = "67612793c4e6a5e6a05e64a3"
        //5 RowIds
        _ = [
            "676127938056dcd158942bad",
            "67612793f70928da78973744",
            "67612793a6cd1f9d39c8433b",
            "67612793a6cd1f9d39c8433c",// deleted
            "67612793a6cd1f9d39c8433d"
        ]
        // 5 total rows , 1 deleted by default
                
        let document = JoyDoc()
            .setDocument()
            .setFile()
            .setMobileView()
            .setPageFieldInMobileView()
            .setPageField()
            .setRequiredTableField(hideColumn: false, isTableRequired: false, isColumnRequired: false, areCellsEmpty: false, isZeroRows: false, isColumnsZero: false, isRowOrderNil: false)
            .setTableFieldPosition(hideColumn: false)
        
        let documentEditor = documentEditor(document: document)
        _ = documentEditor.duplicateRows(rowIDs: ["ID"], fieldIdentifier: FieldIdentifier(fieldID: tableFieldID, pageID: pageID, fileID: fileID))
        let field = documentEditor.field(fieldID: tableFieldID)
        
        // Row order count remain same
        XCTAssertEqual(field?.rowOrder?.count, 5)
    }
    
    // MARK: - Per-row duplicate: quantity, positioning, content fidelity, events

    // Shared table fixture ids for the duplicate tests below.
    private let dupTableFieldID = "67612793c4e6a5e6a05e64a3"
    private let dupTextColumnID = "676127938fb7c5fd4321a2f4"
    private let dupDropdownColumnID = "67612793b5f860ae8d6a4ae6"
    private let dupDateColumnID = "67612793c76286eb2763c366"
    private let dupFirstRowID = "676127938056dcd158942bad"
    private let dupSecondRowID = "67612793f70928da78973744"
    private let dupMidRowID = "67612793a6cd1f9d39c8433b"
    private let dupDeletedRowID = "67612793a6cd1f9d39c8433c"
    private let dupLastRowID = "67612793a6cd1f9d39c8433d"

    private func duplicateTableDocument() -> JoyDoc {
        JoyDoc()
            .setDocument()
            .setFile()
            .setMobileView()
            .setPageFieldInMobileView()
            .setPageField()
            .setRequiredTableField(hideColumn: false, isTableRequired: false, isColumnRequired: false, areCellsEmpty: false, isZeroRows: false, isColumnsZero: false, isRowOrderNil: false)
            .setTableFieldPosition(hideColumn: false)
    }

    private func duplicateFieldIdentifier() -> FieldIdentifier {
        FieldIdentifier(fieldID: dupTableFieldID, pageID: pageID, fileID: fileID)
    }

    // A2: quantity = 3 adds three rows, each with a unique, non-empty id.
    func testDuplicateRowQuantityThreeAddsThreeUniqueRows() {
        let documentEditor = documentEditor(document: duplicateTableDocument())
        _ = documentEditor.duplicateRows(rowIDs: [dupLastRowID], quantity: 3, fieldIdentifier: duplicateFieldIdentifier())
        let field = documentEditor.field(fieldID: dupTableFieldID)

        // 5 + 3 = 8
        XCTAssertEqual(field?.rowOrder?.count, 8)
        let newIDs = Array(field!.rowOrder![5...7])
        XCTAssertEqual(Set(newIDs).count, 3, "All three duplicated ids must be unique")
        XCTAssertFalse(newIDs.contains(where: { $0.isEmpty }), "No duplicated id may be empty")
        XCTAssertFalse(newIDs.contains(dupLastRowID), "Duplicated ids must differ from the original")
    }

    // A3: copies are inserted directly after the original; the trailing rows shift down.
    func testDuplicateRowInsertsCopiesRightAfterOriginal() {
        let documentEditor = documentEditor(document: duplicateTableDocument())
        _ = documentEditor.duplicateRows(rowIDs: [dupFirstRowID], quantity: 2, fieldIdentifier: duplicateFieldIdentifier())
        let rowOrder = documentEditor.field(fieldID: dupTableFieldID)?.rowOrder

        XCTAssertEqual(rowOrder?.count, 7)
        XCTAssertEqual(rowOrder?[0], dupFirstRowID, "Original row stays in place")
        XCTAssertNotEqual(rowOrder?[1], dupSecondRowID, "Index 1 is now a new copy")
        XCTAssertNotEqual(rowOrder?[2], dupSecondRowID, "Index 2 is now a new copy")
        XCTAssertEqual(rowOrder?[3], dupSecondRowID, "Previous second row shifted down by the two copies")
    }

    // insertAtEnd: copies are appended to the bottom of the table; the original and the tail stay put.
    func testDuplicateRowInsertAtEndAppendsCopies() {
        let documentEditor = documentEditor(document: duplicateTableDocument())
        _ = documentEditor.duplicateRows(rowIDs: [dupFirstRowID], quantity: 2, insertAtEnd: true, fieldIdentifier: duplicateFieldIdentifier())
        let rowOrder = documentEditor.field(fieldID: dupTableFieldID)?.rowOrder

        XCTAssertEqual(rowOrder?.count, 7)
        XCTAssertEqual(rowOrder?[0], dupFirstRowID, "Original row stays in place")
        XCTAssertEqual(rowOrder?[1], dupSecondRowID, "Tail is NOT shifted — copies went to the end")
        XCTAssertEqual(rowOrder?[4], dupLastRowID, "Last original row stays ahead of the appended copies")
        let appended = Array(rowOrder![5...6])
        XCTAssertEqual(Set(appended).count, 2, "Two appended copies have unique ids")
        XCTAssertFalse(appended.contains(dupFirstRowID), "Appended rows are new copies, not the original")
    }

    // A5: quantity of 0 clamps to 1.
    func testDuplicateRowQuantityZeroClampsToOne() {
        let documentEditor = documentEditor(document: duplicateTableDocument())
        _ = documentEditor.duplicateRows(rowIDs: [dupLastRowID], quantity: 0, fieldIdentifier: duplicateFieldIdentifier())
        XCTAssertEqual(documentEditor.field(fieldID: dupTableFieldID)?.rowOrder?.count, 6)
    }

    // A5: negative quantity clamps to 1.
    func testDuplicateRowNegativeQuantityClampsToOne() {
        let documentEditor = documentEditor(document: duplicateTableDocument())
        _ = documentEditor.duplicateRows(rowIDs: [dupLastRowID], quantity: -5, fieldIdentifier: duplicateFieldIdentifier())
        XCTAssertEqual(documentEditor.field(fieldID: dupTableFieldID)?.rowOrder?.count, 6)
    }

    // A9: duplicating a mid-list row inserts right after it and shifts the tail down.
    func testDuplicateMidListRowShiftsTail() {
        let documentEditor = documentEditor(document: duplicateTableDocument())
        _ = documentEditor.duplicateRows(rowIDs: [dupMidRowID], fieldIdentifier: duplicateFieldIdentifier())
        let rowOrder = documentEditor.field(fieldID: dupTableFieldID)?.rowOrder

        XCTAssertEqual(rowOrder?.count, 6)
        XCTAssertEqual(rowOrder?[2], dupMidRowID, "Original mid-list row stays at its index")
        XCTAssertNotEqual(rowOrder?[3], dupDeletedRowID, "Index 3 is the new copy")
        XCTAssertEqual(rowOrder?[4], dupDeletedRowID, "Row that followed the original shifted down by one")
    }

    // B10/B11/B12: clone cells match the original across all column types; the clone id is unique; the original is untouched.
    func testDuplicateRowClonesContentAndLeavesOriginalUntouched() {
        let documentEditor = documentEditor(document: duplicateTableDocument())
        _ = documentEditor.duplicateRows(rowIDs: [dupFirstRowID], fieldIdentifier: duplicateFieldIdentifier())
        let field = documentEditor.field(fieldID: dupTableFieldID)
        let newRowID = field?.rowOrder?[1]
        let elements = field?.value?.valueElements
        let newRow = elements?.first(where: { $0.id == newRowID })
        let originalRow = elements?.first(where: { $0.id == dupFirstRowID })

        XCTAssertNotNil(newRow)
        XCTAssertNotEqual(newRowID, dupFirstRowID, "Clone id must be unique")

        // All three column types copied verbatim.
        XCTAssertEqual(newRow?.cells?[dupTextColumnID]?.text, "Value for Row 1, Column 1")
        XCTAssertEqual(newRow?.cells?[dupTextColumnID]?.text, originalRow?.cells?[dupTextColumnID]?.text)
        XCTAssertEqual(newRow?.cells?[dupDropdownColumnID]?.text, originalRow?.cells?[dupDropdownColumnID]?.text)
        XCTAssertEqual(newRow?.cells?[dupDateColumnID]?.number, originalRow?.cells?[dupDateColumnID]?.number)

        // Original stays exactly as it was.
        XCTAssertEqual(originalRow?.cells?[dupTextColumnID]?.text, "Value for Row 1, Column 1")
    }

    // B13: the elements array grows by exactly `quantity`.
    func testDuplicateRowGrowsElementsByQuantity() {
        let documentEditor = documentEditor(document: duplicateTableDocument())
        let before = documentEditor.field(fieldID: dupTableFieldID)?.value?.valueElements?.count ?? 0
        _ = documentEditor.duplicateRows(rowIDs: [dupLastRowID], quantity: 3, fieldIdentifier: duplicateFieldIdentifier())
        let after = documentEditor.field(fieldID: dupTableFieldID)?.value?.valueElements?.count ?? 0
        XCTAssertEqual(after, before + 3)
    }

    // C15: quantity == 1 emits a single `field.value.rowCreate` change (never bulkRowCreate).
    func testDuplicateRowQuantityOneEmitsRowCreate() {
        var captured: [Change] = []
        let events = CaptureChangeHandler { changes, _ in captured.append(contentsOf: changes) }
        let documentEditor = DocumentEditor(document: duplicateTableDocument(), config: DocumentEditorConfig(events: events, validateSchema: false, display: DisplayConfig(enableRowDuplicates: true)))
        captured.removeAll()

        _ = documentEditor.duplicateRows(rowIDs: [dupLastRowID], quantity: 1, fieldIdentifier: duplicateFieldIdentifier())

        let rowCreate = captured.filter { $0.target == "field.value.rowCreate" }
        XCTAssertEqual(rowCreate.count, 1)
        XCTAssertFalse(captured.contains { $0.target == "field.value.bulkRowCreate" })
    }

    // C16: quantity > 1 emits ONE grouped `field.value.bulkRowCreate` change (v: 2)
    // whose `change.rows` holds one entry per created copy.
    func testDuplicateRowQuantityManyEmitsBulkRowCreate() {
        var captured: [Change] = []
        let events = CaptureChangeHandler { changes, _ in captured.append(contentsOf: changes) }
        let documentEditor = DocumentEditor(document: duplicateTableDocument(), config: DocumentEditorConfig(events: events, validateSchema: false, display: DisplayConfig(enableRowDuplicates: true)))
        captured.removeAll()

        _ = documentEditor.duplicateRows(rowIDs: [dupLastRowID], quantity: 3, fieldIdentifier: duplicateFieldIdentifier())

        let bulk = captured.filter { $0.target == "field.value.bulkRowCreate" }
        XCTAssertEqual(bulk.count, 1, "Bulk create emits a single grouped change")
        XCTAssertEqual(bulk.first?.v, 2, "Grouped bulk change is versioned v: 2")
        let rows = bulk.first?.change?["rows"] as? [[String: Any]]
        XCTAssertEqual(rows?.count, 3, "Grouped change carries one row entry per copy")
        XCTAssertFalse(captured.contains { $0.target == "field.value.rowCreate" }, "quantity > 1 must not emit plain rowCreate")
    }

    // C17: every entry inside the grouped change carries the full row dictionary and a targetRowIndex.
    func testDuplicateRowBulkChangesCarryRowPayload() {
        var captured: [Change] = []
        let events = CaptureChangeHandler { changes, _ in captured.append(contentsOf: changes) }
        let documentEditor = DocumentEditor(document: duplicateTableDocument(), config: DocumentEditorConfig(events: events, validateSchema: false, display: DisplayConfig(enableRowDuplicates: true)))
        captured.removeAll()

        _ = documentEditor.duplicateRows(rowIDs: [dupLastRowID], quantity: 3, fieldIdentifier: duplicateFieldIdentifier())

        let bulk = captured.filter { $0.target == "field.value.bulkRowCreate" }
        XCTAssertEqual(bulk.count, 1)
        let rows = bulk.first?.change?["rows"] as? [[String: Any]]
        XCTAssertEqual(rows?.count, 3)
        for row in rows ?? [] {
            XCTAssertNotNil(row["row"], "Each row entry must carry the full row dictionary")
            XCTAssertNotNil(row["targetRowIndex"], "Each row entry must carry a targetRowIndex")
        }
    }

    // C18: targetRowIndexes are consecutive, starting right after the original.
    func testDuplicateRowBulkTargetIndexesAreConsecutive() {
        var captured: [Change] = []
        let events = CaptureChangeHandler { changes, _ in captured.append(contentsOf: changes) }
        let documentEditor = DocumentEditor(document: duplicateTableDocument(), config: DocumentEditorConfig(events: events, validateSchema: false, display: DisplayConfig(enableRowDuplicates: true)))
        captured.removeAll()

        // Duplicating the last row (index 4) three times → indexes 5, 6, 7.
        _ = documentEditor.duplicateRows(rowIDs: [dupLastRowID], quantity: 3, fieldIdentifier: duplicateFieldIdentifier())

        let bulk = captured.filter { $0.target == "field.value.bulkRowCreate" }
        let indexes = (bulk.first?.change?["rows"] as? [[String: Any]])?
            .compactMap { $0["targetRowIndex"] as? Int }
            .sorted()
        XCTAssertEqual(indexes, [5, 6, 7])
    }

    // Multi-row: duplicating two distinct rows in one call inserts a copy after each and shifts the tail.
    func testDuplicateMultipleRowsInOneCall() {
        let documentEditor = documentEditor(document: duplicateTableDocument())
        _ = documentEditor.duplicateRows(rowIDs: [dupFirstRowID, dupMidRowID], fieldIdentifier: duplicateFieldIdentifier())
        let rowOrder = documentEditor.field(fieldID: dupTableFieldID)?.rowOrder

        // 5 + 2 = 7
        XCTAssertEqual(rowOrder?.count, 7)
        XCTAssertEqual(rowOrder?[0], dupFirstRowID, "First source row stays in place")
        XCTAssertNotEqual(rowOrder?[1], dupSecondRowID, "A copy of row 1 sits right after it")
        XCTAssertEqual(rowOrder?[2], dupSecondRowID, "Untouched row shifts down by one copy")
        XCTAssertEqual(rowOrder?[3], dupMidRowID, "Second source row keeps its (shifted) position")
        XCTAssertNotEqual(rowOrder?[4], dupDeletedRowID, "A copy of the mid row sits right after it")
        XCTAssertEqual(rowOrder?[5], dupDeletedRowID, "Tail shifts down by the two copies")
    }

    // Multi-row with quantity > 1: each source row gets `quantity` copies and the event is bulkRowCreate.
    func testDuplicateMultipleRowsWithQuantityEmitsBulk() {
        var captured: [Change] = []
        let events = CaptureChangeHandler { changes, _ in captured.append(contentsOf: changes) }
        let documentEditor = DocumentEditor(document: duplicateTableDocument(), config: DocumentEditorConfig(events: events, validateSchema: false, display: DisplayConfig(enableRowDuplicates: true)))
        captured.removeAll()

        _ = documentEditor.duplicateRows(rowIDs: [dupFirstRowID, dupMidRowID], quantity: 2, fieldIdentifier: duplicateFieldIdentifier())

        // 5 + (2 rows * 2 copies) = 9
        XCTAssertEqual(documentEditor.field(fieldID: dupTableFieldID)?.rowOrder?.count, 9)
        let bulk = captured.filter { $0.target == "field.value.bulkRowCreate" }
        XCTAssertEqual(bulk.count, 1, "Bulk create emits a single grouped change")
        let rows = bulk.first?.change?["rows"] as? [[String: Any]]
        XCTAssertEqual(rows?.count, 4, "Two source rows × two copies = four grouped row entries")
    }

    // Two source rows at quantity 1 still means 2 target rows -> bulkRowCreate (count > 1), not rowCreate.
    func testDuplicateTwoRowsQuantityOneStillEmitsBulk() {
        var captured: [Change] = []
        let events = CaptureChangeHandler { changes, _ in captured.append(contentsOf: changes) }
        let documentEditor = DocumentEditor(document: duplicateTableDocument(), config: DocumentEditorConfig(events: events, validateSchema: false, display: DisplayConfig(enableRowDuplicates: true)))
        captured.removeAll()

        _ = documentEditor.duplicateRows(rowIDs: [dupFirstRowID, dupMidRowID], quantity: 1, fieldIdentifier: duplicateFieldIdentifier())

        let bulk = captured.filter { $0.target == "field.value.bulkRowCreate" }
        XCTAssertEqual(bulk.count, 1)
        XCTAssertEqual((bulk.first?.change?["rows"] as? [[String: Any]])?.count, 2)
        XCTAssertFalse(captured.contains { $0.target == "field.value.rowCreate" })
    }

    // Empty rowIDs is a no-op: nothing is added and no rowCreate/bulkRowCreate change is emitted.
    func testDuplicateEmptyRowIDsIsNoOp() {
        var captured: [Change] = []
        let events = CaptureChangeHandler { changes, _ in captured.append(contentsOf: changes) }
        let documentEditor = DocumentEditor(document: duplicateTableDocument(), config: DocumentEditorConfig(events: events, validateSchema: false, display: DisplayConfig(enableRowDuplicates: true)))
        captured.removeAll()

        _ = documentEditor.duplicateRows(rowIDs: [], fieldIdentifier: duplicateFieldIdentifier())

        XCTAssertEqual(documentEditor.field(fieldID: dupTableFieldID)?.rowOrder?.count, 5, "Row order is unchanged")
        XCTAssertTrue(captured.isEmpty, "No row-create change is emitted for an empty rowIDs list")
    }

    // The returned tuple carries one change per copy (keyed by insert index) and the full updated elements array.
    func testDuplicateRowsReturnValueShape() {
        let documentEditor = documentEditor(document: duplicateTableDocument())
        let elementsBefore = documentEditor.field(fieldID: dupTableFieldID)?.value?.valueElements?.count ?? 0

        let (changes, elements) = documentEditor.duplicateRows(rowIDs: [dupLastRowID], quantity: 3, fieldIdentifier: duplicateFieldIdentifier())

        XCTAssertEqual(changes.count, 3, "One entry per copy")
        XCTAssertEqual(changes.keys.sorted(), [5, 6, 7], "Keys are the consecutive insert indexes")
        XCTAssertEqual(elements.count, elementsBefore + 3, "Returned elements include the three clones")
    }

    // Move row up tests
    func testMoveRowUp() {
        let tableFieldID = "67612793c4e6a5e6a05e64a3"
        //RowIds
        _ = [
            "676127938056dcd158942bad",
            "67612793f70928da78973744",
            "67612793a6cd1f9d39c8433b",
            "67612793a6cd1f9d39c8433c",// deleted
            "67612793a6cd1f9d39c8433d"
        ]
        // 5 total rows , 1 deleted by default
                
        let document = JoyDoc()
            .setDocument()
            .setFile()
            .setMobileView()
            .setPageFieldInMobileView()
            .setPageField()
            .setRequiredTableField(hideColumn: false, isTableRequired: false, isColumnRequired: false, areCellsEmpty: false, isZeroRows: false, isColumnsZero: false, isRowOrderNil: false)
            .setTableFieldPosition(hideColumn: false)
        
        let documentEditor = documentEditor(document: document)
        let fieldIdentifier = FieldIdentifier(fieldID: tableFieldID, pageID: pageID, fileID: fileID)
        _ = documentEditor.moveRowUp(rowID: "67612793a6cd1f9d39c8433d", fieldIdentifier: fieldIdentifier)// Current index = 4
        let field = documentEditor.field(fieldID: tableFieldID)
        
        XCTAssertEqual(field?.rowOrder?.firstIndex(of: "67612793a6cd1f9d39c8433d"), 3)// Row up and index should be 3 now
    }
    
    // Set value to nil - set true to isZeroRows
    func testSetMoveUpRowValueToNil() {
        let tableFieldID = "67612793c4e6a5e6a05e64a3"
        //RowIds
        _ = [
            "676127938056dcd158942bad",
            "67612793f70928da78973744",
            "67612793a6cd1f9d39c8433b",
            "67612793a6cd1f9d39c8433c",// deleted
            "67612793a6cd1f9d39c8433d"
        ]
        // 5 total rows , 1 deleted by default
                
        let document = JoyDoc()
            .setDocument()
            .setFile()
            .setMobileView()
            .setPageFieldInMobileView()
            .setPageField()
            .setRequiredTableField(hideColumn: false, isTableRequired: false, isColumnRequired: false, areCellsEmpty: false, isZeroRows: true, isColumnsZero: false, isRowOrderNil: false)
            .setTableFieldPosition(hideColumn: false)
        
        let documentEditor = documentEditor(document: document)
        let fieldIdentifier = FieldIdentifier(fieldID: tableFieldID, pageID: pageID, fileID: fileID)
        _ = documentEditor.moveRowUp(rowID: "67612793a6cd1f9d39c8433d", fieldIdentifier: fieldIdentifier)// Current index = 4
        let field = documentEditor.field(fieldID: tableFieldID)
        
        XCTAssertEqual(field?.value?.valueElements?.count, nil)
        XCTAssertEqual(field?.rowOrder?.firstIndex(of: "67612793f70928da78973744"), 1)// Row not up
    }
    
    // Set Roworder to nil - set true to isRowOrderNil
    func testSetMoveUpRowRowOrderToNil() {
        let tableFieldID = "67612793c4e6a5e6a05e64a3"
        //RowIds
        _ = [
            "676127938056dcd158942bad",
            "67612793f70928da78973744",
            "67612793a6cd1f9d39c8433b",
            "67612793a6cd1f9d39c8433c",// deleted
            "67612793a6cd1f9d39c8433d"
        ]
        // 5 total rows , 1 deleted by default
                
        let document = JoyDoc()
            .setDocument()
            .setFile()
            .setMobileView()
            .setPageFieldInMobileView()
            .setPageField()
            .setRequiredTableField(hideColumn: false, isTableRequired: false, isColumnRequired: false, areCellsEmpty: false, isZeroRows: false, isColumnsZero: false, isRowOrderNil: true)
            .setTableFieldPosition(hideColumn: false)
        
        let documentEditor = documentEditor(document: document)
        let fieldIdentifier = FieldIdentifier(fieldID: tableFieldID, pageID: pageID, fileID: fileID)
        _ = documentEditor.moveRowUp(rowID: "67612793a6cd1f9d39c8433d", fieldIdentifier: fieldIdentifier)// Current index = 4
        let field = documentEditor.field(fieldID: tableFieldID)
        
        XCTAssertEqual(field?.rowOrder?.count, nil)
    }
    
    // Move up First row - result not move
    func testMoveUpFirstRow() {
        let tableFieldID = "67612793c4e6a5e6a05e64a3"
        //RowIds
        _ = [
            "676127938056dcd158942bad",
            "67612793f70928da78973744",
            "67612793a6cd1f9d39c8433b",
            "67612793a6cd1f9d39c8433c",// deleted
            "67612793a6cd1f9d39c8433d"
        ]
        // 5 total rows , 1 deleted by default
                
        let document = JoyDoc()
            .setDocument()
            .setFile()
            .setMobileView()
            .setPageFieldInMobileView()
            .setPageField()
            .setRequiredTableField(hideColumn: false, isTableRequired: false, isColumnRequired: false, areCellsEmpty: false, isZeroRows: false, isColumnsZero: false, isRowOrderNil: false)
            .setTableFieldPosition(hideColumn: false)
        
        let documentEditor = documentEditor(document: document)
        let fieldIdentifier = FieldIdentifier(fieldID: tableFieldID, pageID: pageID, fileID: fileID)
        _ = documentEditor.moveRowUp(rowID: "676127938056dcd158942bad", fieldIdentifier: fieldIdentifier)// Current index = 0
        let field = documentEditor.field(fieldID: tableFieldID)
        
        XCTAssertEqual(field?.rowOrder?.firstIndex(of: "676127938056dcd158942bad"), 0)// Row not up
    }
    
    // Move row down tests
    func testMoveRowDown() {
        let tableFieldID = "67612793c4e6a5e6a05e64a3"
        //RowIds
        _ = [
            "676127938056dcd158942bad",
            "67612793f70928da78973744",
            "67612793a6cd1f9d39c8433b",
            "67612793a6cd1f9d39c8433c",// deleted
            "67612793a6cd1f9d39c8433d"
        ]
        // 5 total rows , 1 deleted by default
                
        let document = JoyDoc()
            .setDocument()
            .setFile()
            .setMobileView()
            .setPageFieldInMobileView()
            .setPageField()
            .setRequiredTableField(hideColumn: false, isTableRequired: false, isColumnRequired: false, areCellsEmpty: false, isZeroRows: false, isColumnsZero: false, isRowOrderNil: false)
            .setTableFieldPosition(hideColumn: false)
        
        let documentEditor = documentEditor(document: document)
        let fieldIdentifier = FieldIdentifier(fieldID: tableFieldID, pageID: pageID, fileID: fileID)
        _ = documentEditor.moveRowDown(rowID: "676127938056dcd158942bad", fieldIdentifier: fieldIdentifier)// Current index = 0
        let field = documentEditor.field(fieldID: tableFieldID)
        
        XCTAssertEqual(field?.rowOrder?.firstIndex(of: "676127938056dcd158942bad"), 1)// Row Down and index should be 1 now
    }
    
    // Move Down last row - result not move
    func testMoveDownLastRow() {
        let tableFieldID = "67612793c4e6a5e6a05e64a3"
        //RowIds
        _ = [
            "676127938056dcd158942bad",
            "67612793f70928da78973744",
            "67612793a6cd1f9d39c8433b",
            "67612793a6cd1f9d39c8433c",// deleted
            "67612793a6cd1f9d39c8433d"
        ]
        // 5 total rows , 1 deleted by default
                
        let document = JoyDoc()
            .setDocument()
            .setFile()
            .setMobileView()
            .setPageFieldInMobileView()
            .setPageField()
            .setRequiredTableField(hideColumn: false, isTableRequired: false, isColumnRequired: false, areCellsEmpty: false, isZeroRows: false, isColumnsZero: false, isRowOrderNil: false)
            .setTableFieldPosition(hideColumn: false)
        
        let documentEditor = documentEditor(document: document)
        let fieldIdentifier = FieldIdentifier(fieldID: tableFieldID, pageID: pageID, fileID: fileID)
        _ = documentEditor.moveRowDown(rowID: "67612793a6cd1f9d39c8433d", fieldIdentifier: fieldIdentifier)// Current index = 4
        let field = documentEditor.field(fieldID: tableFieldID)
        
        XCTAssertEqual(field?.rowOrder?.firstIndex(of: "67612793a6cd1f9d39c8433d"), 4)// Row not up
    }
    
    // Set value to nil - set true to isZeroRows
    func testSetMoveDownRowValueToNil() {
        let tableFieldID = "67612793c4e6a5e6a05e64a3"
        //RowIds
        _ = [
            "676127938056dcd158942bad",
            "67612793f70928da78973744",
            "67612793a6cd1f9d39c8433b",
            "67612793a6cd1f9d39c8433c",// deleted
            "67612793a6cd1f9d39c8433d"
        ]
        // 5 total rows , 1 deleted by default
                
        let document = JoyDoc()
            .setDocument()
            .setFile()
            .setMobileView()
            .setPageFieldInMobileView()
            .setPageField()
            .setRequiredTableField(hideColumn: false, isTableRequired: false, isColumnRequired: false, areCellsEmpty: false, isZeroRows: true, isColumnsZero: false, isRowOrderNil: false)
            .setTableFieldPosition(hideColumn: false)
        
        let documentEditor = documentEditor(document: document)
        let fieldIdentifier = FieldIdentifier(fieldID: tableFieldID, pageID: pageID, fileID: fileID)
        _ = documentEditor.moveRowDown(rowID: "67612793a6cd1f9d39c8433d", fieldIdentifier: fieldIdentifier)// Current index = 4
        let field = documentEditor.field(fieldID: tableFieldID)
        
        XCTAssertEqual(field?.value?.valueElements?.count, nil)
        XCTAssertEqual(field?.rowOrder?.firstIndex(of: "67612793f70928da78973744"), 1)// Row not up
        XCTAssertEqual(field?.rowOrder?.firstIndex(of: "67612793a6cd1f9d39c8433c"), 3)
    }
    
    // Set Roworder to nil - set true to isRowOrderNil
    func testSetMoveDwonRowRowOrderToNil() {
        let tableFieldID = "67612793c4e6a5e6a05e64a3"
        //RowIds
        _ = [
            "676127938056dcd158942bad",
            "67612793f70928da78973744",
            "67612793a6cd1f9d39c8433b",
            "67612793a6cd1f9d39c8433c",// deleted
            "67612793a6cd1f9d39c8433d"
        ]
        // 5 total rows , 1 deleted by default
                
        let document = JoyDoc()
            .setDocument()
            .setFile()
            .setMobileView()
            .setPageFieldInMobileView()
            .setPageField()
            .setRequiredTableField(hideColumn: false, isTableRequired: false, isColumnRequired: false, areCellsEmpty: false, isZeroRows: false, isColumnsZero: false, isRowOrderNil: true)
            .setTableFieldPosition(hideColumn: false)
        
        let documentEditor = documentEditor(document: document)
        let fieldIdentifier = FieldIdentifier(fieldID: tableFieldID, pageID: pageID, fileID: fileID)
        _ = documentEditor.moveRowDown(rowID: "67612793a6cd1f9d39c8433d", fieldIdentifier: fieldIdentifier)// Current index = 4
        let field = documentEditor.field(fieldID: tableFieldID)
        
        XCTAssertEqual(field?.rowOrder?.count, nil)
    }
    
    //Insert Below tests
    func testInsertBelow() {
        let tableFieldID = "67612793c4e6a5e6a05e64a3"
        //RowIds
        _ = [
            "676127938056dcd158942bad",
            "67612793f70928da78973744",
            "67612793a6cd1f9d39c8433b",
            "67612793a6cd1f9d39c8433c",// deleted
            "67612793a6cd1f9d39c8433d"
        ]
        // 5 total rows , 1 deleted by default
        
        //Table columns Ids
        _ = [
            "676127938fb7c5fd4321a2f4",
            "67612793b5f860ae8d6a4ae6",
            "67612793c76286eb2763c366"
        ]
                
        let document = JoyDoc()
            .setDocument()
            .setFile()
            .setMobileView()
            .setPageFieldInMobileView()
            .setPageField()
            .setRequiredTableField(hideColumn: false, isTableRequired: false, isColumnRequired: false, areCellsEmpty: false, isZeroRows: false, isColumnsZero: false, isRowOrderNil: false)
            .setTableFieldPosition(hideColumn: false)
        
        let documentEditor = documentEditor(document: document)
        let fieldIdentifier = FieldIdentifier(fieldID: tableFieldID, pageID: pageID, fileID: fileID)
        let cellValues: [String: ValueUnion] = ["676127938fb7c5fd4321a2f4": .string("Hello")]
        
        let insertedRow = documentEditor.insertBelow(selectedRowID: "676127938056dcd158942bad", cellValues: cellValues, fieldIdentifier: fieldIdentifier)
        
        let field = documentEditor.field(fieldID: tableFieldID)
        
        //check row order
        XCTAssertEqual(field?.rowOrder?.count, 6) // Total rows count should 6 now
        
        //check row index
        XCTAssertEqual(field?.rowOrder?.firstIndex(of: (insertedRow?.0.id)!), 1)
        
        //check Cell value
        let targetRow = field?.valueToValueElements?.first(where: { valueElement in
            valueElement.id == (insertedRow?.0.id)!
        })
        let targetCellValue = targetRow?.cells?["676127938fb7c5fd4321a2f4"]?.text
        
        XCTAssertEqual(targetCellValue, "Hello")
    }
    
    // Set value to nil - set true to isZeroRows
    func testInsertBelowValueToNil() {
        let tableFieldID = "67612793c4e6a5e6a05e64a3"
        //RowIds
        _ = [
            "676127938056dcd158942bad",
            "67612793f70928da78973744",
            "67612793a6cd1f9d39c8433b",
            "67612793a6cd1f9d39c8433c",// deleted
            "67612793a6cd1f9d39c8433d"
        ]
        // 5 total rows , 1 deleted by default
        
        //Table columns Ids
        _ = [
            "676127938fb7c5fd4321a2f4",
            "67612793b5f860ae8d6a4ae6",
            "67612793c76286eb2763c366"
        ]
                
        let document = JoyDoc()
            .setDocument()
            .setFile()
            .setMobileView()
            .setPageFieldInMobileView()
            .setPageField()
            .setRequiredTableField(hideColumn: false, isTableRequired: false, isColumnRequired: false, areCellsEmpty: false, isZeroRows: true, isColumnsZero: false, isRowOrderNil: false)
            .setTableFieldPosition(hideColumn: false)
        
        let documentEditor = documentEditor(document: document)
        let fieldIdentifier = FieldIdentifier(fieldID: tableFieldID, pageID: pageID, fileID: fileID)
        let cellValues: [String: ValueUnion] = ["676127938fb7c5fd4321a2f4": .string("Hello")]
        
        _ = documentEditor.insertBelow(selectedRowID: "676127938056dcd158942bad", cellValues: cellValues, fieldIdentifier: fieldIdentifier)
        
        let field = documentEditor.field(fieldID: tableFieldID)
        
        //check row order
        XCTAssertEqual(field?.rowOrder?.count, 5) // Same row count
        
        // Check value is nil
        XCTAssertEqual(field?.value?.valueElements?.count, nil)
    }
    
    // Set Roworder to nil - set true to isRowOrderNil
    func testInsertBelowRowOrderToNil() {
        let tableFieldID = "67612793c4e6a5e6a05e64a3"
        //RowIds
        _ = [
            "676127938056dcd158942bad",
            "67612793f70928da78973744",
            "67612793a6cd1f9d39c8433b",
            "67612793a6cd1f9d39c8433c",// deleted
            "67612793a6cd1f9d39c8433d"
        ]
        // 5 total rows , 1 deleted by default
        
        //Table columns Ids
        _ = [
            "676127938fb7c5fd4321a2f4",
            "67612793b5f860ae8d6a4ae6",
            "67612793c76286eb2763c366"
        ]
                
        let document = JoyDoc()
            .setDocument()
            .setFile()
            .setMobileView()
            .setPageFieldInMobileView()
            .setPageField()
            .setRequiredTableField(hideColumn: false, isTableRequired: false, isColumnRequired: false, areCellsEmpty: false, isZeroRows: false, isColumnsZero: false, isRowOrderNil: true)
            .setTableFieldPosition(hideColumn: false)
        
        let documentEditor = documentEditor(document: document)
        let fieldIdentifier = FieldIdentifier(fieldID: tableFieldID, pageID: pageID, fileID: fileID)
        let cellValues: [String: ValueUnion] = ["676127938fb7c5fd4321a2f4": .string("Hello")]
        
        _ = documentEditor.insertBelow(selectedRowID: "676127938056dcd158942bad", cellValues: cellValues, fieldIdentifier: fieldIdentifier)
        
        let field = documentEditor.field(fieldID: tableFieldID)
        
        //check row order
        XCTAssertEqual(field?.rowOrder?.count, nil)
    }
    
    //InsertRow WithFilter tests
    func testInsertRowWitFilter() {
        let tableFieldID = "67612793c4e6a5e6a05e64a3"
        //RowIds
        _ = [
            "676127938056dcd158942bad",
            "67612793f70928da78973744",
            "67612793a6cd1f9d39c8433b",
            "67612793a6cd1f9d39c8433c",// deleted
            "67612793a6cd1f9d39c8433d"
        ]
        // 5 total rows , 1 deleted by default
        
        //Table columns Ids
        _ = [
            "676127938fb7c5fd4321a2f4",
            "67612793b5f860ae8d6a4ae6",
            "67612793c76286eb2763c366"
        ]
                
        let document = JoyDoc()
            .setDocument()
            .setFile()
            .setMobileView()
            .setPageFieldInMobileView()
            .setPageField()
            .setRequiredTableField(hideColumn: false, isTableRequired: false, isColumnRequired: false, areCellsEmpty: false, isZeroRows: false, isColumnsZero: false, isRowOrderNil: false)
            .setTableFieldPosition(hideColumn: false)
        
        let documentEditor = documentEditor(document: document)
        let fieldIdentifier = FieldIdentifier(fieldID: tableFieldID, pageID: pageID, fileID: fileID)
        let cellValues: [String: ValueUnion] = ["676127938fb7c5fd4321a2f4": .string("Hello")]
        let newRowId = "67612793a6cd1f9d39c8434er"
        let result = documentEditor.insertRowWithFilter(id: newRowId, cellValues: cellValues, fieldIdentifier: fieldIdentifier)
        let insertedRow = result.1
        let field = documentEditor.field(fieldID: tableFieldID)
        
        //check row order
        XCTAssertEqual(field?.rowOrder?.count, 6) // Total rows count should 6 now
        
        //check row index
        XCTAssertEqual(field?.rowOrder?.firstIndex(of: (insertedRow.id)!), 5)
        
        //check Cell value
        let targetRow = field?.valueToValueElements?.first(where: { valueElement in
            valueElement.id == (insertedRow.id)!
        })
        let targetCellValue = targetRow?.cells?["676127938fb7c5fd4321a2f4"]?.text
        
        XCTAssertEqual(targetCellValue, "Hello")
                                                           
    }
    
    //InsertRow WithFilter tests
//    func testInsertRowWitFilterValueIsNil() {
//        let tableFieldID = "67612793c4e6a5e6a05e64a3"
//        //RowIds
//        _ = [
//            "676127938056dcd158942bad",
//            "67612793f70928da78973744",
//            "67612793a6cd1f9d39c8433b",
//            "67612793a6cd1f9d39c8433c",// deleted
//            "67612793a6cd1f9d39c8433d"
//        ]
//        // 5 total rows , 1 deleted by default
//        
//        //Table columns Ids
//        _ = [
//            "676127938fb7c5fd4321a2f4",
//            "67612793b5f860ae8d6a4ae6",
//            "67612793c76286eb2763c366"
//        ]
//                
//        let document = JoyDoc()
//            .setDocument()
//            .setFile()
//            .setMobileView()
//            .setPageFieldInMobileView()
//            .setPageField()
//            .setRequiredTableField(hideColumn: false, isTableRequired: false, isColumnRequired: false, areCellsEmpty: false, isZeroRows: true, isColumnsZero: false, isRowOrderNil: false)
//            .setTableFieldPosition(hideColumn: false)
//        
//        let documentEditor = documentEditor(document: document)
//        let fieldIdentifier = FieldIdentifier(fieldID: tableFieldID, pageID: pageID, fileID: fileID)
//        let cellValues: [String: ValueUnion] = ["676127938fb7c5fd4321a2f4": .string("Hello")]
//        let newRowId = "67612793a6cd1f9d39c8434er"
//        let insertedRow = documentEditor.insertRowWithFilter(id: newRowId, cellValues: cellValues, fieldIdentifier: fieldIdentifier)
//        
//        let field = documentEditor.field(fieldID: tableFieldID)
//        
//        //check row order
//        XCTAssertEqual(field?.rowOrder?.count, 5) // Total rows count should 6 now
//        
//        // Check value is nil
//        XCTAssertEqual(field?.value?.valueElements?.count, nil)
//    }
    
    //Bulk edit tests
    func testBulkEdit() {
        let tableFieldID = "67612793c4e6a5e6a05e64a3"
        //RowIds
        let rowIds = [
            "676127938056dcd158942bad",
            "67612793f70928da78973744",
            "67612793a6cd1f9d39c8433b",
            "67612793a6cd1f9d39c8433c",// deleted
            "67612793a6cd1f9d39c8433d"
        ]
        // 5 total rows , 1 deleted by default
        
        //Table columns Ids
        let columnIds = [
            "676127938fb7c5fd4321a2f4",
            "67612793b5f860ae8d6a4ae6",
            "67612793c76286eb2763c366"
        ]
                
        let document = JoyDoc()
            .setDocument()
            .setFile()
            .setMobileView()
            .setPageFieldInMobileView()
            .setPageField()
            .setRequiredTableField(hideColumn: false, isTableRequired: false, isColumnRequired: false, areCellsEmpty: false, isZeroRows: false, isColumnsZero: false, isRowOrderNil: false)
            .setTableFieldPosition(hideColumn: false)
        
        let documentEditor = documentEditor(document: document)
        let fieldIdentifier = FieldIdentifier(fieldID: tableFieldID, pageID: pageID, fileID: fileID)
        
        let changes: [String: ValueUnion] = [
            "676127938fb7c5fd4321a2f4": ValueUnion.string("Hello sir"),
            "67612793b5f860ae8d6a4ae6": ValueUnion.string("67612793a4c7301ba4da1d69"),
            "67612793c76286eb2763c366": ValueUnion.double(1712385780000)
        ]
        var newChanges: [String: [String: ValueUnion]] = [:]
        for rowId in rowIds {
            newChanges[rowId] = changes
        }
        let field2 = documentEditor.field(fieldID: tableFieldID)
        
        documentEditor.bulkEdit(changes: newChanges, selectedRows: rowIds, fieldIdentifier: fieldIdentifier, fieldData: field2?.valueToValueElements ?? [])
        
        let field = documentEditor.field(fieldID: tableFieldID)
        
        for row in field?.valueToValueElements ?? [] {
            XCTAssertEqual(row.cells?[columnIds[0]], .string("Hello sir"))
            XCTAssertEqual(row.cells?[columnIds[1]], .string("67612793a4c7301ba4da1d69"))
            XCTAssertEqual(row.cells?[columnIds[2]], .double(1712385780000))
        }
    }
    
    // Set value to nil - set isZeroRows true
    func testBulkEditValueToNil() {
        let tableFieldID = "67612793c4e6a5e6a05e64a3"
        //RowIds
        let rowIds = [
            "676127938056dcd158942bad",
            "67612793f70928da78973744",
            "67612793a6cd1f9d39c8433b",
            "67612793a6cd1f9d39c8433c",// deleted
            "67612793a6cd1f9d39c8433d"
        ]
        // 5 total rows , 1 deleted by default

//        //Table columns Ids
//        let columnIds = [
//            "676127938fb7c5fd4321a2f4",
//            "67612793b5f860ae8d6a4ae6",
//            "67612793c76286eb2763c366"
//        ]

        let document = JoyDoc()
            .setDocument()
            .setFile()
            .setMobileView()
            .setPageFieldInMobileView()
            .setPageField()
            .setRequiredTableField(hideColumn: false, isTableRequired: false, isColumnRequired: false, areCellsEmpty: false, isZeroRows: true, isColumnsZero: false, isRowOrderNil: false)
            .setTableFieldPosition(hideColumn: false)
        
        let documentEditor = documentEditor(document: document)
        let fieldIdentifier = FieldIdentifier(fieldID: tableFieldID, pageID: pageID, fileID: fileID)
        
        let changes: [String: ValueUnion] = [
            "676127938fb7c5fd4321a2f4": ValueUnion.string("Hello sir"),
            "67612793b5f860ae8d6a4ae6": ValueUnion.string("67612793a4c7301ba4da1d69"),
            "67612793c76286eb2763c366": ValueUnion.double(1712385780000)
        ]
        var newChanges: [String: [String: ValueUnion]] = [:]
        for rowId in rowIds {
            newChanges[rowId] = changes
        }
        let field2 = documentEditor.field(fieldID: tableFieldID)
        
        documentEditor.bulkEdit(changes: newChanges, selectedRows: rowIds, fieldIdentifier: fieldIdentifier, fieldData: field2?.valueToValueElements ?? [])
        
        let field = documentEditor.field(fieldID: tableFieldID)
        
        // Check value is nil
        XCTAssertEqual(field?.value?.valueElements?.count, nil)
    }
    
    // Pass different row id - when row id not match for bulk edit
    func testBulkEditPassDifferentRowId() {
        let tableFieldID = "67612793c4e6a5e6a05e64a3"
//        //RowIds
//        let rowIds = [
//            "676127938056dcd158942bad",
//            "67612793f70928da78973744",
//            "67612793a6cd1f9d39c8433b",
//            "67612793a6cd1f9d39c8433c",// deleted
//            "67612793a6cd1f9d39c8433d"
//        ]
//        // 5 total rows , 1 deleted by default
//
//        //Table columns Ids
//        let columnIds = [
//            "676127938fb7c5fd4321a2f4",
//            "67612793b5f860ae8d6a4ae6",
//            "67612793c76286eb2763c366"
//        ]

        let document = JoyDoc()
            .setDocument()
            .setFile()
            .setMobileView()
            .setPageFieldInMobileView()
            .setPageField()
            .setRequiredTableField(hideColumn: false, isTableRequired: false, isColumnRequired: false, areCellsEmpty: false, isZeroRows: false, isColumnsZero: false, isRowOrderNil: false)
            .setTableFieldPosition(hideColumn: false)
        
        let documentEditor = documentEditor(document: document)
        let fieldIdentifier = FieldIdentifier(fieldID: tableFieldID, pageID: pageID, fileID: fileID)
        
        let changes: [String: ValueUnion] = [
            "676127938fb7c5fd4321a2f4": ValueUnion.string("Hello sir"),
            "67612793b5f860ae8d6a4ae6": ValueUnion.string("67612793a4c7301ba4da1d69"),
            "67612793c76286eb2763c366": ValueUnion.double(1712385780000)
        ]
        // Pass different row id - when row id not match for bulk edit
        let field2 = documentEditor.field(fieldID: tableFieldID)
        documentEditor.bulkEdit(changes: ["rowIds" : changes], selectedRows: ["rowIds"], fieldIdentifier: fieldIdentifier, fieldData: field2?.valueToValueElements ?? [])
        
        let field = documentEditor.field(fieldID: tableFieldID)
        
        let row = field?.valueToValueElements
        XCTAssertEqual(row?[0].cells?["676127938fb7c5fd4321a2f4"]?.text, "Value for Row 1, Column 1")
        XCTAssertEqual(row?[0].cells?["67612793b5f860ae8d6a4ae6"]?.text, "67612793a4c7301ba4da1d69")
        XCTAssertEqual(row?[0].cells?["67612793c76286eb2763c366"]?.number, 1712385780000)
    }

    // MARK: - makeBulkChange Builders

    private func bulkRowUpdateChange(
        rowId: String,
        cells: [String: Any],
        parentPath: String? = nil,
        schemaId: String? = nil
    ) -> Change {
        var change: [String: Any] = [
            "rowId": rowId,
            "row": ["_id": rowId, "cells": cells]
        ]
        if let parentPath { change["parentPath"] = parentPath }
        if let schemaId { change["schemaId"] = schemaId }
        return Change(dictionary: [
            "v": 1, "sdk": "swift", "target": "field.value.rowUpdate", "_id": "doc1",
            "identifier": "doc_ident", "fileId": "file1", "pageId": "page1",
            "fieldId": "field1", "fieldIdentifier": "field_ident", "fieldPositionId": "pos1",
            "change": change, "createdOn": 1.0
        ])
    }

    private func bulkRowDeleteChange(
        rowId: String,
        cells: [String: Any],
        parentPath: String? = nil,
        schemaId: String? = nil
    ) -> Change {
        var change: [String: Any] = [
            "rowId": rowId,
            "row": ["_id": rowId, "cells": cells]
        ]
        if let parentPath { change["parentPath"] = parentPath }
        if let schemaId { change["schemaId"] = schemaId }
        return Change(dictionary: [
            "v": 1, "sdk": "swift", "target": "field.value.rowDelete", "_id": "doc1",
            "identifier": "doc_ident", "fileId": "file1", "pageId": "page1",
            "fieldId": "field1", "fieldIdentifier": "field_ident", "fieldPositionId": "pos1",
            "change": change, "createdOn": 1.0
        ])
    }

    private func bulkChange(target: String) -> Change {
        Change(dictionary: [
            "v": 1, "sdk": "swift", "target": target, "_id": "doc1",
            "fileId": "file1", "pageId": "page1", "fieldId": "field1",
            "change": ["rowId": "r1", "row": ["_id": "r1", "cells": [:] as [String: Any]]],
            "createdOn": 1.0
        ])
    }

    // MARK: - makeBulkChange: Returns nil

    func testMakeBulkChange_EmptyArrayReturnsNil() {
        XCTAssertNil(DocumentEditor.makeBulkChange(from: []))
    }

    func testMakeBulkChange_SingleRowUpdateReturnsOriginalEvent() {
        let result = DocumentEditor.makeBulkChange(from: [bulkRowUpdateChange(rowId: "r1", cells: ["c1": "a"])])
        XCTAssertEqual(result?.target, "field.value.rowUpdate") // unchanged, not a bulk event
        XCTAssertEqual(result?.v, 1)
    }

    func testMakeBulkChange_SingleRowDeleteReturnsOriginalEvent() {
        let result = DocumentEditor.makeBulkChange(from: [bulkRowDeleteChange(rowId: "r1", cells: ["c1": "a"])])
        XCTAssertEqual(result?.target, "field.value.rowDelete") // unchanged, not a bulk event
        XCTAssertEqual(result?.v, 1)
    }

    func testMakeBulkChange_MultiRowCreateReturnsNil() {
        let changes = [bulkChange(target: "field.value.rowCreate"), bulkChange(target: "field.value.rowCreate")]
        XCTAssertNil(DocumentEditor.makeBulkChange(from: changes))
    }

    func testMakeBulkChange_MultiRowMoveReturnsNil() {
        let changes = [bulkChange(target: "field.value.rowMove"), bulkChange(target: "field.value.rowMove")]
        XCTAssertNil(DocumentEditor.makeBulkChange(from: changes))
    }

    func testMakeBulkChange_NilTargetReturnsNil() {
        let c = Change(dictionary: ["v": 1, "sdk": "swift", "change": [:] as [String: Any]])
        XCTAssertNil(DocumentEditor.makeBulkChange(from: [c, c]))
    }

    // MARK: - makeBulkChange: Bulk update

    func testMakeBulkChange_UpdateEnvelope() {
        let changes = [
            bulkRowUpdateChange(rowId: "r1", cells: ["c1": "a"]),
            bulkRowUpdateChange(rowId: "r2", cells: ["c1": "a"])
        ]
        let bulk = DocumentEditor.makeBulkChange(from: changes)
        XCTAssertNotNil(bulk)
        XCTAssertEqual(bulk?.target, "field.value.bulkRowUpdate")
        XCTAssertEqual(bulk?.v, 2)
        XCTAssertEqual(bulk?.sdk, "swift")
        XCTAssertEqual(bulk?.id, "doc1")
        XCTAssertEqual(bulk?.identifier, "doc_ident")
        XCTAssertEqual(bulk?.fileId, "file1")
        XCTAssertEqual(bulk?.pageId, "page1")
        XCTAssertEqual(bulk?.fieldId, "field1")
        XCTAssertEqual(bulk?.fieldIdentifier, "field_ident")
        XCTAssertEqual(bulk?.fieldPositionId, "pos1")
        XCTAssertNotNil(bulk?.createdOn)
    }

    func testMakeBulkChange_UpdateRowsAreOrderedStrings() {
        let changes = [
            bulkRowUpdateChange(rowId: "r1", cells: ["c1": "a"]),
            bulkRowUpdateChange(rowId: "r2", cells: ["c1": "a"]),
            bulkRowUpdateChange(rowId: "r3", cells: ["c1": "a"])
        ]
        let rows = DocumentEditor.makeBulkChange(from: changes)?.change?["rows"] as? [String]
        XCTAssertEqual(rows, ["r1", "r2", "r3"])
    }

    func testMakeBulkChange_UpdateColumnsReflectUniformCells() {
        let changes = [
            bulkRowUpdateChange(rowId: "r1", cells: ["c1": "a", "c2": "x"]),
            bulkRowUpdateChange(rowId: "r2", cells: ["c1": "a", "c2": "x"])
        ]
        let columns = DocumentEditor.makeBulkChange(from: changes)?.change?["columns"] as? [[String: Any]] ?? []
        XCTAssertEqual(columns.count, 2)
        func value(_ id: String) -> Any? { columns.first { $0["id"] as? String == id }?["value"] }
        XCTAssertEqual(value("c1") as? String, "a")
        XCTAssertEqual(value("c2") as? String, "x")
    }

    func testMakeBulkChange_UpdateColumnValueTypeFidelity() {
        let changes = [
            bulkRowUpdateChange(rowId: "r1", cells: ["str": "s", "num": 42, "bool": true]),
            bulkRowUpdateChange(rowId: "r2", cells: ["str": "s", "num": 42, "bool": true])
        ]
        let columns = DocumentEditor.makeBulkChange(from: changes)?.change?["columns"] as? [[String: Any]] ?? []
        func value(_ id: String) -> Any? { columns.first { $0["id"] as? String == id }?["value"] }
        XCTAssertEqual(value("str") as? String, "s")
        XCTAssertEqual(value("num") as? Int, 42)
        XCTAssertEqual(value("bool") as? Bool, true)
    }

    func testMakeBulkChange_UpdateNoParentPathOrSchemaId() {
        let changes = [
            bulkRowUpdateChange(rowId: "r1", cells: ["c1": "a"]),
            bulkRowUpdateChange(rowId: "r2", cells: ["c1": "a"])
        ]
        let bulk = DocumentEditor.makeBulkChange(from: changes)
        XCTAssertNil(bulk?.change?["parentPath"])
        XCTAssertNil(bulk?.change?["schemaId"])
    }

    func testMakeBulkChange_UpdateEmptyCellsGivesEmptyColumns() {
        let changes = [
            bulkRowUpdateChange(rowId: "r1", cells: [:]),
            bulkRowUpdateChange(rowId: "r2", cells: [:])
        ]
        let columns = DocumentEditor.makeBulkChange(from: changes)?.change?["columns"] as? [[String: Any]]
        XCTAssertEqual(columns?.count, 0)
    }

    // MARK: - makeBulkChange: Bulk delete

    func testMakeBulkChange_DeleteTargetAndRowsAreObjects() {
        let changes = [
            bulkRowDeleteChange(rowId: "r1", cells: ["c1": "a"]),
            bulkRowDeleteChange(rowId: "r2", cells: ["c1": "b"])
        ]
        let bulk = DocumentEditor.makeBulkChange(from: changes)
        XCTAssertEqual(bulk?.target, "field.value.bulkRowDelete")
        let rows = bulk?.change?["rows"] as? [[String: Any]]
        XCTAssertEqual(rows?.count, 2)
        XCTAssertEqual(rows?[0]["_id"] as? String, "r1")
        XCTAssertEqual(rows?[1]["_id"] as? String, "r2")
        XCTAssertNotNil(rows?[0]["cells"])
    }

    func testMakeBulkChange_DeleteHasNoColumns() {
        let changes = [
            bulkRowDeleteChange(rowId: "r1", cells: ["c1": "a"]),
            bulkRowDeleteChange(rowId: "r2", cells: ["c1": "b"])
        ]
        XCTAssertNil(DocumentEditor.makeBulkChange(from: changes)?.change?["columns"])
    }

    func testMakeBulkChange_DeleteWithMissingRowIdReturnsNil() {
        func deleteChange(row: [String: Any]) -> Change {
            Change(dictionary: [
                "v": 1, "sdk": "swift", "target": "field.value.rowDelete", "_id": "doc1",
                "identifier": "doc_ident", "fileId": "file1", "pageId": "page1",
                "fieldId": "field1", "fieldIdentifier": "field_ident", "fieldPositionId": "pos1",
                "change": ["rowId": "r1", "row": row], "createdOn": 1.0
            ])
        }
        let changes = [
            bulkRowDeleteChange(rowId: "r1", cells: ["c1": "a"]),
            deleteChange(row: ["cells": ["c1": "b"]]) // no _id
        ]
        XCTAssertNil(DocumentEditor.makeBulkChange(from: changes))
    }

    func testMakeBulkChange_DeleteWithEmptyRowIdReturnsNil() {
        func deleteChange(row: [String: Any]) -> Change {
            Change(dictionary: [
                "v": 1, "sdk": "swift", "target": "field.value.rowDelete", "_id": "doc1",
                "identifier": "doc_ident", "fileId": "file1", "pageId": "page1",
                "fieldId": "field1", "fieldIdentifier": "field_ident", "fieldPositionId": "pos1",
                "change": ["rowId": "r1", "row": row], "createdOn": 1.0
            ])
        }
        let changes = [
            bulkRowDeleteChange(rowId: "r1", cells: ["c1": "a"]),
            deleteChange(row: ["_id": "", "cells": ["c1": "b"]])
        ]
        XCTAssertNil(DocumentEditor.makeBulkChange(from: changes))
    }

    // MARK: - makeBulkChange: Nested collection

    func testMakeBulkChange_NestedUpdateCarriesParentPathAndSchemaId() {
        let changes = [
            bulkRowUpdateChange(rowId: "r1", cells: ["c1": "a"], parentPath: "p.0", schemaId: "sch1"),
            bulkRowUpdateChange(rowId: "r2", cells: ["c1": "a"], parentPath: "p.0", schemaId: "sch1")
        ]
        let bulk = DocumentEditor.makeBulkChange(from: changes)
        XCTAssertEqual(bulk?.target, "field.value.bulkRowUpdate")
        XCTAssertEqual(bulk?.change?["parentPath"] as? String, "p.0")
        XCTAssertEqual(bulk?.change?["schemaId"] as? String, "sch1")
        XCTAssertEqual(bulk?.change?["rows"] as? [String], ["r1", "r2"])
        XCTAssertNotNil(bulk?.change?["columns"])
    }

    func testMakeBulkChange_NestedDeleteCarriesParentPathAndSchemaId() {
        let changes = [
            bulkRowDeleteChange(rowId: "r1", cells: ["c1": "a"], parentPath: "p.0", schemaId: "sch1"),
            bulkRowDeleteChange(rowId: "r2", cells: ["c1": "b"], parentPath: "p.0", schemaId: "sch1")
        ]
        let bulk = DocumentEditor.makeBulkChange(from: changes)
        XCTAssertEqual(bulk?.target, "field.value.bulkRowDelete")
        XCTAssertEqual(bulk?.change?["parentPath"] as? String, "p.0")
        XCTAssertEqual(bulk?.change?["schemaId"] as? String, "sch1")
        XCTAssertNil(bulk?.change?["columns"])
    }

    func testMakeBulkChange_MismatchedParentPathReturnsNil() {
        let changes = [
            bulkRowUpdateChange(rowId: "r1", cells: ["c1": "a"], parentPath: "p.0", schemaId: "sch1"),
            bulkRowUpdateChange(rowId: "r2", cells: ["c1": "b"])
        ]
        XCTAssertNil(DocumentEditor.makeBulkChange(from: changes))
    }

    // MARK: - makeBulkChange: Edge cases

    func testMakeBulkChange_MixedTargetsReturnsNil() {
        let changes = [
            bulkRowUpdateChange(rowId: "r1", cells: ["c1": "a"]),
            bulkRowDeleteChange(rowId: "r2", cells: ["c1": "b"])
        ]
        XCTAssertNil(DocumentEditor.makeBulkChange(from: changes))
    }

    func testMakeBulkChange_MixedFieldIdReturnsNil() {
        let c1 = bulkRowUpdateChange(rowId: "r1", cells: ["c1": "a"])
        var dict = bulkRowUpdateChange(rowId: "r2", cells: ["c1": "b"]).dictionary
        dict["fieldId"] = "field2"
        let changes = [c1, Change(dictionary: dict)]
        XCTAssertNil(DocumentEditor.makeBulkChange(from: changes))
    }

    func testMakeBulkChange_UpdateDivergentCellsReturnsNil() {
        // The flat {rows, columns} shape cannot represent per-row values,
        // so a batch whose rows carry different cell values must not consolidate.
        let changes = [
            bulkRowUpdateChange(rowId: "r1", cells: ["c1": "a"]),
            bulkRowUpdateChange(rowId: "r2", cells: ["c1": "b"])
        ]
        XCTAssertNil(DocumentEditor.makeBulkChange(from: changes))
    }

    func testMakeBulkChange_UpdateWithPerRowTzReturnsNil() {
        // Per-row tz/metadata (date columns) have no slot in the flat bulk shape.
        func tzChange(rowId: String) -> Change {
            Change(dictionary: [
                "v": 1, "sdk": "swift", "target": "field.value.rowUpdate", "_id": "doc1",
                "identifier": "doc_ident", "fileId": "file1", "pageId": "page1",
                "fieldId": "field1", "fieldIdentifier": "field_ident", "fieldPositionId": "pos1",
                "change": [
                    "rowId": rowId,
                    "row": ["_id": rowId, "cells": ["c1": "a"], "tz": "America/New_York"]
                ],
                "createdOn": 1.0
            ])
        }
        XCTAssertNil(DocumentEditor.makeBulkChange(from: [tzChange(rowId: "r1"), tzChange(rowId: "r2")]))
    }

    // MARK: - makeBulkChange: JSON-type-aware cell equality

    func testMakeBulkChange_UpdateBoolVsOneReturnsNil() {
        // true must not be treated as equal to 1 (NSDictionary.isEqual would coerce it).
        let changes = [
            bulkRowUpdateChange(rowId: "r1", cells: ["c1": true]),
            bulkRowUpdateChange(rowId: "r2", cells: ["c1": 1])
        ]
        XCTAssertNil(DocumentEditor.makeBulkChange(from: changes))
    }

    func testMakeBulkChange_UpdateFalseVsZeroReturnsNil() {
        let changes = [
            bulkRowUpdateChange(rowId: "r1", cells: ["c1": false]),
            bulkRowUpdateChange(rowId: "r2", cells: ["c1": 0])
        ]
        XCTAssertNil(DocumentEditor.makeBulkChange(from: changes))
    }

    func testMakeBulkChange_UpdateNestedBoolVsOneReturnsNil() {
        let changes = [
            bulkRowUpdateChange(rowId: "r1", cells: ["c1": ["nested": true]]),
            bulkRowUpdateChange(rowId: "r2", cells: ["c1": ["nested": 1]])
        ]
        XCTAssertNil(DocumentEditor.makeBulkChange(from: changes))
    }

    func testMakeBulkChange_UpdateMatchingBoolTypesConsolidate() {
        let changes = [
            bulkRowUpdateChange(rowId: "r1", cells: ["c1": true]),
            bulkRowUpdateChange(rowId: "r2", cells: ["c1": true])
        ]
        let columns = DocumentEditor.makeBulkChange(from: changes)?.change?["columns"] as? [[String: Any]] ?? []
        XCTAssertEqual(columns.first?["value"] as? Bool, true)
    }

    func testMakeBulkChange_UpdateMatchingNumberTypesConsolidate() {
        let changes = [
            bulkRowUpdateChange(rowId: "r1", cells: ["c1": 1]),
            bulkRowUpdateChange(rowId: "r2", cells: ["c1": 1])
        ]
        let columns = DocumentEditor.makeBulkChange(from: changes)?.change?["columns"] as? [[String: Any]] ?? []
        XCTAssertEqual(columns.first?["value"] as? Int, 1)
    }

    func testMakeBulkChange_UpdateMatchingNestedTypesConsolidate() {
        let changes = [
            bulkRowUpdateChange(rowId: "r1", cells: ["c1": ["nested": true, "n": 2]]),
            bulkRowUpdateChange(rowId: "r2", cells: ["c1": ["nested": true, "n": 2]])
        ]
        XCTAssertNotNil(DocumentEditor.makeBulkChange(from: changes))
    }

    // A non-finite number (NaN/infinity) makes JSONSerialization raise an ObjC
    // exception that `try?` can't catch; the helper must reject it, not crash.

    func testMakeBulkChange_UpdateNaNInFirstRowReturnsNil() {
        let changes = [
            bulkRowUpdateChange(rowId: "r1", cells: ["c1": Double.nan]),
            bulkRowUpdateChange(rowId: "r2", cells: ["c1": 1])
        ]
        XCTAssertNil(DocumentEditor.makeBulkChange(from: changes))
    }

    func testMakeBulkChange_UpdateNaNInLaterRowReturnsNil() {
        let changes = [
            bulkRowUpdateChange(rowId: "r1", cells: ["c1": 1]),
            bulkRowUpdateChange(rowId: "r2", cells: ["c1": Double.nan])
        ]
        XCTAssertNil(DocumentEditor.makeBulkChange(from: changes))
    }

    func testMakeBulkChange_UpdateInfinityReturnsNil() {
        let changes = [
            bulkRowUpdateChange(rowId: "r1", cells: ["c1": Double.infinity]),
            bulkRowUpdateChange(rowId: "r2", cells: ["c1": Double.infinity])
        ]
        XCTAssertNil(DocumentEditor.makeBulkChange(from: changes))
    }

    func testMakeBulkChange_UpdateNaNNestedReturnsNil() {
        let changes = [
            bulkRowUpdateChange(rowId: "r1", cells: ["c1": ["inner": Double.nan]]),
            bulkRowUpdateChange(rowId: "r2", cells: ["c1": ["inner": 1]])
        ]
        XCTAssertNil(DocumentEditor.makeBulkChange(from: changes))
    }
}
// MARK: - Collection (Nested Table) Tests
extension DocumentEditorChangeHandlerTests {
    
    func testDeleteNestedCollectionItem() {
        // Setup: use a document that has a nested collection in one of its rows.
        let collectionFieldID = "67ddc52d35de157f6d7ebb63"
        let parentRowId = "67ddc537b7c2fce05d0c8615" // a parent row that contains nested rows
        let nestedKey = "67ddc5c9910a394a1324bfbe" // key under which nested rows are stored
        
        let document = JoyDoc()
            .setDocument()
            .setFile()
            .setMobileView()
            .setPageFieldInMobileView()
            .setPageField()
            .setCollectionField()
            .setCollectionFieldPosition()
        let documentEditor = self.documentEditor(document: document)
        
        // Fetch the parent element and its nested children.
        guard let field = documentEditor.field(fieldID: collectionFieldID),
              let parentElement = field.valueToValueElements?.first(where: { $0.id == parentRowId }),
              let children = parentElement.childrens?[nestedKey],
              let initialNestedRows = children.valueToValueElements else {
            XCTFail("Nested rows not found in parent")
            return
        }
        
        // Delete one nested row (for example, the last one).
        let rowToDelete = initialNestedRows.last!.id!
        _ = documentEditor.deleteNestedRows(rowIDs: [rowToDelete],
                                            fieldIdentifier: FieldIdentifier(fieldID: collectionFieldID, pageID: pageID, fileID: fileID),
                                            rootSchemaKey: collectionFieldID,
                                            nestedKey: nestedKey,
                                            parentRowId: parentRowId)
        
        // Fetch the parent's nested rows again.
        guard let updatedParent = documentEditor.field(fieldID: collectionFieldID)?.valueToValueElements?.first(where: { $0.id == parentRowId }),
              let updatedChildren = updatedParent.childrens?[nestedKey],
              let updatedNestedRows = updatedChildren.valueToValueElements else {
            XCTFail("Updated nested rows not found")
            return
        }
        
        XCTAssertEqual(updatedNestedRows.filter { !($0.deleted ?? false) }.count, initialNestedRows.count - 1)
    }
    
    // Deleting only a non-existent rowID must leave the document untouched and emit no rowDelete event.
    func testDeleteNonExistingRowNestedCollectionItem() {
        let collectionFieldID = "67ddc52d35de157f6d7ebb63"
        let parentRowId = "67ddc537b7c2fce05d0c8615"
        let nestedKey = "67ddc5c9910a394a1324bfbe"
        let nonExistingRowID = "non-existing-row-id"

        let document = JoyDoc()
            .setDocument()
            .setFile()
            .setMobileView()
            .setPageFieldInMobileView()
            .setPageField()
            .setCollectionField()
            .setCollectionFieldPosition()

        var captured: [Change] = []
        let events = CaptureChangeHandler { changes, _ in captured.append(contentsOf: changes) }
        let documentEditor = DocumentEditor(document: document, config: DocumentEditorConfig(events: events, validateSchema: false))

        let initialElements = documentEditor.field(fieldID: collectionFieldID)?.valueToValueElements

        _ = documentEditor.deleteNestedRows(rowIDs: [nonExistingRowID],
                                            fieldIdentifier: FieldIdentifier(fieldID: collectionFieldID, pageID: pageID, fileID: fileID),
                                            rootSchemaKey: collectionFieldID,
                                            nestedKey: nestedKey,
                                            parentRowId: parentRowId)

        XCTAssertEqual(documentEditor.field(fieldID: collectionFieldID)?.valueToValueElements, initialElements,
                       "Field elements must be untouched when rowID doesn't exist")
        XCTAssertEqual(events.onChangeCallCount, 0,
                       "onChange must not fire at all when the rowID doesn't exist")
        XCTAssertTrue(captured.isEmpty)
    }

    // When enableRowDuplicates is false, duplicateNestedRows must no-op: no new rows, document untouched, no onChange.
    func testDuplicateNestedRowDisabledIsNoOp() {
        let collectionFieldID = "67ddc52d35de157f6d7ebb63"
        let parentRowId = "67ddc537b7c2fce05d0c8615"
        let nestedKey = "67ddc5c9910a394a1324bfbe"
        let existingRowID = "67ddd18bc3a74e6b350987f9"

        let document = JoyDoc()
            .setDocument()
            .setFile()
            .setMobileView()
            .setPageFieldInMobileView()
            .setPageField()
            .setCollectionField()
            .setCollectionFieldPosition()

        var captured: [Change] = []
        let events = CaptureChangeHandler { changes, _ in captured.append(contentsOf: changes) }
        let documentEditor = DocumentEditor(document: document, config: DocumentEditorConfig(events: events, validateSchema: false, display: DisplayConfig(enableRowDuplicates: false)))

        let initialElements = documentEditor.field(fieldID: collectionFieldID)?.valueToValueElements

        let result = documentEditor.duplicateNestedRows(selectedRowIds: [existingRowID],
                                                        fieldIdentifier: FieldIdentifier(fieldID: collectionFieldID, pageID: pageID, fileID: fileID),
                                                        rootSchemaKey: collectionFieldID,
                                                        nestedKey: nestedKey,
                                                        parentRowId: parentRowId)

        XCTAssertTrue(result.0.isEmpty, "No changes should be returned when duplication is disabled")
        XCTAssertEqual(result.1, initialElements, "Disabled duplication must return the field's current elements unchanged, not an empty list")
        XCTAssertEqual(documentEditor.field(fieldID: collectionFieldID)?.valueToValueElements, initialElements, "Field elements must be untouched when duplication is disabled")
        XCTAssertEqual(events.onChangeCallCount, 0, "onChange must not fire when duplication is disabled")
    }

    // Bulk delete with a mix of existing and non-existing rowIDs: only the existing ones get a rowDelete event,
    // and the document only loses the existing ones.
    func testBulkDeleteNestedCollectionItemsWithOneNonExistingRowID() {
        let collectionFieldID = "67ddc52d35de157f6d7ebb63"
        let parentRowId = "67ddc537b7c2fce05d0c8615"
        let nestedKey = "67ddc5c9910a394a1324bfbe"
        let existingRowID = "67ddd18bc3a74e6b350987f9"
        let nonExistingRowID = "non-existing-row-id"

        let document = JoyDoc()
            .setDocument()
            .setFile()
            .setMobileView()
            .setPageFieldInMobileView()
            .setPageField()
            .setCollectionField()
            .setCollectionFieldPosition()

        var captured: [Change] = []
        let events = CaptureChangeHandler { changes, _ in captured.append(contentsOf: changes) }
        let documentEditor = DocumentEditor(document: document, config: DocumentEditorConfig(events: events, validateSchema: false))

        _ = documentEditor.deleteNestedRows(rowIDs: [existingRowID, nonExistingRowID],
                                            fieldIdentifier: FieldIdentifier(fieldID: collectionFieldID, pageID: pageID, fileID: fileID),
                                            rootSchemaKey: collectionFieldID,
                                            nestedKey: nestedKey,
                                            parentRowId: parentRowId)

        // Only the existing row gets removed from the tree.
        let nestedRows = documentEditor.field(fieldID: collectionFieldID)?.valueToValueElements?
            .first(where: { $0.id == parentRowId })?.childrens?[nestedKey]?.valueToValueElements ?? []
        XCTAssertNil(nestedRows.first(where: { $0.id == existingRowID }),
                     "Existing row should be removed from the nested children")

        // Exactly one rowDelete event fires, for the existing row only.
        let deleteEvents = captured.filter { $0.target == "field.value.rowDelete" }
        XCTAssertEqual(deleteEvents.count, 1, "Only one rowDelete event should fire (for the existing row)")
        XCTAssertEqual(deleteEvents.first?.change?["rowId"] as? String, existingRowID)
        XCTAssertFalse((deleteEvents.first?.change?["row"] as? [String: Any])?.isEmpty ?? true,
                       "Embedded row payload must be non-empty for the existing row")
    }

    // Bulk delete with all rowIDs valid: one rowDelete event per row, each with its own payload.
    func testBulkDeleteNestedCollectionItemsAllExisting() {
        let collectionFieldID = "67ddc52d35de157f6d7ebb63"
        let parentRowId = "67ddc537b7c2fce05d0c8615"
        let nestedKey = "67ddc5c9910a394a1324bfbe"
        let rowIDs = ["67ddd18bc3a74e6b350987f9", "67ddd193eae737b64c24851a"]

        let document = JoyDoc()
            .setDocument()
            .setFile()
            .setMobileView()
            .setPageFieldInMobileView()
            .setPageField()
            .setCollectionField()
            .setCollectionFieldPosition()

        var captured: [Change] = []
        let events = CaptureChangeHandler { changes, _ in captured.append(contentsOf: changes) }
        let documentEditor = DocumentEditor(document: document, config: DocumentEditorConfig(events: events, validateSchema: false))

        _ = documentEditor.deleteNestedRows(rowIDs: rowIDs,
                                            fieldIdentifier: FieldIdentifier(fieldID: collectionFieldID, pageID: pageID, fileID: fileID),
                                            rootSchemaKey: collectionFieldID,
                                            nestedKey: nestedKey,
                                            parentRowId: parentRowId)

        // Both rows are gone from the tree.
        let nestedRows = documentEditor.field(fieldID: collectionFieldID)?.valueToValueElements?
            .first(where: { $0.id == parentRowId })?.childrens?[nestedKey]?.valueToValueElements ?? []
        for id in rowIDs {
            XCTAssertNil(nestedRows.first(where: { $0.id == id }), "Row \(id) should be removed")
        }

        // One rowDelete event per row, in input order, each with a non-empty payload.
        let deleteEvents = captured.filter { $0.target == "field.value.rowDelete" }
        XCTAssertEqual(deleteEvents.count, rowIDs.count, "One rowDelete event per deleted row")
        XCTAssertEqual(deleteEvents.compactMap { $0.change?["rowId"] as? String }, rowIDs,
                       "Events should be emitted in the same order as the input rowIDs")
        for event in deleteEvents {
            XCTAssertFalse((event.change?["row"] as? [String: Any])?.isEmpty ?? true,
                           "Embedded row payload must be non-empty for each deleted row")
        }
    }

    // Duplicate rowIDs in the input must produce a single rowDelete event (the second occurrence
    // can't find the already-removed row and is filtered out before emit).
    func testBulkDeleteNestedCollectionItemsWithDuplicateRowIDs() {
        let collectionFieldID = "67ddc52d35de157f6d7ebb63"
        let parentRowId = "67ddc537b7c2fce05d0c8615"
        let nestedKey = "67ddc5c9910a394a1324bfbe"
        let duplicatedRowID = "67ddd18bc3a74e6b350987f9"

        let document = JoyDoc()
            .setDocument()
            .setFile()
            .setMobileView()
            .setPageFieldInMobileView()
            .setPageField()
            .setCollectionField()
            .setCollectionFieldPosition()

        var captured: [Change] = []
        let events = CaptureChangeHandler { changes, _ in captured.append(contentsOf: changes) }
        let documentEditor = DocumentEditor(document: document, config: DocumentEditorConfig(events: events, validateSchema: false))

        _ = documentEditor.deleteNestedRows(rowIDs: [duplicatedRowID, duplicatedRowID],
                                            fieldIdentifier: FieldIdentifier(fieldID: collectionFieldID, pageID: pageID, fileID: fileID),
                                            rootSchemaKey: collectionFieldID,
                                            nestedKey: nestedKey,
                                            parentRowId: parentRowId)

        let deleteEvents = captured.filter { $0.target == "field.value.rowDelete" }
        XCTAssertEqual(deleteEvents.count, 1, "Duplicate rowIDs must collapse into a single rowDelete event")
        XCTAssertEqual(deleteEvents.first?.change?["rowId"] as? String, duplicatedRowID)
    }

    // The embedded row payload in a nested rowDelete change must carry "deleted": true,
    // matching the top-level deleteRows path. The snapshot is mutated via setDeleted() on the
    // removed copy in deleteNestedRows; the underlying data is untouched (already removed).
    func testDeleteNestedCollectionItemPayloadMarksDeletedTrue() {
        let collectionFieldID = "67ddc52d35de157f6d7ebb63"
        let parentRowId = "67ddc537b7c2fce05d0c8615"
        let nestedKey = "67ddc5c9910a394a1324bfbe"
        let rowToDelete = "67ddd18bc3a74e6b350987f9"

        let document = JoyDoc()
            .setDocument()
            .setFile()
            .setMobileView()
            .setPageFieldInMobileView()
            .setPageField()
            .setCollectionField()
            .setCollectionFieldPosition()

        var captured: [Change] = []
        let events = CaptureChangeHandler { changes, _ in captured.append(contentsOf: changes) }
        let documentEditor = DocumentEditor(document: document, config: DocumentEditorConfig(events: events, validateSchema: false))

        _ = documentEditor.deleteNestedRows(rowIDs: [rowToDelete],
                                            fieldIdentifier: FieldIdentifier(fieldID: collectionFieldID, pageID: pageID, fileID: fileID),
                                            rootSchemaKey: collectionFieldID,
                                            nestedKey: nestedKey,
                                            parentRowId: parentRowId)

        let deleteEvents = captured.filter { $0.target == "field.value.rowDelete" }
        XCTAssertEqual(deleteEvents.count, 1)
        let row = deleteEvents.first?.change?["row"] as? [String: Any]
        XCTAssertEqual(row?["deleted"] as? Bool, true, "Embedded row payload must record deleted: true")
    }

    // Deleting an L1 row that owns L2 grandchildren must surface the full subtree in the
    // rowDelete change-log payload. The previous test only covers leaf deletion.
    func testDeleteNestedCollectionItemPayloadIncludesSubtree() {
        let collectionFieldID = "67ddc52d35de157f6d7ebb63"
        let parentRowId = "67ddc537b7c2fce05d0c8615"          // root row owning the L1 schema
        let nestedKey = "67ddc5c9910a394a1324bfbe"            // L1 schema key
        let rowToDelete = "67ddd191ab6a428ea69c77ad"          // L1 row with three L2 grandchildren
        let grandchildSchemaKey = "67ddc5f5c2477e8457956fb4"  // L2 schema key under the deleted row
        let expectedGrandchildIDs: Set<String> = [
            "67ddd1a5e6d0d62d55a7aaad",
            "67ddd1a656a259a9b6ab1263",
            "67ddd1a779642224075bf23c"
        ]

        let document = JoyDoc()
            .setDocument()
            .setFile()
            .setMobileView()
            .setPageFieldInMobileView()
            .setPageField()
            .setCollectionField()
            .setCollectionFieldPosition()

        var captured: [Change] = []
        let events = CaptureChangeHandler { changes, _ in captured.append(contentsOf: changes) }
        let documentEditor = DocumentEditor(document: document, config: DocumentEditorConfig(events: events, validateSchema: false))

        _ = documentEditor.deleteNestedRows(rowIDs: [rowToDelete],
                                            fieldIdentifier: FieldIdentifier(fieldID: collectionFieldID, pageID: pageID, fileID: fileID),
                                            rootSchemaKey: collectionFieldID,
                                            nestedKey: nestedKey,
                                            parentRowId: parentRowId)

        let deleteEvents = captured.filter { $0.target == "field.value.rowDelete" }
        XCTAssertEqual(deleteEvents.count, 1, "Expected exactly one rowDelete change")

        guard let change = deleteEvents.first?.change,
              let row = change["row"] as? [String: Any] else {
            return XCTFail("Missing row payload in rowDelete change")
        }
        XCTAssertEqual(row["_id"] as? String, rowToDelete)

        guard let children = row["children"] as? [String: Any],
              let nestedSchema = children[grandchildSchemaKey] as? [String: Any],
              let grandchildren = nestedSchema["value"] as? [[String: Any]] else {
            return XCTFail("Deleted row payload should embed the L2 subtree under children[\(grandchildSchemaKey)].value")
        }
        let ids = Set(grandchildren.compactMap { $0["_id"] as? String })
        XCTAssertEqual(ids, expectedGrandchildIDs, "All L2 grandchildren must appear in the embedded subtree")
    }

    func testDuplicateNestedCollectionItem() {
        let collectionFieldID = "67ddc52d35de157f6d7ebb63"
        let parentRowId = "67ddc537b7c2fce05d0c8615"
        let nestedKey = "67ddc5c9910a394a1324bfbe"
        
        let document = JoyDoc()
            .setDocument()
            .setFile()
            .setMobileView()
            .setPageFieldInMobileView()
            .setPageField()
            .setCollectionField()
            .setCollectionFieldPosition()
        let documentEditor = self.documentEditor(document: document)
        
        // Get the parent's nested rows.
        guard let field = documentEditor.field(fieldID: collectionFieldID),
              let parentElement = field.valueToValueElements?.first(where: { $0.id == parentRowId }),
              let children = parentElement.childrens?[nestedKey],
              let initialNestedRows = children.valueToValueElements else {
            XCTFail("Nested rows not found in parent")
            return
        }
        
        // Duplicate the first nested row.
        let nestedRowIdToDuplicate = initialNestedRows.first!.id!
        _ = documentEditor.duplicateNestedRows(selectedRowIds: [nestedRowIdToDuplicate],
                                               fieldIdentifier: FieldIdentifier(fieldID: collectionFieldID, pageID: pageID, fileID: fileID),
                                               rootSchemaKey: collectionFieldID,
                                               nestedKey: nestedKey,
                                               parentRowId: parentRowId)
        
        // Check that the count increased by one.
        guard let updatedParent = documentEditor.field(fieldID: collectionFieldID)?.valueToValueElements?.first(where: { $0.id == parentRowId }),
              let updatedChildren = updatedParent.childrens?[nestedKey],
              let updatedNestedRows = updatedChildren.valueToValueElements else {
            XCTFail("Updated nested rows not found")
            return
        }
        
        XCTAssertEqual(updatedNestedRows.count, initialNestedRows.count + 1)
    }
    
    // MARK: - Collection duplicate: quantity + includeChildren

    // Fixture (setCollectionField): 4 root rows; the 2nd root row has children.
    private var dupColRootWithChildren: String { "67ddc537b7c2fce05d0c8615" }
    private var dupColNestedKey: String { "67ddc5c9910a394a1324bfbe" }
    // Nested rows under dupColRootWithChildren[dupColNestedKey].
    private var dupColNestedPlainRow: String { "67ddd18bc3a74e6b350987f9" }       // nested index 0, no grandchildren, text "Grok "
    private var dupColNestedWithGrandchildren: String { "67ddd191ab6a428ea69c77ad" } // nested index 1, has grandchildren
    private var dupColNestedThirdRow: String { "67ddd193eae737b64c24851a" }        // nested index 2
    private var dupColNestedTextColumn: String { "67ddc61edce16f8b9f8dbf4b" }      // text column in the nested table

    private func duplicateCollectionDocument() -> JoyDoc {
        JoyDoc()
            .setDocument()
            .setFile()
            .setMobileView()
            .setPageFieldInMobileView()
            .setPageField()
            .setCollectionField()
            .setCollectionFieldPosition()
    }

    private func collectionFieldIdentifier() -> FieldIdentifier {
        FieldIdentifier(fieldID: collectionFieldID, pageID: pageID, fileID: fileID)
    }

    private func rootRows(_ editor: DocumentEditor) -> [ValueElement] {
        editor.field(fieldID: collectionFieldID)?.valueToValueElements ?? []
    }

    private func nestedRows(_ editor: DocumentEditor, parentId: String, schemaKey: String) -> [ValueElement] {
        rootRows(editor)
            .first(where: { $0.id == parentId })?
            .childrens?[schemaKey]?.valueToValueElements ?? []
    }

    // Collection UI default (unchecked box): duplicating a root row drops its child tables.
    func testDuplicateCollectionRootRowExcludeChildrenKeepsEmptyChildTables() {
        let editor = documentEditor(document: duplicateCollectionDocument())
        let original = rootRows(editor).first { $0.id == dupColRootWithChildren }
        let originalChildKeys = Set(original?.childrens?.keys ?? [:].keys)
        let originalRootIDs = Set(rootRows(editor).compactMap { $0.id })

        _ = editor.duplicateNestedRows(selectedRowIds: [dupColRootWithChildren],
                                       quantity: 1,
                                       includeChildren: false,
                                       fieldIdentifier: collectionFieldIdentifier(),
                                       rootSchemaKey: collectionFieldID,
                                       nestedKey: collectionFieldID,
                                       parentRowId: "")

        let after = rootRows(editor)
        XCTAssertEqual(after.count, originalRootIDs.count + 1, "Root rows grow by one")

        let duplicate = after.first { !originalRootIDs.contains($0.id ?? "") }
        XCTAssertNotNil(duplicate, "A new root row must exist")

        // includeChildren: false must keep each child-table key (so schema logic still
        // builds a visibility map for the clone) but reset every table to empty.
        let childrens = duplicate?.childrens
        XCTAssertNotNil(childrens, "Child-table keys must be preserved, not stripped")
        XCTAssertEqual(Set(childrens?.keys ?? [:].keys), originalChildKeys,
                       "Clone keeps the same child-table schema keys as the original")
        for (key, child) in childrens ?? [:] {
            XCTAssertEqual(child.valueToValueElements?.count ?? 0, 0,
                           "Child table \(key) must be empty when includeChildren is false")
        }
    }

    // Checked box: duplicating a root row deep-copies the child tables with fresh ids.
    func testDuplicateCollectionRootRowIncludeChildrenDeepCopiesWithNewIDs() {
        let editor = documentEditor(document: duplicateCollectionDocument())
        let originalRootIDs = Set(rootRows(editor).compactMap { $0.id })
        let originalNestedIDs = Set(nestedRows(editor, parentId: dupColRootWithChildren, schemaKey: dupColNestedKey).compactMap { $0.id })

        _ = editor.duplicateNestedRows(selectedRowIds: [dupColRootWithChildren],
                                       quantity: 1,
                                       includeChildren: true,
                                       fieldIdentifier: collectionFieldIdentifier(),
                                       rootSchemaKey: collectionFieldID,
                                       nestedKey: collectionFieldID,
                                       parentRowId: "")

        let duplicate = rootRows(editor).first { !originalRootIDs.contains($0.id ?? "") }
        XCTAssertNotNil(duplicate)
        let copiedNested = duplicate?.childrens?[dupColNestedKey]?.valueToValueElements ?? []
        XCTAssertEqual(copiedNested.count, originalNestedIDs.count, "Child rows are copied, not dropped")

        let copiedNestedIDs = Set(copiedNested.compactMap { $0.id })
        XCTAssertTrue(copiedNestedIDs.isDisjoint(with: originalNestedIDs), "Copied child rows must have fresh ids, not shared with the original")
    }

    // Nested row, quantity > 1 inserts that many copies under the same parent.
    func testDuplicateCollectionNestedRowQuantityAddsCopies() {
        let editor = documentEditor(document: duplicateCollectionDocument())
        let before = nestedRows(editor, parentId: dupColRootWithChildren, schemaKey: dupColNestedKey).count

        _ = editor.duplicateNestedRows(selectedRowIds: [dupColNestedPlainRow],
                                       quantity: 2,
                                       includeChildren: false,
                                       fieldIdentifier: collectionFieldIdentifier(),
                                       rootSchemaKey: collectionFieldID,
                                       nestedKey: dupColNestedKey,
                                       parentRowId: dupColRootWithChildren)

        let after = nestedRows(editor, parentId: dupColRootWithChildren, schemaKey: dupColNestedKey)
        XCTAssertEqual(after.count, before + 2)
        XCTAssertEqual(Set(after.compactMap { $0.id }).count, after.count, "All nested row ids remain unique")
    }

    // Nested row, includeChildren: false keeps the grandchild-table keys but empties them.
    func testDuplicateCollectionNestedRowExcludeChildrenKeepsEmptyGrandchildren() {
        let editor = documentEditor(document: duplicateCollectionDocument())
        let original = nestedRows(editor, parentId: dupColRootWithChildren, schemaKey: dupColNestedKey)
            .first { $0.id == dupColNestedWithGrandchildren }
        let originalChildKeys = Set(original?.childrens?.keys ?? [:].keys)
        let originalNestedIDs = Set(nestedRows(editor, parentId: dupColRootWithChildren, schemaKey: dupColNestedKey).compactMap { $0.id })

        _ = editor.duplicateNestedRows(selectedRowIds: [dupColNestedWithGrandchildren],
                                       quantity: 1,
                                       includeChildren: false,
                                       fieldIdentifier: collectionFieldIdentifier(),
                                       rootSchemaKey: collectionFieldID,
                                       nestedKey: dupColNestedKey,
                                       parentRowId: dupColRootWithChildren)

        let duplicate = nestedRows(editor, parentId: dupColRootWithChildren, schemaKey: dupColNestedKey)
            .first { !originalNestedIDs.contains($0.id ?? "") }
        XCTAssertNotNil(duplicate, "A new nested row must exist")

        let childrens = duplicate?.childrens
        XCTAssertNotNil(childrens, "Grandchild-table keys must be preserved, not stripped")
        XCTAssertEqual(Set(childrens?.keys ?? [:].keys), originalChildKeys,
                       "Clone keeps the same grandchild-table schema keys as the original")
        for (key, child) in childrens ?? [:] {
            XCTAssertEqual(child.valueToValueElements?.count ?? 0, 0,
                           "Grandchild table \(key) must be empty when includeChildren is false")
        }
    }

    // quantity == 1 emits a single rowCreate (never bulkRowCreate).
    func testDuplicateCollectionNestedRowQuantityOneEmitsRowCreate() {
        var captured: [Change] = []
        let events = CaptureChangeHandler { changes, _ in captured.append(contentsOf: changes) }
        let editor = DocumentEditor(document: duplicateCollectionDocument(), config: DocumentEditorConfig(events: events, validateSchema: false, display: DisplayConfig(enableRowDuplicates: true)))
        captured.removeAll()

        _ = editor.duplicateNestedRows(selectedRowIds: [dupColNestedPlainRow],
                                       quantity: 1,
                                       includeChildren: false,
                                       fieldIdentifier: collectionFieldIdentifier(),
                                       rootSchemaKey: collectionFieldID,
                                       nestedKey: dupColNestedKey,
                                       parentRowId: dupColRootWithChildren)

        XCTAssertEqual(captured.filter { $0.target == "field.value.rowCreate" }.count, 1)
        XCTAssertFalse(captured.contains { $0.target == "field.value.bulkRowCreate" })
    }

    // quantity > 1 emits one bulkRowCreate per copy (never plain rowCreate).
    func testDuplicateCollectionNestedRowQuantityManyEmitsBulkRowCreate() {
        var captured: [Change] = []
        let events = CaptureChangeHandler { changes, _ in captured.append(contentsOf: changes) }
        let editor = DocumentEditor(document: duplicateCollectionDocument(), config: DocumentEditorConfig(events: events, validateSchema: false, display: DisplayConfig(enableRowDuplicates: true)))
        captured.removeAll()

        _ = editor.duplicateNestedRows(selectedRowIds: [dupColNestedPlainRow],
                                       quantity: 3,
                                       includeChildren: false,
                                       fieldIdentifier: collectionFieldIdentifier(),
                                       rootSchemaKey: collectionFieldID,
                                       nestedKey: dupColNestedKey,
                                       parentRowId: dupColRootWithChildren)

        let bulk = captured.filter { $0.target == "field.value.bulkRowCreate" }
        XCTAssertEqual(bulk.count, 1, "Bulk create emits a single grouped change")
        XCTAssertEqual(bulk.first?.v, 2, "Grouped bulk change is versioned v: 2")
        XCTAssertEqual((bulk.first?.change?["rows"] as? [[String: Any]])?.count, 3)
        XCTAssertFalse(captured.contains { $0.target == "field.value.rowCreate" }, "quantity > 1 must not emit plain rowCreate")
    }

    // quantity <= 0 clamps to a single copy.
    func testDuplicateCollectionNestedRowQuantityZeroClampsToOne() {
        let editor = documentEditor(document: duplicateCollectionDocument())
        let before = nestedRows(editor, parentId: dupColRootWithChildren, schemaKey: dupColNestedKey).count

        _ = editor.duplicateNestedRows(selectedRowIds: [dupColNestedPlainRow],
                                       quantity: 0,
                                       includeChildren: false,
                                       fieldIdentifier: collectionFieldIdentifier(),
                                       rootSchemaKey: collectionFieldID,
                                       nestedKey: dupColNestedKey,
                                       parentRowId: dupColRootWithChildren)

        XCTAssertEqual(nestedRows(editor, parentId: dupColRootWithChildren, schemaKey: dupColNestedKey).count, before + 1)
    }

    // Negative quantity clamps to a single copy.
    func testDuplicateCollectionNestedRowNegativeQuantityClampsToOne() {
        let editor = documentEditor(document: duplicateCollectionDocument())
        let before = nestedRows(editor, parentId: dupColRootWithChildren, schemaKey: dupColNestedKey).count

        _ = editor.duplicateNestedRows(selectedRowIds: [dupColNestedPlainRow],
                                       quantity: -5,
                                       includeChildren: false,
                                       fieldIdentifier: collectionFieldIdentifier(),
                                       rootSchemaKey: collectionFieldID,
                                       nestedKey: dupColNestedKey,
                                       parentRowId: dupColRootWithChildren)

        XCTAssertEqual(nestedRows(editor, parentId: dupColRootWithChildren, schemaKey: dupColNestedKey).count, before + 1)
    }

    // Copies are inserted directly after the original nested row; the trailing rows shift down.
    func testDuplicateCollectionNestedRowInsertsCopiesRightAfterOriginal() {
        let editor = documentEditor(document: duplicateCollectionDocument())

        _ = editor.duplicateNestedRows(selectedRowIds: [dupColNestedPlainRow],
                                       quantity: 2,
                                       includeChildren: false,
                                       fieldIdentifier: collectionFieldIdentifier(),
                                       rootSchemaKey: collectionFieldID,
                                       nestedKey: dupColNestedKey,
                                       parentRowId: dupColRootWithChildren)

        let order = nestedRows(editor, parentId: dupColRootWithChildren, schemaKey: dupColNestedKey).compactMap { $0.id }
        XCTAssertEqual(order.count, 5, "3 original + 2 copies")
        XCTAssertEqual(order[0], dupColNestedPlainRow, "Original nested row stays in place")
        XCTAssertNotEqual(order[1], dupColNestedWithGrandchildren, "Index 1 is now a new copy")
        XCTAssertNotEqual(order[2], dupColNestedWithGrandchildren, "Index 2 is now a new copy")
        XCTAssertEqual(order[3], dupColNestedWithGrandchildren, "Previous second row shifted down by the two copies")
    }

    // insertAtEnd: nested copies are appended to the end of the sibling group; the siblings stay put.
    func testDuplicateCollectionNestedRowInsertAtEndAppendsCopies() {
        let editor = documentEditor(document: duplicateCollectionDocument())

        _ = editor.duplicateNestedRows(selectedRowIds: [dupColNestedPlainRow],
                                       quantity: 2,
                                       includeChildren: false,
                                       insertAtEnd: true,
                                       fieldIdentifier: collectionFieldIdentifier(),
                                       rootSchemaKey: collectionFieldID,
                                       nestedKey: dupColNestedKey,
                                       parentRowId: dupColRootWithChildren)

        let order = nestedRows(editor, parentId: dupColRootWithChildren, schemaKey: dupColNestedKey).compactMap { $0.id }
        XCTAssertEqual(order.count, 5, "3 original + 2 copies")
        XCTAssertEqual(order[0], dupColNestedPlainRow, "Original nested row stays in place")
        XCTAssertEqual(order[1], dupColNestedWithGrandchildren, "Siblings are NOT shifted — copies went to the end")
        XCTAssertEqual(order[2], dupColNestedThirdRow, "Last original sibling stays ahead of the appended copies")
        let appended = Array(order[3...4])
        XCTAssertEqual(Set(appended).count, 2, "Two appended copies have unique ids")
        XCTAssertFalse(appended.contains(dupColNestedPlainRow), "Appended rows are new copies, not the original")
    }

    // Duplicating a mid-list nested row inserts right after it and shifts the tail down.
    func testDuplicateCollectionMidListNestedRowShiftsTail() {
        let editor = documentEditor(document: duplicateCollectionDocument())

        _ = editor.duplicateNestedRows(selectedRowIds: [dupColNestedWithGrandchildren],
                                       quantity: 1,
                                       includeChildren: false,
                                       fieldIdentifier: collectionFieldIdentifier(),
                                       rootSchemaKey: collectionFieldID,
                                       nestedKey: dupColNestedKey,
                                       parentRowId: dupColRootWithChildren)

        let order = nestedRows(editor, parentId: dupColRootWithChildren, schemaKey: dupColNestedKey).compactMap { $0.id }
        XCTAssertEqual(order.count, 4)
        XCTAssertEqual(order[1], dupColNestedWithGrandchildren, "Original mid-list nested row stays at its index")
        XCTAssertNotEqual(order[2], dupColNestedThirdRow, "Index 2 is the new copy")
        XCTAssertEqual(order[3], dupColNestedThirdRow, "Row that followed the original shifted down by one")
    }

    // Clone cells match the original; the clone id is unique; the original is untouched.
    func testDuplicateCollectionNestedRowClonesContentAndLeavesOriginalUntouched() {
        let editor = documentEditor(document: duplicateCollectionDocument())

        _ = editor.duplicateNestedRows(selectedRowIds: [dupColNestedPlainRow],
                                       quantity: 1,
                                       includeChildren: false,
                                       fieldIdentifier: collectionFieldIdentifier(),
                                       rootSchemaKey: collectionFieldID,
                                       nestedKey: dupColNestedKey,
                                       parentRowId: dupColRootWithChildren)

        let after = nestedRows(editor, parentId: dupColRootWithChildren, schemaKey: dupColNestedKey)
        let original = after.first { $0.id == dupColNestedPlainRow }
        let clone = after[1]

        XCTAssertNotEqual(clone.id, dupColNestedPlainRow, "Clone id must be unique")
        XCTAssertEqual(clone.cells?[dupColNestedTextColumn]?.text, "Grok ", "Clone copies the cell content verbatim")
        XCTAssertEqual(clone.cells?[dupColNestedTextColumn]?.text, original?.cells?[dupColNestedTextColumn]?.text)
        XCTAssertEqual(original?.cells?[dupColNestedTextColumn]?.text, "Grok ", "Original stays exactly as it was")
    }

    // The nested array grows by exactly `quantity`.
    func testDuplicateCollectionNestedRowGrowsElementsByQuantity() {
        let editor = documentEditor(document: duplicateCollectionDocument())
        let before = nestedRows(editor, parentId: dupColRootWithChildren, schemaKey: dupColNestedKey).count

        _ = editor.duplicateNestedRows(selectedRowIds: [dupColNestedPlainRow],
                                       quantity: 3,
                                       includeChildren: false,
                                       fieldIdentifier: collectionFieldIdentifier(),
                                       rootSchemaKey: collectionFieldID,
                                       nestedKey: dupColNestedKey,
                                       parentRowId: dupColRootWithChildren)

        XCTAssertEqual(nestedRows(editor, parentId: dupColRootWithChildren, schemaKey: dupColNestedKey).count, before + 3)
    }

    // Nested context (schemaId/parentPath) sits beside `rows` at the bulk level — matching
    // Kotlin — while each row entry carries only the row dictionary and targetRowIndex.
    func testDuplicateCollectionNestedRowBulkChangesCarryRowPayload() {
        var captured: [Change] = []
        let events = CaptureChangeHandler { changes, _ in captured.append(contentsOf: changes) }
        let editor = DocumentEditor(document: duplicateCollectionDocument(), config: DocumentEditorConfig(events: events, validateSchema: false, display: DisplayConfig(enableRowDuplicates: true)))
        captured.removeAll()

        _ = editor.duplicateNestedRows(selectedRowIds: [dupColNestedPlainRow],
                                       quantity: 3,
                                       includeChildren: false,
                                       fieldIdentifier: collectionFieldIdentifier(),
                                       rootSchemaKey: collectionFieldID,
                                       nestedKey: dupColNestedKey,
                                       parentRowId: dupColRootWithChildren)

        let bulk = captured.filter { $0.target == "field.value.bulkRowCreate" }
        XCTAssertEqual(bulk.count, 1)
        // Nested context lives at the bulk level, beside `rows`.
        XCTAssertEqual(bulk.first?.change?["schemaId"] as? String, dupColNestedKey, "schemaId must sit beside rows")
        XCTAssertNotNil(bulk.first?.change?["parentPath"], "parentPath must sit beside rows")
        let rows = bulk.first?.change?["rows"] as? [[String: Any]]
        XCTAssertEqual(rows?.count, 3)
        for row in rows ?? [] {
            XCTAssertNotNil(row["row"], "Each row entry must carry the full row dictionary")
            XCTAssertNotNil(row["targetRowIndex"], "Each row entry must carry a targetRowIndex")
            XCTAssertNil(row["schemaId"], "schemaId must NOT be duplicated inside each row entry")
        }
    }

    // targetRowIndexes are consecutive, starting right after the original nested row (index 0 → 1, 2, 3).
    func testDuplicateCollectionNestedRowBulkTargetIndexesAreConsecutive() {
        var captured: [Change] = []
        let events = CaptureChangeHandler { changes, _ in captured.append(contentsOf: changes) }
        let editor = DocumentEditor(document: duplicateCollectionDocument(), config: DocumentEditorConfig(events: events, validateSchema: false, display: DisplayConfig(enableRowDuplicates: true)))
        captured.removeAll()

        _ = editor.duplicateNestedRows(selectedRowIds: [dupColNestedPlainRow],
                                       quantity: 3,
                                       includeChildren: false,
                                       fieldIdentifier: collectionFieldIdentifier(),
                                       rootSchemaKey: collectionFieldID,
                                       nestedKey: dupColNestedKey,
                                       parentRowId: dupColRootWithChildren)

        let bulk = captured.filter { $0.target == "field.value.bulkRowCreate" }
        let indexes = (bulk.first?.change?["rows"] as? [[String: Any]])?
            .compactMap { $0["targetRowIndex"] as? Int }
            .sorted()
        XCTAssertEqual(indexes, [1, 2, 3])
    }

    // Multi-row: duplicating two distinct nested rows in one call inserts a copy after each and shifts the tail.
    func testDuplicateCollectionMultipleNestedRowsInOneCall() {
        let editor = documentEditor(document: duplicateCollectionDocument())

        _ = editor.duplicateNestedRows(selectedRowIds: [dupColNestedPlainRow, dupColNestedThirdRow],
                                       quantity: 1,
                                       includeChildren: false,
                                       fieldIdentifier: collectionFieldIdentifier(),
                                       rootSchemaKey: collectionFieldID,
                                       nestedKey: dupColNestedKey,
                                       parentRowId: dupColRootWithChildren)

        let order = nestedRows(editor, parentId: dupColRootWithChildren, schemaKey: dupColNestedKey).compactMap { $0.id }
        XCTAssertEqual(order.count, 5, "3 original + 2 copies")
        XCTAssertEqual(order[0], dupColNestedPlainRow, "First source row stays in place")
        XCTAssertNotEqual(order[1], dupColNestedWithGrandchildren, "A copy of the first row sits right after it")
        XCTAssertEqual(order[2], dupColNestedWithGrandchildren, "Untouched row shifts down by one copy")
        XCTAssertEqual(order[3], dupColNestedThirdRow, "Second source row keeps its (shifted) position")
        XCTAssertNotEqual(order[4], dupColNestedThirdRow, "A copy of the third row sits right after it")
    }

    // Multi-row with quantity > 1: each source nested row gets `quantity` copies and the event is bulkRowCreate.
    func testDuplicateCollectionMultipleNestedRowsWithQuantityEmitsBulk() {
        var captured: [Change] = []
        let events = CaptureChangeHandler { changes, _ in captured.append(contentsOf: changes) }
        let editor = DocumentEditor(document: duplicateCollectionDocument(), config: DocumentEditorConfig(events: events, validateSchema: false, display: DisplayConfig(enableRowDuplicates: true)))
        captured.removeAll()

        _ = editor.duplicateNestedRows(selectedRowIds: [dupColNestedPlainRow, dupColNestedThirdRow],
                                       quantity: 2,
                                       includeChildren: false,
                                       fieldIdentifier: collectionFieldIdentifier(),
                                       rootSchemaKey: collectionFieldID,
                                       nestedKey: dupColNestedKey,
                                       parentRowId: dupColRootWithChildren)

        XCTAssertEqual(nestedRows(editor, parentId: dupColRootWithChildren, schemaKey: dupColNestedKey).count, 7, "3 original + (2 rows × 2 copies)")
        let bulk = captured.filter { $0.target == "field.value.bulkRowCreate" }
        XCTAssertEqual(bulk.count, 1, "Bulk create emits a single grouped change")
        XCTAssertEqual((bulk.first?.change?["rows"] as? [[String: Any]])?.count, 4, "Two source rows × two copies = four grouped row entries")
    }

    // Two source nested rows at quantity 1 still means 2 target rows -> bulkRowCreate (count > 1), not rowCreate.
    func testDuplicateCollectionTwoNestedRowsQuantityOneStillEmitsBulk() {
        var captured: [Change] = []
        let events = CaptureChangeHandler { changes, _ in captured.append(contentsOf: changes) }
        let editor = DocumentEditor(document: duplicateCollectionDocument(), config: DocumentEditorConfig(events: events, validateSchema: false, display: DisplayConfig(enableRowDuplicates: true)))
        captured.removeAll()

        _ = editor.duplicateNestedRows(selectedRowIds: [dupColNestedPlainRow, dupColNestedThirdRow],
                                       quantity: 1,
                                       includeChildren: false,
                                       fieldIdentifier: collectionFieldIdentifier(),
                                       rootSchemaKey: collectionFieldID,
                                       nestedKey: dupColNestedKey,
                                       parentRowId: dupColRootWithChildren)

        let bulk = captured.filter { $0.target == "field.value.bulkRowCreate" }
        XCTAssertEqual(bulk.count, 1)
        XCTAssertEqual((bulk.first?.change?["rows"] as? [[String: Any]])?.count, 2)
        XCTAssertFalse(captured.contains { $0.target == "field.value.rowCreate" })
    }

    // Empty selectedRowIds is a no-op: nothing is added and no row-create change is emitted.
    func testDuplicateCollectionEmptyRowIDsIsNoOp() {
        var captured: [Change] = []
        let events = CaptureChangeHandler { changes, _ in captured.append(contentsOf: changes) }
        let editor = DocumentEditor(document: duplicateCollectionDocument(), config: DocumentEditorConfig(events: events, validateSchema: false, display: DisplayConfig(enableRowDuplicates: true)))
        let beforeRoot = rootRows(editor).count
        let beforeNested = nestedRows(editor, parentId: dupColRootWithChildren, schemaKey: dupColNestedKey).count
        captured.removeAll()

        _ = editor.duplicateNestedRows(selectedRowIds: [],
                                       quantity: 1,
                                       includeChildren: false,
                                       fieldIdentifier: collectionFieldIdentifier(),
                                       rootSchemaKey: collectionFieldID,
                                       nestedKey: dupColNestedKey,
                                       parentRowId: dupColRootWithChildren)

        XCTAssertEqual(rootRows(editor).count, beforeRoot, "Root rows unchanged")
        XCTAssertEqual(nestedRows(editor, parentId: dupColRootWithChildren, schemaKey: dupColNestedKey).count, beforeNested, "Nested rows unchanged")
        XCTAssertTrue(captured.isEmpty, "No row-create change is emitted for an empty selection")
    }

    // The returned tuple carries one change per copy (keyed by nested insert index) and the full updated root elements array.
    func testDuplicateCollectionNestedRowsReturnValueShape() {
        let editor = documentEditor(document: duplicateCollectionDocument())
        let rootCount = rootRows(editor).count

        let (changes, elements) = editor.duplicateNestedRows(selectedRowIds: [dupColNestedPlainRow],
                                                             quantity: 3,
                                                             includeChildren: false,
                                                             fieldIdentifier: collectionFieldIdentifier(),
                                                             rootSchemaKey: collectionFieldID,
                                                             nestedKey: dupColNestedKey,
                                                             parentRowId: dupColRootWithChildren)

        XCTAssertEqual(changes.count, 3, "One entry per copy")
        XCTAssertEqual(changes.keys.sorted(), [1, 2, 3], "Keys are the consecutive nested insert indexes")
        XCTAssertEqual(elements.count, rootCount, "Returned elements are the root rows (nested growth lives inside them)")
    }

    // Root-row parity: copies are inserted directly after the original root row.
    func testDuplicateCollectionRootRowInsertsCopiesRightAfterOriginal() {
        let editor = documentEditor(document: duplicateCollectionDocument())
        let originalOrder = rootRows(editor).compactMap { $0.id }
        let originalIndex = originalOrder.firstIndex(of: dupColRootWithChildren) ?? 0
        let followerID = originalIndex + 1 < originalOrder.count ? originalOrder[originalIndex + 1] : nil

        _ = editor.duplicateNestedRows(selectedRowIds: [dupColRootWithChildren],
                                       quantity: 2,
                                       includeChildren: false,
                                       fieldIdentifier: collectionFieldIdentifier(),
                                       rootSchemaKey: collectionFieldID,
                                       nestedKey: collectionFieldID,
                                       parentRowId: "")

        let order = rootRows(editor).compactMap { $0.id }
        XCTAssertEqual(order.count, originalOrder.count + 2)
        XCTAssertEqual(order[originalIndex], dupColRootWithChildren, "Original root row stays in place")
        XCTAssertFalse(originalOrder.contains(order[originalIndex + 1]), "Index after original is a new copy")
        XCTAssertFalse(originalOrder.contains(order[originalIndex + 2]), "Second slot after original is a new copy")
        if let followerID = followerID {
            XCTAssertEqual(order[originalIndex + 3], followerID, "Following root row shifted down by the two copies")
        }
    }

    // insertAtEnd: root copies are appended to the end of the root list; the original and its follower stay put.
    func testDuplicateCollectionRootRowInsertAtEndAppendsCopies() {
        let editor = documentEditor(document: duplicateCollectionDocument())
        let originalOrder = rootRows(editor).compactMap { $0.id }
        let originalIndex = originalOrder.firstIndex(of: dupColRootWithChildren) ?? 0
        let followerID = originalIndex + 1 < originalOrder.count ? originalOrder[originalIndex + 1] : nil

        _ = editor.duplicateNestedRows(selectedRowIds: [dupColRootWithChildren],
                                       quantity: 2,
                                       includeChildren: false,
                                       insertAtEnd: true,
                                       fieldIdentifier: collectionFieldIdentifier(),
                                       rootSchemaKey: collectionFieldID,
                                       nestedKey: collectionFieldID,
                                       parentRowId: "")

        let order = rootRows(editor).compactMap { $0.id }
        XCTAssertEqual(order.count, originalOrder.count + 2)
        XCTAssertEqual(order[originalIndex], dupColRootWithChildren, "Original root row stays in place")
        if let followerID = followerID {
            XCTAssertEqual(order[originalIndex + 1], followerID, "Following root row is NOT shifted — copies went to the end")
        }
        let appended = Array(order.suffix(2))
        XCTAssertEqual(Set(appended).count, 2, "Two appended copies have unique ids")
        XCTAssertFalse(appended.contains(where: { originalOrder.contains($0) }), "Appended rows are new copies")
    }

    func testMoveNestedCollectionItemUp() {
        let collectionFieldID = "67ddc52d35de157f6d7ebb63"
        let parentRowId = "67ddc537b7c2fce05d0c8615"
        let nestedKey = "67ddc5c9910a394a1324bfbe"
        
        let document = JoyDoc()
            .setDocument()
            .setFile()
            .setMobileView()
            .setPageFieldInMobileView()
            .setPageField()
            .setCollectionField()
            .setCollectionFieldPosition()
        let documentEditor = self.documentEditor(document: document)
        
        // Get the nested rows from the parent.
        guard let field = documentEditor.field(fieldID: collectionFieldID),
              let parentElement = field.valueToValueElements?.first(where: { $0.id == parentRowId }),
              let children = parentElement.childrens?[nestedKey],
              let nestedRows = children.valueToValueElements,
              nestedRows.count >= 2 else {
            XCTFail("Not enough nested rows for move up test")
            return
        }
        
        // Move the last nested row up.
        let rowIdToMove = nestedRows.last!.id!
        _ = documentEditor.moveNestedRowUp(rowID: rowIdToMove,
                                           fieldIdentifier: FieldIdentifier(fieldID: collectionFieldID, pageID: pageID, fileID: fileID),
                                           rootSchemaKey: collectionFieldID,
                                           nestedKey: nestedKey,
                                           parentRowId: parentRowId)
        
        // Fetch updated nested rows.
        guard let updatedParent = documentEditor.field(fieldID: collectionFieldID)?.valueToValueElements?.first(where: { $0.id == parentRowId }),
              let updatedChildren = updatedParent.childrens?[nestedKey],
              let updatedNestedRows = updatedChildren.valueToValueElements else {
            XCTFail("Updated nested rows not found")
            return
        }
        
        // Verify that the moved row is no longer the last.
        XCTAssertFalse(updatedNestedRows.last!.id == rowIdToMove)
    }
    
    func testMoveNestedCollectionItemDown() {
        let collectionFieldID = "67ddc52d35de157f6d7ebb63"
        let parentRowId = "67ddc537b7c2fce05d0c8615"
        let nestedKey = "67ddc5c9910a394a1324bfbe"
        
        let document = JoyDoc()
            .setDocument()
            .setFile()
            .setMobileView()
            .setPageFieldInMobileView()
            .setPageField()
            .setCollectionField()
            .setCollectionFieldPosition()
        let documentEditor = self.documentEditor(document: document)
        
        // Get the parent's nested rows.
        guard let field = documentEditor.field(fieldID: collectionFieldID),
              let parentElement = field.valueToValueElements?.first(where: { $0.id == parentRowId }),
              let children = parentElement.childrens?[nestedKey],
              let nestedRows = children.valueToValueElements,
              nestedRows.count >= 2 else {
            XCTFail("Not enough nested rows for move down test")
            return
        }
        
        // Move the first nested row down.
        let rowIdToMove = nestedRows.first!.id!
        _ = documentEditor.moveNestedRowDown(rowID: rowIdToMove,
                                             fieldIdentifier: FieldIdentifier(fieldID: collectionFieldID, pageID: pageID, fileID: fileID),
                                             rootSchemaKey: collectionFieldID,
                                             nestedKey: nestedKey,
                                             parentRowId: parentRowId)
        
        // Fetch updated nested rows.
        guard let updatedParent = documentEditor.field(fieldID: collectionFieldID)?.valueToValueElements?.first(where: { $0.id == parentRowId }),
              let updatedChildren = updatedParent.childrens?[nestedKey],
              let updatedNestedRows = updatedChildren.valueToValueElements else {
            XCTFail("Updated nested rows not found")
            return
        }
        
        // Verify that the moved row is no longer the first.
        XCTAssertFalse(updatedNestedRows.first!.id == rowIdToMove)
    }
    
    func testInsertBelowNestedCollectionItem() {
        let collectionFieldID = "67ddc52d35de157f6d7ebb63"
        let parentRowId = "67ddc537b7c2fce05d0c8615"
        let nestedKey = "67ddc5c9910a394a1324bfbe"
        
        let document = JoyDoc()
            .setDocument()
            .setFile()
            .setMobileView()
            .setPageFieldInMobileView()
            .setPageField()
            .setCollectionField()
            .setCollectionFieldPosition()
        let documentEditor = self.documentEditor(document: document)
        
        // Get the parent's nested rows before insertion.
        guard let field = documentEditor.field(fieldID: collectionFieldID),
              let parentElement = field.valueToValueElements?.first(where: { $0.id == parentRowId }),
              let children = parentElement.childrens?[nestedKey],
              let initialNestedRows = children.valueToValueElements else {
            XCTFail("Nested rows not found")
            return
        }
        
        // Insert a new nested row below the first nested row.
        let cellValues: [String: ValueUnion] = ["dummyKey": .string("New Nested Item")]
        guard documentEditor.insertBelowNestedRow(selectedRowID: initialNestedRows.first!.id!,
                                                 cellValues: cellValues,
                                                 fieldIdentifier: FieldIdentifier(fieldID: collectionFieldID, pageID: pageID, fileID: fileID),
                                                 childrenKeys: [nestedKey],
                                                 rootSchemaKey: collectionFieldID,
                                                 nestedKey: nestedKey,
                                                 parentRowId: parentRowId, fieldData: field.valueToValueElements ?? []) != nil else {
            XCTFail("Insertion failed")
            return
        }
        
        // Verify that the nested rows count increased by one.
        guard let updatedParent = documentEditor.field(fieldID: collectionFieldID)?.valueToValueElements?.first(where: { $0.id == parentRowId }),
              let updatedChildren = updatedParent.childrens?[nestedKey],
              let updatedNestedRows = updatedChildren.valueToValueElements else {
            XCTFail("Updated nested rows not found")
            return
        }
        
        XCTAssertEqual(updatedNestedRows.count, initialNestedRows.count + 1)
        
        // Verify that the new nested row is inserted immediately after the selected one.
        if let firstIndex = updatedNestedRows.firstIndex(where: { $0.id == initialNestedRows.first!.id }),
           let newIndex = updatedNestedRows.firstIndex(where: { $0.cells?["dummyKey"] == .string("New Nested Item") }) {
            XCTAssertEqual(newIndex, firstIndex + 1)
        } else {
            XCTFail("New nested item not found in expected position")
        }
    }
    
    func testBulkEditNestedCollection() async {
        let collectionFieldID = "67ddc52d35de157f6d7ebb63"
        let parentRowId = "67ddc537b7c2fce05d0c8615"
        let nestedKey = "67ddc5c9910a394a1324bfbe"
        
        let document = JoyDoc()
            .setDocument()
            .setFile()
            .setMobileView()
            .setPageFieldInMobileView()
            .setPageField()
            .setCollectionField()
            .setCollectionFieldPosition()
        let documentEditor = self.documentEditor(document: document)
        
        // Get the parent's nested rows.
        guard let field = documentEditor.field(fieldID: collectionFieldID),
              let parentElement = field.valueToValueElements?.first(where: { $0.id == parentRowId }),
              let children = parentElement.childrens?[nestedKey],
              let initialNestedRows = children.valueToValueElements else {
            XCTFail("Nested rows not found")
            return
        }
        
        // Bulk edit: update a specific cell for all nested rows.
        let changes: [String: ValueUnion] = ["67ddc5adbb96a9b9f9ff1480": .string("Updated Nested")]
        var newChanges: [String: [String: ValueUnion]] = [:]
        let nestedRowIds = initialNestedRows.map { $0.id! }
        for nestedRowId in nestedRowIds {
            newChanges[nestedRowId] = changes
        }
        _ = documentEditor.bulkEditForNested(changes: newChanges,
                                            selectedRows: nestedRowIds,
                                            fieldIdentifier: FieldIdentifier(fieldID: collectionFieldID, pageID: pageID, fileID: fileID),
                                            parentRowId: parentRowId,
                                            nestedKey: nestedKey,
                                            rootSchemaKey: collectionFieldID,
                                                   isRootRow: false,
                                                   fieldvalue: field.valueToValueElements ?? [])
        // Fetch the nested rows again.
        guard let updatedParent = documentEditor.field(fieldID: collectionFieldID)?.valueToValueElements?.first(where: { $0.id == parentRowId }),
              let updatedChildren = updatedParent.childrens?[nestedKey],
              let updatedNestedRows = updatedChildren.valueToValueElements else {
            XCTFail("Updated nested rows not found")
            return
        }
        
        for row in updatedNestedRows {
            XCTAssertEqual(row.cells?["67ddc5adbb96a9b9f9ff1480"], .string("Updated Nested"))
        }
    }
    
    func testCollectionFieldConditionalLogicShow() {
        // Create a document with a collection field.
        let document = JoyDoc()
            .setDocument()
            .setFile()
            .setMobileView()
            .setPageFieldInMobileView()
            .setPageField()
            .setCollectionField()
            .setCollectionFieldPosition()
        
        // Define a logic dictionary that should show the schema.
        let logicDict: [String: Any] = [
            "action": "hide",
            "eval": "or",
            "conditions": [
                [
                    "schema": "collectionSchemaId",
                    "column": "67ddc4db157f14f67da0616a",
                    "value": "joyfill",
                    "condition": "="
                ],
                [
                    "schema": "collectionSchemaId",
                    "column": "67ddc4db898e2fb0ad3a8d19",
                    "value": "67ddc4db77b4a1f62ae14cbd",
                    "condition": "="
                ]
            ],
            "_id": "test_logic_show_id"
        ]
        
        guard let logic = Logic(field: logicDict) else {
            XCTFail("Failed to create Logic instance for show action")
            return
        }
        
        // Update the document by setting conditional logic in the collection field.
        let updatedDoc = document.setConditionalLogicInCollectionField(schemaKey: "67ddc5c9910a394a1324bfbe", logic: logic)
        
        // Obtain the DocumentEditor.
        let editor = documentEditor(document: updatedDoc)
        
        // For testing, we use the first value element's row id as our row of interest.
        guard let field = editor.field(fieldID: collectionFieldID),
              let valueElements = field.valueToValueElements,
              let firstRowID = valueElements.first?.id else {
            XCTFail("Collection field or its value elements not found")
            return
        }
        
        // Create a RowSchemaID for the root schema key (here assumed to be "collectionSchemaId")
        let rowSchemaID = RowSchemaID(rowID: firstRowID, schemaID: "67ddc5c9910a394a1324bfbe")
        let isVisible = editor.shouldShowSchema(for: collectionFieldID, rowSchemaID: rowSchemaID)
        
        XCTAssertEqual(isVisible, false)
    }
    
    func testCollectionFieldConditionalLogicHide() {
        let document = JoyDoc()
            .setDocument()
            .setFile()
            .setMobileView()
            .setPageFieldInMobileView()
            .setPageField()
            .setCollectionField()
            .setCollectionFieldPosition()
        
        let logicDict: [String: Any] = [
            "action": "hide",
            "eval": "and",
            "conditions": [
                [
                    "schema": "collectionSchemaId",
                    "column": "67ddc4db157f14f67da0616a",
                    "value": "",
                    "condition": "="
                ]
            ],
            "_id": "test_logic_hide_id"
        ]
        
        guard let logic = Logic(field: logicDict) else {
            XCTFail("Failed to create Logic instance for hide action")
            return
        }
        
        let updatedDoc = document.setConditionalLogicInCollectionField(schemaKey: "67ddc5c9910a394a1324bfbe", logic: logic)
        let editor = documentEditor(document: updatedDoc)
        
        guard let field = editor.field(fieldID: collectionFieldID),
              let valueElements = field.valueToValueElements,
              let firstRowID = valueElements.first?.id else {
            XCTFail("Collection field or its value elements not found")
            return
        }
        //first row text cell value is nil
        let rowSchemaID = RowSchemaID(rowID: firstRowID, schemaID: "67ddc5c9910a394a1324bfbe")
        let shouldShow = editor.shouldShowSchema(for: collectionFieldID, rowSchemaID: rowSchemaID)
        XCTAssertEqual(shouldShow, true)
    }
    
    func testCollectionFieldConditionalLogicNil() {
        let document = JoyDoc()
            .setDocument()
            .setFile()
            .setMobileView()
            .setPageFieldInMobileView()
            .setPageField()
            .setCollectionField()
            .setCollectionFieldPosition()
        
        // Call with nil logic.
        let updatedDoc = document.setConditionalLogicInCollectionField(schemaKey: "collectionSchemaId", logic: nil)
        let editor = documentEditor(document: updatedDoc)
        
        // Use the first value element's row id for testing.
        guard let field = editor.field(fieldID: collectionFieldID),
              let valueElements = field.valueToValueElements,
              let firstRowID = valueElements.first?.id else {
            XCTFail("Collection field or its value elements not found")
            return
        }
        
        let rowSchemaID = RowSchemaID(rowID: firstRowID, schemaID: "collectionSchemaId")
        let isVisible = editor.shouldShowSchema(for: collectionFieldID, rowSchemaID: rowSchemaID)
        
        // With nil logic applied, we expect the default (visible) behavior.
        XCTAssertTrue(isVisible, "When nil logic is passed, the collection schema should default to visible.")
    }
    
    // MARK: - Conditional Logic Tests on Collection Schema
    
    func testConditionalLogicOnRootSchemaKey_Show() {
        // Create a document with a collection field.
        let document = JoyDoc()
            .setDocument()
            .setFile()
            .setMobileView()
            .setPageFieldInMobileView()
            .setPageField()
            .setCollectionField()
            .setCollectionFieldPosition()
        
        // Define a logic that would mark the root schema as visible (action: "show").
        let logicDict: [String: Any] = [
            "action": "show",
            "eval": "or",
            "conditions": [
                [
                    "schema": "collectionSchemaId",
                    "column": "67ddc4db157f14f67da0616a",
                    "value": "joyfill",
                    "condition": "="
                ]
            ],
            "_id": "logic_root_show"
        ]
        guard let logic = Logic(field: logicDict) else {
            XCTFail("Failed to create Logic instance.")
            return
        }
        
        // Apply the logic on the root schema key.
        let updatedDoc = document.setConditionalLogicInCollectionField(schemaKey: "67ddc5c9910a394a1324bfbe", logic: logic)
        let editor = documentEditor(document: updatedDoc)
        
        // For testing, use the first row of the collection value.
        guard let field = editor.field(fieldID: collectionFieldID),
              let valueElements = field.valueToValueElements,
              let firstRowID = valueElements.first?.id else {
            XCTFail("Collection field or value elements not found.")
            return
        }
        
        let rowSchemaID = RowSchemaID(rowID: firstRowID, schemaID: "67ddc5c9910a394a1324bfbe")
        let isVisible = editor.shouldShowSchema(for: collectionFieldID, rowSchemaID: rowSchemaID)
        XCTAssertTrue(isVisible, "The root schema should be visible for 'show' logic.")
    }
    
    func testConditionalLogicOnChildSchemaKey_Hide() {
        // Create a document with a collection field.
        let document = JoyDoc()
            .setDocument()
            .setFile()
            .setMobileView()
            .setPageFieldInMobileView()
            .setPageField()
            .setCollectionField()
            .setCollectionFieldPosition()
        
        // Define a logic that would mark a child schema as hidden (action: "hide").
        let logicDict: [String: Any] = [
            "action": "hide",
            "eval": "and",
            "conditions": [
                [
                    "schema": "67ddc5c9910a394a1324bfbe",
                    "column": "67ddc4db157f14f67da0616a",
                    "value": "",
                    "condition": "="
                ]
            ],
            "_id": "logic_child_hide"
        ]
        guard let logic = Logic(field: logicDict) else {
            XCTFail("Failed to create Logic instance for child hide logic.")
            return
        }
        
        // Apply the logic on the child schema key.
        let updatedDoc = document.setConditionalLogicInCollectionField(schemaKey: "67ddc5c9910a394a1324bfbe", logic: logic)
        let editor = documentEditor(document: updatedDoc)
        
        guard let field = editor.field(fieldID: collectionFieldID),
              let valueElements = field.valueToValueElements,
              let firstRowID = valueElements.first?.id else {
            XCTFail("Collection field or its value elements not found.")
            return
        }
        
        // In this test, note that the logic is applied to the child schema key.
        // We check the visibility of the root schema ("collectionSchemaId") remains unaffected.
        let rootRowSchemaID = RowSchemaID(rowID: firstRowID, schemaID: "collectionSchemaId")
        let isRootVisible = editor.shouldShowSchema(for: collectionFieldID, rowSchemaID: rootRowSchemaID)
        // Assuming default behavior is visible at root.
        XCTAssertTrue(isRootVisible, "The root schema should remain visible.")
        
        // Now check the child schema key.
        let childRowSchemaID = RowSchemaID(rowID: firstRowID, schemaID: "67ddc5c9910a394a1324bfbe")
        let isChildVisible = editor.shouldShowSchema(for: collectionFieldID, rowSchemaID: childRowSchemaID)
        XCTAssertEqual(isChildVisible, true)
    }
    
    func testConditionalLogicWithNilLogic() {
        // Create a document with a collection field.
        let document = JoyDoc()
            .setDocument()
            .setFile()
            .setMobileView()
            .setPageFieldInMobileView()
            .setPageField()
            .setCollectionField()
            .setCollectionFieldPosition()
        
        // Apply nil logic on the root schema key.
        let updatedDoc = document.setConditionalLogicInCollectionField(schemaKey: "collectionSchemaId", logic: nil)
        let editor = documentEditor(document: updatedDoc)
        
        guard let field = editor.field(fieldID: collectionFieldID),
              let valueElements = field.valueToValueElements,
              let firstRowID = valueElements.first?.id else {
            XCTFail("Collection field or its value elements not found.")
            return
        }
        
        // With nil logic, default behavior should prevail (assume visible).
        let rowSchemaID = RowSchemaID(rowID: firstRowID, schemaID: "collectionSchemaId")
        let isVisible = editor.shouldShowSchema(for: collectionFieldID, rowSchemaID: rowSchemaID)
        XCTAssertTrue(isVisible, "With nil logic, the schema should default to visible.")
    }
    
    func testConditionalLogicOnNonexistentSchemaKey() {
        // Create a document with a collection field.
        let document = JoyDoc()
            .setDocument()
            .setFile()
            .setMobileView()
            .setPageFieldInMobileView()
            .setPageField()
            .setCollectionField()
            .setCollectionFieldPosition()
        
        // Define a logic for a schema key that does not exist.
        let logicDict: [String: Any] = [
            "action": "hide",
            "eval": "and",
            "conditions": [
                [
                    "schema": "nonexistentSchemaKey",
                    "column": "someColumnID",
                    "value": "anyValue",
                    "condition": "="
                ]
            ],
            "_id": "logic_nonexistent"
        ]
        guard let logic = Logic(field: logicDict) else {
            XCTFail("Failed to create Logic instance for nonexistent schema key.")
            return
        }
        
        // Apply logic on a nonexistent schema key. In this case, nothing should change.
        let updatedDoc = document.setConditionalLogicInCollectionField(schemaKey: "nonexistentSchemaKey", logic: logic)
        let editor = documentEditor(document: updatedDoc)
        
        // Use the root schema key to test default behavior.
        guard let field = editor.field(fieldID: collectionFieldID),
              let valueElements = field.valueToValueElements,
              let firstRowID = valueElements.first?.id else {
            XCTFail("Collection field or its value elements not found.")
            return
        }
        
        let rowSchemaID = RowSchemaID(rowID: firstRowID, schemaID: "collectionSchemaId")
        let isVisible = editor.shouldShowSchema(for: collectionFieldID, rowSchemaID: rowSchemaID)
        // Expecting default visible (unchanged) since our logic was applied to a key that doesn't exist.
        XCTAssertTrue(isVisible, "Applying logic on a nonexistent schema key should not affect default visibility.")
    }
    
    func testCollectionFieldConditionalLogicWithGreaterThanOperator() {
        let document = JoyDoc()
            .setDocument()
            .setFile()
            .setMobileView()
            .setPageFieldInMobileView()
            .setPageField()
            .setCollectionField()
            .setCollectionFieldPosition()
        
        let logicDict: [String: Any] = [
            "action": "hide",
            "eval": "and",
            "conditions": [
                [
                    "schema": "collectionSchemaId",
                    "column": "67ddc59c4aba2df34a6dd1c4",
                    "value": ValueUnion.double(100),
                    "condition": ">"
                ]
            ],
            "_id": "test_logic_gt"
        ]
        
        guard let logic = Logic(field: logicDict) else {
            XCTFail("Failed to create Logic instance")
            return
        }
        
        let updatedDoc = document.setConditionalLogicInCollectionField(schemaKey: "67ddc5c9910a394a1324bfbe", logic: logic)
        let editor = documentEditor(document: updatedDoc)
        
        guard let field = editor.field(fieldID: collectionFieldID),
              let valueElements = field.valueToValueElements,
              let firstRowID = valueElements.first?.id else {
            XCTFail("Collection field or its value elements not found")
            return
        }
        
        let rowSchemaID = RowSchemaID(rowID: firstRowID, schemaID: "67ddc5c9910a394a1324bfbe")
        let isVisible = editor.shouldShowSchema(for: collectionFieldID, rowSchemaID: rowSchemaID)
        
        XCTAssertEqual(isVisible, false)
    }
    
    func testCollectionFieldConditionalLogicWithNotEqualsOperator() {
        let document = JoyDoc()
            .setDocument()
            .setFile()
            .setMobileView()
            .setPageFieldInMobileView()
            .setPageField()
            .setCollectionField()
            .setCollectionFieldPosition()
        
        let logicDict: [String: Any] = [
            "action": "hide",
            "eval": "and",
            "conditions": [
                [
                    "schema": "collectionSchemaId",
                    "column": "67ddc4db157f14f67da0616a",
                    "value": "hideMe",
                    "condition": "!="
                ]
            ],
            "_id": "test_logic_neq"
        ]
        
        guard let logic = Logic(field: logicDict) else {
            XCTFail("Failed to create Logic instance")
            return
        }
        
        let updatedDoc = document.setConditionalLogicInCollectionField(schemaKey: "67ddc5c9910a394a1324bfbe", logic: logic)
        let editor = documentEditor(document: updatedDoc)
        
        guard let field = editor.field(fieldID: collectionFieldID),
              let valueElements = field.valueToValueElements,
              let firstRowID = valueElements.first?.id else {
            XCTFail("Collection field or its value elements not found")
            return
        }
        
        let rowSchemaID = RowSchemaID(rowID: firstRowID, schemaID: "67ddc5c9910a394a1324bfbe")
        let isVisible = editor.shouldShowSchema(for: collectionFieldID, rowSchemaID: rowSchemaID)
        
        XCTAssertEqual(isVisible, false)
    }
    
    func testCollectionConditionalLogicContainsOperator() {
        let document = JoyDoc()
            .setDocument()
            .setFile()
            .setMobileView()
            .setPageFieldInMobileView()
            .setPageField()
            .setCollectionField()
            .setCollectionFieldPosition()

        let logicDict: [String: Any] = [
            "action": "hide",
            "eval": "and",
            "conditions": [
                [
                    "schema": "collectionSchemaId",
                    "column": "67ddc4db157f14f67da0616a",
                    "value": "joy",
                    "condition": "?="
                ]
            ],
            "_id": "test_logic_contains"
        ]

        guard let logic = Logic(field: logicDict) else { XCTFail("Logic creation failed"); return }
        let updatedDoc = document.setConditionalLogicInCollectionField(schemaKey: "67ddc5c9910a394a1324bfbe", logic: logic)
        let editor = documentEditor(document: updatedDoc)

        guard let field = editor.field(fieldID: collectionFieldID),
              let valueElements = field.valueToValueElements,
              let firstRowID = valueElements.first?.id else {
            XCTFail("Collection field or its value elements not found")
            return
        }

        let rowSchemaID = RowSchemaID(rowID: firstRowID, schemaID: "67ddc5c9910a394a1324bfbe")
        let isVisible = editor.shouldShowSchema(for: collectionFieldID, rowSchemaID: rowSchemaID)
        XCTAssertEqual(isVisible, false)
    }
    
    func testCollectionConditionalLogicLessThanOperator() {
        let document = JoyDoc()
            .setDocument()
            .setFile()
            .setMobileView()
            .setPageFieldInMobileView()
            .setPageField()
            .setCollectionField()
            .setCollectionFieldPosition()

        let logicDict: [String: Any] = [
            "action": "hide",
            "eval": "and",
            "conditions": [
                [
                    "schema": "collectionSchemaId",
                    "column": "67ddc59c4aba2df34a6dd1c4",
                    "value": ValueUnion.double(500),
                    "condition": "<"
                ]
            ],
            "_id": "test_logic_less_than"
        ]

        guard let logic = Logic(field: logicDict) else { XCTFail("Logic creation failed"); return }
        let updatedDoc = document.setConditionalLogicInCollectionField(schemaKey: "67ddc5c9910a394a1324bfbe", logic: logic)
        let editor = documentEditor(document: updatedDoc)

        guard let field = editor.field(fieldID: collectionFieldID),
              let valueElements = field.valueToValueElements,
              let firstRowID = valueElements.first?.id else {
            XCTFail("Collection field or its value elements not found")
            return
        }

        let rowSchemaID = RowSchemaID(rowID: firstRowID, schemaID: "67ddc5c9910a394a1324bfbe")
        let isVisible = editor.shouldShowSchema(for: collectionFieldID, rowSchemaID: rowSchemaID)
        XCTAssertEqual(isVisible, false)
    }
    
    func testCollectionConditionalLogicIsNullOperator() {
        let document = JoyDoc()
            .setDocument()
            .setFile()
            .setMobileView()
            .setPageFieldInMobileView()
            .setPageField()
            .setCollectionField()
            .setCollectionFieldPosition()

        let logicDict: [String: Any] = [
            "action": "hide",
            "eval": "and",
            "conditions": [
                [
                    "schema": "collectionSchemaId",
                    "column": "67ddc5981816e52ad55b71e6",
                    "condition": "null="
                ]
            ],
            "_id": "test_logic_is_null"
        ]

        guard let logic = Logic(field: logicDict) else { XCTFail("Logic creation failed"); return }
        let updatedDoc = document.setConditionalLogicInCollectionField(schemaKey: "67ddc5c9910a394a1324bfbe", logic: logic)
        let editor = documentEditor(document: updatedDoc)

        guard let field = editor.field(fieldID: collectionFieldID),
              let valueElements = field.valueToValueElements,
              let firstRowID = valueElements.first?.id else {
            XCTFail("Collection field or its value elements not found")
            return
        }

        let rowSchemaID = RowSchemaID(rowID: firstRowID, schemaID: "67ddc5c9910a394a1324bfbe")
        let isVisible = editor.shouldShowSchema(for: collectionFieldID, rowSchemaID: rowSchemaID)
        XCTAssertEqual(isVisible, false)
    }
    
    func testCollectionConditionalLogicIsNotNullOperator() {
        let document = JoyDoc()
            .setDocument()
            .setFile()
            .setMobileView()
            .setPageFieldInMobileView()
            .setPageField()
            .setCollectionField()
            .setCollectionFieldPosition()

        let logicDict: [String: Any] = [
            "action": "hide",
            "eval": "and",
            "conditions": [
                [
                    "schema": "collectionSchemaId",
                    "column": "67ddc59c4aba2df34a6dd1c4",
                    "condition": "*="
                ]
            ],
            "_id": "test_logic_is_not_null"
        ]

        guard let logic = Logic(field: logicDict) else { XCTFail("Logic creation failed"); return }
        let updatedDoc = document.setConditionalLogicInCollectionField(schemaKey: "67ddc5c9910a394a1324bfbe", logic: logic)
        let editor = documentEditor(document: updatedDoc)

        guard let field = editor.field(fieldID: collectionFieldID),
              let valueElements = field.valueToValueElements,
              let firstRowID = valueElements.first?.id else {
            XCTFail("Collection field or its value elements not found")
            return
        }

        let rowSchemaID = RowSchemaID(rowID: firstRowID, schemaID: "67ddc5c9910a394a1324bfbe")
        let isVisible = editor.shouldShowSchema(for: collectionFieldID, rowSchemaID: rowSchemaID)
        
        XCTAssertEqual(isVisible, false)
    }

    // MARK: - Nested Schema Visibility Map (buildSchemaMap)

    // The tests above all assert against `valueElements.first`, whose `children` is
    // empty in the shared fixture. The cases below cover rows that DO hold child data:
    // their declared sibling schemas still have to be evaluated, because the collection
    // view walks the declared children when expanding a row, and an unmapped schema
    // reads back as visible.

    private var visibilityRootSchemaKey: String { "collectionSchemaId" }
    private var visibilityTypeColumnID: String { "multiselect1" }
    private var visibilityOptionA: String { "option_a" }
    private var visibilityOptionB: String { "option_b" }
    private var visibilityPopulatedSchemaID: String { "schema_populated" }
    private var visibilityMatchingSchemaID: String { "schema_matching" }
    private var visibilityNonMatchingSchemaID: String { "schema_nonmatch" }
    private var visibilityParentRowID: String { "row_001" }
    private var visibilityNestedRowID: String { "nested_row_001" }

    private func visibilityTypeColumn() -> [String: Any] {
        [
            "_id": visibilityTypeColumnID,
            "type": "multiSelect",
            "title": "Type",
            "width": 0,
            "multi": true,
            "identifier": "properties_type",
            "options": [
                ["_id": visibilityOptionA, "value": "A"],
                ["_id": visibilityOptionB, "value": "B"]
            ]
        ]
    }

    private func visibilityTextColumn(id: String) -> [String: Any] {
        ["_id": id, "type": "text", "title": "Text", "width": 0, "identifier": "field_column_\(id)"]
    }

    /// A child schema hidden by default and revealed when the parent row's type column
    /// equals `optionID` — the shape used by the NFPA-style inspection templates.
    private func visibilityHiddenChildSchema(
        title: String,
        optionID: String,
        parentSchemaKey: String,
        action: String = "show"
    ) -> [String: Any] {
        [
            "title": title,
            "hidden": true,
            "children": [String](),
            "tableColumns": [visibilityTextColumn(id: "col_\(optionID)_\(action)")],
            "logic": [
                "action": action,
                "eval": "or",
                "conditions": [
                    [
                        "condition": "=",
                        "value": optionID,
                        "column": visibilityTypeColumnID,
                        "schema": parentSchemaKey
                    ]
                ]
            ]
        ]
    }

    /// Root schema declaring three children; only one of them ever holds row data.
    private func visibilitySchema() -> [String: Any] {
        [
            visibilityRootSchemaKey: [
                "root": true,
                "title": "",
                "children": [visibilityPopulatedSchemaID, visibilityMatchingSchemaID, visibilityNonMatchingSchemaID],
                "tableColumns": [visibilityTypeColumn()]
            ],
            visibilityPopulatedSchemaID: [
                "title": "Populated",
                "children": [String](),
                "tableColumns": [visibilityTextColumn(id: "col_nested")]
            ],
            visibilityMatchingSchemaID: visibilityHiddenChildSchema(
                title: "Matching",
                optionID: visibilityOptionA,
                parentSchemaKey: visibilityRootSchemaKey
            ),
            visibilityNonMatchingSchemaID: visibilityHiddenChildSchema(
                title: "Non matching",
                optionID: visibilityOptionB,
                parentSchemaKey: visibilityRootSchemaKey
            )
        ]
    }

    /// A root row selecting `optionA`, carrying child data for the populated schema only.
    private func visibilityParentRow(
        rowID: String? = nil,
        selecting optionID: String? = nil,
        nestedChildren: [String: Any] = [:],
        populatedRows: [[String: Any]]? = nil
    ) -> [String: Any] {
        let nestedRow: [String: Any] = [
            "_id": visibilityNestedRowID,
            "deleted": false,
            "cells": ["col_nested": "value"],
            "children": nestedChildren
        ]
        return [
            "_id": rowID ?? visibilityParentRowID,
            "deleted": false,
            "cells": [visibilityTypeColumnID: [optionID ?? visibilityOptionA]],
            "children": [
                visibilityPopulatedSchemaID: ["value": populatedRows ?? [nestedRow]]
            ]
        ]
    }

    private func visibilityCollectionField(schema: [String: Any], rows: [[String: Any]]) -> JoyDocField {
        var field = JoyDocField()
        field.type = "collection"
        field.id = collectionFieldID
        field.identifier = "field_\(collectionFieldID)"
        field.title = "Collection"
        field.description = ""
        field.file = fileID
        field.dictionary["schema"] = schema
        field.value = .valueElementArray(rows.map { ValueElement(dictionary: $0) })
        return field
    }

    private func visibilityEditor(schema: [String: Any], rows: [[String: Any]]) -> DocumentEditor {
        var document = JoyDoc()
            .setDocument()
            .setFile()
            .setMobileView()
            .setPageFieldInMobileView()
            .setPageField()
        document.fields.append(visibilityCollectionField(schema: schema, rows: rows))
        document = document.setFieldPositionToPage(pageId: pageID, idAndTypes: [collectionFieldID: .collection])
        return documentEditor(document: document)
    }

    private func visibilityShouldShow(_ editor: DocumentEditor, rowID: String, schemaID: String) -> Bool {
        editor.shouldShowSchema(
            for: collectionFieldID,
            rowSchemaID: RowSchemaID(rowID: rowID, schemaID: schemaID)
        )
    }

    /// Regression: a declared sibling with no data on the row must still be evaluated.
    /// The map used to be built only from the keys present in `children`, so this hidden
    /// schema had no entry and the read-side default made it visible.
    func testSiblingSchemaWithoutRowDataStaysHiddenWhenLogicDoesNotMatch() {
        let editor = visibilityEditor(schema: visibilitySchema(), rows: [visibilityParentRow()])

        XCTAssertFalse(
            visibilityShouldShow(editor, rowID: visibilityParentRowID, schemaID: visibilityNonMatchingSchemaID),
            "Schema is hidden and its show condition (type == B) does not match the row (type == A)"
        )
    }

    /// The matching sibling — also without data — must be revealed by its logic.
    func testSiblingSchemaWithoutRowDataIsShownWhenLogicMatches() {
        let editor = visibilityEditor(schema: visibilitySchema(), rows: [visibilityParentRow()])

        XCTAssertTrue(
            visibilityShouldShow(editor, rowID: visibilityParentRowID, schemaID: visibilityMatchingSchemaID),
            "Schema's show condition (type == A) matches the row"
        )
    }

    /// The schema that does hold data keeps working as before.
    func testPopulatedChildSchemaRemainsVisible() {
        let editor = visibilityEditor(schema: visibilitySchema(), rows: [visibilityParentRow()])

        XCTAssertTrue(
            visibilityShouldShow(editor, rowID: visibilityParentRowID, schemaID: visibilityPopulatedSchemaID),
            "Schema without logic and without a hidden flag is visible"
        )
    }

    /// A row with no children at all already worked; keep it covered so the two paths
    /// cannot drift apart again.
    func testRowWithoutAnyChildrenEvaluatesAllDeclaredSchemas() {
        let row: [String: Any] = [
            "_id": visibilityParentRowID,
            "deleted": false,
            "cells": [visibilityTypeColumnID: [visibilityOptionA]],
            "children": [String: Any]()
        ]
        let editor = visibilityEditor(schema: visibilitySchema(), rows: [row])

        XCTAssertTrue(visibilityShouldShow(editor, rowID: visibilityParentRowID, schemaID: visibilityMatchingSchemaID))
        XCTAssertFalse(visibilityShouldShow(editor, rowID: visibilityParentRowID, schemaID: visibilityNonMatchingSchemaID))
    }

    /// The same gap existed at every nesting level: a nested row's declared children
    /// were only mapped when they already had data.
    func testNestedRowDeclaredChildrenAreEvaluated() {
        let grandChildID = "schema_grandchild"
        var schema = visibilitySchema()
        schema[visibilityPopulatedSchemaID] = [
            "title": "Populated",
            "children": [grandChildID],
            "tableColumns": [visibilityTextColumn(id: "col_nested"), visibilityTypeColumn()]
        ]
        schema[grandChildID] = visibilityHiddenChildSchema(
            title: "Grandchild",
            optionID: visibilityOptionB,
            parentSchemaKey: visibilityPopulatedSchemaID
        )

        let editor = visibilityEditor(schema: schema, rows: [visibilityParentRow()])

        XCTAssertFalse(
            visibilityShouldShow(editor, rowID: visibilityNestedRowID, schemaID: grandChildID),
            "Nested row does not select option B, so its hidden grandchild schema stays hidden"
        )
    }

    /// Defensive: child data under a schema the parent does not declare is still
    /// evaluated rather than dropped from the map.
    func testUndeclaredChildDataIsStillEvaluated() {
        var schema = visibilitySchema()
        schema[visibilityRootSchemaKey] = [
            "root": true,
            "title": "",
            "children": [visibilityMatchingSchemaID, visibilityNonMatchingSchemaID], // populated schema omitted
            "tableColumns": [visibilityTypeColumn()]
        ]

        let editor = visibilityEditor(schema: schema, rows: [visibilityParentRow()])

        XCTAssertTrue(visibilityShouldShow(editor, rowID: visibilityParentRowID, schemaID: visibilityPopulatedSchemaID))
        XCTAssertFalse(visibilityShouldShow(editor, rowID: visibilityParentRowID, schemaID: visibilityNonMatchingSchemaID))
    }

    /// A hidden schema carrying no logic at all must stay hidden on a row that has
    /// child data — there is nothing to reveal it.
    func testHiddenSchemaWithoutLogicStaysHiddenOnRowWithChildren() {
        let plainHiddenID = "schema_plain_hidden"
        var schema = visibilitySchema()
        schema[visibilityRootSchemaKey] = [
            "root": true,
            "title": "",
            "children": [visibilityPopulatedSchemaID, plainHiddenID],
            "tableColumns": [visibilityTypeColumn()]
        ]
        schema[plainHiddenID] = [
            "title": "Plain hidden",
            "hidden": true,
            "children": [String](),
            "tableColumns": [visibilityTextColumn(id: "col_plain")]
        ]

        let editor = visibilityEditor(schema: schema, rows: [visibilityParentRow()])

        XCTAssertFalse(visibilityShouldShow(editor, rowID: visibilityParentRowID, schemaID: plainHiddenID))
    }

    /// A `hide` action on a sibling without data must be honoured too.
    func testHideActionOnSiblingSchemaWithoutRowData() {
        let hideSchemaID = "schema_hide"
        var schema = visibilitySchema()
        schema[visibilityRootSchemaKey] = [
            "root": true,
            "title": "",
            "children": [visibilityPopulatedSchemaID, hideSchemaID],
            "tableColumns": [visibilityTypeColumn()]
        ]
        // Visible by default, hidden when the row selects option A — which it does.
        schema[hideSchemaID] = [
            "title": "Hide on A",
            "hidden": false,
            "children": [String](),
            "tableColumns": [visibilityTextColumn(id: "col_hide")],
            "logic": [
                "action": "hide",
                "eval": "or",
                "conditions": [
                    [
                        "condition": "=",
                        "value": visibilityOptionA,
                        "column": visibilityTypeColumnID,
                        "schema": visibilityRootSchemaKey
                    ]
                ]
            ]
        ]

        let editor = visibilityEditor(schema: schema, rows: [visibilityParentRow()])

        XCTAssertFalse(visibilityShouldShow(editor, rowID: visibilityParentRowID, schemaID: hideSchemaID))
    }

    /// A child entry present in the data but holding an empty row array is still a row
    /// with children, so its siblings must not fall back to visible.
    func testChildSchemaWithEmptyRowArrayStillEvaluatesSiblings() {
        let row: [String: Any] = [
            "_id": visibilityParentRowID,
            "deleted": false,
            "cells": [visibilityTypeColumnID: [visibilityOptionA]],
            "children": [visibilityPopulatedSchemaID: ["value": [[String: Any]]()]]
        ]
        let editor = visibilityEditor(schema: visibilitySchema(), rows: [row])

        XCTAssertTrue(visibilityShouldShow(editor, rowID: visibilityParentRowID, schemaID: visibilityMatchingSchemaID))
        XCTAssertFalse(visibilityShouldShow(editor, rowID: visibilityParentRowID, schemaID: visibilityNonMatchingSchemaID))
    }

    /// Each row is evaluated against its own cells: two rows selecting different
    /// options must resolve the same schema differently.
    func testSchemaVisibilityIsEvaluatedPerRow() {
        let secondRowID = "row_002"
        let rows = [
            visibilityParentRow(),
            visibilityParentRow(
                rowID: secondRowID,
                selecting: visibilityOptionB,
                populatedRows: [["_id": "nested_row_002", "deleted": false, "cells": [String: Any](), "children": [String: Any]()]]
            )
        ]
        let editor = visibilityEditor(schema: visibilitySchema(), rows: rows)

        XCTAssertTrue(visibilityShouldShow(editor, rowID: visibilityParentRowID, schemaID: visibilityMatchingSchemaID))
        XCTAssertFalse(visibilityShouldShow(editor, rowID: visibilityParentRowID, schemaID: visibilityNonMatchingSchemaID))

        XCTAssertFalse(visibilityShouldShow(editor, rowID: secondRowID, schemaID: visibilityMatchingSchemaID))
        XCTAssertTrue(visibilityShouldShow(editor, rowID: secondRowID, schemaID: visibilityNonMatchingSchemaID))
    }

    /// The shared fixture's second row is the one that carries child data, and no test
    /// above asserts against it. Its nested and grand-nested rows must be mapped.
    func testFixtureRowWithChildrenMapsNestedAndGrandNestedSchemas() {
        let document = JoyDoc()
            .setDocument()
            .setFile()
            .setMobileView()
            .setPageFieldInMobileView()
            .setPageField()
            .setCollectionField()
            .setCollectionFieldPosition()
        let editor = documentEditor(document: document)

        // Row 2 of the fixture holds children for both declared child schemas.
        let rowWithChildren = "67ddc537b7c2fce05d0c8615"
        XCTAssertTrue(visibilityShouldShow(editor, rowID: rowWithChildren, schemaID: "67ddc5c9910a394a1324bfbe"))
        XCTAssertTrue(visibilityShouldShow(editor, rowID: rowWithChildren, schemaID: "67ddcf4f622984fb4518cbc2"))

        // A nested row of that row declares a grandchild schema.
        let nestedRow = "67ddd191ab6a428ea69c77ad"
        XCTAssertTrue(visibilityShouldShow(editor, rowID: nestedRow, schemaID: "67ddc5f5c2477e8457956fb4"))
    }

    // MARK: - clearHiddenColumnsOnDuplicate

    /// Builds a JoyDoc from JSON the same way real documents load, so cells/children are ValueUnion-backed.
    private func docFromJSON(_ json: String) -> JoyDoc {
        let data = json.data(using: .utf8)!
        let dict = try! JSONSerialization.jsonObject(with: data) as! [String: Any]
        return JoyDoc(dictionary: dict)
    }

    private func clearDupEditor(_ document: JoyDoc, clear: Bool, events: FormChangeEvent? = nil) -> DocumentEditor {
        DocumentEditor(document: document, config: DocumentEditorConfig(events: events, validateSchema: false, display: DisplayConfig(enableRowDuplicates: true, clearHiddenColumnsOnDuplicate: clear)))
    }

    private var clearTableFieldID: String { "tableF" }
    private var clearCollectionFieldID: String { "colF" }

    /// Table with one row covering every column case. Logic column is driven by text field `driver` == "hide".
    private func clearHiddenTableDoc() -> JoyDoc {
        docFromJSON("""
        {
          "_id": "doc1",
          "files": [{
            "_id": "66a0fdb2acd89d30121053b9",
            "pageOrder": ["66aa286569ad25c65517385e"],
            "pages": [{
              "_id": "66aa286569ad25c65517385e",
              "name": "P1",
              "fieldPositions": [
                {"_id": "fpDriver", "type": "text", "field": "driver"},
                {"_id": "fpTable", "type": "table", "field": "tableF"}
              ]
            }]
          }],
          "fields": [
            {"_id": "driver", "type": "text", "identifier": "field_driver", "value": "hide", "file": "66a0fdb2acd89d30121053b9"},
            {
              "_id": "tableF", "type": "table", "identifier": "field_tableF", "file": "66a0fdb2acd89d30121053b9",
              "tableColumnOrder": ["cVisible","cStatic","cLogic","cCell","cMobile","cKeep","cFormula"],
              "rowOrder": ["row1"],
              "tableColumns": [
                {"_id": "cVisible", "type": "text", "title": "Visible"},
                {"_id": "cStatic", "type": "text", "title": "Static", "hidden": true},
                {"_id": "cLogic", "type": "text", "title": "Logic", "logic": {"action": "hide", "eval": "and", "conditions": [{"field": "driver", "condition": "=", "value": "hide"}]}},
                {"_id": "cCell", "type": "text", "title": "Cell", "cellsHidden": true, "cellVisibilityLogic": {"action": "hide", "eval": "and", "conditions": [{"column": "cVisible", "condition": "=", "value": "x"}]}},
                {"_id": "cMobile", "type": "text", "title": "Mobile", "hiddenViews": ["mobile"]},
                {"_id": "cKeep", "type": "text", "title": "Keep", "hidden": true, "keepOnDuplicate": true},
                {"_id": "cFormula", "type": "text", "title": "Formula", "hidden": true}
              ],
              "value": [
                {"_id": "row1", "cells": {"cVisible": "vis", "cStatic": "stat", "cLogic": "log", "cCell": "cell", "cMobile": "mob", "cKeep": "kept", "cFormula": "=1 + 1"}}
              ]
            }
          ]
        }
        """)
    }

    /// Collection: one root row (+ nested child) covering root and nested column cases at every level.
    private func clearHiddenCollectionDoc() -> JoyDoc {
        docFromJSON("""
        {
          "_id": "doc1",
          "files": [{
            "_id": "66a0fdb2acd89d30121053b9",
            "pageOrder": ["66aa286569ad25c65517385e"],
            "pages": [{
              "_id": "66aa286569ad25c65517385e",
              "name": "P1",
              "fieldPositions": [
                {"_id": "fpDriver", "type": "text", "field": "driver"},
                {"_id": "fpCol", "type": "collection", "field": "colF"}
              ]
            }]
          }],
          "fields": [
            {"_id": "driver", "type": "text", "identifier": "field_driver", "value": "hide", "file": "66a0fdb2acd89d30121053b9"},
            {
              "_id": "colF", "type": "collection", "identifier": "field_colF", "file": "66a0fdb2acd89d30121053b9",
              "schema": {
                "rootS": {"root": true, "title": "Root", "children": ["nestS"], "tableColumns": [
                  {"_id": "rcVisible", "type": "text", "title": "RVisible"},
                  {"_id": "rcStatic", "type": "text", "title": "RStatic", "hidden": true},
                  {"_id": "rcLogic", "type": "text", "title": "RLogic", "logic": {"action": "hide", "eval": "and", "conditions": [{"field": "driver", "condition": "=", "value": "hide"}]}},
                  {"_id": "rcKeep", "type": "text", "title": "RKeep", "hidden": true, "keepOnDuplicate": true},
                  {"_id": "rcFormula", "type": "text", "title": "RFormula", "hidden": true}
                ]},
                "nestS": {"title": "Nested", "children": [], "tableColumns": [
                  {"_id": "ncVisible", "type": "text", "title": "NVisible"},
                  {"_id": "ncStatic", "type": "text", "title": "NStatic", "hidden": true},
                  {"_id": "ncKeep", "type": "text", "title": "NKeep", "hidden": true, "keepOnDuplicate": true}
                ]}
              },
              "value": [
                {"_id": "rrow1", "cells": {"rcVisible": "rvis", "rcStatic": "rstat", "rcLogic": "rlog", "rcKeep": "rkept", "rcFormula": "=2 + 2"},
                 "children": {"nestS": {"value": [
                   {"_id": "nrow1", "cells": {"ncVisible": "nvis", "ncStatic": "nstat", "ncKeep": "nkept"}, "children": {}}
                 ]}}}
              ]
            }
          ]
        }
        """)
    }

    private func clearTableFieldIdentifier() -> FieldIdentifier {
        FieldIdentifier(fieldID: clearTableFieldID, pageID: pageID, fileID: fileID)
    }

    /// The row inserted right after `row1` by a table duplicate.
    private func duplicatedTableRow(_ editor: DocumentEditor) -> ValueElement? {
        let field = editor.field(fieldID: clearTableFieldID)
        guard let newID = field?.rowOrder?[1] else { return nil }
        return field?.valueToValueElements?.first { $0.id == newID }
    }

    // MARK: Table — flag OFF copies everything (baseline unchanged)

    func testClearOffTableCopiesAllColumnsIncludingHidden() {
        let editor = clearDupEditor(clearHiddenTableDoc(), clear: false)
        _ = editor.duplicateRows(rowIDs: ["row1"], fieldIdentifier: clearTableFieldIdentifier())
        let row = duplicatedTableRow(editor)
        XCTAssertNotNil(row)
        XCTAssertEqual(row?.cells?["cVisible"]?.text, "vis")
        XCTAssertEqual(row?.cells?["cStatic"]?.text, "stat")
        XCTAssertEqual(row?.cells?["cLogic"]?.text, "log")
        XCTAssertEqual(row?.cells?["cCell"]?.text, "cell")
        XCTAssertEqual(row?.cells?["cMobile"]?.text, "mob")
        XCTAssertEqual(row?.cells?["cKeep"]?.text, "kept")
        XCTAssertEqual(row?.cells?["cFormula"]?.text, "=1 + 1")
    }

    // MARK: Table — flag ON clears only fully-hidden columns

    func testClearOnTableClearsStaticHiddenColumn() {
        let editor = clearDupEditor(clearHiddenTableDoc(), clear: true)
        _ = editor.duplicateRows(rowIDs: ["row1"], fieldIdentifier: clearTableFieldIdentifier())
        XCTAssertNil(duplicatedTableRow(editor)?.cells?["cStatic"], "hidden:true column must be blank in the copy")
    }

    func testClearOnTableClearsLogicHiddenColumn() {
        let editor = clearDupEditor(clearHiddenTableDoc(), clear: true)
        _ = editor.duplicateRows(rowIDs: ["row1"], fieldIdentifier: clearTableFieldIdentifier())
        XCTAssertNil(duplicatedTableRow(editor)?.cells?["cLogic"], "column hidden by column logic must be blank in the copy")
    }

    func testClearOnTableClearsFormulaInHiddenCell() {
        let editor = clearDupEditor(clearHiddenTableDoc(), clear: true)
        _ = editor.duplicateRows(rowIDs: ["row1"], fieldIdentifier: clearTableFieldIdentifier())
        XCTAssertNil(duplicatedTableRow(editor)?.cells?["cFormula"], "a formula stored in a hidden cell must be cleared")
    }

    func testClearOnTableKeepsVisibleColumn() {
        let editor = clearDupEditor(clearHiddenTableDoc(), clear: true)
        _ = editor.duplicateRows(rowIDs: ["row1"], fieldIdentifier: clearTableFieldIdentifier())
        XCTAssertEqual(duplicatedTableRow(editor)?.cells?["cVisible"]?.text, "vis")
    }

    func testClearOnTableKeepsIndividuallyHiddenCells() {
        let editor = clearDupEditor(clearHiddenTableDoc(), clear: true)
        _ = editor.duplicateRows(rowIDs: ["row1"], fieldIdentifier: clearTableFieldIdentifier())
        XCTAssertEqual(duplicatedTableRow(editor)?.cells?["cCell"]?.text, "cell", "cellsHidden / cellVisibilityLogic in a visible column is copied")
    }

    func testClearOnTableKeepsHiddenViewsColumn() {
        let editor = clearDupEditor(clearHiddenTableDoc(), clear: true)
        _ = editor.duplicateRows(rowIDs: ["row1"], fieldIdentifier: clearTableFieldIdentifier())
        XCTAssertEqual(duplicatedTableRow(editor)?.cells?["cMobile"]?.text, "mob", "column hidden only by hiddenViews is copied")
    }

    func testClearOnTableKeepsKeepOnDuplicateColumn() {
        let editor = clearDupEditor(clearHiddenTableDoc(), clear: true)
        _ = editor.duplicateRows(rowIDs: ["row1"], fieldIdentifier: clearTableFieldIdentifier())
        XCTAssertEqual(duplicatedTableRow(editor)?.cells?["cKeep"]?.text, "kept", "hidden column with keepOnDuplicate:true is copied")
    }

    func testClearOnTableLeavesOriginalRowUntouched() {
        let editor = clearDupEditor(clearHiddenTableDoc(), clear: true)
        _ = editor.duplicateRows(rowIDs: ["row1"], fieldIdentifier: clearTableFieldIdentifier())
        let original = editor.field(fieldID: clearTableFieldID)?.valueToValueElements?.first { $0.id == "row1" }
        XCTAssertEqual(original?.cells?["cStatic"]?.text, "stat", "the source row must keep its hidden values")
        XCTAssertEqual(original?.cells?["cFormula"]?.text, "=1 + 1")
    }

    // MARK: Table — bulk (quantity > 1 and multiple rows)

    func testClearOnTableBulkQuantityClearsEveryCopy() {
        let editor = clearDupEditor(clearHiddenTableDoc(), clear: true)
        _ = editor.duplicateRows(rowIDs: ["row1"], quantity: 3, fieldIdentifier: clearTableFieldIdentifier())
        let field = editor.field(fieldID: clearTableFieldID)
        let copies = (field?.rowOrder?.dropFirst() ?? []).compactMap { id in field?.valueToValueElements?.first { $0.id == id } }
        XCTAssertEqual(copies.count, 3)
        for copy in copies {
            XCTAssertNil(copy.cells?["cStatic"])
            XCTAssertNil(copy.cells?["cLogic"])
            XCTAssertNil(copy.cells?["cFormula"])
            XCTAssertEqual(copy.cells?["cVisible"]?.text, "vis")
            XCTAssertEqual(copy.cells?["cKeep"]?.text, "kept")
        }
    }

    // MARK: Table — change payload reflects cleared cells

    func testClearOnTableRowCreatePayloadOmitsClearedCells() {
        var captured: [Change] = []
        let events = CaptureChangeHandler { changes, _ in captured.append(contentsOf: changes) }
        let editor = clearDupEditor(clearHiddenTableDoc(), clear: true, events: events)
        captured.removeAll()

        _ = editor.duplicateRows(rowIDs: ["row1"], quantity: 1, fieldIdentifier: clearTableFieldIdentifier())

        let rowCreate = captured.first { $0.target == "field.value.rowCreate" }
        let cells = (rowCreate?.change?["row"] as? [String: Any])?["cells"] as? [String: Any]
        XCTAssertNotNil(cells, "rowCreate payload must carry the row's cells")
        XCTAssertNil(cells?["cStatic"], "payload must omit the cleared hidden cell")
        XCTAssertNil(cells?["cFormula"], "payload must omit the cleared formula cell")
        XCTAssertNotNil(cells?["cVisible"], "payload keeps visible cells")
        XCTAssertNotNil(cells?["cKeep"], "payload keeps keepOnDuplicate cells")
    }

    func testClearOnTableBulkRowCreatePayloadOmitsClearedCells() {
        var captured: [Change] = []
        let events = CaptureChangeHandler { changes, _ in captured.append(contentsOf: changes) }
        let editor = clearDupEditor(clearHiddenTableDoc(), clear: true, events: events)
        captured.removeAll()

        _ = editor.duplicateRows(rowIDs: ["row1"], quantity: 2, fieldIdentifier: clearTableFieldIdentifier())

        let bulk = captured.first { $0.target == "field.value.bulkRowCreate" }
        let rows = bulk?.change?["rows"] as? [[String: Any]]
        XCTAssertEqual(rows?.count, 2)
        for entry in rows ?? [] {
            let cells = (entry["row"] as? [String: Any])?["cells"] as? [String: Any]
            XCTAssertNil(cells?["cStatic"], "each bulk entry omits the cleared hidden cell")
            XCTAssertNotNil(cells?["cVisible"], "each bulk entry keeps visible cells")
        }
    }

    // MARK: Collection — flag OFF copies everything at every level

    func testClearOffCollectionCopiesAllColumns() {
        let editor = clearDupEditor(clearHiddenCollectionDoc(), clear: false)
        let result = editor.duplicateNestedRows(selectedRowIds: ["rrow1"], includeChildren: true, fieldIdentifier: FieldIdentifier(fieldID: clearCollectionFieldID, pageID: pageID, fileID: fileID), rootSchemaKey: "rootS", nestedKey: "rootS", parentRowId: "")
        let dup = result.0[1]
        XCTAssertEqual(dup?.cells?["rcStatic"]?.text, "rstat")
        XCTAssertEqual(dup?.cells?["rcLogic"]?.text, "rlog")
        XCTAssertEqual(dup?.cells?["rcFormula"]?.text, "=2 + 2")
        let nested = dup?.childrens?["nestS"]?.valueToValueElements?.first
        XCTAssertEqual(nested?.cells?["ncStatic"]?.text, "nstat")
    }

    // MARK: Collection — flag ON clears root AND nested hidden columns (every level)

    func testClearOnCollectionClearsRootHiddenColumns() {
        let editor = clearDupEditor(clearHiddenCollectionDoc(), clear: true)
        let result = editor.duplicateNestedRows(selectedRowIds: ["rrow1"], includeChildren: true, fieldIdentifier: FieldIdentifier(fieldID: clearCollectionFieldID, pageID: pageID, fileID: fileID), rootSchemaKey: "rootS", nestedKey: "rootS", parentRowId: "")
        let dup = result.0[1]
        XCTAssertNil(dup?.cells?["rcStatic"], "root hidden:true column cleared")
        XCTAssertNil(dup?.cells?["rcLogic"], "root logic-hidden column cleared")
        XCTAssertNil(dup?.cells?["rcFormula"], "root hidden formula cell cleared")
        XCTAssertEqual(dup?.cells?["rcVisible"]?.text, "rvis", "root visible column kept")
        XCTAssertEqual(dup?.cells?["rcKeep"]?.text, "rkept", "root keepOnDuplicate column kept")
    }

    func testClearOnCollectionClearsNestedHiddenColumns() {
        let editor = clearDupEditor(clearHiddenCollectionDoc(), clear: true)
        let result = editor.duplicateNestedRows(selectedRowIds: ["rrow1"], includeChildren: true, fieldIdentifier: FieldIdentifier(fieldID: clearCollectionFieldID, pageID: pageID, fileID: fileID), rootSchemaKey: "rootS", nestedKey: "rootS", parentRowId: "")
        let nested = result.0[1]?.childrens?["nestS"]?.valueToValueElements?.first
        XCTAssertNotNil(nested, "nested child row must be copied")
        XCTAssertNil(nested?.cells?["ncStatic"], "nested hidden:true column cleared at its own level")
        XCTAssertEqual(nested?.cells?["ncVisible"]?.text, "nvis", "nested visible column kept")
        XCTAssertEqual(nested?.cells?["ncKeep"]?.text, "nkept", "nested keepOnDuplicate column kept")
    }

    func testClearOnCollectionBulkQuantityClearsEveryCopy() {
        let editor = clearDupEditor(clearHiddenCollectionDoc(), clear: true)
        let result = editor.duplicateNestedRows(selectedRowIds: ["rrow1"], quantity: 2, includeChildren: true, fieldIdentifier: FieldIdentifier(fieldID: clearCollectionFieldID, pageID: pageID, fileID: fileID), rootSchemaKey: "rootS", nestedKey: "rootS", parentRowId: "")
        XCTAssertEqual(result.0.count, 2, "two copies created")
        for (_, dup) in result.0 {
            XCTAssertNil(dup.cells?["rcStatic"])
            XCTAssertEqual(dup.cells?["rcVisible"]?.text, "rvis")
            XCTAssertNil(dup.childrens?["nestS"]?.valueToValueElements?.first?.cells?["ncStatic"])
        }
    }
}

private final class CaptureChangeHandler: FormChangeEvent {
    private let onChanges: ([Change], JoyDoc) -> Void
    private(set) var onChangeCallCount = 0

    init(_ onChange: @escaping ([Change], JoyDoc) -> Void) {
        self.onChanges = onChange
    }

    func onChange(changes: [Change], document: JoyDoc) {
        onChangeCallCount += 1
        onChanges(changes, document)
    }
    func onFocus(event: Joyfill.Event) {}
    func onBlur(event: Joyfill.Event) {}
    func onUpload(event: UploadEvent) {}
    func onCapture(event: CaptureEvent) {}
    func onError(error: JoyfillError) {}
}
