//
//  CrossPageDecoratorDemoView.swift
//  JoyfillExample
//
//  Purpose
//  -------
//  Demonstrates a *cross-page* Change API call driven by a decorator tap.
//
//  Scenario:
//    1. The document has 8 pages. Every page carries a Table field and a
//       Collection field. Each table's "Name" column has a decorator
//       ("Push to Page 8", action = "PushToPage8").
//    2. On Page 1, open a row of the table and tap that column's decorator.
//    3. The SDK fires `onFocus(event:)` with the decorator action in
//       `event.fieldEvent.target` plus the tapped row/column.
//    4. We catch it and target a DIFFERENT field on a DIFFERENT page —
//       Page 8's Collection field — and push a `field.value.rowCreate`
//       Change that appends a new row there.
//    5. Jump to Page 8 (or navigate there) to see the new row.
//
//  Key point: the Change API resolves the field by `fieldId` in a global
//  field map, so the target field does NOT need to be the visible page.
//

import Foundation
import SwiftUI
import Joyfill
import JoyfillModel

struct CrossPageDecoratorDemoView: View {
    @StateObject private var box = CrossPageDecoratorBox()

    var body: some View {
        VStack(spacing: 0) {
            instructions
            Form(documentEditor: box.editor)
        }
        .navigationTitle("Decorator → Page 8 Cell")
        .navigationBarTitleDisplayMode(.inline)
        .overlay(alignment: .bottom) {
            if let status = box.lastStatus {
                statusBanner(status).padding(.bottom, 24)
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: box.lastStatus)
    }

    private var instructions: some View {
        Text("On Page 1, open a Table row and tap the \"Push to Page 8\" decorator. The app catches onFocus and, via the Change API, adds a new row to Page 8's Collection field. Tap \"Jump to Page 8\" in the banner to verify.")
            .font(.footnote)
            .foregroundColor(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(Color(uiColor: .secondarySystemBackground))
    }

    private func statusBanner(_ text: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.uturn.forward")
            Text(text).font(.subheadline.weight(.medium))
            if box.page8ID != nil {
                Button("Jump to Page 8") { box.jumpToPage8() }
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(Color.white.opacity(0.18))
                    .cornerRadius(8)
            }
        }
        .foregroundColor(.white)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.black.opacity(0.85))
        .cornerRadius(14)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

// MARK: - Box: owns the DocumentEditor and the change handler

private final class CrossPageDecoratorBox: ObservableObject {
    let editor: DocumentEditor
    @Published var lastStatus: String?
    var page8ID: String?

    private let handler = CrossPageDecoratorHandler()

    init() {
        let document = JoyDoc(dictionary: CrossPageDocBuilder.build(pageCount: 8))
        editor = DocumentEditor(
            document: document,
            config: DocumentEditorConfig(
                mode: .fill,
                events: handler,
                license: licenseKey,
                validateSchema: false,
                display: DisplayConfig(singleClickRowEdit: true)
            )
        )
        // 8th page in page order = the cross-page target.
        page8ID = editor.document.files.first?.pageOrder?.dropFirst(7).first

        handler.editor = editor
        handler.onStatus = { [weak self] text in self?.lastStatus = text }
    }

    func jumpToPage8() {
        guard let page8ID else { return }
        editor.currentPageID = page8ID
    }
}

// MARK: - Handler: decorator onFocus -> cross-page rowUpdate

private final class CrossPageDecoratorHandler: FormChangeEvent {
    weak var editor: DocumentEditor?
    var onStatus: ((String) -> Void)?

    private static let triggerAction = "PushToPage8"
    private var pushCount = 0

    func onFocus(event: Event) {
        guard let editor, let f = event.fieldEvent else { return }
        // Decorator taps arrive via onFocus with the action in `target`.
        guard f.target == Self.triggerAction else { return }

        // --- Resolve the target: Page 8's COLLECTION field + its root schema ---
        guard let file = editor.document.files.first,
              let order = file.pageOrder, order.count >= 8,
              let page8ID = order.dropFirst(7).first,
              let page8 = file.pages?.first(where: { $0.id == page8ID }) else {
            report("Could not resolve Page 8")
            return
        }

        // Find the collection field on page 8 via its field positions.
        var targetField: JoyDocField?
        var targetPositionID: String?
        for pos in page8.fieldPositions ?? [] {
            if let fid = pos.field, let fld = editor.field(fieldID: fid), fld.fieldType == .collection {
                targetField = fld
                targetPositionID = pos.id
                break
            }
        }
        guard let collectionField = targetField,
              let targetFieldID = collectionField.id,
              let root = rootSchema(of: collectionField) else {
            report("Page 8 collection/schema not found")
            return
        }

        // Source context (where the tap happened) — just for the status message.
        let srcPage = f.pageID.flatMap { pid in file.pages?.first(where: { $0.id == pid })?.name } ?? "a page"

        pushCount += 1
        // Append the new row after the collection's current rows.
        let appendIndex = collectionField.valueToValueElements?.count ?? 0

        applyRowCreate(
            fileID: file.id ?? "",
            pageID: page8ID,
            fieldID: targetFieldID,
            fieldIdentifier: collectionField.identifier,
            fieldPositionID: targetPositionID ?? "",
            schemaID: root.id,
            columnIDs: root.columnIDs,
            targetRowIndex: appendIndex,
            sourceLabel: "\(srcPage) (#\(pushCount))"
        )
        report("Page 8 → collection → added row #\(pushCount) at index \(appendIndex)")
    }

    // MARK: Change API — cross-page collection row create

    private func applyRowCreate(fileID: String, pageID: String, fieldID: String,
                                fieldIdentifier: String?, fieldPositionID: String,
                                schemaID: String, columnIDs: [String],
                                targetRowIndex: Int, sourceLabel: String) {
        guard let editor else { return }
        let doc = editor.document
        let newRowID = Self.oid()

        // Fill every column so the new row is visibly populated.
        var cells: [String: Any] = [:]
        for colID in columnIDs { cells[colID] = "Added from \(sourceLabel)" }

        let change = Change(
            v: 1,
            sdk: "swift",
            target: "field.value.rowCreate",
            _id: doc.id ?? "",
            identifier: doc.identifier ?? "",
            fileId: fileID,
            pageId: pageID,
            fieldId: fieldID,
            fieldIdentifier: fieldIdentifier,
            fieldPositionId: fieldPositionID,
            change: [
                "schemaId": schemaID,
                "targetRowIndex": targetRowIndex,
                "parentPath": "",
                "row": [
                    "_id": newRowID,
                    "cells": cells,
                    "children": [:] as [String: Any]
                ]
            ],
            createdOn: Date().timeIntervalSince1970
        )
        editor.change(changes: [change])
    }

    // Root schema id + its column ids for a collection field.
    private func rootSchema(of field: JoyDocField) -> (id: String, columnIDs: [String])? {
        guard let schema = field.schema else { return nil }
        for (id, value) in schema where value.root == true {
            return (id, (value.tableColumns ?? []).compactMap { $0.id })
        }
        return nil
    }

    private static func oid() -> String {
        let chars = Array("0123456789abcdef")
        return String((0..<24).map { _ in chars.randomElement()! })
    }

    private func report(_ text: String) {
        DispatchQueue.main.async { [weak self] in self?.onStatus?(text) }
    }

    // Unused FormChangeEvent requirements.
    func onChange(changes: [Change], document: JoyDoc) {}
    func onBlur(event: Event) {}
    func onUpload(event: UploadEvent) {}
    func onCapture(event: CaptureEvent) {}
    func onError(error: JoyfillError) {}
}

// MARK: - Doc builder: N pages, each with a Table + Collection field

private enum CrossPageDocBuilder {
    static func oid() -> String {
        let chars = Array("0123456789abcdef")
        return String((0..<24).map { _ in chars.randomElement()! })
    }

    static func build(pageCount: Int) -> [String: Any] {
        let fileID = oid()
        var pages: [[String: Any]] = []
        var pageOrder: [String] = []
        var fields: [[String: Any]] = []

        for p in 1...pageCount {
            let pageID = oid()
            pageOrder.append(pageID)

            let table = makeTable(fileID: fileID, pageNumber: p)
            let collection = makeCollection(fileID: fileID, pageNumber: p)
            fields.append(table.field)
            fields.append(collection.field)

            pages.append([
                "_id": pageID,
                "name": "Page \(p)",
                "width": 816, "height": 1056,
                "cols": 12, "rowHeight": 8,
                "layout": "grid", "presentation": "normal",
                "margin": 0, "padding": 0, "borderWidth": 0,
                "hidden": false,
                "fieldPositions": [
                    ["_id": oid(), "type": "table", "displayType": "original",
                     "x": 0, "y": 0, "width": 12, "height": 14, "field": table.fieldID],
                    ["_id": oid(), "type": "collection", "displayType": "original",
                     "x": 0, "y": 15, "width": 12, "height": 14, "field": collection.fieldID]
                ]
            ])
        }

        return [
            "_id": oid(),
            "identifier": "cross_page_decorator_demo",
            "type": "document",
            "stage": "published",
            "metadata": [:],
            "fields": fields,
            "files": [[
                "_id": fileID,
                "version": 1,
                "metadata": [:],
                "pageOrder": pageOrder,
                "views": [],
                "pages": pages
            ]]
        ]
    }

    // Table with a Name column (carrying the trigger decorator) and a Status column.
    private static func makeTable(fileID: String, pageNumber: Int) -> (field: [String: Any], fieldID: String) {
        let fieldID = oid()
        let nameCol = oid()
        let statusCol = oid()

        let columns: [[String: Any]] = [
            ["_id": nameCol, "type": "text", "title": "Name", "width": 0, "deleted": false,
             "identifier": "\(fieldID)_column_\(nameCol)",
             "decorators": [[
                 "_id": oid(), "icon": "paperplane", "label": "Push to Page 8",
                 "action": "PushToPage8", "color": "#1c6ea4"
             ]]],
            ["_id": statusCol, "type": "text", "title": "Status", "width": 0, "deleted": false,
             "identifier": "\(fieldID)_column_\(statusCol)"]
        ]

        let rows: [[String: Any]] = (1...3).map { r in
            ["_id": oid(), "deleted": false,
             "cells": [nameCol: "Item \(r)", statusCol: "—"]]
        }

        let field: [String: Any] = [
            "_id": fieldID,
            "file": fileID,
            "type": "table",
            "title": "Table (Page \(pageNumber))",
            "identifier": "field_\(fieldID)",
            "tableColumns": columns,
            "tableColumnOrder": [nameCol, statusCol],
            "rowOrder": rows.map { $0["_id"] as! String },
            "value": rows
        ]
        return (field, fieldID)
    }

    // Flat collection: one root schema with 3 text columns and 2 rows.
    private static func makeCollection(fileID: String, pageNumber: Int) -> (field: [String: Any], fieldID: String) {
        let fieldID = oid()
        let schemaID = oid()
        let c1 = oid(), c2 = oid(), c3 = oid()

        let tableColumns: [[String: Any]] = [
            ["_id": c1, "type": "text", "title": "Task", "width": 0, "deleted": false,
             "identifier": "\(fieldID)_column_\(c1)"],
            ["_id": c2, "type": "text", "title": "Owner", "width": 0, "deleted": false,
             "identifier": "\(fieldID)_column_\(c2)"],
            ["_id": c3, "type": "text", "title": "Notes", "width": 0, "deleted": false,
             "identifier": "\(fieldID)_column_\(c3)"]
        ]

        let rows: [[String: Any]] = (1...2).map { r in
            ["_id": oid(),
             "cells": [c1: "Task \(r)", c2: "Owner \(r)", c3: "—"],
             "children": [:]]
        }

        let field: [String: Any] = [
            "_id": fieldID,
            "file": fileID,
            "type": "collection",
            "title": "Collection (Page \(pageNumber))",
            "identifier": "field_\(fieldID)",
            "schema": [
                schemaID: [
                    "title": "Items",
                    "root": true,
                    "children": [],
                    "tableColumns": tableColumns
                ]
            ],
            "value": rows
        ]
        return (field, fieldID)
    }
}
