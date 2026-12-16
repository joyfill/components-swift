//
//  CollectionViewModelDocumentEditorDelegateTests.swift
//  JoyfillTests
//
//  Created by iOS developer on 22/7/25
//

import XCTest
import Foundation
import SwiftUI
import JoyfillModel
@testable import Joyfill

final class CollectionViewModelDocumentEditorDelegateTests: XCTestCase {
    
    /// Keeps helper-built view models alive and registered so `editor.change(...)` routes to a live one (`[weak self]` cells).
    private var retainedViewModels: [CollectionViewModel] = []

    private let fileID = "685750ef698da1ab427761ba"
    private let pageID = "685750efeb612f4fac5819dd"
    private let tableFieldID = "6857510fbfed1553e168161b"
    
    // MARK: - Test Helpers
    
    private func createTestDocument() -> JoyDoc {
        sampleJSONDocument(fileName: "ChangerHandlerUnit")
    }
    
    private func createCollectionViewModel(documentEditor: DocumentEditor) async throws -> CollectionViewModel {
        let field = documentEditor.field(fieldID: tableFieldID)
        let fieldHeaderModel = FieldHeaderModel(title: field?.title, required: field?.required, tipDescription: field?.tipDescription, tipTitle: field?.tipTitle, tipVisible: field?.tipVisible, visibleLimitInFields: documentEditor.decoratorConfig.visibleLimitInFields)
        let tableDataModel = TableDataModel(
            fieldHeaderModel: fieldHeaderModel,
            mode: Mode.fill,
            documentEditor: documentEditor,
            fieldIdentifier: FieldIdentifier(fieldID: tableFieldID, pageID: pageID, fileID: fileID)
        )
        guard let tableDataModel else { fatalError("TableViewModel not found") }
        let viewModel = CollectionViewModel(tableDataModel: tableDataModel)
        retainedViewModels.append(viewModel)
        return viewModel
    }
    
    func waitForMainQueueToDrain(file: StaticString = #filePath, line: UInt = #line) {
        let exp = expectation(description: "Drain main queue")
        DispatchQueue.main.async { exp.fulfill() }
        wait(for: [exp], timeout: 1.0)
    }
    
    func testApplyRowEditChanges_AddNewRow() async throws {
        let document = createTestDocument()
        let documentEditor = DocumentEditor(document: document, config: DocumentEditorConfig(validateSchema: false))
        
        let viewModel = try await createCollectionViewModel(documentEditor: documentEditor)
        sleep(10)
        
        let changeDict: [String: Any] = [
            "fieldIdentifier": "field_68575112847f32f878c77daf",
            "_id": "685750eff3216b45ffe73c80",
            "fieldPositionId": "68575112158ff5dbaa9f78e1",
            "identifier": "doc_685750eff3216b45ffe73c80",
            "v": 1,
            "pageId": "685750efeb612f4fac5819dd",
            "sdk": "swift",
            "target": "field.value.rowCreate",
            "fileId": "685750ef698da1ab427761ba",
            "fieldId": "6857510fbfed1553e168161b",
            "createdOn": 1756809956.175348,
            "change": [
                "row": [
                    "_id": "68b6cae471b0cf51b557e9e2",
                    "cells": [:] as [String: Any],
                    "children": [
                        "685753949107b403e2e4a949": [
                            "value": [] as [Any]
                        ] as [String: Any]
                    ] as [String: Any]
                ] as [String: Any],
                "schemaId": "collectionSchemaId",
                "targetRowIndex": 4,
                "parentPath": ""
            ] as [String: Any]
        ]
        
        let change = Change(dictionary: changeDict)
        documentEditor.change(changes: [change])
        
        let updatedNumberOfRows = viewModel.tableDataModel.valueToValueElements?.count
        let updatedNumberOFRowsFromDocumentEditor = documentEditor.field(fieldID: "6857510fbfed1553e168161b")?.valueToValueElements?.count
        XCTAssertEqual(updatedNumberOfRows, 5, "Rows should be updated")
        XCTAssertEqual(updatedNumberOFRowsFromDocumentEditor, 5, "Rows should be updated")
    }
    
    // A grouped `field.value.bulkRowCreate` (v: 2) with two root entries under `change.rows`
    // replays both rows through insertRow(for:). The nested context (schemaId/parentPath)
    // lives beside `rows` at the bulk level, matching Kotlin.
    func testApplyRowEditChanges_BulkRowCreateGroupedRows() async throws {
        let document = createTestDocument()
        let documentEditor = DocumentEditor(document: document, config: DocumentEditorConfig(validateSchema: false))
        let viewModel = try await createCollectionViewModel(documentEditor: documentEditor)
        sleep(10)

        func rootRow(_ id: String, _ index: Int) -> [String: Any] {
            [
                "row": [
                    "_id": id,
                    "cells": [:] as [String: Any],
                    "children": [
                        "685753949107b403e2e4a949": ["value": [] as [Any]] as [String: Any]
                    ] as [String: Any]
                ] as [String: Any],
                "targetRowIndex": index
            ]
        }

        let changeDict: [String: Any] = [
            "fieldIdentifier": "field_68575112847f32f878c77daf",
            "_id": "685750eff3216b45ffe73c80",
            "fieldPositionId": "68575112158ff5dbaa9f78e1",
            "identifier": "doc_685750eff3216b45ffe73c80",
            "v": 2,
            "pageId": "685750efeb612f4fac5819dd",
            "sdk": "swift",
            "target": "field.value.bulkRowCreate",
            "fileId": "685750ef698da1ab427761ba",
            "fieldId": "6857510fbfed1553e168161b",
            "createdOn": 1756809956.175348,
            "change": [
                "schemaId": "collectionSchemaId",
                "parentPath": "",
                "rows": [
                    rootRow("68b6cae471b0cf51b557e9e2", 4),
                    rootRow("68b6cae471b0cf51b557e9e3", 5)
                ]
            ] as [String: Any]
        ]

        let change = Change(dictionary: changeDict)
        documentEditor.change(changes: [change])

        XCTAssertEqual(viewModel.tableDataModel.valueToValueElements?.count, 6, "Both grouped root rows should be inserted")
        XCTAssertEqual(documentEditor.field(fieldID: "6857510fbfed1553e168161b")?.valueToValueElements?.count, 6)
    }

    // A grouped `field.value.bulkRowCreate` targeting a nested child schema (Kotlin shape:
    // schemaId/parentPath beside `rows`, entries carry only row + targetRowIndex) must route
    // every copy INTO the intended child table, leaving the root row count unchanged.
    func testApplyRowEditChanges_BulkRowCreateRoutesToNestedChildTable() async throws {
        let document = createTestDocument()
        let documentEditor = DocumentEditor(document: document, config: DocumentEditorConfig(validateSchema: false))
        let viewModel = try await createCollectionViewModel(documentEditor: documentEditor)
        sleep(10)

        // Root row 0 (68575bb9cdb3707c78d6b2ff) owns child schema 685753949107b403e2e4a949
        // with 3 existing rows. parentPath "0.<childSchema>" decodes to that root row.
        let childSchema = "685753949107b403e2e4a949"
        let rootRowID = "68575bb9cdb3707c78d6b2ff"

        func childRowCount() -> Int {
            documentEditor.field(fieldID: "6857510fbfed1553e168161b")?.valueToValueElements?
                .first { $0.id == rootRowID }?
                .childrens?[childSchema]?.valueToValueElements?.count ?? 0
        }

        let rootBefore = documentEditor.field(fieldID: "6857510fbfed1553e168161b")?.valueToValueElements?.count ?? 0
        let childBefore = childRowCount()
        XCTAssertEqual(childBefore, 3, "Child table should start with 3 rows")

        func childRow(_ id: String, _ index: Int) -> [String: Any] {
            ["row": ["_id": id, "cells": [:] as [String: Any]] as [String: Any], "targetRowIndex": index]
        }

        let changeDict: [String: Any] = [
            "fieldIdentifier": "field_68575112847f32f878c77daf",
            "_id": "685750eff3216b45ffe73c80",
            "fieldPositionId": "68575112158ff5dbaa9f78e1",
            "identifier": "doc_685750eff3216b45ffe73c80",
            "v": 2,
            "pageId": "685750efeb612f4fac5819dd",
            "sdk": "swift",
            "target": "field.value.bulkRowCreate",
            "fileId": "685750ef698da1ab427761ba",
            "fieldId": "6857510fbfed1553e168161b",
            "createdOn": 1756809956.175348,
            "change": [
                "schemaId": childSchema,
                "parentPath": "0.\(childSchema)",
                "rows": [
                    childRow("68b6cae471b0cf51b557e9f1", 3),
                    childRow("68b6cae471b0cf51b557e9f2", 4)
                ]
            ] as [String: Any]
        ]

        documentEditor.change(changes: [Change(dictionary: changeDict)])
        waitForMainQueueToDrain()

        XCTAssertEqual(documentEditor.field(fieldID: "6857510fbfed1553e168161b")?.valueToValueElements?.count, rootBefore,
                       "Root row count must be unchanged — copies go into the nested child table, not the root")
        XCTAssertEqual(childRowCount(), childBefore + 2,
                       "Both grouped copies must land in the intended nested child table")
        _ = viewModel
    }

    func testApplyRowEditChanges_BulkUpdate() async throws {
        let document = createTestDocument()
        let documentEditor = DocumentEditor(document: document, config: DocumentEditorConfig(validateSchema: false))
        let viewModel = try await createCollectionViewModel(documentEditor: documentEditor)
        sleep(10)

        let changeDict1: [String: Any] = [
            "pageId": "685750efeb612f4fac5819dd",
            "fieldIdentifier": "field_68575112847f32f878c77daf",
            "_id": "685750eff3216b45ffe73c80",
            "fieldPositionId": "68575112158ff5dbaa9f78e1",
            "change": [
                "schemaId": "collectionSchemaId",
                "row": [
                    "_id": "68575bb9cdb3707c78d6b2ff",
                    "cells": [
                        "684c3fedb0afd867adaeb3b4": "Testing"
                    ] as [String: Any]
                ] as [String: Any],
                "parentPath": "",
                "rowId": "68575bb9cdb3707c78d6b2ff"
            ] as [String: Any],
            "fieldId": "6857510fbfed1553e168161b",
            "target": "field.value.rowUpdate",
            "v": 1,
            "fileId": "685750ef698da1ab427761ba",
            "createdOn": 1756812875.717525,
            "sdk": "swift",
            "identifier": "doc_685750eff3216b45ffe73c80"
        ]
        
        let changeDict2: [String: Any] = [
            "target": "field.value.rowUpdate",
            "fieldIdentifier": "field_68575112847f32f878c77daf",
            "fileId": "685750ef698da1ab427761ba",
            "createdOn": 1756812875.717535,
            "identifier": "doc_685750eff3216b45ffe73c80",
            "pageId": "685750efeb612f4fac5819dd",
            "fieldPositionId": "68575112158ff5dbaa9f78e1",
            "sdk": "swift",
            "change": [
                "schemaId": "collectionSchemaId",
                "parentPath": "",
                "rowId": "685765dcf190077e95796c41",
                "row": [
                    "cells": [
                        "684c3fedb0afd867adaeb3b4": "Testing"
                    ] as [String: Any],
                    "_id": "685765dcf190077e95796c41"
                ] as [String: Any]
            ] as [String: Any],
            "_id": "685750eff3216b45ffe73c80",
            "fieldId": "6857510fbfed1553e168161b",
            "v": 1
        ]
        
        let changeDict3: [String: Any] = [
            "identifier": "doc_685750eff3216b45ffe73c80",
            "pageId": "685750efeb612f4fac5819dd",
            "createdOn": 1756812875.7175369,
            "fileId": "685750ef698da1ab427761ba",
            "_id": "685750eff3216b45ffe73c80",
            "fieldPositionId": "68575112158ff5dbaa9f78e1",
            "sdk": "swift",
            "fieldId": "6857510fbfed1553e168161b",
            "v": 1,
            "target": "field.value.rowUpdate",
            "fieldIdentifier": "field_68575112847f32f878c77daf",
            "change": [
                "row": [
                    "_id": "68582dd76e0e93dd2017372a",
                    "cells": [
                        "684c3fedb0afd867adaeb3b4": "Testing"
                    ] as [String: Any]
                ] as [String: Any],
                "schemaId": "collectionSchemaId",
                "parentPath": "",
                "rowId": "68582dd76e0e93dd2017372a"
            ] as [String: Any]
        ]
        
        let changeDict4: [String: Any] = [
            "fileId": "685750ef698da1ab427761ba",
            "target": "field.value.rowUpdate",
            "fieldId": "6857510fbfed1553e168161b",
            "fieldIdentifier": "field_68575112847f32f878c77daf",
            "pageId": "685750efeb612f4fac5819dd",
            "sdk": "swift",
            "change": [
                "rowId": "68582dde1b30a59b4272a5c7",
                "schemaId": "collectionSchemaId",
                "parentPath": "",
                "row": [
                    "_id": "68582dde1b30a59b4272a5c7",
                    "cells": [
                        "684c3fedb0afd867adaeb3b4": "Testing"
                    ] as [String: Any]
                ] as [String: Any]
            ] as [String: Any],
            "createdOn": 1756812875.71754,
            "identifier": "doc_685750eff3216b45ffe73c80",
            "_id": "685750eff3216b45ffe73c80",
            "v": 1,
            "fieldPositionId": "68575112158ff5dbaa9f78e1"
        ]
        
        let change1 = Change(dictionary: changeDict1)
        let change2 = Change(dictionary: changeDict2)
        let change3 = Change(dictionary: changeDict3)
        let change4 = Change(dictionary: changeDict4)
        documentEditor.change(changes: [change1, change2, change3, change4])
        waitForMainQueueToDrain()
        let updatedRows = viewModel.tableDataModel.valueToValueElements
        let updatedRowsFromDocumentEditor = documentEditor.field(fieldID: "6857510fbfed1553e168161b")?.valueToValueElements
        
        let ChangeValue1 = updatedRows?.first(where: {$0.id == "68575bb9cdb3707c78d6b2ff"})?.cells?["684c3fedb0afd867adaeb3b4"]
        let ChangeValue2 = updatedRows?.first(where: {$0.id == "685765dcf190077e95796c41"})?.cells?["684c3fedb0afd867adaeb3b4"]
        let ChangeValue3 = updatedRows?.first(where: {$0.id == "68582dd76e0e93dd2017372a"})?.cells?["684c3fedb0afd867adaeb3b4"]
        let ChangeValue4 = updatedRows?.first(where: {$0.id == "68582dde1b30a59b4272a5c7"})?.cells?["684c3fedb0afd867adaeb3b4"]
        XCTAssertEqual(ChangeValue1?.text, "Testing", "Value should be equal")
        XCTAssertEqual(ChangeValue2?.text, "Testing", "Value should be equal")
        XCTAssertEqual(ChangeValue3?.text, "Testing", "Value should be equal")
        XCTAssertEqual(ChangeValue4?.text, "Testing", "Value should be equal")
        
        let ChangeValueFromDocument1 = updatedRowsFromDocumentEditor?.first(where: {$0.id == "68575bb9cdb3707c78d6b2ff"})?.cells?["684c3fedb0afd867adaeb3b4"]
        let ChangeValueFromDocument2 = updatedRowsFromDocumentEditor?.first(where: {$0.id == "685765dcf190077e95796c41"})?.cells?["684c3fedb0afd867adaeb3b4"]
        let ChangeValueFromDocument3 = updatedRowsFromDocumentEditor?.first(where: {$0.id == "68582dd76e0e93dd2017372a"})?.cells?["684c3fedb0afd867adaeb3b4"]
        let ChangeValueFromDocument4 = updatedRowsFromDocumentEditor?.first(where: {$0.id == "68582dde1b30a59b4272a5c7"})?.cells?["684c3fedb0afd867adaeb3b4"]
        XCTAssertEqual(ChangeValueFromDocument1?.text, "Testing", "Value should be equal")
        XCTAssertEqual(ChangeValueFromDocument2?.text, "Testing", "Value should be equal")
        XCTAssertEqual(ChangeValueFromDocument3?.text, "Testing", "Value should be equal")
        XCTAssertEqual(ChangeValueFromDocument4?.text, "Testing", "Value should be equal")
    }
    
    func testApplyRowEditChanges_AddAndInsert() async throws {
        let document = createTestDocument()
        let documentEditor = DocumentEditor(document: document, config: DocumentEditorConfig(validateSchema: false))
        let viewModel = try await createCollectionViewModel(documentEditor: documentEditor)
        sleep(10)
        let changeDict1: [String: Any] = [
            "fieldIdentifier": "field_68575112847f32f878c77daf",
            "_id": "685750eff3216b45ffe73c80",
            "fieldId": "6857510fbfed1553e168161b",
            "v": 1,
            "sdk": "swift",
            "fileId": "685750ef698da1ab427761ba",
            "identifier": "doc_685750eff3216b45ffe73c80",
            "fieldPositionId": "68575112158ff5dbaa9f78e1",
            "pageId": "685750efeb612f4fac5819dd",
            "change": [
                "parentPath": "",
                "schemaId": "collectionSchemaId",
                "targetRowIndex": 4,
                "row": [
                    "cells": [:] as [String: Any],
                    "_id": "68b6e21dbf076c55c4c4c23d",
                    "children": [
                        "685753949107b403e2e4a949": [
                            "value": [] as [Any]
                        ] as [String: Any]
                    ] as [String: Any]
                ] as [String: Any]
            ] as [String: Any],
            "createdOn": 1756815901.14731,
            "target": "field.value.rowCreate"
        ]
        
        let changeDict2: [String: Any] = [
            "fieldPositionId": "68575112158ff5dbaa9f78e1",
            "target": "field.value.rowUpdate",
            "fieldId": "6857510fbfed1553e168161b",
            "createdOn": 1756815907.229795,
            "pageId": "685750efeb612f4fac5819dd",
            "fieldIdentifier": "field_68575112847f32f878c77daf",
            "v": 1,
            "sdk": "swift",
            "_id": "685750eff3216b45ffe73c80",
            "identifier": "doc_685750eff3216b45ffe73c80",
            "fileId": "685750ef698da1ab427761ba",
            "change": [
                "rowId": "68b6e21dbf076c55c4c4c23d",
                "row": [
                    "_id": "68b6e21dbf076c55c4c4c23d",
                    "cells": [
                        "684c3fedb0afd867adaeb3b4": "New row"
                    ] as [String: Any]
                ] as [String: Any],
                "parentPath": "",
                "schemaId": "collectionSchemaId"
            ] as [String: Any]
        ]
        
        let change1 = Change(dictionary: changeDict1)
        let change2 = Change(dictionary: changeDict2)
        documentEditor.change(changes: [change1, change2])
        // Ensure that main-queue work has executed before asserting
        waitForMainQueueToDrain()
        
        // Get the updated rows from both sources
        let updatedRows = viewModel.tableDataModel.valueToValueElements
        let updatedRowsFromDocumentEditor = documentEditor.field(fieldID: "6857510fbfed1553e168161b")?.valueToValueElements
        XCTAssertEqual(updatedRows?.count, 5, "rows count should be 6")
        XCTAssertEqual(updatedRowsFromDocumentEditor?.count, 5, "rows count should be 6 from document")
        
        
        let ChangeValue1 = updatedRows?.first(where: {$0.id == "68b6e21dbf076c55c4c4c23d"})?.cells?["684c3fedb0afd867adaeb3b4"]
        XCTAssertEqual(ChangeValue1?.text, "New row", "Value should be equal")
        
        let ChangeValueFromDocument1 = updatedRowsFromDocumentEditor?.first(where: {$0.id == "68b6e21dbf076c55c4c4c23d"})?.cells?["684c3fedb0afd867adaeb3b4"]
        XCTAssertEqual(ChangeValueFromDocument1?.text, "New row", "Value should be equal from document")
    }
    
    func testApplyRowEditChanges_DeleteAddAndInsert() async throws {
        let document = createTestDocument()
        let documentEditor = DocumentEditor(document: document, config: DocumentEditorConfig(validateSchema: false))
        let viewModel = try await createCollectionViewModel(documentEditor: documentEditor)
        sleep(10)
        // 1) rowDelete — "68575bb9cdb3707c78d6b2ff"
        let changeDict1: [String: Any] = [
            "v": 1,
            "fieldPositionId": "68575112158ff5dbaa9f78e1",
            "target": "field.value.rowDelete",
            "_id": "685750eff3216b45ffe73c80",
            "fileId": "685750ef698da1ab427761ba",
            "createdOn": 1756891232.610369,
            "identifier": "doc_685750eff3216b45ffe73c80",
            "change": [
                "rowId": "68575bb9cdb3707c78d6b2ff",
                "parentPath": "",
                "schemaId": "collectionSchemaId"
            ] as [String: Any],
            "fieldId": "6857510fbfed1553e168161b",
            "pageId": "685750efeb612f4fac5819dd",
            "fieldIdentifier": "field_68575112847f32f878c77daf",
            "sdk": "swift"
        ]

        // 2) rowDelete — "685765dcf190077e95796c41"
        let changeDict2: [String: Any] = [
            "fileId": "685750ef698da1ab427761ba",
            "fieldIdentifier": "field_68575112847f32f878c77daf",
            "sdk": "swift",
            "change": [
                "rowId": "685765dcf190077e95796c41",
                "schemaId": "collectionSchemaId",
                "parentPath": ""
            ] as [String: Any],
            "createdOn": 1756891232.6103849,
            "fieldId": "6857510fbfed1553e168161b",
            "v": 1,
            "pageId": "685750efeb612f4fac5819dd",
            "_id": "685750eff3216b45ffe73c80",
            "identifier": "doc_685750eff3216b45ffe73c80",
            "fieldPositionId": "68575112158ff5dbaa9f78e1",
            "target": "field.value.rowDelete"
        ]

        // 3) rowDelete — "68582dd76e0e93dd2017372a"
        let changeDict3: [String: Any] = [
            "fileId": "685750ef698da1ab427761ba",
            "fieldIdentifier": "field_68575112847f32f878c77daf",
            "v": 1,
            "change": [
                "schemaId": "collectionSchemaId",
                "rowId": "68582dd76e0e93dd2017372a",
                "parentPath": ""
            ] as [String: Any],
            "sdk": "swift",
            "identifier": "doc_685750eff3216b45ffe73c80",
            "target": "field.value.rowDelete",
            "pageId": "685750efeb612f4fac5819dd",
            "fieldPositionId": "68575112158ff5dbaa9f78e1",
            "createdOn": 1756891232.610394,
            "_id": "685750eff3216b45ffe73c80",
            "fieldId": "6857510fbfed1553e168161b"
        ]

        // 4) rowDelete — "68582dde1b30a59b4272a5c7"
        let changeDict4: [String: Any] = [
            "fieldIdentifier": "field_68575112847f32f878c77daf",
            "fieldPositionId": "68575112158ff5dbaa9f78e1",
            "createdOn": 1756891232.610404,
            "target": "field.value.rowDelete",
            "fieldId": "6857510fbfed1553e168161b",
            "identifier": "doc_685750eff3216b45ffe73c80",
            "_id": "685750eff3216b45ffe73c80",
            "fileId": "685750ef698da1ab427761ba",
            "change": [
                "parentPath": "",
                "schemaId": "collectionSchemaId",
                "rowId": "68582dde1b30a59b4272a5c7"
            ] as [String: Any],
            "pageId": "685750efeb612f4fac5819dd",
            "sdk": "swift",
            "v": 1
        ]

        // 5) rowCreate — new row at index 0 with id "68b80861acbc45d5fb5d16b9" (with children)
        let changeDict5: [String: Any] = [
            "fieldId": "6857510fbfed1553e168161b",
            "fieldIdentifier": "field_68575112847f32f878c77daf",
            "target": "field.value.rowCreate",
            "change": [
                "schemaId": "collectionSchemaId",
                "parentPath": "",
                "row": [
                    "cells": [:] as [String: Any],
                    "children": [
                        "685753949107b403e2e4a949": [
                            "value": [] as [Any]
                        ] as [String: Any]
                    ] as [String: Any],
                    "_id": "68b80861acbc45d5fb5d16b9"
                ] as [String: Any],
                "targetRowIndex": 0
            ] as [String: Any],
            "identifier": "doc_685750eff3216b45ffe73c80",
            "fileId": "685750ef698da1ab427761ba",
            "fieldPositionId": "68575112158ff5dbaa9f78e1",
            "pageId": "685750efeb612f4fac5819dd",
            "createdOn": 1756891233.8103271,
            "v": 1,
            "sdk": "swift",
            "_id": "685750eff3216b45ffe73c80"
        ]

        // 6) rowUpdate — set "New row" for "68b80861acbc45d5fb5d16b9"
        let changeDict6: [String: Any] = [
            "target": "field.value.rowUpdate",
            "_id": "685750eff3216b45ffe73c80",
            "createdOn": 1756891239.80039,
            "fileId": "685750ef698da1ab427761ba",
            "fieldPositionId": "68575112158ff5dbaa9f78e1",
            "v": 1,
            "change": [
                "rowId": "68b80861acbc45d5fb5d16b9",
                "row": [
                    "cells": [
                        "684c3fedb0afd867adaeb3b4": "New row"
                    ] as [String: Any],
                    "_id": "68b80861acbc45d5fb5d16b9"
                ] as [String: Any],
                "parentPath": "",
                "schemaId": "collectionSchemaId"
            ] as [String: Any],
            "sdk": "swift",
            "identifier": "doc_685750eff3216b45ffe73c80",
            "pageId": "685750efeb612f4fac5819dd",
            "fieldIdentifier": "field_68575112847f32f878c77daf",
            "fieldId": "6857510fbfed1553e168161b"
        ]
        
        let change1 = Change(dictionary: changeDict1)
        let change2 = Change(dictionary: changeDict2)
        let change3 = Change(dictionary: changeDict3)
        let change4 = Change(dictionary: changeDict4)
        let change5 = Change(dictionary: changeDict5)
        let change6 = Change(dictionary: changeDict6)
        documentEditor.change(changes: [change1, change2, change3, change4, change5, change6])
        waitForMainQueueToDrain()
        // Get the updated rows from both sources
        let updatedRows = viewModel.tableDataModel.valueToValueElements
        let updatedRowsFromDocumentEditor = documentEditor.field(fieldID: "6857510fbfed1553e168161b")?.valueToValueElements
        XCTAssertEqual(updatedRows?.count, 1, "rows count should be 1")
        XCTAssertEqual(updatedRowsFromDocumentEditor?.count, 1, "rows count should be 1 from document")
        
        
        let ChangeValue1 = updatedRows?.first(where: {$0.id == "68b80861acbc45d5fb5d16b9"})?.cells?["684c3fedb0afd867adaeb3b4"]
        XCTAssertEqual(ChangeValue1?.text, "New row", "Value should be equal")
        
        let ChangeValueFromDocument1 = updatedRowsFromDocumentEditor?.first(where: {$0.id == "68b80861acbc45d5fb5d16b9"})?.cells?["684c3fedb0afd867adaeb3b4"]
        XCTAssertEqual(ChangeValueFromDocument1?.text, "New row", "Value should be equal from document")
    }
    
    func testApplyRowEditChanges_MoveUpRow() async throws{
        // Given
        let document = createTestDocument()
        let documentEditor = DocumentEditor(document: document, config: DocumentEditorConfig(validateSchema: false))
        let viewModel = try await createCollectionViewModel(documentEditor: documentEditor)
        sleep(10)
        let changeDict: [String: Any] = [
            "identifier": "doc_685750eff3216b45ffe73c80",
            "fieldId": "6857510fbfed1553e168161b",
            "fieldPositionId": "68575112158ff5dbaa9f78e1",
            "sdk": "swift",
            "fileId": "685750ef698da1ab427761ba",
            "pageId": "685750efeb612f4fac5819dd",
            "createdOn": 1756900592.3140302,
            "fieldIdentifier": "field_68575112847f32f878c77daf",
            "change": [
                "targetRowIndex": 0,
                "rowId": "68582dde1b30a59b4272a5c7",
                "parentPath": "",
                "schemaId": "collectionSchemaId"
            ] as [String: Any],
            "target": "field.value.rowMove",
            "_id": "685750eff3216b45ffe73c80",
            "v": 1
        ]

        
        let change = Change(dictionary: changeDict)
        documentEditor.change(changes: [change])
    
        // Get the updated rows from both sources
        let updatedRows = viewModel.tableDataModel.valueToValueElements
        let updatedRowsFromDocumentEditor = documentEditor.field(fieldID: "6857510fbfed1553e168161b")?.valueToValueElements
        XCTAssertEqual(updatedRows?.count, 4, "rows count should be 4")
        XCTAssertEqual(updatedRowsFromDocumentEditor?.count, 4, "rows count should be 4 from document")
        
        let rowIndex = updatedRows?.firstIndex(where: {$0.id == "68582dde1b30a59b4272a5c7"})
        XCTAssertEqual(rowIndex, 0, "Value should be equal")
        
        let rowIndexForDocument = updatedRowsFromDocumentEditor?.firstIndex(where: {$0.id == "68582dde1b30a59b4272a5c7"})
        XCTAssertEqual(rowIndexForDocument, 0, "Value should be equal")
    }
    
    func testApplyRowEditChanges_MoveDownRow() async throws {
        // Given
        let document = createTestDocument()
        let documentEditor = DocumentEditor(document: document, config: DocumentEditorConfig(validateSchema: false))
        let viewModel = try await createCollectionViewModel(documentEditor: documentEditor)
        sleep(10)
        let changeDict: [String: Any] = [
            "fieldId": "6857510fbfed1553e168161b",
            "fieldPositionId": "68575112158ff5dbaa9f78e1",
            "createdOn": 1756900688.324821,
            "change": [
                "rowId": "68575bb9cdb3707c78d6b2ff",
                "parentPath": "",
                "schemaId": "collectionSchemaId",
                "targetRowIndex": 3
            ] as [String: Any],
            "identifier": "doc_685750eff3216b45ffe73c80",
            "pageId": "685750efeb612f4fac5819dd",
            "fieldIdentifier": "field_68575112847f32f878c77daf",
            "fileId": "685750ef698da1ab427761ba",
            "_id": "685750eff3216b45ffe73c80",
            "sdk": "swift",
            "target": "field.value.rowMove",
            "v": 1
        ]
        
        let change = Change(dictionary: changeDict)
        documentEditor.change(changes: [change])
    
        // Get the updated rows from both sources
        let updatedRows = viewModel.tableDataModel.valueToValueElements
        let updatedRowsFromDocumentEditor = documentEditor.field(fieldID: "6857510fbfed1553e168161b")?.valueToValueElements
        XCTAssertEqual(updatedRows?.count, 4, "rows count should be 4")
        XCTAssertEqual(updatedRowsFromDocumentEditor?.count, 4, "rows count should be 4 from document")
        
        let rowIndex = updatedRows?.firstIndex(where: {$0.id == "68575bb9cdb3707c78d6b2ff"})
        XCTAssertEqual(rowIndex, 3, "Value should be equal")
        
        let rowIndexForDocument = updatedRowsFromDocumentEditor?.firstIndex(where: {$0.id == "68575bb9cdb3707c78d6b2ff"})
        XCTAssertEqual(rowIndexForDocument, 3, "Value should be equal")
    }

    // MARK: - bulkEdit(changes:) — regression coverage for RUID 5ZYFSV
    // The reported crash was in CollectionViewModel.bulkEdit, which keyed row edits by
    // column *index* and read arrays out of bounds. These lock in the columnID-keyed path.

    private let rootTextColumnID = "684c3fedb0afd867adaeb3b4"
    private let rootDateColumnID = "68575306e1f4dc7da46e671b"
    private let rootRowA = "68575bb9cdb3707c78d6b2ff"
    private let rootRowB = "685765dcf190077e95796c41"
    private let rootRowUnselected = "68582dd76e0e93dd2017372a"

    private func cellText(_ documentEditor: DocumentEditor, row: String, column: String) -> String? {
        documentEditor.field(fieldID: tableFieldID)?.valueToValueElements?
            .first(where: { $0.id == row })?.cells?[column]?.text
    }

    private func cellValue(_ documentEditor: DocumentEditor, row: String, column: String) -> ValueUnion? {
        documentEditor.field(fieldID: tableFieldID)?.valueToValueElements?
            .first(where: { $0.id == row })?.cells?[column]
    }

    // Core of the fix: changes are keyed by columnID, so each entry must land in its
    // own root column across every type in the switch, on all selected rows.
    func testBulkEdit_mapsEachColumnIDToItsOwnColumnAcrossTypes() async throws {
        let documentEditor = DocumentEditor(document: createTestDocument(), config: DocumentEditorConfig(validateSchema: false))
        let viewModel = try await createCollectionViewModel(documentEditor: documentEditor)
        sleep(10)

        let dropdownColumnID = "684c3fed52b1d1145f1e2790"
        let numberColumnID   = "685753044b333dd442ea29d4"
        let multiColumnID    = "6857530158fb7edb102344fa"
        let barcodeColumnID  = "68575312d8c5679a05ee29e0"
        let dropdownOptionID = "684c3fedf47cc0fea6bca947"          // "No D1"
        let multiOptionIDs   = ["68575301e490d0ce22ae5e7b", "685767dae7cf2193a50ff550"]
        let dateEpochMillis: Double = 1749000000000

        viewModel.tableDataModel.selectedRows = [rootRowA, rootRowB]

        await viewModel.bulkEdit(changes: [
            rootTextColumnID: .string("BulkText"),
            dropdownColumnID: .string(dropdownOptionID),
            numberColumnID:   .double(42),
            multiColumnID:    .array(multiOptionIDs),
            barcodeColumnID:  .string("BC-123"),
            rootDateColumnID: .double(dateEpochMillis),
        ])
        waitForMainQueueToDrain()

        for row in [rootRowA, rootRowB] {
            XCTAssertEqual(cellValue(documentEditor, row: row, column: rootTextColumnID)?.text, "BulkText", "text column on \(row)")
            XCTAssertEqual(cellValue(documentEditor, row: row, column: dropdownColumnID)?.text, dropdownOptionID, "dropdown column on \(row)")
            XCTAssertEqual(cellValue(documentEditor, row: row, column: numberColumnID)?.number, 42, "number column on \(row)")
            XCTAssertEqual(cellValue(documentEditor, row: row, column: multiColumnID)?.multiSelector, multiOptionIDs, "multiSelect column on \(row)")
            XCTAssertEqual(cellValue(documentEditor, row: row, column: barcodeColumnID)?.text, "BC-123", "barcode column on \(row)")
            // Exercises makeChangeDict's multi-row timezone-conversion path for .date columns.
            // Source and target timezone are both TimeZone.current here, so the value round-trips unchanged.
            XCTAssertEqual(cellValue(documentEditor, row: row, column: rootDateColumnID)?.number, dateEpochMillis, "date column on \(row)")
        }
    }

    func testBulkEdit_appliesValueToAllSelectedRows() async throws {
        let documentEditor = DocumentEditor(document: createTestDocument(), config: DocumentEditorConfig(validateSchema: false))
        let viewModel = try await createCollectionViewModel(documentEditor: documentEditor)
        sleep(10)

        let unselectedBefore = cellText(documentEditor, row: rootRowUnselected, column: rootTextColumnID)
        viewModel.tableDataModel.selectedRows = [rootRowA, rootRowB]

        await viewModel.bulkEdit(changes: [rootTextColumnID: .string("Testing")])
        waitForMainQueueToDrain()

        XCTAssertEqual(cellText(documentEditor, row: rootRowA, column: rootTextColumnID), "Testing", "Selected root row A should get the bulk value")
        XCTAssertEqual(cellText(documentEditor, row: rootRowB, column: rootTextColumnID), "Testing", "Selected root row B should get the bulk value")
        XCTAssertEqual(cellText(documentEditor, row: rootRowUnselected, column: rootTextColumnID), unselectedBefore, "Unselected root row must be untouched")
    }

    func testBulkEdit_unknownColumnID_isNoOpAndDoesNotCrash() async throws {
        let documentEditor = DocumentEditor(document: createTestDocument(), config: DocumentEditorConfig(validateSchema: false))
        let viewModel = try await createCollectionViewModel(documentEditor: documentEditor)
        sleep(10)

        let before = cellText(documentEditor, row: rootRowA, column: rootTextColumnID)
        viewModel.tableDataModel.selectedRows = [rootRowA, rootRowB]

        await viewModel.bulkEdit(changes: ["nonexistent-column-id": .string("ShouldNotApply")])
        waitForMainQueueToDrain()

        XCTAssertEqual(cellText(documentEditor, row: rootRowA, column: rootTextColumnID), before, "An unknown columnID must not mutate any cell")
    }

    func testBulkEdit_emptyChanges_isNoOp() async throws {
        let documentEditor = DocumentEditor(document: createTestDocument(), config: DocumentEditorConfig(validateSchema: false))
        let viewModel = try await createCollectionViewModel(documentEditor: documentEditor)
        sleep(10)

        let before = cellText(documentEditor, row: rootRowA, column: rootTextColumnID)
        viewModel.tableDataModel.selectedRows = [rootRowA, rootRowB]

        await viewModel.bulkEdit(changes: [:])
        waitForMainQueueToDrain()

        XCTAssertEqual(cellText(documentEditor, row: rootRowA, column: rootTextColumnID), before, "Empty changes must be a no-op")
    }

    func testBulkEdit_rowWithFewerCellsThanColumns_doesNotCrash() async throws {
        let documentEditor = DocumentEditor(document: createTestDocument(), config: DocumentEditorConfig(validateSchema: false))
        let viewModel = try await createCollectionViewModel(documentEditor: documentEditor)
        sleep(10)

        guard let idx = viewModel.tableDataModel.filteredcellModels.firstIndex(where: { $0.rowID == rootRowA }) else {
            return XCTFail("Row \(rootRowA) not found in filteredcellModels")
        }
        viewModel.tableDataModel.selectedRows = [rootRowA]
        viewModel.tableDataModel.filteredcellModels[idx].cells = []

        await viewModel.bulkEdit(changes: [rootTextColumnID: .string("Testing")])
        waitForMainQueueToDrain()

        XCTAssertEqual(cellText(documentEditor, row: rootRowA, column: rootTextColumnID), "Testing", "bulkEdit must complete and persist despite a truncated cells array")
    }

    // MARK: - updateCellModelForNested — regression for the ServiceTrade/RC31 OOB crash
    //
    // A nested rowUpdate without schemaId falls back to the root schema, so the caller's
    // `colIndex` is computed against the (wider) root columns and can point past the
    // nested row's own `cells`. The old body did `cells[colIndex]` directly → EXC_BAD_ACCESS.
    // The fix ignores the positional colIndex and re-resolves the cell by its column id.

    // colIndex is deliberately out of range; the fix must still land the update on the
    // correct cell by matching its column id, not crash on cells[colIndex].
    func testUpdateCellModelForNested_outOfRangeColIndex_matchesByColumnIDInsteadOfCrashing() async throws {
        let documentEditor = DocumentEditor(document: createTestDocument(), config: DocumentEditorConfig(validateSchema: false))
        let viewModel = try await createCollectionViewModel(documentEditor: documentEditor)
        sleep(10)

        guard let idx = viewModel.tableDataModel.filteredcellModels.firstIndex(where: { $0.rowID == rootRowA }),
              let cell = viewModel.tableDataModel.filteredcellModels[idx].cells.first(where: { $0.data.id == rootTextColumnID }) else {
            return XCTFail("Row \(rootRowA) / column \(rootTextColumnID) not found in filteredcellModels")
        }

        var updated = cell.data
        updated.title = "guard-worked"
        // Far past the row's cell count — the pre-fix body would subscript out of bounds.
        viewModel.tableDataModel.updateCellModelForNested(rowId: rootRowA, colIndex: 999, cellDataModel: updated, isBulkEdit: false)

        let landed = viewModel.tableDataModel.filteredcellModels[idx].cells.first(where: { $0.data.id == rootTextColumnID })?.data.title
        XCTAssertEqual(landed, "guard-worked", "The update must land on the id-matched cell despite an out-of-range colIndex")
    }

    // The nested-row case: the row holds fewer cells than the root-derived colIndex.
    // Must be a safe no-op (the schemaId-less update can't resolve a cell), never a crash.
    func testUpdateCellModelForNested_rowCellsNarrowerThanColIndex_isNoOpAndDoesNotCrash() async throws {
        let documentEditor = DocumentEditor(document: createTestDocument(), config: DocumentEditorConfig(validateSchema: false))
        let viewModel = try await createCollectionViewModel(documentEditor: documentEditor)
        sleep(10)

        guard let idx = viewModel.tableDataModel.filteredcellModels.firstIndex(where: { $0.rowID == rootRowA }),
              let cell = viewModel.tableDataModel.filteredcellModels[idx].cells.first(where: { $0.data.id == rootTextColumnID }) else {
            return XCTFail("Row \(rootRowA) / column \(rootTextColumnID) not found in filteredcellModels")
        }

        // Emulate a nested row whose cells are narrower than the root column list.
        viewModel.tableDataModel.filteredcellModels[idx].cells = []

        var updated = cell.data
        updated.title = "should-not-apply"
        viewModel.tableDataModel.updateCellModelForNested(rowId: rootRowA, colIndex: 999, cellDataModel: updated, isBulkEdit: false)

        XCTAssertTrue(viewModel.tableDataModel.filteredcellModels[idx].cells.isEmpty, "A column id absent from the row's cells must be a safe no-op, not a crash")
    }

    // End-to-end on the real apply path: an external field.value.rowUpdate to a NESTED
    // row with NO schemaId falls back to the root schema, and updateUIModels then drives
    // colIndex across the root columns. When the nested row holds fewer cells than the
    // root has columns, the old code indexed past the row's cells → the reported crash.
    //
    // ChangerHandlerUnit's schemas all have 9 columns, so the counts never mismatch on
    // their own; we truncate the expanded nested row's cells to force the narrow-row
    // condition the real doc had (root 8 cols / nested 1), then push the schemaId-less
    // update through documentEditor.change so the full
    // handleFieldValueRowUpdate → applyRowEditChanges → updateUIModels path stays covered.
    func testExternalRowUpdate_nestedRowWithoutSchemaId_doesNotCrash() async throws {
        let documentEditor = DocumentEditor(document: createTestDocument(), config: DocumentEditorConfig(validateSchema: false))
        let viewModel = try await createCollectionViewModel(documentEditor: documentEditor)
        sleep(10)

        // Child of root row 68575bb9… under schema 685753949107b403e2e4a949.
        let nestedRowID = "68575bc1921b69c15fad6c3f"
        XCTAssertTrue(viewModel.expandToRow(rowId: nestedRowID),
                      "Nested row must be built into filteredcellModels for the apply path to touch it")

        // Force the narrow-row mismatch: keep only the first cell so the root-derived
        // colIndex (up to 8) runs past this row's cells, exactly as in the crash report.
        guard let nestedIdx = viewModel.tableDataModel.filteredcellModels.firstIndex(where: { $0.rowID == nestedRowID }),
              let firstCell = viewModel.tableDataModel.filteredcellModels[nestedIdx].cells.first else {
            return XCTFail("Expanded nested row \(nestedRowID) not found in filteredcellModels")
        }
        viewModel.tableDataModel.filteredcellModels[nestedIdx].cells = [firstCell]

        // schemaId deliberately omitted → root-schema fallback (the crash trigger).
        let change = externalChange(target: "field.value.rowUpdate", change: [
            "rowId": nestedRowID,
            "row": ["_id": nestedRowID, "cells": [rootTextColumnID: "x"] as [String: Any]] as [String: Any]
        ])
        documentEditor.change(changes: [change])
        waitForMainQueueToDrain()

        // Reaching here without an out-of-bounds crash is the assertion.
        XCTAssertNotNil(viewModel.tableDataModel.filteredcellModels.first(where: { $0.rowID == nestedRowID }),
                        "Nested row must still be present after the schemaId-less update")
    }

    // Reproduces the off-main validate() data race that crashes in production: background readers
    // call validate() while the main thread churns a row's cell-logic cache, as editing does.
    // Unguarded, the concurrent Dictionary access crashes on a normal run; guarded, it passes.
    // Synchronous so the writer stays on the main thread (an async XCTest body would not).
    func testDataRace_validateOffMain_cacheChurn() throws {
        let documentEditor = DocumentEditor(document: createTestDocument(), config: DocumentEditorConfig(validateSchema: false))

        let setupField = documentEditor.field(fieldID: tableFieldID)
        let fieldHeaderModel = FieldHeaderModel(title: setupField?.title, required: setupField?.required, tipDescription: setupField?.tipDescription, tipTitle: setupField?.tipTitle, tipVisible: setupField?.tipVisible, visibleLimitInFields: documentEditor.decoratorConfig.visibleLimitInFields)
        guard let tableDataModel = TableDataModel(fieldHeaderModel: fieldHeaderModel, mode: .fill, documentEditor: documentEditor, fieldIdentifier: FieldIdentifier(fieldID: tableFieldID, pageID: pageID, fileID: fileID)) else {
            return XCTFail("TableDataModel not found for \(tableFieldID)")
        }
        _ = CollectionViewModel(tableDataModel: tableDataModel)

        guard let field = documentEditor.field(fieldID: tableFieldID),
              let rootSchemaKey = field.schema?.first(where: { $0.value.root == true })?.key,
              let row = field.valueToValueElements?.first,
              let rowID = row.id else {
            return XCTFail("Collection field \(tableFieldID) must have a root schema and at least one row")
        }

        let iterations = 20_000
        let readerCount = 3
        let readers = DispatchGroup()

        // Readers: validate() off-main — the racing call from the production crash.
        for i in 0..<readerCount {
            let readerQ = DispatchQueue(label: "com.servicetrade.forms.search.\(i)")
            readers.enter()
            readerQ.async {
                for _ in 0..<iterations { _ = documentEditor.validate() }
                readers.leave()
            }
        }

        // Writer: churn the row's cell-logic cache on main, as editing does (remove then re-add).
        for _ in 0..<iterations {
            documentEditor.conditionalLogicHandler.removeCellLogicForRow(fieldID: tableFieldID, rowID: rowID)
            documentEditor.conditionalLogicHandler.addCellLogicForNewRow(fieldID: tableFieldID, schemaID: rootSchemaKey, row: row)
        }

        readers.wait()
    }

    // MARK: - bulkEdit(changes:) keeps the nested-schema visibility map in step
    //
    // The visibility map is read on the main thread from SwiftUI body evaluation, so the
    // update has to happen in refreshRowsOnLogic (main actor) rather than inside
    // updateBulkLocalCellModels (bulk-edit queue). These lock in the *behaviour* that move
    // has to preserve: drop the call and the map goes stale, so the nested table stays on
    // screen after a bulk edit that should have hidden it.
    //
    // Schema 685753949107b403e2e4a949 declares `action: hide, eval: and` over five root
    // columns, so it hides only when all five match at once.

    private var hideDepth2SchemaID: String { "685753949107b403e2e4a949" }
    private var rootDropdownColumnID: String { "684c3fed52b1d1145f1e2790" }
    private var rootNumberColumnID: String { "685753044b333dd442ea29d4" }
    private var rootMultiColumnID: String { "6857530158fb7edb102344fa" }
    private var rootBarcodeColumnID: String { "68575312d8c5679a05ee29e0" }

    private func schemaIsVisible(_ documentEditor: DocumentEditor, row: String, schema: String) -> Bool {
        documentEditor.shouldShowSchema(
            for: tableFieldID,
            rowSchemaID: RowSchemaID(rowID: row, schemaID: schema)
        )
    }

    /// Values that satisfy every condition of the hide logic at once.
    /// `?=` is "contains", `*=` is "is not empty", `!=` needs any other dropdown option.
    private var hidingChanges: [String: ValueUnion] {
        [
            rootTextColumnID: .string("hide depth2"),
            rootDropdownColumnID: .string("684c3fedf47cc0fea6bca947"),
            rootNumberColumnID: .double(1000),
            rootBarcodeColumnID: .string("BC-567"),
            rootMultiColumnID: .array(["68575301e490d0ce22ae5e7b"])
        ]
    }

    func testBulkEdit_hidesNestedSchemaOnEveryEditedRow() async throws {
        let documentEditor = DocumentEditor(document: createTestDocument(), config: DocumentEditorConfig(validateSchema: false))
        let viewModel = try await createCollectionViewModel(documentEditor: documentEditor)
        sleep(10)

        for row in [rootRowA, rootRowB, rootRowUnselected] {
            XCTAssertTrue(schemaIsVisible(documentEditor, row: row, schema: hideDepth2SchemaID),
                          "Precondition: nested schema starts visible on \(row)")
        }

        viewModel.tableDataModel.selectedRows = [rootRowA, rootRowB]
        await viewModel.bulkEdit(changes: hidingChanges)
        waitForMainQueueToDrain()

        XCTAssertFalse(schemaIsVisible(documentEditor, row: rootRowA, schema: hideDepth2SchemaID),
                       "All five hide conditions now match on row A, so the nested schema must be hidden")
        XCTAssertFalse(schemaIsVisible(documentEditor, row: rootRowB, schema: hideDepth2SchemaID),
                       "The bulk edit applies to every selected row, so row B must hide too")
        XCTAssertTrue(schemaIsVisible(documentEditor, row: rootRowUnselected, schema: hideDepth2SchemaID),
                      "An unselected row was not edited, so its visibility must be untouched")
    }

    /// The map has to move back as well — `updateSchemaVisibility` only writes when the
    /// state actually changed, so a one-way test would pass on a half-broken update.
    func testBulkEdit_revealsNestedSchemaWhenConditionsStopMatching() async throws {
        let documentEditor = DocumentEditor(document: createTestDocument(), config: DocumentEditorConfig(validateSchema: false))
        let viewModel = try await createCollectionViewModel(documentEditor: documentEditor)
        sleep(10)

        viewModel.tableDataModel.selectedRows = [rootRowA]
        await viewModel.bulkEdit(changes: hidingChanges)
        waitForMainQueueToDrain()
        XCTAssertFalse(schemaIsVisible(documentEditor, row: rootRowA, schema: hideDepth2SchemaID),
                       "Precondition: the schema is hidden before we break the condition")

        // Breaking the text condition alone is enough - the logic evaluates with `and`.
        await viewModel.bulkEdit(changes: [rootTextColumnID: .string("show depth2 again")])
        waitForMainQueueToDrain()

        XCTAssertTrue(schemaIsVisible(documentEditor, row: rootRowA, schema: hideDepth2SchemaID),
                      "One condition no longer matches, so the nested schema must come back")
    }

    /// A bulk edit on a column no schema logic depends on must not disturb the map.
    func testBulkEdit_onUnrelatedColumnLeavesVisibilityUntouched() async throws {
        let documentEditor = DocumentEditor(document: createTestDocument(), config: DocumentEditorConfig(validateSchema: false))
        let viewModel = try await createCollectionViewModel(documentEditor: documentEditor)
        sleep(10)

        viewModel.tableDataModel.selectedRows = [rootRowA]
        await viewModel.bulkEdit(changes: [rootDateColumnID: .double(1749000000000)])
        waitForMainQueueToDrain()

        XCTAssertTrue(schemaIsVisible(documentEditor, row: rootRowA, schema: hideDepth2SchemaID),
                      "The date column is not referenced by any schema logic, so nothing should change")
    }

    // MARK: - External changes keep the nested-schema visibility map in step
    //
    // documentEditor.change(changes:) is the API/host-app entry point, a different route
    // into the view model than bulkEdit: rowUpdate lands in applyRowEditChanges and
    // rowCreate in addNestedCellModel. Both have to refresh the visibility map, otherwise
    // a nested table stays on screen after a change the host pushed in.

    private func externalChange(target: String, change: [String: Any]) -> Change {
        Change(dictionary: [
            "target": target,
            "_id": "685750eff3216b45ffe73c80",
            "identifier": "doc_685750eff3216b45ffe73c80",
            "fieldIdentifier": "field_68575112847f32f878c77daf",
            "fieldPositionId": "68575112158ff5dbaa9f78e1",
            "fieldId": tableFieldID,
            "fileId": fileID,
            "pageId": pageID,
            "sdk": "swift",
            "v": 1,
            "createdOn": Date().timeIntervalSince1970,
            "change": change
        ])
    }

    private func externalRowUpdate(rowID: String, cells: [String: Any]) -> Change {
        externalChange(target: "field.value.rowUpdate", change: [
            "rowId": rowID,
            "schemaId": "collectionSchemaId",
            "parentPath": "",
            "row": ["_id": rowID, "cells": cells] as [String: Any]
        ])
    }

    /// The raw-JSON form of `hidingChanges`, derived from it so the two cannot drift apart.
    private var hidingCells: [String: Any] {
        hidingChanges.compactMapValues { $0.dictionary }
    }

    func testExternalRowUpdate_hidesNestedSchemaOnTheEditedRow() async throws {
        let documentEditor = DocumentEditor(document: createTestDocument(), validateSchema: false)
        _ = try await createCollectionViewModel(documentEditor: documentEditor)
        sleep(10)

        XCTAssertTrue(schemaIsVisible(documentEditor, row: rootRowA, schema: hideDepth2SchemaID),
                      "Precondition: nested schema starts visible on row A")

        documentEditor.change(changes: [externalRowUpdate(rowID: rootRowA, cells: hidingCells)])
        waitForMainQueueToDrain()

        XCTAssertFalse(schemaIsVisible(documentEditor, row: rootRowA, schema: hideDepth2SchemaID),
                       "The external update makes all five hide conditions match, so the nested schema must be hidden")
        XCTAssertTrue(schemaIsVisible(documentEditor, row: rootRowB, schema: hideDepth2SchemaID),
                      "The change targets one row, so every other row's visibility must be untouched")
    }

    /// The map has to move back too - `updateSchemaVisibility` only writes when the state
    /// actually changed, so a one-way test would pass on a half-broken update.
    func testExternalRowUpdate_revealsNestedSchemaWhenConditionsStopMatching() async throws {
        let documentEditor = DocumentEditor(document: createTestDocument(), validateSchema: false)
        _ = try await createCollectionViewModel(documentEditor: documentEditor)
        sleep(10)

        documentEditor.change(changes: [externalRowUpdate(rowID: rootRowA, cells: hidingCells)])
        waitForMainQueueToDrain()
        XCTAssertFalse(schemaIsVisible(documentEditor, row: rootRowA, schema: hideDepth2SchemaID),
                       "Precondition: the schema is hidden before we break the condition")

        // Breaking the text condition alone is enough - the logic evaluates with `and`.
        documentEditor.change(changes: [externalRowUpdate(rowID: rootRowA, cells: [rootTextColumnID: "show depth2 again"])])
        waitForMainQueueToDrain()

        XCTAssertTrue(schemaIsVisible(documentEditor, row: rootRowA, schema: hideDepth2SchemaID),
                      "One condition no longer matches, so the nested schema must come back")
    }

    /// An external update on a column no schema logic depends on must not disturb the map.
    func testExternalRowUpdate_onUnrelatedColumnLeavesVisibilityUntouched() async throws {
        let documentEditor = DocumentEditor(document: createTestDocument(), validateSchema: false)
        _ = try await createCollectionViewModel(documentEditor: documentEditor)
        sleep(10)

        documentEditor.change(changes: [externalRowUpdate(rowID: rootRowA, cells: [rootDateColumnID: 1749000000000])])
        waitForMainQueueToDrain()

        XCTAssertTrue(schemaIsVisible(documentEditor, row: rootRowA, schema: hideDepth2SchemaID),
                      "The date column is not referenced by any schema logic, so nothing should change")
    }

    /// A row the host creates has to be evaluated too, not left to the read-side default.
    func testExternalRowCreate_evaluatesVisibilityForTheNewRow() async throws {
        let documentEditor = DocumentEditor(document: createTestDocument(), validateSchema: false)
        _ = try await createCollectionViewModel(documentEditor: documentEditor)
        sleep(10)

        let newRowID = "68b6cae471b0cf51b557e9e2"
        let create = externalChange(target: "field.value.rowCreate", change: [
            "schemaId": "collectionSchemaId",
            "parentPath": "",
            "targetRowIndex": 4,
            "row": [
                "_id": newRowID,
                "cells": hidingCells,
                "children": [hideDepth2SchemaID: ["value": [] as [Any]] as [String: Any]] as [String: Any]
            ] as [String: Any]
        ])

        documentEditor.change(changes: [create])
        waitForMainQueueToDrain()

        XCTAssertFalse(schemaIsVisible(documentEditor, row: newRowID, schema: hideDepth2SchemaID),
                       "The created row's cells match the hide logic, so its nested schema must start hidden")
    }

    // MARK: - maxRows (per-schema row limit)
    //
    // Collections enforce maxRows per schema level: the root schema limits the top-level
    // rows, each nested schema limits its own level. The limit lives on `Schema.maxRows`.
    // UI disables the add-row affordances via `canAddRows(schemaKey:parentRowID:)`; the external
    // host path (`insertRow(for:)`) blocks + warns when the level is already at its limit.

    private let rootSchemaID = "collectionSchemaId"

    /// Injects `maxRows` onto a given schema of the collection field, before the editor is built.
    private func documentWithSchemaMaxRows(schemaKey: String, _ maxRows: Int?) -> JoyDoc {
        var document = createTestDocument()
        var fields = document.fields
        guard let idx = fields.firstIndex(where: { $0.id == tableFieldID }) else { return document }
        var schema = fields[idx].schema ?? [:]
        if var s = schema[schemaKey] {
            s.maxRows = maxRows
            schema[schemaKey] = s
        }
        fields[idx].schema = schema
        document.fields = fields
        return document
    }

    private func rootRowCount(_ documentEditor: DocumentEditor) -> Int {
        documentEditor.field(fieldID: tableFieldID)?.valueToValueElements?.filter { !($0.deleted ?? false) }.count ?? 0
    }

    /// Injects field-level `maxRows` onto the collection field, before the editor is built.
    private func documentWithFieldMaxRows(_ maxRows: Int?) -> JoyDoc {
        var document = createTestDocument()
        var fields = document.fields
        guard let idx = fields.firstIndex(where: { $0.id == tableFieldID }) else { return document }
        fields[idx].maxRows = maxRows
        document.fields = fields
        return document
    }

    func testIsRowLimitReached_falseForCollectionField() {
        // Collections enforce maxRows per schema, not field-level; the field-level engine helper
        // must ignore them so it can't block ahead of the per-schema check.
        let documentEditor = DocumentEditor(document: documentWithFieldMaxRows(1), config: DocumentEditorConfig(validateSchema: false))
        XCTAssertFalse(documentEditor.isRowLimitReached(fieldID: tableFieldID),
                       "isRowLimitReached must exclude collection fields even when field-level maxRows is set")
    }

    private func externalRootRowCreate(rowID: String) -> Change {
        externalChange(target: "field.value.rowCreate", change: [
            "schemaId": rootSchemaID,
            "parentPath": "",
            "targetRowIndex": 4,
            "row": [
                "_id": rowID,
                "cells": [:] as [String: Any],
                "children": [hideDepth2SchemaID: ["value": [] as [Any]] as [String: Any]] as [String: Any]
            ] as [String: Any]
        ])
    }

    func testSchemaMaxRows_absentByDefault_readsNil() {
        let document = createTestDocument()
        let schema = document.fields.first(where: { $0.id == tableFieldID })?.schema?[rootSchemaID]
        XCTAssertNil(schema?.maxRows, "maxRows should be absent on the root schema by default")
    }

    func testSchemaMaxRows_roundTripsThroughDictionary() {
        let document = documentWithSchemaMaxRows(schemaKey: rootSchemaID, 3)
        let schema = document.fields.first(where: { $0.id == tableFieldID })?.schema?[rootSchemaID]
        XCTAssertEqual(schema?.maxRows, 3, "maxRows should round-trip through the schema dictionary")
    }

    func testCanAddRow_root_trueWhenNoLimit() async throws {
        let documentEditor = DocumentEditor(document: createTestDocument(), config: DocumentEditorConfig(validateSchema: false))
        let viewModel = try await createCollectionViewModel(documentEditor: documentEditor)
        XCTAssertTrue(viewModel.canAddRows(schemaKey: viewModel.rootSchemaKey), "No limit means rows can always be added")
    }

    func testCanAddRow_root_falseWhenAtLimit() async throws {
        let documentEditor = DocumentEditor(document: documentWithSchemaMaxRows(schemaKey: rootSchemaID, 4), config: DocumentEditorConfig(validateSchema: false))
        let viewModel = try await createCollectionViewModel(documentEditor: documentEditor)
        XCTAssertFalse(viewModel.canAddRows(schemaKey: viewModel.rootSchemaKey), "At four rows with maxRows 4, no more rows may be added")
    }

    func testCanAddRow_root_trueWhenBelowLimit() async throws {
        let documentEditor = DocumentEditor(document: documentWithSchemaMaxRows(schemaKey: rootSchemaID, 5), config: DocumentEditorConfig(validateSchema: false))
        let viewModel = try await createCollectionViewModel(documentEditor: documentEditor)
        XCTAssertTrue(viewModel.canAddRows(schemaKey: viewModel.rootSchemaKey), "Four rows with maxRows 5 still allows one more")
    }

    func testExternalRowCreate_root_preservedWhenAtLimit() async throws {
        let documentEditor = DocumentEditor(document: documentWithSchemaMaxRows(schemaKey: rootSchemaID, 4), config: DocumentEditorConfig(validateSchema: false))
        _ = try await createCollectionViewModel(documentEditor: documentEditor)
        sleep(10)

        XCTAssertEqual(rootRowCount(documentEditor), 4, "Precondition: at the limit")
        documentEditor.change(changes: [externalRootRowCreate(rowID: "68b6cae471b0cf51b557e9e2")])
        waitForMainQueueToDrain()

        XCTAssertEqual(rootRowCount(documentEditor), 5, "A received row at the limit must still be applied so offline clients stay in sync")
    }

    func testExternalRowCreate_root_allowedWhenNoLimit() async throws {
        let documentEditor = DocumentEditor(document: createTestDocument(), config: DocumentEditorConfig(validateSchema: false))
        _ = try await createCollectionViewModel(documentEditor: documentEditor)
        sleep(10)

        XCTAssertEqual(rootRowCount(documentEditor), 4, "Precondition: four rows, no limit")
        documentEditor.change(changes: [externalRootRowCreate(rowID: "68b6cae471b0cf51b557e9e2")])
        waitForMainQueueToDrain()

        XCTAssertEqual(rootRowCount(documentEditor), 5, "With no limit the external row must be inserted")
    }

    func testExternalRowCreate_root_preservedPastLimit() async throws {
        let documentEditor = DocumentEditor(document: documentWithSchemaMaxRows(schemaKey: rootSchemaID, 5), config: DocumentEditorConfig(validateSchema: false))
        _ = try await createCollectionViewModel(documentEditor: documentEditor)
        sleep(10)

        documentEditor.change(changes: [externalRootRowCreate(rowID: "68b6cae471b0cf51b557e9e2")])
        waitForMainQueueToDrain()
        XCTAssertEqual(rootRowCount(documentEditor), 5, "First add fills the fifth slot")

        documentEditor.change(changes: [externalRootRowCreate(rowID: "68b6cae471b0cf51b557e9e3")])
        waitForMainQueueToDrain()
        XCTAssertEqual(rootRowCount(documentEditor), 6, "A received row past the limit must still be applied so offline clients stay in sync")
    }

    // MARK: remainingCapacity for the current selection (drives the duplicate popover's on-screen message)

    func testRemainingCapacityForSelection_root_nilWhenNoLimit() async throws {
        let documentEditor = DocumentEditor(document: createTestDocument(), config: DocumentEditorConfig(validateSchema: false))
        let viewModel = try await createCollectionViewModel(documentEditor: documentEditor)
        XCTAssertNil(viewModel.remainingCapacity(schemaKey: viewModel.selectionLevel.schemaKey, parentRowID: viewModel.selectionLevel.parentRowID), "No root maxRows means unlimited capacity (nil)")
    }

    func testRemainingCapacityForSelection_root_valueBelowLimit() async throws {
        let documentEditor = DocumentEditor(document: documentWithSchemaMaxRows(schemaKey: rootSchemaID, 6), config: DocumentEditorConfig(validateSchema: false))
        let viewModel = try await createCollectionViewModel(documentEditor: documentEditor)
        XCTAssertEqual(viewModel.remainingCapacity(schemaKey: viewModel.selectionLevel.schemaKey, parentRowID: viewModel.selectionLevel.parentRowID), 2, "Four root rows with maxRows 6 leaves 2 slots")
    }

    func testRemainingCapacityForSelection_root_zeroAtLimit() async throws {
        let documentEditor = DocumentEditor(document: documentWithSchemaMaxRows(schemaKey: rootSchemaID, 4), config: DocumentEditorConfig(validateSchema: false))
        let viewModel = try await createCollectionViewModel(documentEditor: documentEditor)
        XCTAssertEqual(viewModel.remainingCapacity(schemaKey: viewModel.selectionLevel.schemaKey, parentRowID: viewModel.selectionLevel.parentRowID), 0, "At the limit, remaining capacity is 0")
    }

    func testRemainingCapacityForSelection_root_clampedToZeroWhenOverLimit() async throws {
        let documentEditor = DocumentEditor(document: documentWithSchemaMaxRows(schemaKey: rootSchemaID, 2), config: DocumentEditorConfig(validateSchema: false))
        let viewModel = try await createCollectionViewModel(documentEditor: documentEditor)
        XCTAssertEqual(viewModel.remainingCapacity(schemaKey: viewModel.selectionLevel.schemaKey, parentRowID: viewModel.selectionLevel.parentRowID), 0, "A limit below the current count clamps to 0 (never negative)")
    }

    // MARK: duplicateRow (block + warn when quantity would exceed the schema limit)

    func testDuplicateRow_root_blockedWhenQuantityExceedsLimit() async throws {
        // One free slot, but the user asks to duplicate 3 rows.
        let documentEditor = DocumentEditor(document: documentWithSchemaMaxRows(schemaKey: rootSchemaID, 5), config: DocumentEditorConfig(validateSchema: false, display: DisplayConfig(enableRowDuplicates: true)))
        let viewModel = try await createCollectionViewModel(documentEditor: documentEditor)
        sleep(10)
        XCTAssertEqual(rootRowCount(documentEditor), 4, "Precondition: four root rows")

        viewModel.duplicateRow(rowID: rootRowA, quantity: 3)

        XCTAssertEqual(rootRowCount(documentEditor), 4, "Duplicating more rows than the remaining capacity must be blocked (no-op)")
    }

    func testDuplicateRow_root_allowedWhenQuantityFitsLimit() async throws {
        // Two free slots, duplicate two rows — fills to the limit.
        let documentEditor = DocumentEditor(document: documentWithSchemaMaxRows(schemaKey: rootSchemaID, 6), config: DocumentEditorConfig(validateSchema: false, display: DisplayConfig(enableRowDuplicates: true)))
        let viewModel = try await createCollectionViewModel(documentEditor: documentEditor)
        sleep(10)
        XCTAssertEqual(rootRowCount(documentEditor), 4, "Precondition: four root rows")

        viewModel.duplicateRow(rowID: rootRowA, quantity: 2)

        XCTAssertEqual(rootRowCount(documentEditor), 6, "Duplicating within the remaining capacity should succeed and fill to the limit")
    }

    func testDuplicateRow_root_allowedWhenNoLimit() async throws {
        let documentEditor = DocumentEditor(document: createTestDocument(), config: DocumentEditorConfig(validateSchema: false, display: DisplayConfig(enableRowDuplicates: true)))
        let viewModel = try await createCollectionViewModel(documentEditor: documentEditor)
        sleep(10)
        XCTAssertEqual(rootRowCount(documentEditor), 4, "Precondition: four root rows")

        viewModel.duplicateRow(rowID: rootRowA, quantity: 3)

        XCTAssertEqual(rootRowCount(documentEditor), 7, "With no limit, duplicating any quantity should succeed")
    }

    // MARK: Nested schema maxRows
    //
    // `rootRowA` starts with three children under the nested schema. These exercise the per-schema
    // limit at a nested level, and that the count reads the live value tree (not the asynchronously
    // built `rowToValueElementMap`), so an external nested rowCreate can't bypass the limit before
    // the collection is on screen.

    private func nestedRowCount(_ documentEditor: DocumentEditor, parentRowID: String, schemaKey: String) -> Int {
        documentEditor.field(fieldID: tableFieldID)?.valueToValueElements?
            .first(where: { $0.id == parentRowID })?
            .childrens?[schemaKey]?.valueToValueElements?
            .filter { !($0.deleted ?? false) }.count ?? 0
    }

    private func externalNestedRowCreate(rowID: String, parentRootIndex: Int, schemaKey: String, targetRowIndex: Int) -> Change {
        externalChange(target: "field.value.rowCreate", change: [
            "schemaId": schemaKey,
            "parentPath": "\(parentRootIndex).\(schemaKey)",
            "targetRowIndex": targetRowIndex,
            "row": [
                "_id": rowID,
                "cells": [:] as [String: Any],
                "children": [:] as [String: Any]
            ] as [String: Any]
        ])
    }

    func testCanAddRow_nested_trueWhenNoLimit() async throws {
        let documentEditor = DocumentEditor(document: createTestDocument(), config: DocumentEditorConfig(validateSchema: false))
        let viewModel = try await createCollectionViewModel(documentEditor: documentEditor)
        XCTAssertTrue(viewModel.canAddRows(schemaKey: hideDepth2SchemaID, parentRowID: rootRowA),
                      "No nested limit means rows can always be added")
    }

    func testCanAddRow_nested_falseWhenAtLimit() async throws {
        // Fresh view model, no `sleep`: proves the limit holds even before the async map is built.
        let documentEditor = DocumentEditor(document: documentWithSchemaMaxRows(schemaKey: hideDepth2SchemaID, 3), config: DocumentEditorConfig(validateSchema: false))
        let viewModel = try await createCollectionViewModel(documentEditor: documentEditor)
        XCTAssertFalse(viewModel.canAddRows(schemaKey: hideDepth2SchemaID, parentRowID: rootRowA),
                       "Three nested rows with maxRows 3 blocks adding more")
    }

    func testCanAddRow_nested_trueWhenBelowLimit() async throws {
        let documentEditor = DocumentEditor(document: documentWithSchemaMaxRows(schemaKey: hideDepth2SchemaID, 5), config: DocumentEditorConfig(validateSchema: false))
        let viewModel = try await createCollectionViewModel(documentEditor: documentEditor)
        XCTAssertTrue(viewModel.canAddRows(schemaKey: hideDepth2SchemaID, parentRowID: rootRowA),
                      "Three nested rows with maxRows 5 still allows more")
    }

    func testExternalRowCreate_nested_preservedWhenAtLimit() async throws {
        let documentEditor = DocumentEditor(document: documentWithSchemaMaxRows(schemaKey: hideDepth2SchemaID, 3), config: DocumentEditorConfig(validateSchema: false))
        _ = try await createCollectionViewModel(documentEditor: documentEditor)
        sleep(10)
        XCTAssertEqual(nestedRowCount(documentEditor, parentRowID: rootRowA, schemaKey: hideDepth2SchemaID), 3, "Precondition: nested level at the limit")

        documentEditor.change(changes: [externalNestedRowCreate(rowID: "68b6cae471b0cf51b557e9f1", parentRootIndex: 0, schemaKey: hideDepth2SchemaID, targetRowIndex: 3)])
        waitForMainQueueToDrain()

        XCTAssertEqual(nestedRowCount(documentEditor, parentRowID: rootRowA, schemaKey: hideDepth2SchemaID), 4,
                       "A received nested row at the limit must still be applied so offline clients stay in sync")
    }

    func testExternalRowCreate_nested_allowedWhenBelowLimit() async throws {
        let documentEditor = DocumentEditor(document: documentWithSchemaMaxRows(schemaKey: hideDepth2SchemaID, 5), config: DocumentEditorConfig(validateSchema: false))
        _ = try await createCollectionViewModel(documentEditor: documentEditor)
        sleep(10)
        XCTAssertEqual(nestedRowCount(documentEditor, parentRowID: rootRowA, schemaKey: hideDepth2SchemaID), 3, "Precondition: three nested rows, below the limit")

        documentEditor.change(changes: [externalNestedRowCreate(rowID: "68b6cae471b0cf51b557e9f2", parentRootIndex: 0, schemaKey: hideDepth2SchemaID, targetRowIndex: 3)])
        waitForMainQueueToDrain()

        XCTAssertEqual(nestedRowCount(documentEditor, parentRowID: rootRowA, schemaKey: hideDepth2SchemaID), 4,
                       "Below the limit, the external nested row must be inserted")
    }

    // MARK: duplicate with children — descendant (child/grandchild) limit preflight
    //
    // Duplicating a row with `includeChildren` copies the whole subtree. Each copied child table is a
    // fresh instance, so its copied non-deleted rows must fit under that schema's maxRows. The whole
    // duplication is rejected atomically if any descendant copy would overflow. An already-over-limit
    // source is never rejected — only the copy is measured. `rootRowA`'s first Depth-2 child holds three
    // Depth-3 (grandchild) rows, so the Depth-3 schema is the deepest level these exercise.

    private let depth3SchemaID = "685753be00360cf5d545a89e"

    func testDuplicateRow_withChildren_blockedWhenGrandchildExceedsLimit() async throws {
        // Depth-3 maxRows 2, but a copied Depth-3 table would carry three rows.
        let documentEditor = DocumentEditor(document: documentWithSchemaMaxRows(schemaKey: depth3SchemaID, 2), config: DocumentEditorConfig(validateSchema: false, display: DisplayConfig(enableRowDuplicates: true)))
        let viewModel = try await createCollectionViewModel(documentEditor: documentEditor)
        sleep(10)
        XCTAssertEqual(rootRowCount(documentEditor), 4, "Precondition: four root rows")

        viewModel.duplicateRow(rowID: rootRowA, quantity: 1, includeChildren: true)

        XCTAssertEqual(rootRowCount(documentEditor), 4,
                       "Duplicating with children must be rejected atomically when a grandchild table would exceed its maxRows")
    }

    func testDuplicateRow_withChildren_allowedWhenDescendantAtCapacity() async throws {
        // Depth-3 maxRows 3 == the largest copied Depth-3 table, so every copy fits exactly.
        let documentEditor = DocumentEditor(document: documentWithSchemaMaxRows(schemaKey: depth3SchemaID, 3), config: DocumentEditorConfig(validateSchema: false, display: DisplayConfig(enableRowDuplicates: true)))
        let viewModel = try await createCollectionViewModel(documentEditor: documentEditor)
        sleep(10)
        XCTAssertEqual(rootRowCount(documentEditor), 4, "Precondition: four root rows")

        viewModel.duplicateRow(rowID: rootRowA, quantity: 1, includeChildren: true)

        XCTAssertEqual(rootRowCount(documentEditor), 5,
                       "A descendant exactly at capacity still allows the duplication")
    }

    func testDuplicateRow_withoutChildren_allowedEvenWhenDescendantWouldExceedLimit() async throws {
        // Depth-3 maxRows 2 would overflow if children were copied, but includeChildren is false.
        let documentEditor = DocumentEditor(document: documentWithSchemaMaxRows(schemaKey: depth3SchemaID, 2), config: DocumentEditorConfig(validateSchema: false, display: DisplayConfig(enableRowDuplicates: true)))
        let viewModel = try await createCollectionViewModel(documentEditor: documentEditor)
        sleep(10)
        XCTAssertEqual(rootRowCount(documentEditor), 4, "Precondition: four root rows")

        viewModel.duplicateRow(rowID: rootRowA, quantity: 1, includeChildren: false)

        XCTAssertEqual(rootRowCount(documentEditor), 5,
                       "Without children the descendant limit is irrelevant and duplication succeeds")
    }

    // With row duplication disabled, duplicating through the VM must be a no-op that leaves the
    // existing rows intact rather than wiping them.
    func testDuplicateRow_disabled_leavesRowsIntact() async throws {
        let documentEditor = DocumentEditor(document: createTestDocument(), config: DocumentEditorConfig(validateSchema: false, display: DisplayConfig(enableRowDuplicates: false)))
        let viewModel = try await createCollectionViewModel(documentEditor: documentEditor)
        sleep(10)
        XCTAssertEqual(rootRowCount(documentEditor), 4, "Precondition: four root rows")

        viewModel.duplicateRow(rowID: rootRowA, quantity: 2)

        XCTAssertEqual(rootRowCount(documentEditor), 4,
                       "Duplication disabled must be a no-op, not a wipe of the live rows")
        XCTAssertFalse(documentEditor.field(fieldID: tableFieldID)?.valueToValueElements?.isEmpty ?? true,
                       "The field's elements must not be cleared when duplication is disabled")
    }
}
