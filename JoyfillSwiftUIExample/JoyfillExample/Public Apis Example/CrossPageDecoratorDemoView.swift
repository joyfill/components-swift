//
//  CrossPageDecoratorDemoView.swift
//  JoyfillExample
//
//  Purpose
//  -------
//  Demonstrates *cross-page* Change API calls driven by decorator taps.
//
//  Two decorator sources on Page 1, each carrying one decorator per row
//  operation (Add / Insert below / Edit / Delete / Bulk edit / Bulk delete):
//    • Page 1 TABLE      → Page 8 TABLE        (route "t2t")
//    • Page 1 COLLECTION → Page 8 COLLECTION   (route "c2c")
//
//  Tapping a decorator fires `onFocus(event:)` with the decorator action in
//  `event.fieldEvent.target`. We parse "<op>_<route>", resolve the matching
//  field on Page 8, and push the Change(s). Bulk ops are sent as an array of
//  single-row changes (editor.change ignores the bulk* targets).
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
        .navigationTitle("Decorator → Page 8")
        .navigationBarTitleDisplayMode(.inline)
        .overlay(alignment: .bottom) {
            if let status = box.lastStatus {
                statusBanner(status).padding(.bottom, 24)
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: box.lastStatus)
    }

    private var instructions: some View {
        Text("On Page 1, tap a decorator (Add / Insert below / Edit / Delete / Bulk edit / Bulk delete) to drive Page 8 cross-page. Page 1 Table → Page 8 Table; Page 1 Collection → Page 8 Collection. Tap \"Jump to Page 8\" to verify. Note: edit/delete land reliably once Page 8 has been opened once (its view model must be live).")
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

// MARK: - Handler: decorator onFocus -> cross-page row op

private final class CrossPageDecoratorHandler: FormChangeEvent {
    weak var editor: DocumentEditor?
    var onStatus: ((String) -> Void)?

    // A decorator action is "<op>_<route>", e.g. "add_t2c" or "bulkDelete_t2t".
    private enum Op: String { case add, insertBelow, edit, delete, bulkEdit, bulkDelete }
    private enum Route: String {
        case t2c, t2t, c2c
        // Which Page-8 field this route targets.
        var targetType: FieldTypes { self == .t2t ? .table : .collection }
    }
    private var opCount = 0

    // Resolved Page-8 target + context for building changes.
    private struct Target {
        let fieldType: FieldTypes
        let fileID: String
        let pageID: String
        let fieldID: String
        let fieldIdentifier: String?
        let fieldPositionID: String
        let schemaID: String        // "" for table (ignored by its delegate)
        let columnIDs: [String]
        let rows: [ValueElement]
    }

    func onFocus(event: Event) {
        guard let editor, let f = event.fieldEvent else { return }
        // Decorator taps arrive via onFocus with the action in `target`.
        guard let action = f.target, let (op, route) = Self.parse(action) else { return }
        guard let t = resolveTarget(editor: editor, fieldType: route.targetType) else { return }

        opCount += 1
        let rows = t.rows
        let label = "\(t.fieldType == .table ? "table" : "collection")"

        // Each op applies the change, then re-reads Page 8's rows and reports
        // only what actually landed. When Page 8 has no live view model, a
        // collection row update/delete is silently dropped by the SDK, so we
        // say so instead of claiming a success that never happened.
        switch op {
        case .add:
            let tag = "add #\(opCount)"
            apply([makeCreate(t, index: rows.count, tag: tag)])
            verify(editor, route, label, "added row at index \(rows.count)") {
                self.anyCell($0, contains: tag)
            }

        case .insertBelow:
            guard !rows.isEmpty else { return reportEmpty(label) }
            let tag = "insert #\(opCount)"
            apply([makeCreate(t, index: 1, tag: tag)])
            verify(editor, route, label, "inserted row below row 1") {
                self.anyCell($0, contains: tag)
            }

        case .edit:
            guard let id = rows.first?.id else { return reportEmpty(label) }
            let tag = "edit #\(opCount)"
            apply([makeUpdate(t, rowID: id, tag: tag)])
            verify(editor, route, label, "edited first row") {
                self.anyCell($0, contains: tag)
            }

        case .delete:
            guard let id = rows.last?.id else { return reportEmpty(label) }
            apply([makeDelete(t, rowID: id)])
            verify(editor, route, label, "deleted last row") { fresh in
                !fresh.contains { $0.id == id }
            }

        case .bulkEdit:
            guard !rows.isEmpty else { return reportEmpty(label) }
            let tag = "bulk #\(opCount)"
            let changes = rows.compactMap { $0.id }.map { makeUpdate(t, rowID: $0, tag: tag) }
            apply(changes)
            verify(editor, route, label, "bulk-edited \(changes.count) rows") {
                self.anyCell($0, contains: tag)
            }

        case .bulkDelete:
            guard !rows.isEmpty else { return reportEmpty(label) }
            let changes = rows.compactMap { $0.id }.map { makeDelete(t, rowID: $0) }
            apply(changes)
            verify(editor, route, label, "bulk-deleted \(changes.count) rows") { $0.isEmpty }
        }
    }

    /// Re-reads Page 8's rows after a change and reports the real outcome:
    /// `landed` on success, or an honest "not applied" note when the SDK
    /// dropped it because Page 8 has no live view model.
    private func verify(_ editor: DocumentEditor, _ route: Route, _ label: String,
                        _ landed: String, _ applied: @escaping ([ValueElement]) -> Bool) {
        // The SDK applies row updates on a later main-queue pass
        // (`DispatchQueue.main.async`), so the change isn't live yet when this
        // runs. Read back on the next main pass, after that batch has drained;
        // reading synchronously here would check the old values and report a
        // false "not applied" for edits that actually succeeded.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let fresh = self.resolveTarget(editor: editor, fieldType: route.targetType)?.rows ?? []
            if applied(fresh) {
                self.report("P8 \(label) → \(landed)")
            } else {
                self.report("P8 \(label) → not applied — open Page 8 once so its view model is live")
            }
        }
    }

    /// True if any cell in any row contains the unique tag just written.
    private func anyCell(_ rows: [ValueElement], contains tag: String) -> Bool {
        rows.contains { ($0.cells ?? [:]).values.contains { ($0.text ?? "").contains(tag) } }
    }

    private static func parse(_ action: String) -> (Op, Route)? {
        let parts = action.split(separator: "_").map(String.init)
        guard parts.count == 2, let op = Op(rawValue: parts[0]), let route = Route(rawValue: parts[1]) else {
            return nil
        }
        return (op, route)
    }

    // MARK: Target resolution — find Page 8's field of the requested type

    private func resolveTarget(editor: DocumentEditor, fieldType: FieldTypes) -> Target? {
        guard let file = editor.document.files.first,
              let order = file.pageOrder, order.count >= 8,
              let page8ID = order.dropFirst(7).first,
              let page8 = file.pages?.first(where: { $0.id == page8ID }) else {
            report("Could not resolve Page 8")
            return nil
        }
        var field: JoyDocField?
        var positionID: String?
        for pos in page8.fieldPositions ?? [] {
            if let fid = pos.field, let fld = editor.field(fieldID: fid), fld.fieldType == fieldType {
                field = fld
                positionID = pos.id
                break
            }
        }
        guard let targetField = field, let targetFieldID = targetField.id else {
            report("Page 8 \(fieldType == .table ? "table" : "collection") not found")
            return nil
        }

        let schemaID: String
        let columnIDs: [String]
        if fieldType == .collection {
            guard let root = rootSchema(of: targetField) else {
                report("Page 8 collection schema not found")
                return nil
            }
            schemaID = root.id
            columnIDs = root.columnIDs
        } else {
            schemaID = ""
            columnIDs = (targetField.tableColumns ?? []).compactMap { $0.id }
        }
        let rows = (targetField.valueToValueElements ?? []).filter { $0.deleted != true }
        return Target(fieldType: fieldType, fileID: file.id ?? "", pageID: page8ID, fieldID: targetFieldID,
                      fieldIdentifier: targetField.identifier, fieldPositionID: positionID ?? "",
                      schemaID: schemaID, columnIDs: columnIDs, rows: rows)
    }

    // MARK: Change builders — one Change per single-row op; bulk = an array of these

    private func makeCreate(_ t: Target, index: Int, tag: String) -> Change {
        var cells: [String: Any] = [:]
        for colID in t.columnIDs { cells[colID] = "Added (\(tag))" }
        return change(t, target: "field.value.rowCreate", body: [
            "schemaId": t.schemaID,
            "targetRowIndex": index,
            "parentPath": "",
            "row": ["_id": Self.oid(), "cells": cells, "children": [:] as [String: Any]]
        ])
    }

    private func makeUpdate(_ t: Target, rowID: String, tag: String) -> Change {
        var cells: [String: Any] = [:]
        for colID in t.columnIDs { cells[colID] = "Edited (\(tag))" }
        return change(t, target: "field.value.rowUpdate", body: [
            "rowId": rowID,
            "schemaId": t.schemaID,
            "parentPath": "",
            "row": ["cells": cells]
        ])
    }

    private func makeDelete(_ t: Target, rowID: String) -> Change {
        change(t, target: "field.value.rowDelete", body: [
            "rowId": rowID,
            "schemaId": t.schemaID,
            "parentPath": ""
        ])
    }

    private func change(_ t: Target, target: String, body: [String: Any]) -> Change {
        let doc = editor?.document
        return Change(
            v: 1, sdk: "swift", target: target,
            _id: doc?.id ?? "", identifier: doc?.identifier ?? "",
            fileId: t.fileID, pageId: t.pageID, fieldId: t.fieldID,
            fieldIdentifier: t.fieldIdentifier, fieldPositionId: t.fieldPositionID,
            change: body, createdOn: Date().timeIntervalSince1970
        )
    }

    private func apply(_ changes: [Change]) {
        editor?.change(changes: changes)
    }

    private func reportEmpty(_ label: String) {
        report("P8 \(label) is empty — tap \"Add row\" first")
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

    // Six decorators (one per op) whose actions are "<op>_<route>".
    static func opDecorators(route: String) -> [[String: Any]] {
        let ops: [(op: String, label: String, icon: String, color: String)] = [
            ("add", "Add row", "paperplane", "#1c6ea4"),
            ("insertBelow", "Insert below", "arrow.down", "#1c6ea4"),
            ("edit", "Edit first row", "pencil", "#2e7d32"),
            ("delete", "Delete last row", "trash", "#c62828"),
            ("bulkEdit", "Bulk edit all", "square.stack", "#2e7d32"),
            ("bulkDelete", "Bulk delete all", "trash.slash", "#c62828")
        ]
        return ops.map {
            ["_id": oid(), "icon": $0.icon, "label": $0.label, "action": "\($0.op)_\(route)", "color": $0.color]
        }
    }

    static func build(pageCount: Int) -> [String: Any] {
        let fileID = oid()
        var pages: [[String: Any]] = []
        var pageOrder: [String] = []
        var fields: [[String: Any]] = []

        for p in 1...pageCount {
            let pageID = oid()
            pageOrder.append(pageID)

            // Same-type routes, both from Page 1: table→Page 8 table, collection→Page 8 collection.
            let tableDecorators: [[String: Any]] = p == 1 ? opDecorators(route: "t2t") : []
            let collectionDecorators: [[String: Any]] = p == 1 ? opDecorators(route: "c2c") : []

            let table = makeTable(fileID: fileID, pageNumber: p, decorators: tableDecorators)
            let collection = makeCollection(fileID: fileID, pageNumber: p, decorators: collectionDecorators)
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

    // Table with a Name column (carrying any trigger decorators) and a Status column.
    private static func makeTable(fileID: String, pageNumber: Int, decorators: [[String: Any]]) -> (field: [String: Any], fieldID: String) {
        let fieldID = oid()
        let nameCol = oid()
        let statusCol = oid()

        var nameColumn: [String: Any] = [
            "_id": nameCol, "type": "text", "title": "Name", "width": 0, "deleted": false,
            "identifier": "\(fieldID)_column_\(nameCol)"
        ]
        if !decorators.isEmpty { nameColumn["decorators"] = decorators }

        let columns: [[String: Any]] = [
            nameColumn,
            ["_id": statusCol, "type": "text", "title": "Status", "width": 0, "deleted": false,
             "identifier": "\(fieldID)_column_\(statusCol)"]
        ]

        // Seed a few rows so edit / delete / bulk ops always have something to act on.
        let rows: [[String: Any]] = (1...5).map { r in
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

    // Flat collection: one root schema with 3 text columns; first column carries any decorators.
    private static func makeCollection(fileID: String, pageNumber: Int, decorators: [[String: Any]]) -> (field: [String: Any], fieldID: String) {
        let fieldID = oid()
        let schemaID = oid()
        let c1 = oid(), c2 = oid(), c3 = oid()

        var taskColumn: [String: Any] = [
            "_id": c1, "type": "text", "title": "Task", "width": 0, "deleted": false,
            "identifier": "\(fieldID)_column_\(c1)"
        ]
        if !decorators.isEmpty { taskColumn["decorators"] = decorators }

        let tableColumns: [[String: Any]] = [
            taskColumn,
            ["_id": c2, "type": "text", "title": "Owner", "width": 0, "deleted": false,
             "identifier": "\(fieldID)_column_\(c2)"],
            ["_id": c3, "type": "text", "title": "Notes", "width": 0, "deleted": false,
             "identifier": "\(fieldID)_column_\(c3)"]
        ]

        // Seed a few rows so edit / delete / bulk ops always have something to act on.
        let rows: [[String: Any]] = (1...5).map { r in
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
