//
//  File.swift
//
//
//  Created by Vishnu Dutt on 05/12/24.
//

import JoyfillModel
import Foundation

extension DocumentEditor {
    /// Deletes specified rows from a table field.
    /// - Parameters:
    ///   - rowIDs: An array of String identifiers for the rows to be deleted.
    ///   - fieldIdentifier: A `FieldIdentifier` object that uniquely identifies the table field.
    public func deleteRows(rowIDs: [String], fieldIdentifier: FieldIdentifier, shouldSendEvent: Bool = true) -> [ValueElement] {
        let fieldId = fieldIdentifier.fieldID
        guard let field = fieldMap[fieldId] else {
            Log("Field not found: \(fieldId)", type: .error)
            return []
        }
        guard var elements = field.valueToValueElements else {
            Log("No elements found for field: \(fieldId)", type: .error)
            return []
        }
        guard !rowIDs.isEmpty else {
            Log("No rows to delete", type: .warning)
            return elements
        }
        guard var lastRowOrder = field.rowOrder else {
            return elements
        }
        var deletedRowsByID = [String: [String: Any]]()

        // Build a rowID → index map once. Safe here because deletes are SOFT
        // (setDeleted + in-place write); indices don't shift during the loop.
        var indexByID: [String: Int] = [:]
        indexByID.reserveCapacity(elements.count)
        for (i, el) in elements.enumerated() {
            if let id = el.id { indexByID[id] = i }
        }

        for row in rowIDs {
            guard let index = indexByID[row] else {
                Log("Row not found: \(row)", type: .error)
                continue
            }
            var element = elements[index]
            element.setDeleted()
            if shouldSendEvent {
                deletedRowsByID[row] = element.anyDictionary
            }
            elements[index] = element
        }
        // Single O(rowOrder) cleanup instead of O(rowOrder) per deleted row.
        let rowIDsSet = Set(rowIDs)
        lastRowOrder.removeAll(where: { rowIDsSet.contains($0) })

        fieldMap[fieldId]?.value = ValueUnion.valueElementArray(elements)
        fieldMap[fieldId]?.rowOrder = lastRowOrder
        guard shouldSendEvent else { return elements }
        onChangeForDelete(fieldIdentifier: fieldIdentifier, rowIDs: rowIDs, rowsByID: deletedRowsByID)
        return elements
    }
    
    public func deleteNestedRows(rowIDs: [String], fieldIdentifier: FieldIdentifier, rootSchemaKey: String, nestedKey: String, parentRowId: String, shouldSendEvent: Bool = true) -> [ValueElement] {
        let fieldId = fieldIdentifier.fieldID
        guard let field = fieldMap[fieldId] else {
            Log("Field not found: \(fieldId)", type: .error)
            return []
        }
        guard var elements = field.valueToValueElements else { return [] }
        guard !rowIDs.isEmpty else { return elements }
        var deletedRowsByID = [String: [String: Any]]()
        var deletedRowIDs = [String]()

        for row in rowIDs {
            if let index = elements.firstIndex(where: { $0.id == row }) {
                var deletedElement = elements.remove(at: index)
                if shouldSendEvent {
                    deletedElement.setDeleted()
                    deletedRowsByID[row] = deletedElement.anyDictionary
                    deletedRowIDs.append(row)
                }
            } else {
                if var deletedElement = deleteRowRecursively(rowId: row, in: &elements) {
                    if shouldSendEvent {
                        deletedElement.setDeleted()
                        deletedRowsByID[row] = deletedElement.anyDictionary
                        deletedRowIDs.append(row)
                    }
                }
            }
        }
        fieldMap[fieldId]?.value = ValueUnion.valueElementArray(elements)
        guard shouldSendEvent, !deletedRowIDs.isEmpty else { return elements }
        let parentPath = computeParentPath(targetParentId: parentRowId, nestedKey: nestedKey, in: [rootSchemaKey : elements]) ?? ""
        onChangeForDeleteNestedRow(fieldIdentifier: fieldIdentifier, rowIDs: deletedRowIDs, parentPath: parentPath, schemaId: nestedKey, rowsByID: deletedRowsByID)
        return elements
    }

    private func deleteRowRecursively(rowId: String, in elements: inout [ValueElement]) -> ValueElement? {
        for i in 0..<elements.count {
            if elements[i].id == rowId {
                return elements.remove(at: i)
            }
            if var children = elements[i].childrens {
                for key in children.keys {
                    if var nestedElements = children[key]?.valueToValueElements {
                        if let deletedElement = deleteRowRecursively(rowId: rowId, in: &nestedElements) {
                            children[key]?.value = ValueUnion.valueElementArray(nestedElements)
                            elements[i].childrens = children
                            return deletedElement
                        }
                    }
                }
            }
        }
        return nil
    }
    
    /// bulkRowCreate when more than one row is created in a single duplicate action, otherwise rowCreate.
    private func duplicateChangeTarget(for targetRows: [TargetRowModel]) -> String {
        targetRows.count > 1 ? "field.value.bulkRowCreate" : "field.value.rowCreate"
    }

    /// Duplicates specified rows in a table field.
    /// - Parameters:
    ///   - rowIDs: An array of String identifiers for the rows to be duplicated.
    ///   - fieldIdentifier: A `FieldIdentifier` object that uniquely identifies the table field.
    public func duplicateRows(rowIDs: [String], quantity: Int = 1, insertAtEnd: Bool = false, fieldIdentifier: FieldIdentifier) -> ([Int: ValueElement], [ValueElement]) {
        guard enableRowDuplicates else {
            Log("Row duplication is disabled for this document", type: .warning)
            // No change: return the field's current elements so a caller assigning the result can't wipe the rows.
            return ([:], field(fieldID: fieldIdentifier.fieldID)?.valueToValueElements ?? [])
        }
        let fieldId = fieldIdentifier.fieldID
        guard var elements = field(fieldID: fieldId)?.valueToValueElements else {
            Log("No elements found for field: \(fieldId)", type: .error)
            return ([:], [])
        }
        let copies = max(quantity, 1)
        var targetRows = [TargetRowModel]()
        guard var lastRowOrder = fieldMap[fieldId]?.rowOrder else {
            return ([:], [])
        }
        let tableColumns = field(fieldID: fieldId)?.tableColumns ?? []

        var changes = [Int: ValueElement]()

        for rowID in rowIDs {
            guard var element = elements.first(where: { $0.id == rowID }) else {
                Log("Original row not found: \(rowID)", type: .error)
                continue
            }
            guard let originalIndex = lastRowOrder.firstIndex(of: rowID) else {
                Log("Row order index not found for: \(rowID)", type: .error)
                continue
            }
            // Blank the copied cells of fully-hidden columns (no-op unless the option is enabled).
            clearHiddenColumnCells(in: &element, columns: tableColumns)

            for offset in 0..<copies {
                let newRowID = generateObjectId()
                element.id = newRowID
                elements.append(element)
                let insertAt = insertAtEnd ? lastRowOrder.count : originalIndex + 1 + offset
                lastRowOrder.insert(newRowID, at: insertAt)
                targetRows.append(TargetRowModel(id: newRowID, index: insertAt))
                changes[insertAt] = element
            }
        }

        fieldMap[fieldId]?.value = ValueUnion.valueElementArray(elements)
        fieldMap[fieldId]?.rowOrder = lastRowOrder

        let changeEvent = FieldChangeData(fieldIdentifier: fieldIdentifier)
        let target = duplicateChangeTarget(for: targetRows)
        addRowOnChange(event: changeEvent, targetRowIndexes: targetRows, target: target)
        return (changes, elements)
    }
    
    public func duplicateNestedRows(selectedRowIds: [String], quantity: Int = 1, includeChildren: Bool = true, insertAtEnd: Bool = false, fieldIdentifier: FieldIdentifier, rootSchemaKey: String, nestedKey: String, parentRowId: String) -> ([Int: ValueElement], [ValueElement]) {
        guard enableRowDuplicates else {
            Log("Row duplication is disabled for this document", type: .warning)
            // No change: return the field's current elements so a caller assigning the result can't wipe the rows.
            return ([:], field(fieldID: fieldIdentifier.fieldID)?.valueToValueElements ?? [])
        }
        let fieldId = fieldIdentifier.fieldID
        guard var elements = field(fieldID: fieldId)?.valueToValueElements else {
            return ([:],[])
        }
        let copies = max(quantity, 1)
        var targetRows = [TargetRowModel]()
        var changes = [Int: ValueElement]()
        // Per-schema columns used to clear hidden-column cells at every nesting level.
        let schema = field(fieldID: fieldId)?.schema

        for rowId in selectedRowIds {
            if let index = elements.firstIndex(where: { $0.id == rowId }) {
                for offset in 0..<copies {
                    let duplicate = duplicateValueElement(elements[index], includeChildren: includeChildren, schemaKey: rootSchemaKey, schema: schema)
                    guard let duplicateID = duplicate.id else {
                        Log("Could not find id for duplicate row", type: .error)
                        continue
                    }
                    let insertAt = insertAtEnd ? elements.count : index + 1 + offset
                    elements.insert(duplicate, at: insertAt)
                    targetRows.append(TargetRowModel(id: duplicateID, index: insertAt))
                    changes[insertAt] = duplicate
                }
            } else {
                let targets = duplicateNestedRow(rowId: rowId, quantity: copies, includeChildren: includeChildren, insertAtEnd: insertAtEnd, in: &elements, changes: &changes, schemaKey: rootSchemaKey, schema: schema)
                targetRows.append(contentsOf: targets)
            }
        }
        
        fieldMap[fieldId]?.value = ValueUnion.valueElementArray(elements)
        let changeEvent = FieldChangeData(fieldIdentifier: fieldIdentifier)
        let parentPath = computeParentPath(targetParentId: parentRowId, nestedKey: nestedKey, in: [rootSchemaKey : elements]) ?? ""
        let target = duplicateChangeTarget(for: targetRows)

        addNestedRowOnChange(event: changeEvent,
                             targetRowIndexes: targetRows,
                             valueElements: Array(changes.values),
                             parentPath: parentPath,
                             schemaKey: nestedKey,
                             target: target)
        return (changes, elements)
    }

    private func duplicateNestedRow(rowId: String, quantity: Int = 1, includeChildren: Bool = true, insertAtEnd: Bool = false, in elements: inout [ValueElement], changes: inout [Int: ValueElement], schemaKey: String? = nil, schema: [String: Schema]? = nil) -> [TargetRowModel] {
        let copies = max(quantity, 1)
        for i in 0..<elements.count {
            if elements[i].id == rowId {
                var targets = [TargetRowModel]()
                for offset in 0..<copies {
                    let duplicate = duplicateValueElement(elements[i], includeChildren: includeChildren, schemaKey: schemaKey, schema: schema)
                    guard let duplicateID = duplicate.id else {
                        Log("Could not find id for duplicate row", type: .error)
                        continue
                    }
                    let insertAt = insertAtEnd ? elements.count : i + 1 + offset
                    elements.insert(duplicate, at: insertAt)
                    changes[insertAt] = duplicate
                    targets.append(TargetRowModel(id: duplicateID, index: insertAt))
                }
                return targets
            }
            if var children = elements[i].childrens {
                for key in children.keys {
                    if var nestedElements = children[key]?.valueToValueElements {
                        let nestedTargets = duplicateNestedRow(rowId: rowId, quantity: copies, includeChildren: includeChildren, insertAtEnd: insertAtEnd, in: &nestedElements, changes: &changes, schemaKey: key, schema: schema)
                        if !nestedTargets.isEmpty {
                            children[key]?.value = ValueUnion.valueElementArray(nestedElements)
                            elements[i].childrens = children
                            return nestedTargets
                        }
                    }
                }
            }
        }
        return []
    }

    func duplicateValueElement(_ element: ValueElement, includeChildren: Bool = true, schemaKey: String? = nil, schema: [String: Schema]? = nil) -> ValueElement {
        var duplicate = element
        duplicate.id = generateObjectId()

        // Clear this level's hidden-column cells using its own schema's columns.
        if let schemaKey = schemaKey, let columns = schema?[schemaKey]?.tableColumns {
            clearHiddenColumnCells(in: &duplicate, columns: columns)
        }

        if includeChildren {
            if var children = duplicate.childrens {
                for key in children.keys {
                    if let nestedElements = children[key]?.valueToValueElements {
                        // Each child key is its own schema key, so clearing uses that schema's columns.
                        let newNestedElements = nestedElements.map { duplicateValueElement($0, includeChildren: includeChildren, schemaKey: key, schema: schema) }
                        children[key]?.value = ValueUnion.valueElementArray(newNestedElements)
                    }
                }
                duplicate.childrens = children
            }
        } else {
            if var children = duplicate.childrens {
                for key in children.keys {
                    children[key] = getEmptyChildrenObject()
                }
                duplicate.childrens = children
            }
        }
        
        return duplicate
    }

    /// Blanks a duplicated row's cells for fully-hidden columns (no-op unless the option is on, skips `keepOnDuplicate`).
    func clearHiddenColumnCells(in element: inout ValueElement, columns: [FieldTableColumn]) {
        guard clearHiddenColumnsOnDuplicate else { return }
        guard var cells = element.cells else { return }
        for column in columns {
            guard let columnID = column.id else { continue }
            if column.keepOnDuplicate ?? false { continue }
            if conditionalLogicHandler.isColumnHiddenForDuplicate(column: column) {
                cells[columnID] = nil
            }
        }
        element.cells = cells
    }


    /// Moves a specified row up in a table field.
    /// - Parameters:
    ///   - rowID: The String identifier of the row to be moved up.
    ///   - fieldIdentifier: A `FieldIdentifier` object that uniquely identifies the table field.
    public func moveRowUp(rowID: String, fieldIdentifier: FieldIdentifier, shouldSendEvent: Bool = true) -> [ValueElement] {
        let fieldId = fieldIdentifier.fieldID
        guard let elements = field(fieldID: fieldId)?.valueToValueElements else {
            Log("No elements found for field: \(fieldId)", type: .error)
            return []
        }
        guard var lastRowOrder = fieldMap[fieldId]?.rowOrder else {
            return elements
        }
        guard let lastRowIndex = lastRowOrder.firstIndex(of: rowID) else {
            Log("Row index not found: \(rowID)", type: .error)
            return elements
        }

        guard lastRowIndex != 0 else {
            Log("Row already at the top, cannot move up", type: .warning)
            return elements
        }
        lastRowOrder.swapAt(lastRowIndex, lastRowIndex-1)
        fieldMap[fieldId]?.rowOrder = lastRowOrder
        guard shouldSendEvent else { return elements }
        let targetRows = [TargetRowModel(id: rowID, index: lastRowIndex-1)]
        let changeEvent = FieldChangeData(fieldIdentifier: fieldIdentifier)
        moveRowOnChange(event: changeEvent, targetRowIndexes: targetRows)
        return elements
    }
    
    func rowUpdateEvent(
        fieldIdentifier: FieldIdentifier,
        rowID: String,
        cellDataModel: CellDataModel,
        elements: [ValueElement]
    ) {
        let valueElement = elements.first(where: { $0.id == rowID })
        let newCell = getNewCellValue(for: cellDataModel)
        
        let cells = [
            cellDataModel.id: newCell?.dictionary
        ]
        var row: [String : Any] = [
            "_id" : rowID,
            "cells" : cells
        ]
        if cellDataModel.type == .date {
            row["tz"] = valueElement?.tz
        }
        if valueElement?.metadata != nil {
            row["metadata"] = valueElement?.metadata?.dictionary
        }
        sendRowUpdateEvent(for: fieldIdentifier, with: [row])
    }
    
    public func moveNestedRowUp(rowID: String, fieldIdentifier: FieldIdentifier, rootSchemaKey: String, nestedKey: String, parentRowId: String, shouldSendEvent: Bool = true) -> [ValueElement] {
        let fieldId = fieldIdentifier.fieldID
        guard var elements = field(fieldID: fieldId)?.valueToValueElements else { return [] }
        var parentPath: String = ""
        var targetRows: [TargetRowModel] = []
        
        if let topIndex = elements.firstIndex(where: { $0.id == rowID }) {
            guard topIndex != 0 else { return elements }
            elements.swapAt(topIndex, topIndex - 1)
            fieldMap[fieldId]?.value = ValueUnion.valueElementArray(elements)
            targetRows = [TargetRowModel(id: rowID, index: topIndex - 1)]
        } else if let (success, newIndex) = moveRowUpRecursively(rowID: rowID, in: &elements) {
            if success {
                fieldMap[fieldId]?.value = ValueUnion.valueElementArray(elements)
                targetRows = [TargetRowModel(id: rowID, index: newIndex)]
            }
        }
        guard shouldSendEvent else { return elements }
        parentPath = computeParentPath(targetParentId: parentRowId, nestedKey: nestedKey, in: [rootSchemaKey : elements]) ?? ""
        let changeEvent = FieldChangeData(fieldIdentifier: fieldIdentifier)
        moveNestedRowOnChange(event: changeEvent, targetRowIndexes: targetRows, parentPath: parentPath, schemaId: nestedKey)
        return elements
    }

    private func moveRowUpRecursively(rowID: String, in elements: inout [ValueElement]) -> (Bool, Int)? {
        for i in 0..<elements.count {
            if elements[i].id == rowID {
                elements.swapAt(i, i - 1)
                return (true, i - 1)
            }
            // Not found at this level; search recursively in nested children.
            if var children = elements[i].childrens {
                for key in children.keys {
                    if var nestedElements = children[key]?.valueToValueElements {
                        if let result = moveRowUpRecursively(rowID: rowID, in: &nestedElements) {
                            children[key]?.value = ValueUnion.valueElementArray(nestedElements)
                            elements[i].childrens = children
                            return result
                        }
                    }
                }
            }
        }
        return nil
    }

    /// Moves a specified row down in a table field.
    /// - Parameters:
    ///   - rowID: The String identifier of the row to be moved down.
    ///   - fieldIdentifier: A `FieldIdentifier` object that uniquely identifies the table field.
    public func moveRowDown(rowID: String, fieldIdentifier: FieldIdentifier, shouldSendEvent: Bool = true) -> [ValueElement] {
        let fieldId = fieldIdentifier.fieldID
        guard let elements = field(fieldID: fieldId)?.valueToValueElements else {
            Log("No elements found for field: \(fieldId)", type: .error)
            return []
        }
        guard var lastRowOrder = fieldMap[fieldId]?.rowOrder else {
            return elements
        }
        guard let lastRowIndex = lastRowOrder.firstIndex(of: rowID) else {
            Log("Row index not found: \(rowID)", type: .error)
            return elements
        }

        guard (lastRowOrder.count - 1) != lastRowIndex else {
            Log("Row already at the bottom, cannot move down", type: .warning)
            return elements
        }
        lastRowOrder.swapAt(lastRowIndex, lastRowIndex+1)
        fieldMap[fieldId]?.rowOrder = lastRowOrder
        guard shouldSendEvent else { return elements }
        let targetRows = [TargetRowModel(id: rowID, index: lastRowIndex+1)]
        let changeEvent = FieldChangeData(fieldIdentifier: fieldIdentifier)
        moveRowOnChange(event: changeEvent, targetRowIndexes: targetRows)
        return elements
    }
    
    public func moveNestedRowDown(rowID: String, fieldIdentifier: FieldIdentifier, rootSchemaKey: String, nestedKey: String, parentRowId: String, shouldSendEvent: Bool = true) -> [ValueElement] {
        let fieldId = fieldIdentifier.fieldID
        guard var elements = field(fieldID: fieldId)?.valueToValueElements else { return [] }
        var parentPath: String = ""
        var targetRows: [TargetRowModel] = []
        
        if let topIndex = elements.firstIndex(where: { $0.id == rowID }) {
            guard topIndex < elements.count - 1 else { return elements }
            elements.swapAt(topIndex, topIndex + 1)
            fieldMap[fieldId]?.value = ValueUnion.valueElementArray(elements)
            targetRows = [TargetRowModel(id: rowID, index: topIndex + 1)]
        } else if let (success, newIndex) = moveRowDownRecursively(rowID: rowID, in: &elements) {
            if success {
                fieldMap[fieldId]?.value = ValueUnion.valueElementArray(elements)
                targetRows = [TargetRowModel(id: rowID, index: newIndex)]
            }
        }
        guard shouldSendEvent else { return elements }
        parentPath = computeParentPath(targetParentId: parentRowId, nestedKey: nestedKey, in: [rootSchemaKey : elements]) ?? ""
        let changeEvent = FieldChangeData(fieldIdentifier: fieldIdentifier)
        moveNestedRowOnChange(event: changeEvent, targetRowIndexes: targetRows, parentPath: parentPath, schemaId: nestedKey)
        return elements
    }

    private func moveRowDownRecursively(rowID: String, in elements: inout [ValueElement]) -> (Bool, Int)? {
        for i in 0..<elements.count {
            if elements[i].id == rowID {
                // If the row is found, ensure it's not the last row in this nested array.
                guard i < elements.count - 1 else { return nil }
                elements.swapAt(i, i + 1)
                return (true, i + 1)
            }
            if var children = elements[i].childrens {
                for key in children.keys {
                    if var nestedElements = children[key]?.valueToValueElements {
                        if let result = moveRowDownRecursively(rowID: rowID, in: &nestedElements) {
                            children[key]?.value = ValueUnion.valueElementArray(nestedElements)
                            elements[i].childrens = children
                            return result
                        }
                    }
                }
            }
        }
        return nil
    }


    ///Inserts a new row below a specified row in a table field.
    /// - Parameters:
    ///   - selectedRowID: The String identifier of the row below which the new row will be inserted.
    ///   - cellValues: A dictionary mapping column IDs to their values in ValueUnion format.
    ///   - fieldIdentifier: A `FieldIdentifier` object that uniquely identifies the table field.
    /// - Returns: A tuple containing the newly created ValueElement and its insert index if successful, nil otherwise.
    public func insertBelow(selectedRowID: String, cellValues: [String: ValueUnion], fieldIdentifier: FieldIdentifier) -> (ValueElement, Int)? {
        let fieldId = fieldIdentifier.fieldID
        
        guard var elements = field(fieldID: fieldId)?.valueToValueElements else {
            return nil
        }
        
        guard var lastRowOrder = fieldMap[fieldId]?.rowOrder,
              let selectedRowIndex = lastRowOrder.firstIndex(of: selectedRowID) else {
            return nil
        }
        
        let newRowID = generateObjectId()
        var newRow = ValueElement(id: newRowID)
        
        if newRow.cells == nil {
            newRow.cells = [:]
        }
        for cellValue in cellValues {
            newRow.cells![cellValue.key] = cellValue.value
        }
        
        elements.append(newRow)
        let insertIndex = selectedRowIndex + 1
        lastRowOrder.insert(newRowID, at: insertIndex)
        
        fieldMap[fieldId]?.value = ValueUnion.valueElementArray(elements)
        fieldMap[fieldId]?.rowOrder = lastRowOrder
        
        let changeEvent = FieldChangeData(fieldIdentifier: fieldIdentifier)
        addRowOnChange(event: changeEvent, targetRowIndexes: [TargetRowModel(id: newRowID, index: insertIndex)])
        
        return (newRow, insertIndex)
    }
    
    public func insertBelowNestedRow(selectedRowID: String,
                                     cellValues: [String: ValueUnion],
                                     fieldIdentifier: FieldIdentifier,
                                     childrenKeys: [String]? = nil,
                                     rootSchemaKey: String,
                                     nestedKey: String,
                                     parentRowId: String,
                                     fieldData: [ValueElement]? = nil) -> (all: [ValueElement], inserted: ValueElement)? {
        let fieldId = fieldIdentifier.fieldID
        var elements = fieldData ?? field(fieldID: fieldId)?.valueToValueElements ?? []

        let newRowID = generateObjectId()
        var newRow = ValueElement(id: newRowID)
        newRow.cells = [:]
        for (key, value) in cellValues {
            newRow.cells?[key] = value
        }
        let children = getEmptyChildrenObject()
        var childrens: [String: Children] = [:]
        if let childrenKeys = childrenKeys, !childrenKeys.isEmpty {
            for childrenSchemaKey in childrenKeys {
                childrens[childrenSchemaKey] = children
            }
        }
        newRow.childrens = childrens

        if let (insertedRow, insertIndex) = insertBelowNestedRecursively(selectedRowID: selectedRowID,
                                                                         in: &elements,
                                                                         newRow: newRow) {
            fieldMap[fieldId]?.value = ValueUnion.valueElementArray(elements)

            let changeEvent = FieldChangeData(fieldIdentifier: fieldIdentifier)
            let parentPath = computeParentPath(targetParentId: parentRowId, nestedKey: nestedKey, in: [rootSchemaKey : elements]) ?? ""
            addNestedRowOnChange(event: changeEvent,
                                 targetRowIndexes: [TargetRowModel(id: newRowID, index: insertIndex)],
                                 valueElements: [newRow],
                                 parentPath: parentPath,
                                 schemaKey: nestedKey)
            return (elements, insertedRow)
        }

        return nil
    }

    private func insertBelowNestedRecursively(selectedRowID: String,
                                              in elements: inout [ValueElement],
                                              newRow: ValueElement) -> (ValueElement, Int)? {
        for i in 0..<elements.count {
            if elements[i].id == selectedRowID {
                let insertIndex = i + 1
                elements.insert(newRow, at: insertIndex)
                return (newRow, insertIndex)
            }
            if var childrenDict = elements[i].childrens {
                for (key, var child) in childrenDict {
                    if var nestedElements = child.valueToValueElements {
                        if let (insertedRow, insertIndex) = insertBelowNestedRecursively(selectedRowID: selectedRowID, in: &nestedElements, newRow: newRow) {
                            child.value = ValueUnion.valueElementArray(nestedElements)
                            childrenDict[key] = child
                            elements[i].childrens = childrenDict
                            return (insertedRow, insertIndex)
                        }
                    }
                }
            }
        }
        return nil
    }

    
    /// Inserts a new row with specified cell values in a table field.
    /// - Parameters:
    ///   - id: The String identifier for the new row.
    ///   - cellValues: A dictionary mapping column IDs to their values in ValueUnion format.
    ///   - fieldIdentifier: A `FieldIdentifier` object that uniquely identifies the table field.
    /// - Returns: The newly created ValueElement if successful, nil otherwise.
    public func insertRowWithFilter(id: String, cellValues: [String: ValueUnion], metadata: Metadata? = nil, fieldIdentifier: FieldIdentifier, shouldSendEvent: Bool = true) -> ([ValueElement], ValueElement) {
        var elements = field(fieldID: fieldIdentifier.fieldID)?.valueToValueElements ?? []

        var newRow = ValueElement(id: id)
        if newRow.cells == nil {
            newRow.cells = [:]
        }
        if let metadata = metadata {
            newRow.metadata = metadata
        }
        for cellValue in cellValues {
            newRow.cells![cellValue.key] = cellValue.value
        }
        elements.append(newRow)
        
        fieldMap[fieldIdentifier.fieldID]?.value = ValueUnion.valueElementArray(elements)
        fieldMap[fieldIdentifier.fieldID]?.rowOrder?.append(id)
        
        guard shouldSendEvent else { return (elements,newRow) }
        
        let changeEvent = FieldChangeData(fieldIdentifier: fieldIdentifier)
        let index = elements.filter({ $0.deleted != true }).count - 1
        addRowOnChange(event: changeEvent, targetRowIndexes: [TargetRowModel(id: id, index: index)])
        return (elements,newRow)
    }
    
    /// Inserts a new row at a specified index in a table field.
    public func insertRow(at index: Int,
                          id: String,
                          cellValues: [String: ValueUnion],
                          metadata: Metadata? = nil,
                          fieldIdentifier: FieldIdentifier,
                          shouldSendEvent: Bool = true) -> ([ValueElement], ValueElement)? {
        var elements = field(fieldID: fieldIdentifier.fieldID)?.valueToValueElements ?? []

        guard index >= 0 && index <= elements.count else {
            Log("Invalid index \(index) for inserting row", type: .error)
            return nil
        }
        
        // Build the new row
        var newRow = ValueElement(id: id)
        if newRow.cells == nil {
            newRow.cells = [:]
        }
        for (key, value) in cellValues {
            newRow.cells?[key] = value
        }
        if let metadata = metadata {
            newRow.metadata = metadata
        }
        // Insert into the elements array
        elements.insert(newRow, at: index)
        
        // Update rowOrder if it exists
        if var rowOrder = fieldMap[fieldIdentifier.fieldID]?.rowOrder {
            if index >= rowOrder.count {
                rowOrder.append(id)
            } else {
                rowOrder.insert(id, at: index)
            }
            fieldMap[fieldIdentifier.fieldID]?.rowOrder = rowOrder
        }
        
        fieldMap[fieldIdentifier.fieldID]?.value = ValueUnion.valueElementArray(elements)
        
        // Fire change event if needed
        guard shouldSendEvent else { return (elements, newRow) }
        let changeEvent = FieldChangeData(fieldIdentifier: fieldIdentifier)
        addRowOnChange(event: changeEvent,
                       targetRowIndexes: [TargetRowModel(id: id, index: index)])
        
        return (elements, newRow)
    }
    
    private func insertNestedRow(in elements: inout [ValueElement],
                                 targetParentId: String,
                                 nestedKey: String,
                                 newRow: ValueElement) -> Int? {
        for i in 0..<elements.count {
            // If this element is the target parent:
            if elements[i].id == targetParentId {
                var children = elements[i].childrens ?? [:]
                if children.isEmpty {
                    children = [nestedKey : getEmptyChildrenObject()]
                }
                
                if children[nestedKey] == nil {
                    children[nestedKey] = getEmptyChildrenObject()
                }
                var nestedElements = children[nestedKey]?.valueToValueElements ?? []
                nestedElements.append(newRow)
                children[nestedKey]?.value = ValueUnion.valueElementArray(nestedElements)
                elements[i].childrens = children
                return nestedElements.count - 1
            }
            // Otherwise, search recursively in this element’s children.
            if var children = elements[i].childrens {
                for key in children.keys {
                    if var nestedElements = children[key]?.valueToValueElements {
                        if let index = insertNestedRow(in: &nestedElements, targetParentId: targetParentId, nestedKey: nestedKey, newRow: newRow) {
                            children[key]?.value = ValueUnion.valueElementArray(nestedElements)
                            elements[i].childrens = children
                            return index
                        }
                    }
                }
            }
        }
        return nil
    }
    
    func insertRowWithFilterWithAnyIndex(id: String,
                                                cellValues: [String: ValueUnion],
                                                metadata: Metadata? = nil,
                                                fieldIdentifier: FieldIdentifier,
                                                parentRowId: String? = nil,
                                                schemaKey: String? = nil,
                                                childrenKeys: [String]? = nil,
                                                rootSchemaKey: String,
                                                index: Int?) -> (all: [ValueElement], inserted: ValueElement)? {
        var elements = field(fieldID: fieldIdentifier.fieldID)?.valueToValueElements ?? []
        var newRow = ValueElement(id: id)
        if newRow.cells == nil {
            newRow.cells = [:]
        }
        if let metadata = metadata {
            newRow.metadata = metadata
        }
        for (key, value) in cellValues {
            newRow.cells![key] = value
        }
        let children = getEmptyChildrenObject()
        var childrens: [String: Children] = [:]
        if let childrenKeys = childrenKeys, !childrenKeys.isEmpty {
            for childrenSchemaKey in childrenKeys {
                childrens[childrenSchemaKey] = children
            }
        }
        newRow.childrens = childrens
        if let parentRowId = parentRowId, let nestedKey = schemaKey {
            // Attempt to insert recursively into the nested structure.
            let inserted = insertNestedRowWithAnyIndex(in: &elements, targetParentId: parentRowId, nestedKey: nestedKey, newRow: newRow, index: index) ?? false
            if inserted == false {
                return nil
            }
        } else {
            // Insert as a top-level row.
            let safeIndex: Int
            if let idx = index, idx >= 0 && idx <= elements.count {
                safeIndex = idx
            } else {
                safeIndex = elements.count  // Append at the end
            }
            elements.insert(newRow, at: safeIndex)
            
        }
        // Update the field's stored value.
        fieldMap[fieldIdentifier.fieldID]?.value = ValueUnion.valueElementArray(elements)
        
        return (elements, newRow)
    }
    
    private func insertNestedRowWithAnyIndex(in elements: inout [ValueElement],
                                             targetParentId: String,
                                             nestedKey: String,
                                             newRow: ValueElement,
                                             index: Int?) -> Bool? {
        for i in 0..<elements.count {
            // If this element is the target parent:
            if elements[i].id == targetParentId {
                var children = elements[i].childrens ?? [:]
                if children.isEmpty {
                    children = [nestedKey : getEmptyChildrenObject()]
                }
                
                if children[nestedKey] == nil {
                    children[nestedKey] = getEmptyChildrenObject()
                }
                var nestedElements = children[nestedKey]?.valueToValueElements ?? []
                let safeIndex: Int
                if let idx = index, idx >= 0 && idx <= nestedElements.count {
                    safeIndex = idx
                } else {
                    safeIndex = nestedElements.count  // Append at the end
                }
                nestedElements.insert(newRow, at: safeIndex)
                children[nestedKey]?.value = ValueUnion.valueElementArray(nestedElements)
                elements[i].childrens = children
                return true
            }
            // Otherwise, search recursively in this element’s children.
            if var children = elements[i].childrens {
                for key in children.keys {
                    if var nestedElements = children[key]?.valueToValueElements {
                        if let inserted = insertNestedRowWithAnyIndex(in: &nestedElements, targetParentId: targetParentId, nestedKey: nestedKey, newRow: newRow, index: index) {
                            children[key]?.value = ValueUnion.valueElementArray(nestedElements)
                            elements[i].childrens = children
                            return inserted
                        }
                    }
                }
            }
        }
        return nil
    }
    
    public func computeParentPath(targetParentId: String, nestedKey: String, in child: [String : [ValueElement]]) -> String? {
        for (_,elements) in child {
            guard !elements.isEmpty else { continue }
            for i in 0..<elements.count {
                if elements[i].id == targetParentId {
                    return "\(i).\(nestedKey)"
                }
                
                if let children = elements[i].childrens {
                    for (key, child) in children {
                        if let nestedElements = child.valueToValueElements,
                           let subPath = computeParentPath(targetParentId: targetParentId, nestedKey: nestedKey, in: [key : nestedElements]) {
                            return "\(i).\(key)." + subPath
                        }
                    }
                }
            }
            return nil
        }
        return nil
    }
    
    public func insertRowWithFilter(id: String,
                                    cellValues: [String: ValueUnion],
                                    fieldIdentifier: FieldIdentifier,
                                    parentRowId: String? = nil,
                                    schemaKey: String? = nil,
                                    childrenKeys: [String]? = nil,
                                    rootSchemaKey: String,
                                    shouldSendEvent: Bool = true) -> (all: [ValueElement], inserted: ValueElement)? {
        var elements = field(fieldID: fieldIdentifier.fieldID)?.valueToValueElements ?? []
        var parentPath = ""
        var newRow = ValueElement(id: id)
        if newRow.cells == nil {
            newRow.cells = [:]
        }

        for (key, value) in cellValues {
            newRow.cells![key] = value
        }
        let children = getEmptyChildrenObject()
        var childrens: [String: Children] = [:]
        if let childrenKeys = childrenKeys, !childrenKeys.isEmpty {
            for childrenSchemaKey in childrenKeys {
                childrens[childrenSchemaKey] = children
            }
        }
        newRow.childrens = childrens
        var insertedIndex: Int?
        if let parentRowId = parentRowId, let nestedKey = schemaKey {
            // Attempt to insert recursively into the nested structure.
            insertedIndex = insertNestedRow(in: &elements, targetParentId: parentRowId, nestedKey: nestedKey, newRow: newRow)
            
            parentPath = computeParentPath(targetParentId: parentRowId, nestedKey: nestedKey, in: [rootSchemaKey : elements]) ?? ""
        } else {
            // Insert as a top-level row.
            elements.append(newRow)
            insertedIndex = elements.count - 1
        }
        
        // Update the field's stored value.
        fieldMap[fieldIdentifier.fieldID]?.value = ValueUnion.valueElementArray(elements)
        
        guard shouldSendEvent else { return (elements, newRow) }
        
        // Fire off a change event.
        let changeEvent = FieldChangeData(fieldIdentifier: fieldIdentifier)
        
        addNestedRowOnChange(event: changeEvent, targetRowIndexes: [TargetRowModel(id: id, index: insertedIndex ?? 0)], valueElements: [newRow], parentPath: parentPath, schemaKey: schemaKey ?? "")
        
        return (elements, newRow)
    }

    fileprivate func updateValueElementsForBulk(_ changes: [String: [String : ValueUnion]], _ elements: inout [ValueElement], _ rowID: String, _ indexMap: [String: Int]) {
        let change = changes[rowID] ?? [:]
        guard let index = indexMap[rowID] else {
            return
        }
        
        var cells = elements[index].cells ?? [:]
        for (cellDataModelId, changeValue) in change {
            cells[cellDataModelId] = changeValue
        }
        elements[index].cells = cells
        updateTimeZoneIfNeeded(&elements[index])
    }
    
    /// Performs bulk editing on specified rows in a table field.
    /// - Parameters:
    ///   - changes: A dictionary of String keys and values representing the changes to be made.
    ///   - selectedRows: An array of String identifiers for the rows to be edited.
    ///   - fieldIdentifier: A `FieldIdentifier` object that uniquely identifies the table field.
    @discardableResult
    public func bulkEdit(changes: [String: [String: ValueUnion]], selectedRows: [String], fieldIdentifier: FieldIdentifier, fieldData: [ValueElement]) -> [ValueElement] {
        var elements = fieldData
        let columns = field(fieldID: fieldIdentifier.fieldID)?.tableColumns ?? []
        var isDateColumn: Bool = false
        var rows: [[String : Any]] = []
        
        var indexMap: [String: Int] = [:]
        indexMap.reserveCapacity(elements.count)
        for (idx, element) in elements.enumerated() {
            if let id = element.id {
                indexMap[id] = idx
            }
        }
        
        for rowID in selectedRows {
            var changeToSend: [String: Any] = [:]
            for (key, value) in changes[rowID] ?? [:] {
                if let column = columns.first(where: {$0.id == key}) {
                    if column.type == .date {
                        isDateColumn = true
                    }
                }
                changeToSend[key] = value.dictionary
            }
            var row: [String : Any] = [
                "_id" : rowID,
                "cells" : changeToSend
            ]
            
            updateValueElementsForBulk(changes, &elements, rowID, indexMap)
            
            if isDateColumn {
                if let idx = indexMap[rowID] {
                    row["tz"] = elements[idx].tz
                    if elements[idx].metadata != nil {
                        row["metadata"] = elements[idx].metadata?.dictionary
                    }
                }
            }
            rows.append(row)
        }

        fieldMap[fieldIdentifier.fieldID]?.value = ValueUnion.valueElementArray(elements)
        
        sendRowUpdateEvent(for: fieldIdentifier, with: rows)
        return elements
    }
    
    public func bulkEditForNested(changes: [String: [String : ValueUnion]],
                                  selectedRows: [String],
                                  fieldIdentifier: FieldIdentifier,
                                  parentRowId: String,
                                  nestedKey: String,
                                  rootSchemaKey: String,
                                  isRootRow: Bool,
                                  fieldvalue: [ValueElement]) -> ([ValueElement], [String : ValueElement]) {
                var elements = fieldvalue

                let parentPath = isRootRow ?  "" : self.computeParentPath(targetParentId: parentRowId,
                                                        nestedKey: nestedKey,
                                                        in: [rootSchemaKey : elements]) ?? ""
                let columns = self.field(fieldID: fieldIdentifier.fieldID)?.schema?[nestedKey]?.tableColumns ?? []
                var isDateColumn = false
                var updatedElements: [String : ValueElement] = [:]
                var rows: [[String : Any]] = []

                // Apply all updates in one pass for this parentPath (depth-sensitive fast path)
                updatedElements = self.applyBulkChanges(at: parentPath,
                                                        selectedRows: selectedRows,
                                                        changes: changes,
                                                        in: &elements)
                // Build rows payload after mutation
                for rowId in selectedRows {
                    var changeToSend: [String: Any] = [:]
                    for (key, value) in changes[rowId] ?? [:] {
                        if let column = columns.first(where: {$0.id == key}) {
                            if column.type == .date {
                                isDateColumn = true
                            }
                        }
                        changeToSend[key] = value.dictionary
                    }
                    
                    if let updated = updatedElements[rowId] {
                        var row: [String: Any] = ["_id": rowId, "cells": changeToSend]
                        if isDateColumn {
                            row["tz"] = updated.tz
                        }
                        if updated.metadata != nil {
                            row["metadata"] = updated.metadata?.dictionary
                        }
                        rows.append(row)
                    }
                }
                
                self.fieldMap[fieldIdentifier.fieldID]?.value = ValueUnion.valueElementArray(elements)
                
                let changeEvent = FieldChangeData(fieldIdentifier: fieldIdentifier)

                self.handleRowCellOnChange(event: changeEvent,
                                           rows: rows,
                                           parentPath: parentPath,
                                           schemaId: nestedKey)
                let result = (elements, updatedElements)
                return result
    }

    private func updateCells(for rowId: String, with changes: [String: ValueUnion], in elements: inout [ValueElement]) -> ValueElement? {
        for i in 0..<elements.count {
            if elements[i].id == rowId {
                var cells = elements[i].cells ?? [:]
                for (cellDataModelId, change) in changes {
                    cells[cellDataModelId] = change
                }
                elements[i].cells = cells
                return elements[i]
            }
            // If not found at this level, search recursively in children.
            if var children = elements[i].childrens {
                for key in children.keys {
                    if var nestedElements = children[key]?.valueToValueElements {
                        if let updated = updateCells(for: rowId, with: changes, in: &nestedElements) {
                            children[key]?.value = ValueUnion.valueElementArray(nestedElements)
                            elements[i].childrens = children
                            return updated
                        }
                    }
                }
            }
        }
        return nil
    }

    /// Applies bulk changes to a nested array addressed by `parentPath` in one pass,
    /// minimizing array copy/bubble overhead by writing back only once.
    /// Returns a map of updated rowId -> updated ValueElement.
    private func applyBulkChanges(at parentPath: String,
                                  selectedRows: [String],
                                  changes: [String: [String : ValueUnion]],
                                  in elements: inout [ValueElement]) -> [String : ValueElement] {
        // Root-level fast path
        if parentPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            var updated: [String : ValueElement] = [:]
            // Build an index map once
            var indexById: [String : Int] = [:]
            indexById.reserveCapacity(elements.count)
            for (idx, el) in elements.enumerated() { if let id = el.id { indexById[id] = idx } }

            for rowId in selectedRows {
                guard let idx = indexById[rowId] else { continue }
                var row = elements[idx]
                var cells = row.cells ?? [:]
                let changesToSave = changes[rowId] ?? [:]
                for (k, v) in changesToSave {
                    cells[k] = v
                }
                row.cells = cells
                updateTimeZoneIfNeeded(&row)
                elements[idx] = row
                updated[rowId] = row
            }
            return updated
        }

        // Nested path: resolve once, mutate many, bubble once
        let tokens = parentPath.split(separator: ".").map(String.init)
        guard !tokens.isEmpty, tokens.count % 2 == 0 else { return [:] }

        // Descend keeping a stack for bubbling back up later
        var current = elements
        var stack: [(container: [ValueElement], parentIndex: Int, childKey: String)] = []
        var i = 0
        while i + 1 < tokens.count {
            guard let idx = Int(tokens[i]) else { return [:] }
            let key = tokens[i + 1]
            guard idx >= 0 && idx < current.count else { return [:] }

            let parentEl = current[idx]
            guard let children = parentEl.childrens,
                  let child = children[key],
                  let nested = child.valueToValueElements else {
                return [:]
            }
            stack.append((container: current, parentIndex: idx, childKey: key))
            current = nested
            i += 2
        }

        // Build index map once for the resolved nested array
        var indexById: [String : Int] = [:]
        indexById.reserveCapacity(current.count)
        for (idx, el) in current.enumerated() { if let id = el.id { indexById[id] = idx } }

        var updated: [String : ValueElement] = [:]
        for rowId in selectedRows {
            guard let idx = indexById[rowId] else { continue }
            var row = current[idx]
            var cells = row.cells ?? [:]
            let changesToSave = changes[rowId] ?? [:]
            for (k, v) in changesToSave {
                cells[k] = v
            }
            row.cells = cells
            updateTimeZoneIfNeeded(&row)
            current[idx] = row
            updated[rowId] = row
        }

        // Bubble updated nested array back up once
        while let frame = stack.popLast() {
            var container = frame.container
            var parentEl = container[frame.parentIndex]
            var children = parentEl.childrens ?? [:]
            if var child = children[frame.childKey] {
                child.value = ValueUnion.valueElementArray(current)
                children[frame.childKey] = child
                parentEl.childrens = children
                container[frame.parentIndex] = parentEl
                current = container
            } else {
                return [:]
            }
        }
        // Write back to root elements reference
        elements = current
        return updated
    }

    private func getEmptyChildrenObject() -> Children {
        return Children(dictionary: [
            "value": ValueUnion.valueElementArray([])
        ])
    }

    func cellDidChange(rowId: String, cellDataModel: CellDataModel, fieldIdentifier: FieldIdentifier, callOnChange: Bool = true, metadata: Metadata? = nil) -> [ValueElement] {
        let fieldId = fieldIdentifier.fieldID
        guard var elements = field(fieldID: fieldId)?.valueToValueElements else {
            return []
        }
        
        guard let rowIndex = elements.firstIndex(where: { $0.id == rowId }) else {
            return elements
        }
        
        switch cellDataModel.type {
        case .text:
            elements = changeCell(elements: elements, index: rowIndex, cellDataModelId: cellDataModel.id, newCell: ValueUnion.string(cellDataModel.title), fieldId: fieldId, metadata: metadata)
        case .dropdown:
            elements = changeCell(elements: elements, index: rowIndex, cellDataModelId: cellDataModel.id, newCell: ValueUnion.string(cellDataModel.defaultDropdownSelectedId ?? ""), fieldId: fieldId, metadata: metadata)
        case .image:
            elements = changeCell(elements: elements, index: rowIndex, cellDataModelId: cellDataModel.id, newCell: ValueUnion.valueElementArray(cellDataModel.valueElements), fieldId: fieldId, metadata: metadata)
        case .date:
            elements = changeCell(elements: elements, index: rowIndex, cellDataModelId: cellDataModel.id, newCell: cellDataModel.date.map(ValueUnion.double), fieldId: fieldId, metadata: metadata)
        case .number:
            elements = changeCell(elements: elements, index: rowIndex, cellDataModelId: cellDataModel.id, newCell: cellDataModel.number.map(ValueUnion.double), fieldId: fieldId, metadata: metadata)
        case .multiSelect:
            elements = changeCell(elements: elements, index: rowIndex, cellDataModelId: cellDataModel.id, newCell: cellDataModel.multiSelectValues.map(ValueUnion.array), fieldId: fieldId, metadata: metadata)
        case .barcode:
            elements = changeCell(elements: elements, index: rowIndex, cellDataModelId: cellDataModel.id, newCell: ValueUnion.string(cellDataModel.title), fieldId: fieldId, metadata: metadata)
        case .table:
            elements = changeCell(elements: elements, index: rowIndex, cellDataModelId: cellDataModel.id, newCell: cellDataModel.multiSelectValues.map(ValueUnion.array), fieldId: fieldId, metadata: metadata)
        case .signature:
            elements = changeCell(elements: elements, index: rowIndex, cellDataModelId: cellDataModel.id, newCell: ValueUnion.string(cellDataModel.title), fieldId: fieldId, metadata: metadata)
        case .block:
            elements = changeCell(elements: elements, index: rowIndex, cellDataModelId: cellDataModel.id, newCell: ValueUnion.string(cellDataModel.title), fieldId: fieldId, metadata: metadata)
        default:
            return []
        }
        // Fire row update event
        if callOnChange {
            rowUpdateEvent(fieldIdentifier: fieldIdentifier, rowID: rowId, cellDataModel: cellDataModel, elements: elements)
        }
        
        return elements
    }
    
    private func getNewCellValue(for cellDataModel: CellDataModel) -> ValueUnion? {
        var newCell: ValueUnion?
        switch cellDataModel.type {
        case .text:
            newCell = ValueUnion.string(cellDataModel.title)
        case .dropdown:
            newCell = ValueUnion.string(cellDataModel.defaultDropdownSelectedId ?? "")
        case .image:
            newCell = ValueUnion.valueElementArray(cellDataModel.valueElements)
        case .date:
            newCell = cellDataModel.date.map(ValueUnion.double)
        case .number:
            newCell = cellDataModel.number.map(ValueUnion.double)
        case .multiSelect:
            newCell = cellDataModel.multiSelectValues.map(ValueUnion.array)
        case .barcode:
            newCell = ValueUnion.string(cellDataModel.title)
        case .signature:
            newCell = ValueUnion.string(cellDataModel.title)
        default:
            break
        }
        return newCell
    }
    
    func nestedCellDidChange(rowId: String, cellDataModel: CellDataModel, fieldIdentifier: FieldIdentifier, rootSchemaKey: String, nestedKey: String, parentRowId: String, callOnChange: Bool, valueElements: [ValueElement], isRootRow: Bool, metadata: Metadata? = nil) -> ([ValueElement], ValueElement?) {
        let fieldId = fieldIdentifier.fieldID
        var elements = valueElements
        var newCell: ValueUnion?
        var updatedElement: ValueElement? = nil
        switch cellDataModel.type {
        case .text:
            newCell = ValueUnion.string(cellDataModel.title)
            updatedElement = recursiveChangeCell(in: &elements, rowId: rowId, cellDataModelId: cellDataModel.id, newCell: newCell, metadata: metadata)
        case .dropdown:
            newCell = ValueUnion.string(cellDataModel.defaultDropdownSelectedId ?? "")
            updatedElement = recursiveChangeCell(in: &elements, rowId: rowId, cellDataModelId: cellDataModel.id, newCell: newCell, metadata: metadata)
        case .image:
            newCell = ValueUnion.valueElementArray(cellDataModel.valueElements)
            updatedElement = recursiveChangeCell(in: &elements, rowId: rowId, cellDataModelId: cellDataModel.id, newCell: newCell, metadata: metadata)
        case .date:
            newCell = cellDataModel.date.map(ValueUnion.double)
            updatedElement = recursiveChangeCell(in: &elements, rowId: rowId, cellDataModelId: cellDataModel.id, newCell: newCell, metadata: metadata)
        case .number:
            newCell = cellDataModel.number.map(ValueUnion.double)
            updatedElement = recursiveChangeCell(in: &elements, rowId: rowId, cellDataModelId: cellDataModel.id, newCell: newCell, metadata: metadata)
        case .multiSelect:
            newCell = cellDataModel.multiSelectValues.map(ValueUnion.array)
            updatedElement = recursiveChangeCell(in: &elements, rowId: rowId, cellDataModelId: cellDataModel.id, newCell: newCell, metadata: metadata)
        case .barcode:
            newCell = ValueUnion.string(cellDataModel.title)
            updatedElement = recursiveChangeCell(in: &elements, rowId: rowId, cellDataModelId: cellDataModel.id, newCell: newCell, metadata: metadata)
        case .signature:
            newCell = ValueUnion.string(cellDataModel.title)
            updatedElement = recursiveChangeCell(in: &elements, rowId: rowId, cellDataModelId: cellDataModel.id, newCell: newCell, metadata: metadata)
        case .block:
            newCell = ValueUnion.string(cellDataModel.title)
            updatedElement = recursiveChangeCell(in: &elements, rowId: rowId, cellDataModelId: cellDataModel.id, newCell: newCell, metadata: metadata)
        default:
            return ([], nil)
        }
                
        fieldMap[fieldId]?.value = ValueUnion.valueElementArray(elements)
        if callOnChange {
            let changeEvent = FieldChangeData(fieldIdentifier: fieldIdentifier)
            let cells = [
                cellDataModel.id : newCell?.dictionary
            ]
            var row: [String : Any] = [
                "_id" : rowId,
                "cells" : cells
            ]
            if cellDataModel.type == .date {
                row["tz"] = updatedElement?.tz
            }
            if updatedElement?.metadata != nil {
                row["metadata"] = updatedElement?.metadata?.dictionary
            }
            guard fieldMap[fieldId] != nil else {
                Log("Failed to find field \(fieldId)", type: .error)
                return ([], nil)
            }
            let parentPath = isRootRow ? "" : computeParentPath(targetParentId: parentRowId, nestedKey: nestedKey, in: [rootSchemaKey : elements]) ?? ""
            handleRowCellOnChange(event: changeEvent, rows: [row], parentPath: parentPath, schemaId: nestedKey)
        }

        return (elements, updatedElement)
    }

    /// Handles changes in a specific field.
    /// - Parameter fieldIdentifier: A `FieldIdentifier` object that uniquely identifies the changed field.
    public func onChange(fieldIdentifier: FieldIdentifier) {
        let fieldId = fieldIdentifier.fieldID
        let changeEvent = FieldChangeData(fieldIdentifier: fieldIdentifier, updateValue: fieldMap[fieldId]?.value)
        guard let currentField = field(fieldID: fieldId) else {
            Log("Could not find field with ID: \(fieldId)", type: .error)
            return
        }
        updateField(event: changeEvent)
        handleFieldsOnChange(fieldIdentifier: changeEvent.fieldIdentifier, currentField: currentField)
    }

    /// Handles changes based on a `FieldChangeData` event.
    /// - Parameter event: A `FieldChangeData` object representing the change event.
    public func onChange(event: FieldChangeData) {
        guard var currentField = field(fieldID: event.fieldIdentifier.fieldID) else {
            Log("Could not find field with ID: \(event.fieldIdentifier.fieldID)", type: .error)
            return
        }
        guard currentField.value != event.updateValue || event.chartData != nil else {
            Log("Either no change or same value was received", type: .info)
            return
        }
        guard !((currentField.value == nil || currentField.value!.nullOrEmpty) && (event.updateValue == nil || event.updateValue!.nullOrEmpty) && (event.chartData == nil)) else {
            Log("Either no change or same value was received", type: .info)
            return
        }
        updateField(event: event)
        if let field = field(fieldID: event.fieldIdentifier.fieldID) {
            currentField = field
            handleFieldsOnChange(fieldIdentifier: event.fieldIdentifier, currentField: currentField)
        } else {
            Log("Could not find field with ID: \(event.fieldIdentifier.fieldID)", type: .error)
        }
        
    }

    func onFocus(event: FieldIdentifier) {
        events?.onFocus(event: Event(fieldEvent: event))
    }

    func reportDecoratorAction(fieldIdentifier: FieldIdentifier, action: String, rowIds: [String]? = nil, columnId: String? = nil, parentPath: String? = nil) {
        var fieldEvent = fieldIdentifier
        fieldEvent.type = action
        fieldEvent.target = action
        if let rowIds = rowIds { fieldEvent.rowIds = rowIds }
        if let columnId = columnId { fieldEvent.columnId = columnId }
        if let parentPath = parentPath { fieldEvent.parentPath = parentPath }
        onFocus(event: fieldEvent)
    }

    func onBlur(event: FieldIdentifier) {
        events?.onBlur(event: Event(fieldEvent: event))
    }

    func onUpload(event: UploadEvent) {
        events?.onUpload(event: event)
    }
    
    func onCapture(event: CaptureEvent) {
        events?.onCapture(event: event)
    }
    
    func onFocus(event: PageEvent) {
        events?.onFocus(event: Event(pageEvent: event))
    }
    
    func onBlur(event: PageEvent) {
        events?.onBlur(event: Event(pageEvent: event))
    }
}

extension DocumentEditor {
    private func addRowOnChange(event: FieldChangeData, targetRowIndexes: [TargetRowModel], target: String = "field.value.rowCreate") {
        guard let context = makeFieldChangeContext(for: event.fieldIdentifier) else { return }

        // Bulk create (2+ rows): one grouped v:2 change with `change.rows` (Kotlin parity); single-row stays v:1 `change.row`.
        if target == "field.value.bulkRowCreate" {
            let rows = targetRowIndexes.map { addRowChanges(fieldData: context.field, targetRow: $0) }
            let change = Change(v: 2,
                                sdk: "swift",
                                target: target,
                                _id: context.documentID,
                                identifier: context.documentIdentifier,
                                fileId: context.fileID,
                                pageId: context.pageID,
                                fieldId: event.fieldIdentifier.fieldID,
                                fieldIdentifier: context.fieldIdentifier,
                                fieldPositionId: context.fieldPositionID,
                                change: ["rows": rows],
                                createdOn: Date().timeIntervalSince1970)
            events?.onChange(changes: [change], document: document)
            refreshFormulaDependents(for: event.fieldIdentifier.fieldID)
            return
        }

        var changes = [Change]()
        
        for targetRow in targetRowIndexes {
            let change = Change(v: 1,
                                sdk: "swift",
                                target: target,
                                _id: context.documentID,
                                identifier: context.documentIdentifier,
                                fileId: context.fileID,
                                pageId: context.pageID,
                                fieldId: event.fieldIdentifier.fieldID,
                                fieldIdentifier: context.fieldIdentifier,
                                fieldPositionId: context.fieldPositionID,
                                change: addRowChanges(fieldData: context.field, targetRow: targetRow),
                                createdOn: Date().timeIntervalSince1970)
            changes.append(change)
        }

        events?.onChange(changes: changes, document: document)
        refreshFormulaDependents(for: event.fieldIdentifier.fieldID)
    }
    
    private func addNestedRowOnChange(event: FieldChangeData, targetRowIndexes: [TargetRowModel], valueElements: [ValueElement], parentPath: String, schemaKey: String, target: String = "field.value.rowCreate") {
        guard let context = makeFieldChangeContext(for: event.fieldIdentifier) else { return }
        
        // Bulk create (2+ rows): one grouped v:2 change with `parentPath`/`schemaId` beside `rows` at the bulk level (Kotlin parity), each entry carrying only `row` + `targetRowIndex`; single-row stays v:1.
        if target == "field.value.bulkRowCreate" {
            let rows: [[String: Any]] = targetRowIndexes.compactMap { targetRow in
                guard let valueElement = valueElements.first(where: { $0.id == targetRow.id }) else {
                    Log("Value element not found for row: \(targetRow.id)", type: .error)
                    return nil
                }
                return ["row": valueElement.anyDictionary, "targetRowIndex": targetRow.index]
            }
            let change = Change(v: 2,
                                sdk: "swift",
                                target: target,
                                _id: context.documentID,
                                identifier: context.documentIdentifier,
                                fileId: context.fileID,
                                pageId: context.pageID,
                                fieldId: event.fieldIdentifier.fieldID,
                                fieldIdentifier: context.fieldIdentifier,
                                fieldPositionId: context.fieldPositionID,
                                change: ["rows": rows, "parentPath": parentPath, "schemaId": schemaKey],
                                createdOn: Date().timeIntervalSince1970)
            events?.onChange(changes: [change], document: document)
            refreshFormulaDependents(for: event.fieldIdentifier.fieldID)
            return
        }

        var changes = [Change]()
        
        for targetRow in targetRowIndexes {
            guard let valueElement = valueElements.first(where: { $0.id == targetRow.id }) else {
                Log("Value element not found for row: \(targetRow.id)", type: .error)
                continue
            }
            
            let change = Change(v: 1,
                                sdk: "swift",
                                target: target,
                                _id: context.documentID,
                                identifier: context.documentIdentifier,
                                fileId: context.fileID,
                                pageId: context.pageID,
                                fieldId: event.fieldIdentifier.fieldID,
                                fieldIdentifier: context.fieldIdentifier,
                                fieldPositionId: context.fieldPositionID,
                                change: addNestedRowChanges(valueElement: valueElement, targetRow: targetRow, parentPath: parentPath, schemaId: schemaKey),
                                createdOn: Date().timeIntervalSince1970)
            changes.append(change)
        }

        events?.onChange(changes: changes, document: document)
        refreshFormulaDependents(for: event.fieldIdentifier.fieldID)
    }

    private func onChangeForDelete(fieldIdentifier: FieldIdentifier, rowIDs: [String], rowsByID: [String: [String: Any]]) {
        guard let context = makeFieldChangeContext(for: fieldIdentifier) else { return }
        
        let event = FieldChangeData(fieldIdentifier: fieldIdentifier)
        let targetRowIndexes = rowIDs.map { TargetRowModel(id: $0, index: 0)}
        var changes = [Change]()
        
        for targetRow in targetRowIndexes {
            let rowObject = rowsByID[targetRow.id] ?? [:]
            let change = Change(v: 1,
                                sdk: "swift",
                                target: "field.value.rowDelete",
                                _id: context.documentID,
                                identifier: context.documentIdentifier,
                                fileId: context.fileID,
                                pageId: context.pageID,
                                fieldId: event.fieldIdentifier.fieldID,
                                fieldIdentifier: context.fieldIdentifier,
                                fieldPositionId: context.fieldPositionID,
                                change: [
                                    "rowId": targetRow.id,
                                    "row": rowObject
                                ],
                                createdOn: Date().timeIntervalSince1970)
            changes.append(change)
        }
        events?.onChange(changes: changes, document: document)
        refreshFormulaDependents(for: fieldIdentifier.fieldID)
//        refreshField(fieldId: fieldIdentifier.fieldID, fieldIdentifier: fieldIdentifier)
    }
    
    private func onChangeForDeleteNestedRow(fieldIdentifier: FieldIdentifier, rowIDs: [String], parentPath: String, schemaId: String, rowsByID: [String: [String: Any]]) {
        guard let context = makeFieldChangeContext(for: fieldIdentifier) else { return }

        let targetRowIndexes = rowIDs.map { TargetRowModel.init(id: $0, index: 0)}
        var changes = [Change]()
        
        for targetRow in targetRowIndexes {
            let rowObject = rowsByID[targetRow.id] ?? [:]
            let change = Change(v: 1,
                                sdk: "swift",
                                target: "field.value.rowDelete",
                                _id: context.documentID,
                                identifier: documentIdentifier,
                                fileId: context.fileID,
                                pageId: context.pageID,
                                fieldId: fieldIdentifier.fieldID,
                                fieldIdentifier: context.fieldIdentifier,
                                fieldPositionId: context.fieldPositionID,
                                change: [
                                    "parentPath": parentPath,
                                    "schemaId": schemaId,
                                    "rowId": targetRow.id,
                                    "row": rowObject
                                ],
                                createdOn: Date().timeIntervalSince1970)
            changes.append(change)
        }
        events?.onChange(changes: changes, document: document)
        refreshFormulaDependents(for: fieldIdentifier.fieldID)
    }

    private func moveRowOnChange(event: FieldChangeData, targetRowIndexes: [TargetRowModel]) {
        guard let context = makeFieldChangeContext(for: event.fieldIdentifier) else { return }
        
        var changes = [Change]()
        
        for targetRow in targetRowIndexes {
            let change = Change(v: 1,
                                sdk: "swift",
                                target: "field.value.rowMove",
                                _id: context.documentID,
                                identifier: context.documentIdentifier,
                                fileId: context.fileID,
                                pageId: context.pageID,
                                fieldId: event.fieldIdentifier.fieldID,
                                fieldIdentifier: context.fieldIdentifier,
                                fieldPositionId: context.fieldPositionID,
                                change: [
                                    "rowId": targetRow.id,
                                    "targetRowIndex": targetRow.index,
                                ],
                                createdOn: Date().timeIntervalSince1970)
            changes.append(change)
        }
        events?.onChange(changes: changes, document: document)
        refreshFormulaDependents(for: event.fieldIdentifier.fieldID)
    }
    
    private func sendRowUpdateEvent(
        for fieldIdentifier: FieldIdentifier,
        with rows: [[String : Any]]
    ) {
        guard let context = makeFieldChangeContext(for: fieldIdentifier) else { return }
        var changes: [Change] = []
        for row in rows {
            changes.append(Change(v: 1,
                                  sdk: "swift",
                                  target: "field.value.rowUpdate",
                                  _id: context.documentID,
                                  identifier: context.documentIdentifier,
                                  fileId: context.fileID,
                                  pageId: context.pageID,
                                  fieldId: fieldIdentifier.fieldID,
                                  fieldIdentifier: context.fieldIdentifier,
                                  fieldPositionId: context.fieldPositionID,
                                  change: [
                                    "rowId": row["_id"] as Any,
                                    "row": row,
                                  ],
                                  createdOn: Date().timeIntervalSince1970)
            )
        }
        events?.onChange(changes: changes, document: document)
        refreshFormulaDependents(for: fieldIdentifier.fieldID)
    }
    
    /// Returns `nil` for non-`rowUpdate`/`rowDelete` input; passes a single change through unchanged; consolidates 2+ into one v2 `bulkRowUpdate`/`bulkRowDelete` event.
    public static func makeBulkChange(from changes: [Change]) -> Change? {
        guard let first = changes.first,
              let target = first.target,
              target == "field.value.rowUpdate" || target == "field.value.rowDelete" else {
            return nil
        }
        // A single change needs no consolidation — return the original event as-is.
        if changes.count == 1 { return first }
        
        let parentPath = first.change?["parentPath"] as? String
        let schemaId = first.change?["schemaId"] as? String
        guard changes.allSatisfy({
            $0.target == target
            && $0.fieldId == first.fieldId
            && ($0.change?["parentPath"] as? String) == parentPath
            && ($0.change?["schemaId"] as? String) == schemaId
        }) else {
            return nil
        }
        var change: [String: Any]
        if target == "field.value.rowUpdate" {
            let cells = (first.change?["row"] as? [String: Any])?["cells"] as? [String: Any] ?? [:]
            guard let firstCellsKey = cellsEqualityKey(cells) else { return nil }
            let allRowsIdentical = changes.allSatisfy { ch in
                let row = ch.change?["row"] as? [String: Any] ?? [:]
                let rowCells = row["cells"] as? [String: Any] ?? [:]
                let hasExtraContext = row["tz"] != nil || row["metadata"] != nil
                return !hasExtraContext && cellsEqualityKey(rowCells) == firstCellsKey
            }
            guard allRowsIdentical else { return nil }
            change = [
                "rows": changes.compactMap { $0.change?["rowId"] as? String },
                "columns": cells.map { ["id": $0.key, "value": $0.value] }
            ]
        } else {
            let rows = changes.compactMap { $0.change?["row"] as? [String: Any] }
            guard rows.count == changes.count,
                  rows.allSatisfy({ ($0["_id"] as? String)?.isEmpty == false }) else { return nil }
            change = ["rows": rows]
        }
        if let parentPath { change["parentPath"] = parentPath }
        if let schemaId { change["schemaId"] = schemaId }
        return Change(v: 2,
                      sdk: "swift",
                      target: target == "field.value.rowUpdate" ? "field.value.bulkRowUpdate" : "field.value.bulkRowDelete",
                      _id: first.id ?? "",
                      identifier: first.identifier,
                      fileId: first.fileId ?? "",
                      pageId: first.pageId ?? "",
                      fieldId: first.fieldId ?? "",
                      fieldIdentifier: first.fieldIdentifier,
                      fieldPositionId: first.fieldPositionId ?? "",
                      change: change,
                      createdOn: Date().timeIntervalSince1970)
    }

    /// Builds a type-aware key so two rows' cells can be compared without treating a bool as a number.
    private static func cellsEqualityKey(_ cells: [String: Any]) -> Data? {
        guard JSONSerialization.isValidJSONObject(cells) else { return nil }
        return try? JSONSerialization.data(withJSONObject: cells, options: .sortedKeys)
    }

    private func moveNestedRowOnChange(event: FieldChangeData, targetRowIndexes: [TargetRowModel], parentPath: String, schemaId: String) {
        guard let context = makeFieldChangeContext(for: event.fieldIdentifier) else { return }
        
        var changes = [Change]()
        
        for targetRow in targetRowIndexes {
            let change = Change(v: 1,
                                sdk: "swift",
                                target: "field.value.rowMove",
                                _id: context.documentID,
                                identifier: context.documentIdentifier,
                                fileId: context.fileID,
                                pageId: context.pageID,
                                fieldId: event.fieldIdentifier.fieldID,
                                fieldIdentifier: context.fieldIdentifier,
                                fieldPositionId: context.fieldPositionID,
                                change: [
                                    "parentPath": parentPath,
                                    "schemaId": schemaId,
                                    "rowId": targetRow.id,
                                    "targetRowIndex": targetRow.index,
                                ],
                                createdOn: Date().timeIntervalSince1970)
            changes.append(change)
        }
        events?.onChange(changes: changes, document: document)
        refreshFormulaDependents(for: event.fieldIdentifier.fieldID)
    }
    
    private func handleRowCellOnChange(event: FieldChangeData, rows: [[String: Any]], parentPath: String, schemaId: String) {
        guard let context = makeFieldChangeContext(for: event.fieldIdentifier) else { return }
        var changes = [Change]()
        for row in rows {
            guard let rowId = row["_id"] else {
                Log("Row ID is missing for row cell change", type: .error)
                return
            }
            changes.append(
                Change(v: 1,
                       sdk: "swift",
                       target: "field.value.rowUpdate",
                       _id: context.documentID,
                       identifier: context.documentIdentifier,
                       fileId: context.fileID,
                       pageId: context.pageID,
                       fieldId: event.fieldIdentifier.fieldID,
                       fieldIdentifier: context.fieldIdentifier,
                       fieldPositionId: context.fieldPositionID,
                       change: [
                        "parentPath": parentPath,
                        "schemaId": schemaId,
                        "rowId": rowId,
                        "row": row // Row object with only changed cell
                       ],
                       createdOn: Date().timeIntervalSince1970)
            )
        }
        events?.onChange(changes: changes, document: document)
        refreshFormulaDependents(for: event.fieldIdentifier.fieldID)
    }

    func handleFieldsOnChange(fieldIdentifier: FieldIdentifier, currentField: JoyDocField) {
        guard let context = makeFieldChangeContext(for: fieldIdentifier) else { return }
        
        let change = Change(v: 1,
                            sdk: "swift",
                            target: "field.update",
                            _id: context.documentID,
                            identifier: context.documentIdentifier,
                            fileId: context.fileID,
                            pageId: context.pageID,
                            fieldId: fieldIdentifier.fieldID,
                            fieldIdentifier: context.fieldIdentifier,
                            fieldPositionId: context.fieldPositionID,
                            change: changes(fieldData: currentField),
                            createdOn: Date().timeIntervalSince1970)
        events?.onChange(changes: [change], document: document)
    }

    private func changes(fieldData: JoyDocField) -> [String: Any] {
        var base: [String: Any]
        switch fieldData.type {
        case "chart":
            return chartChanges(fieldData: fieldData)
        case "date":
            base = [
                "value": fieldData.value?.dictionary as Any,
                "tz": fieldData.tz as Any
            ]
        default:
            base = ["value": fieldData.value?.dictionary as Any]
        }
        if let meta = fieldData.metadata?.dictionary {
            base["metadata"] = meta
        }
        return base
    }

    private func chartChanges(fieldData: JoyDocField) -> [String: Any] {
        guard let value = fieldData.value?.dictionary else {
            Log("Chart field value dictionary is missing", type: .error)
            return [:]
        }
        
        var valueDict = ["value": value]
        valueDict["yTitle"] = fieldData.yTitle
        valueDict["yMin"] = fieldData.yMin
        valueDict["yMax"] = fieldData.yMax
        valueDict["xTitle"] = fieldData.xTitle
        valueDict["xMin"] = fieldData.xMin
        valueDict["xMax"] = fieldData.xMax
        if let meta = fieldData.metadata?.dictionary {
            valueDict["metadata"] = meta
        }
        return valueDict
    }

    private func addRowChanges(fieldData: JoyDocField, targetRow: TargetRowModel) -> [String: Any] {
        guard let value = fieldData.value else {
            Log("Field value is missing", type: .error)
            return [:]
        }
        
        let lastValueElement = value.valueElements?.first(where: { valueElement in
            valueElement.id == targetRow.id
        })
        var valueDict: [String: Any] = ["row": lastValueElement?.anyDictionary as Any]
        valueDict["targetRowIndex"] = targetRow.index
        return valueDict
    }
    
    private func addNestedRowChanges(valueElement: ValueElement, targetRow: TargetRowModel, parentPath: String, schemaId: String) -> [String: Any] {
        var valueDict: [String: Any] = ["row": valueElement.anyDictionary]
        valueDict["parentPath"] = parentPath
        valueDict["schemaId"] = schemaId // The ID of the associated schema.
        valueDict["targetRowIndex"] = targetRow.index
        return valueDict
    }

    private func changeCell(elements: [ValueElement], index: Int, cellDataModelId: String, newCell: ValueUnion?, fieldId: String, metadata: Metadata? = nil) -> [ValueElement] {
        var elements = elements
        
        if var cells = elements[index].cells {
            if let newCell = newCell {
                cells[cellDataModelId] = newCell
            } else {
                cells.removeValue(forKey: cellDataModelId)
            }
            updateTimeZoneIfNeeded(&elements[index])
            // Preserve existing row metadata on a plain cell edit (nil); only overwrite when supplied.
            if let metadata = metadata {
                elements[index].metadata = metadata
            }
            elements[index].cells = cells
        } else if let newCell = newCell {
            updateTimeZoneIfNeeded(&elements[index])
            if let metadata = metadata {
                elements[index].metadata = metadata
            }
            elements[index].cells = [cellDataModelId: newCell]
        }
        
        fieldMap[fieldId]?.value = ValueUnion.valueElementArray(elements)
        return elements
    }

    fileprivate func updateTimeZoneIfNeeded(_ element: inout ValueElement) {
        if let timeZoneString = element.tz {
            if timeZoneString.isEmpty || TimeZone(identifier: timeZoneString) == nil {
                element.tz = TimeZone.current.identifier
            }
        } else {
            element.tz = TimeZone.current.identifier
        }
    }
    
    private func recursiveChangeCell(in elements: inout [ValueElement], rowId: String, cellDataModelId: String, newCell: ValueUnion?, metadata: Metadata? = nil) -> ValueElement? {
        for i in 0..<elements.count {
            if elements[i].id == rowId {
                if var cells = elements[i].cells {
                    if let newCell = newCell {
                        cells[cellDataModelId] = newCell
                    } else {
                        cells.removeValue(forKey: cellDataModelId)
                    }
                    elements[i].cells = cells
                } else if let newCell = newCell {
                    elements[i].cells = [cellDataModelId: newCell]
                }
                if let metadata = metadata {
                    elements[i].metadata = metadata
                }
                updateTimeZoneIfNeeded(&elements[i])
                return elements[i]
            }
            if var childrenDict = elements[i].childrens {
                for (key, var child) in childrenDict {
                    if var nestedElements = child.valueToValueElements {
                        if let updated = recursiveChangeCell(in: &nestedElements, rowId: rowId, cellDataModelId: cellDataModelId, newCell: newCell, metadata: metadata) {
                            child.value = ValueUnion.valueElementArray(nestedElements)
                            childrenDict[key] = child
                            elements[i].childrens = childrenDict
                            return updated
                        }
                    }
                }
            }
        }
        return nil
    }
    
    func onChangeDuplicatePage(view: ModelView? = nil,viewId: String, page: Page, fields: [JoyDocField], fileId: String, targetIndex: Int, newFields: [JoyDocField], viewPage: Page? = nil) {
        var newFieldsArray: [Change] = []
        guard let documentID = documentID else {
            Log("DocumentID is missing for duplicate page on change", type: .error)
            return
        }
        guard let documentIdentifier = documentIdentifier else {
            Log("DocumentIdentifier is missing for duplicate page on change", type: .error)
            return
        }
        
        if newFields.count > 0 {
            for field in newFields {
                newFieldsArray.append(
                    Change(v: 1,
                           sdk: "swift",
                           id: documentID,
                           identifier: documentIdentifier,
                           target: "field.create",
                           fileId: fileId,
                           change: field.dictionary,
                           createdOn: Date().timeIntervalSince1970)
                )
            }
        }
        
        if !viewId.isEmpty {
            guard let viewPage = viewPage else {
                Log(" viewPage is missing for duplicate page on change", type: .error)
                return
            }
            newFieldsArray.append(Change(v: 1,
                                         sdk: "swift",
                                         id: documentID,
                                         identifier: documentIdentifier,
                                         target: "page.create",
                                         fileId: fileId,
                                         viewType: "mobile",
                                         viewId: viewId,
                                         change: [
                                            "page": viewPage.dictionary,
                                            "targetIndex": targetIndex
                                         ],
                                         createdOn: Date().timeIntervalSince1970)
            )
        }
        newFieldsArray.append(Change(v: 1,
                                     sdk: "swift",
                                     id: documentID,
                                     identifier: documentIdentifier,
                                     target: "page.create",
                                     fileId: fileId,
                                     change: [
                                        "page": page.dictionary,
                                        "targetIndex": targetIndex
                                     ],
                                     createdOn: Date().timeIntervalSince1970)
        )
        events?.onChange(changes: newFieldsArray, document: document)
    }
    
    /// Emits `page.update` (`change: { name }`) for the renamed primary and/or mobile view page.
    func onChangeRenamePage(pageID: String, name: String, fileId: String, hasPrimary: Bool, hasMobileView: Bool) {
        guard let documentID = documentID else {
            Log("DocumentID is missing for rename page on change", type: .error)
            return
        }
        guard let documentIdentifier = documentIdentifier else {
            Log("DocumentIdentifier is missing for rename page on change", type: .error)
            return
        }

        var changes: [Change] = []

        // Primary page update
        if hasPrimary {
            changes.append(Change(
                v: 1,
                sdk: "swift",
                id: documentID,
                identifier: documentIdentifier,
                target: "page.update",
                fileId: fileId,
                pageId: pageID,
                change: ["name": name],
                createdOn: Date().timeIntervalSince1970
            ))
        }

        // Mobile view page update
        if hasMobileView {
            changes.append(Change(
                v: 1,
                sdk: "swift",
                id: documentID,
                identifier: documentIdentifier,
                target: "page.update",
                fileId: fileId,
                viewType: "mobile",
                pageId: pageID,
                change: ["name": name],
                createdOn: Date().timeIntervalSince1970
            ))
        }

        events?.onChange(changes: changes, document: document)
    }

    /// Fires change events for page deletion
    /// - Parameters:
    ///   - pageID: The ID of the deleted page
    ///   - fieldIDs: Array of field IDs that were deleted with the page
    ///   - fileId: The file ID
    ///   - viewId: Optional view ID if views exist
    func onChangeDeletePage(pageID: String, fieldsData: [(id: String, identifier: String?, positionId: String?)], fileId: String, viewId: String = "") {
        var changes: [Change] = []
        
        guard let documentID = documentID else {
            Log("DocumentID is missing for delete page on change", type: .error)
            return
        }
        guard let documentIdentifier = documentIdentifier else {
            Log("DocumentIdentifier is missing for delete page on change", type: .error)
            return
        }
        
        // Generate field.delete events for all deleted fields using pre-collected data
        for fieldData in fieldsData {
            changes.append(Change(
                v: 1,
                sdk: "swift",
                target: "field.delete",
                _id: documentID,
                identifier: documentIdentifier,
                fileId: fileId,
                pageId: pageID,
                fieldId: fieldData.id,
                fieldIdentifier: fieldData.identifier ?? "",
                fieldPositionId: fieldData.positionId ?? "",
                change: ["fieldId": fieldData.id],
                createdOn: Date().timeIntervalSince1970
            ))
        }
        
        // Generate page.delete event for the main page
        if !viewId.isEmpty {
            // Delete mobile view page
            changes.append(Change(
                v: 1,
                sdk: "swift",
                id: documentID,
                identifier: documentIdentifier,
                target: "page.delete",
                fileId: fileId,
                viewType: "mobile",
                pageId: pageID,
                createdOn: Date().timeIntervalSince1970
            ))
        }
        
        // Delete main page on change
        changes.append(Change(
            v: 1,
            sdk: "swift",
            id: documentID,
            identifier: documentIdentifier,
            target: "page.delete",
            fileId: fileId,
            pageId: pageID,
            createdOn: Date().timeIntervalSince1970
        ))
        
        events?.onChange(changes: changes, document: document)
    }
}
extension DocumentEditor {
    func makeFieldChangeContext(for fieldIdentifier: FieldIdentifier) -> FieldChangeContext? {
        guard let documentID = documentID else {
            Log("DocumentID is missing", type: .error)
            return nil
        }
        guard let fileID = fieldIdentifier.fileID else {
            Log("FileID is missing", type: .error)
            return nil
        }
        guard let pageID = fieldIdentifier.pageID else {
            Log("PageID is missing", type: .error)
            return nil
        }
        guard let field = field(fieldID: fieldIdentifier.fieldID) else {
            Log("Field not found: \(fieldIdentifier.fieldID)", type: .error)
            return nil
        }
        guard let fieldPosition = fieldPosition(fieldID: fieldIdentifier.fieldID),
              let fieldPositionID = fieldPosition.id else {
            Log("Field position ID is missing for field: \(fieldIdentifier.fieldID)", type: .error)
            return nil
        }

        return FieldChangeContext(
            documentID: documentID,
            documentIdentifier: documentIdentifier,
            fileID: fileID,
            pageID: pageID,
            field: field,
            fieldIdentifier: field.identifier,
            fieldPositionID: fieldPositionID
        )
    }
}

struct FieldChangeContext {
    let documentID: String
    let documentIdentifier: String?
    let fileID: String
    let pageID: String
    let field: JoyDocField
    let fieldIdentifier: String?
    let fieldPositionID: String
}
