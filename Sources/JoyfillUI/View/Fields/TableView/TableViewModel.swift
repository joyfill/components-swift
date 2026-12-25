//
//  File.swift
//
//
//  Created by Nand Kishore on 04/03/24.
//

import Foundation
import SwiftUI
import JoyfillModel

class TableViewModel: ObservableObject, TableDataViewModelProtocol {
    @Published var tableDataModel: TableDataModel
    
    @Published var shouldShowAddRowButton: Bool = false
    @Published var showRowSelector: Bool = false
    private var requiredColumnIds: [String] = []
    @Published var isBulkLoading: Bool = false
    let dispatchQueue = DispatchQueue(label: "TableViewModel", qos: .userInitiated)
    @Published var uuid = UUID()
    
    var showRowDecorators: Bool {
        return tableDataModel.decorate
    }

    var tableContentWidth: CGFloat {
        let decoratorsWidth = showRowDecorators ? decoratorsCellWidth() : 0
        return decoratorsWidth + CGFloat(tableDataModel.tableColumns.count) * Utility.singleColumnWidth
    }

    private func refreshRowDecoratorMap() {
        guard let field = tableDataModel.documentEditor?.field(fieldID: tableDataModel.fieldIdentifier.fieldID) else { return }
        tableDataModel.setTableRowDecorators(rowDecorators: field.rowDecorators, rows: tableDataModel.valueToValueElements ?? [])
    }

    /// Seeds the row + cell decorator caches for a single newly-inserted
    /// row so common `rowDecorators` show up immediately without rebuilding
    /// the cache for every existing row in the table.
    private func seedRowDecorators(for row: ValueElement) {
        let fieldRowDecorators = tableDataModel.documentEditor?
            .field(fieldID: tableDataModel.fieldIdentifier.fieldID)?
            .rowDecorators
        tableDataModel.updateTableRowDecorators(for: row, fieldRowDecorators: fieldRowDecorators)
    }

    init(tableDataModel: TableDataModel) {
        self.tableDataModel = tableDataModel
        self.showRowSelector = tableDataModel.mode == .fill
        self.shouldShowAddRowButton = tableDataModel.mode == .fill
        
        setupCellModels()
        self.tableDataModel.filterRowsIfNeeded()
        self.requiredColumnIds = tableDataModel.tableColumns
            .filter { $0.required == true }
            .compactMap { $0.id }
        self.tableDataModel.documentEditor?.registerDelegate(self, for: self.tableDataModel.fieldIdentifier.fieldID)
    }

    func addCellModel(rowID: String, index: Int, valueElement: ValueElement) {
        tableDataModel.documentEditor?.addCellLogicForNewRow(fieldID: tableDataModel.fieldIdentifier.fieldID, row: valueElement)
        tableDataModel.documentEditor?.addFormulaValuesForNewRow(fieldID: tableDataModel.fieldIdentifier.fieldID, row: valueElement)
        var rowCellModels = [TableCellModel]()
        let gridEditMode = tableDataModel.editModeForGrid()
        let rowDataModels = tableDataModel.buildAllCellsForRow(tableColumns: tableDataModel.tableColumns, valueElement)
            for rowDataModel in rowDataModels {
                let cellModel = TableCellModel(rowID: rowID,
                                               timezoneId: valueElement.tz,
                                               data: rowDataModel,
                                               documentEditor: tableDataModel.documentEditor,
                                               fieldIdentifier: tableDataModel.fieldIdentifier,
                                               viewMode: .modalView,
                                               editMode: gridEditMode,
                                               didFocusBlur: { [weak self] action, cellDataModel in
                    self?.emitCellFocusBlur(action: action, rowID: rowID, columnID: cellDataModel.id)
                }) { [weak self] cellDataModel in
                    if let colIndex = self?.tableDataModel.tableColumns.firstIndex( where: { fieldTableColumn in
                        fieldTableColumn.id == cellDataModel.id
                    }) {
                        self?.tableDataModel.valueToValueElements = self?.cellDidChange(rowId: rowID, colIndex: colIndex, cellDataModel: cellDataModel, isNestedCell: false)
                    } else {
                        Log("Could not find column index for \(rowDataModel.id)", type: .error)
                    }
                }
                rowCellModels.append(cellModel)
            }
        if self.tableDataModel.cellModels.count > (index - 1) {
            self.tableDataModel.cellModels.insert(RowDataModel(rowID: rowID, cells: rowCellModels, rowType: .row(index: index)), at: index)
        } else {
            self.tableDataModel.cellModels.append(RowDataModel(rowID: rowID, cells: rowCellModels, rowType: .row(index: self.tableDataModel.cellModels.count)))
        }
    }
    
    func getThreeRowsForQuickView() -> [RowDataModel] {
        return Array(tableDataModel.filteredcellModels.prefix(3))
    }
    
    /// Rebuilds the grid from the editor's current field value after a document formula replaces the
    /// whole table value (e.g. rows mapped from a collection) — the per-cell edit path never touches it.
    func reloadFromModel() {
        guard let field = tableDataModel.documentEditor?.field(fieldID: tableDataModel.fieldIdentifier.fieldID) else { return }
        tableDataModel.rowOrder = field.rowOrder ?? []
        tableDataModel.valueToValueElements = field.valueToValueElements
        setupCellModels()
        tableDataModel.filterRowsIfNeeded()
        uuid = UUID()
    }

    func setupCellModels() {
        var cellModels = [RowDataModel]()
        let rowDataMap = setupRows()
        let gridEditMode = tableDataModel.editModeForGrid()
        tableDataModel.rowOrder.enumerated().forEach { rowIndex, rowID in
            var rowCellModels = [TableCellModel]()
            tableDataModel.tableColumns.enumerated().forEach { colIndex, column in
                let columnModel = rowDataMap[rowID]?.1[colIndex]
                let timezoneId = rowDataMap[rowID]?.0
                if let columnModel = columnModel {
                    let cellModel = TableCellModel(rowID: rowID,
                                                   timezoneId: timezoneId,
                                                   data: columnModel,
                                                    documentEditor: tableDataModel.documentEditor,
                                                    fieldIdentifier: tableDataModel.fieldIdentifier,
                                                    viewMode: .modalView,
                                                    editMode: gridEditMode,
                                                   didFocusBlur: { [weak self] action, cellDataModel in
                        self?.emitCellFocusBlur(action: action, rowID: rowID, columnID: cellDataModel.id)
                    }) { [weak self] cellDataModel in
                        self?.tableDataModel.valueToValueElements = self?.cellDidChange(rowId: rowID, colIndex: colIndex, cellDataModel: cellDataModel, isNestedCell: false)
                    }
                    rowCellModels.append(cellModel)
                }
            }
            cellModels.append(RowDataModel(rowID: rowID, cells: rowCellModels, rowType: .row(index: cellModels.count)))
        }
        tableDataModel.cellModels = cellModels
        tableDataModel.filteredcellModels = cellModels
    }

    private func setupRows() -> [String: (String?, [CellDataModel])] {
        guard let valueElements = tableDataModel.valueToValueElements, !valueElements.isEmpty else {
            return [:]
        }

        let nonDeletedRows = valueElements.filter { !($0.deleted ?? false) }
        let tableColumns = tableDataModel.tableColumns
        var rowToCellMap = [String: (String?, [CellDataModel])]()
        for row in nonDeletedRows {
            let cellRowModel = tableDataModel.buildAllCellsForRow(tableColumns: tableColumns, row)
            guard let rowID = row.id else {
                Log("Could not find row ID for row: \(row)", type: .error)
                continue
            }
            rowToCellMap[rowID] = (row.tz, cellRowModel)
        }
        return rowToCellMap
    }

    var rowTitle: String {
        "\(tableDataModel.selectedRows.count) " + (tableDataModel.selectedRows.count > 1 ? "rows": "row")
    }
    
    func deleteSelectedRow(_ rows: [String]? = nil, shouldSendEvent: Bool = true) {
        let selectedRows: [String] =  rows ?? tableDataModel.selectedRows
        guard !selectedRows.isEmpty else { return }
        let selectedRowSet = Set(selectedRows)
        let fieldID = tableDataModel.fieldIdentifier.fieldID
        tableDataModel.valueToValueElements = tableDataModel.documentEditor?.deleteRows(
            rowIDs: selectedRows,
            fieldIdentifier: tableDataModel.fieldIdentifier,
            shouldSendEvent: shouldSendEvent
        )
        // Bulk cleanup in one pass per map/array instead of one pass per deleted row.
        tableDataModel.documentEditor?.removeCellLogicForRows(fieldID: fieldID, rowIDs: selectedRowSet)
        tableDataModel.documentEditor?.removeFormulaValues(fieldID: fieldID, rowIDs: selectedRows)
        tableDataModel.rowOrder.removeAll { selectedRowSet.contains($0) }
        tableDataModel.cellModels.removeAll { selectedRowSet.contains($0.rowID) }
        tableDataModel.filterRowsIfNeeded()
        tableDataModel.emptySelection()
    }
    
    func duplicateRow(rowID: String, quantity: Int = 1, insertAtEnd: Bool = false) {
        guard tableDataModel.canAddRows(max(quantity, 1)) else {
            Log("Cannot duplicate row: would exceed maxRows limit for field \(tableDataModel.fieldIdentifier.fieldID)", type: .warning)
            return
        }
        guard let result = tableDataModel.documentEditor?.duplicateRows(rowIDs: [rowID], quantity: quantity, insertAtEnd: insertAtEnd, fieldIdentifier: tableDataModel.fieldIdentifier) else { return }
        self.tableDataModel.valueToValueElements = result.1
        let sortedChanges = result.0.sorted { $0.key < $1.key }
        sortedChanges.forEach { (index, value) in
            seedRowDecorators(for: value)
            updateRow(valueElement: value, at: index)
        }
        tableDataModel.emptySelection()
    }

    func insertBelow() -> String? {
        guard let firstSelectedRowID = tableDataModel.selectedRows.first else {
            Log("No selected row", type: .error)
            return nil
        }
        let cellValues = getCellValues()
        guard let targetRows = tableDataModel.documentEditor?.insertBelow(selectedRowID: firstSelectedRowID, cellValues: cellValues, fieldIdentifier: tableDataModel.fieldIdentifier) else { return nil }
        guard let lastRowIndex = tableDataModel.rowOrder.firstIndex(of: firstSelectedRowID) else {
            Log("Could not find index of last selected row", type: .error)
            return nil
        }

        tableDataModel.valueToValueElements?.append(targetRows.0)

        seedRowDecorators(for: targetRows.0)
        updateRow(valueElement: targetRows.0, at: lastRowIndex+1)
        tableDataModel.emptySelection()
        return targetRows.0.id
    }
    
    func insertBelowFromBulkEdit() {
        if let newRowID = insertBelow() {
            tableDataModel.selectedRows = [newRowID]
        }
    }

    func selectBelowRow() {
        guard let currentRowID = tableDataModel.selectedRows.first,
              let currentIndex = tableDataModel.cellModels.firstIndex(where: { $0.rowID == currentRowID }) else {
            return
        }

        let nextIndex = currentIndex + 1
        guard nextIndex < tableDataModel.cellModels.count else {
            Log("No next row to select", type: .warning)
            return
        }

        let nextRowID = tableDataModel.cellModels[nextIndex].rowID
        tableDataModel.selectedRows = [nextRowID]
    }
    
    func selectUpperRow() {
        guard let currentRowID = tableDataModel.selectedRows.first,
              let currentIndex = tableDataModel.cellModels.firstIndex(where: { $0.rowID == currentRowID }) else {
            return
        }

        let prevIndex = currentIndex - 1
        guard prevIndex >= 0 else {
            Log("No previous row to select", type: .warning)
            return
        }

        let prevRowID = tableDataModel.cellModels[prevIndex].rowID
        tableDataModel.selectedRows = [prevRowID]
    }

    func moveUP(rowIDs: [String]? = nil, shouldSendEvent: Bool = true) {
        let selectedRows = rowIDs ?? tableDataModel.selectedRows
        guard let firstSelectedRowID = selectedRows.first else {
            Log("No selected row", type: .error)
            return
        }
        tableDataModel.valueToValueElements = tableDataModel.documentEditor?.moveRowUp(
            rowID: firstSelectedRowID,
            fieldIdentifier: tableDataModel.fieldIdentifier,
            shouldSendEvent: shouldSendEvent)
        guard let lastRowIndex = tableDataModel.rowOrder.firstIndex(of: firstSelectedRowID) else {
            Log("RowID not found in rowOrder", type: .error)
            return
        }
        moveUP(at: lastRowIndex, rowID: firstSelectedRowID)
    }

    func moveDown(rowIDs: [String]? = nil, shouldSendEvent: Bool = true) {
        let selectedRows = rowIDs ?? tableDataModel.selectedRows
        guard let firstSelectedRowID = selectedRows.first else {
            Log("No selected row", type: .error)
            return
        }
        tableDataModel.valueToValueElements = tableDataModel.documentEditor?.moveRowDown(
            rowID: firstSelectedRowID,
            fieldIdentifier: tableDataModel.fieldIdentifier,
            shouldSendEvent: shouldSendEvent)
        guard let lastRowIndex = tableDataModel.rowOrder.firstIndex(of: firstSelectedRowID) else {
            Log("RowID not found in rowOrder", type: .error)
            return
        }
        moveDown(at: lastRowIndex, rowID: firstSelectedRowID)
    }
    
    fileprivate func updateRow(valueElement: ValueElement, at index: Int) {
        guard let rowID = valueElement.id else {
            Log("Could not get ID for update row", type: .error)
            return
        }
        if tableDataModel.rowOrder.count > (index - 1) {
            tableDataModel.rowOrder.insert(rowID, at: index)
        } else {
            tableDataModel.rowOrder.append(rowID)
        }
        addCellModel(rowID: rowID, index: index, valueElement: valueElement)
        tableDataModel.filterRowsIfNeeded()
    }
    
    fileprivate func deleteRow(at index: Int, rowID: String) {
        tableDataModel.documentEditor?.removeCellLogicForRow(fieldID: tableDataModel.fieldIdentifier.fieldID, rowID: rowID)
        tableDataModel.documentEditor?.removeFormulaValues(fieldID: tableDataModel.fieldIdentifier.fieldID, rowIDs: [rowID])
        tableDataModel.rowOrder.remove(at: index)
        self.tableDataModel.cellModels.remove(at: index)
        tableDataModel.filterRowsIfNeeded()
    }

    fileprivate func moveUP(at index: Int, rowID: String) {
        tableDataModel.rowOrder.swapAt(index, index-1)
        self.tableDataModel.cellModels.swapAt(index, index-1)
        tableDataModel.filterRowsIfNeeded()
        tableDataModel.emptySelection()
    }

    fileprivate func moveDown(at index: Int, rowID: String) {
        tableDataModel.rowOrder.swapAt(index, index+1)
        self.tableDataModel.cellModels.swapAt(index, index+1)
        tableDataModel.filterRowsIfNeeded()
        tableDataModel.emptySelection()
    }

    func addRow(with rowID: String? = nil, and cellValues: [String: ValueUnion]? = nil, metadata: Metadata? = nil, shouldSendEvent: Bool = true) {
        let id = rowID ?? generateObjectId()
        let cellValues = cellValues ?? getCellValues()
        
        if let result = tableDataModel.documentEditor?.insertRowWithFilter(
            id: id, cellValues: cellValues, metadata: metadata,
            fieldIdentifier: tableDataModel.fieldIdentifier,
            shouldSendEvent: shouldSendEvent
        ) {
            tableDataModel.valueToValueElements = result.0
            seedRowDecorators(for: result.1)
            updateRow(valueElement: result.1, at: tableDataModel.rowOrder.count)
        } else {
            Log("Row data is nil", type: .error)
            return
        }
    }
    
    func addRowAtIndex(with rowID: String? = nil, and cellValues: [String: ValueUnion]? = nil, metadata: Metadata? = nil, shouldSendEvent: Bool = true, index: Int) {
        let id = rowID ?? generateObjectId()
        let cellValues = cellValues ?? getCellValues()
        
        if let result = tableDataModel.documentEditor?.insertRow(at: index, id: id, cellValues: cellValues, metadata: metadata, fieldIdentifier: tableDataModel.fieldIdentifier, shouldSendEvent: shouldSendEvent) {
            tableDataModel.valueToValueElements = result.0
            seedRowDecorators(for: result.1)
            updateRow(valueElement: result.1, at: index)
        } else {
            Log("Row data is nil", type: .error)
            return
        }
    }
    
    func getCellValues() -> [String: ValueUnion] {
        var cellValues: [String: ValueUnion] = [:]
        
        for filterModel in tableDataModel.filterModels {
            let change = filterModel.filterText
            let columnId = filterModel.colID
            
            if change.isEmpty {
                // No filter Applied, Extract default value if present
                if let defaultValue = tableDataModel.tableColumns.first(where: { $0.id == columnId })?.value,
                   JoyfillDocContext.formulaSource(of: defaultValue.text) == nil {
                    cellValues[columnId] = defaultValue
                }
            } else {
                // Filter Applied based on column type
                switch filterModel.type {
                case .text:
                    cellValues[columnId] = ValueUnion.string(change)
                case .dropdown:
                    cellValues[columnId] = ValueUnion.string(change)
                case .number:
                    if let doubleChange = Double(change) {
                        cellValues[columnId] = ValueUnion.double(doubleChange)
                    } else {
                        cellValues[columnId] = ValueUnion.null
                    }
                case .multiSelect:
                    cellValues[columnId] = ValueUnion.array([change])
                case .barcode:
                    cellValues[columnId] = ValueUnion.string(change)
                case .signature:
                    cellValues[columnId] = ValueUnion.string(change)
                case .date:
                    if let doubleChange = Double(change) {
                        cellValues[columnId] = ValueUnion.double(doubleChange)
                    } else {
                        cellValues[columnId] = ValueUnion.null
                    }
                default:
                    break
                }
            }
        }
        return cellValues
    }

    func cellDidChange(rowId: String, colIndex: Int, cellDataModel: CellDataModel, isNestedCell: Bool, callOnChange: Bool = true, metadata: Metadata? = nil, isBulkEdit: Bool = false) -> [ValueElement] {
        if isNestedCell {
            tableDataModel.updateCellModelForNested(rowId: rowId, colIndex: colIndex, cellDataModel: cellDataModel, isBulkEdit: isBulkEdit)
        } else {
            tableDataModel.updateCellModel(rowIndex: tableDataModel.rowOrder.firstIndex(of: rowId) ?? 0, rowId: rowId, colIndex: colIndex, cellDataModel: cellDataModel, isBulkEdit: isBulkEdit)
        }
        
        let elements = tableDataModel.documentEditor?.cellDidChange(rowId: rowId, cellDataModel: cellDataModel, fieldIdentifier: tableDataModel.fieldIdentifier, callOnChange: callOnChange, metadata: metadata) ?? []
        refreshDependentCellLogic(rowId: rowId, editedColumnID: cellDataModel.id, in: elements)
        refreshFormulas(rowId: rowId, editedColumnID: cellDataModel.id, in: elements)
        return elements
    }

    fileprivate func makeChangeDict(_ newChanges: inout [String : [String : ValueUnion]], _ columnIDChanges: [String : ValueUnion], _ tableColumns: [FieldTableColumn], rowIndexMap: [String: Int], tableDataModel: TableDataModel) {
        for rowId in tableDataModel.selectedRows {
            guard let rowIndex = rowIndexMap[rowId] else { continue }
            let rowDataModel = tableDataModel.cellModels[rowIndex]
            var perRowChanges: [String: ValueUnion] = newChanges[rowId] ?? [:]
            for (key,value) in columnIDChanges {
                if let column = tableColumns.first(where: { $0.id == key }) {
                    if column.type == .date && tableDataModel.selectedRows.count > 1 {
                        let sourceTimeZone = TimeZone.current
                        let targetTimeZone = TimeZone(identifier: rowDataModel.cells.first?.timezoneId ?? TimeZone.current.identifier) ?? .current
                        if let epochMillis = value.number {
                            let format = DateFormatType(rawValue: column.format ?? "")
                            let converted = Utility.convertEpochBetweenTimezones(epochMillis: epochMillis,
                                                                         from: sourceTimeZone,
                                                                         to: targetTimeZone,
                                                                         format: format)
                            perRowChanges[key] = ValueUnion.double(converted)
                        }
                    } else {
                        perRowChanges[key] = value
                    }
                }
            }
            if !perRowChanges.isEmpty {
                newChanges[rowId] = perRowChanges
            }
        }
    }
    
    @MainActor
    func bulkEdit(changes: [String: ValueUnion]) async {
        if changes.count == 0 { return }
        isBulkLoading = true
        let tableDataModel = self.tableDataModel

        // Perform heavy processing on background thread
        let (newValueToValueElements, updatedCellModels): ([ValueElement]?, [RowDataModel]) = await withCheckedContinuation { cont in
            dispatchQueue.async { [weak self] in
                guard let self else {
                    cont.resume(returning: (nil, []))
                    return
                }
                
                let rowIndexMap = Dictionary(uniqueKeysWithValues:
                    tableDataModel.cellModels.enumerated().map { ($1.rowID, $0) }
                )
                
                var newChanges: [String: [String: ValueUnion]] = [:]
                self.makeChangeDict(&newChanges, changes, tableDataModel.tableColumns, rowIndexMap: rowIndexMap, tableDataModel: tableDataModel)

                let result = tableDataModel.documentEditor?.bulkEdit(changes: newChanges, selectedRows: tableDataModel.selectedRows, fieldIdentifier: tableDataModel.fieldIdentifier, fieldData: tableDataModel.valueToValueElements ?? [])
                
                var updatedModels = tableDataModel.cellModels
                for rowId in tableDataModel.selectedRows {
                    guard let rowIndex = rowIndexMap[rowId] else { continue }
                    guard rowIndex < updatedModels.count else { continue }
                    
                    tableDataModel.tableColumns.enumerated().forEach { colIndex, column in
                        guard colIndex < updatedModels[rowIndex].cells.count else { return }
                        var cellDataModel = updatedModels[rowIndex].cells[colIndex].data
                        guard let change = newChanges[rowId]?[column.id ?? ""] else { return }
                        
                        switch cellDataModel.type {
                        case .dropdown:
                            cellDataModel.selectedOptionText = cellDataModel.options?.filter { $0.id == change.text }.first?.value ?? ""
                            cellDataModel.defaultDropdownSelectedId = change.text
                        case .text:
                            cellDataModel.title = change.text ?? ""
                        case .date:
                            cellDataModel.date = change.number
                        case .number:
                            cellDataModel.number = change.number
                        case .multiSelect:
                            cellDataModel.multiSelectValues = change.stringArray
                        case .barcode:
                            cellDataModel.title = change.text ?? ""
                        case .image:
                            cellDataModel.valueElements = change.valueElements ?? []
                        case .signature:
                            cellDataModel.title = change.text ?? ""
                        default:
                            break
                        }
                        
                        // Update the cell in the copied array
                        var cellModel = updatedModels[rowIndex].cells[colIndex]
                        cellModel.data = cellDataModel
                        cellModel.id = UUID()
                        updatedModels[rowIndex].cells[colIndex] = cellModel
                    }
                }
                
                cont.resume(returning: (result, updatedModels))
            }
        }
        
        if let newValueToValueElements = newValueToValueElements {
            self.tableDataModel.valueToValueElements = newValueToValueElements
        }
        self.tableDataModel.cellModels = updatedCellModels
        self.tableDataModel.filterRowsIfNeeded()
        let editedColumnIDs = changes.keys
        // `tableDataModel` here is the snapshot taken before the edit; evaluate against
        // the rows just written back.
        let rowsByID = Dictionary(
            (self.tableDataModel.valueToValueElements ?? []).compactMap { row in row.id.map { ($0, row) } },
            uniquingKeysWith: { first, _ in first })
        for rowId in self.tableDataModel.selectedRows {
            guard let row = rowsByID[rowId] else { continue }
            for columnID in editedColumnIDs {
                refreshDependentCellLogic(row: row, editedColumnID: columnID)
                refreshFormulas(row: row, editedColumnID: columnID)
            }
        }
        isBulkLoading = false
    }
    
    func sendEventsIfNeeded() {
        if tableDataModel.mode == .fill {
            tableDataModel.documentEditor?.onChange(fieldIdentifier: tableDataModel.fieldIdentifier)
        }
        tableDataModel.documentEditor?.setOpenNavigationFieldID(nil)
    }

    private func makeCellFieldEvent(rowID: String, columnID: String) -> FieldIdentifier? {
        guard !rowID.isEmpty, !columnID.isEmpty else { return nil }
        var fieldEvent = tableDataModel.fieldIdentifier
        fieldEvent.rowIds = [rowID]
        fieldEvent.columnId = columnID
        return fieldEvent
    }

    func emitCellFocusBlur(action: FocusBlurAction, rowID: String, columnID: String) {
        guard var event = makeCellFieldEvent(rowID: rowID, columnID: columnID) else { return }
        guard tableDataModel.mode == .fill else { return }

        event.type = action.rawValue
        event.target = action.rawValue

        switch action {
        case .focus:
            tableDataModel.documentEditor?.onFocus(event: event)
        case .blur:
            tableDataModel.documentEditor?.onBlur(event: event)
        }
    }
    
    func getParenthPath(rowId: String) -> (String, String) {
        return ("", "")
    }
}

// MARK: - Required logic
extension TableViewModel {
    func isCellRequired(columnID: String, rowID: String) -> Bool {
        guard let documentEditor = tableDataModel.documentEditor else {
            return tableDataModel.requiredColumnIDs.contains(columnID)
        }
        return documentEditor.isCellRequired(
            columnID: columnID,
            fieldID: tableDataModel.fieldIdentifier.fieldID,
            rowID: rowID
        )
    }

    func getProgress(rowId: String) -> (Int, Int) {
        guard let rowCells = tableDataModel.cellModels
            .first(where: { $0.rowID == rowId })?.cells else {
            return (0,0)
        }

        let filledCount = rowCells.filter { cellModel in
            requiredColumnIds.contains(cellModel.data.id) && cellModel.isFilled
        }.count

        return (filledCount, requiredColumnIds.count)
    }
}

// MARK: - Cell visibility
extension TableViewModel {
    func shouldShowCell(columnID: String, rowID: String) -> Bool {
        guard let documentEditor = tableDataModel.documentEditor else { return true }
        return documentEditor.shouldShowCell(
            columnID: columnID,
            fieldID: tableDataModel.fieldIdentifier.fieldID,
            rowID: rowID
        )
    }

    func rowElement(forRowID rowID: String) -> ValueElement? {
        tableDataModel.valueToValueElements?.first(where: { $0.id == rowID })
    }

    func refreshDependentCellLogic(rowId: String, editedColumnID: String, in elements: [ValueElement]? = nil) {
        guard let documentEditor = tableDataModel.documentEditor else { return }
        let fieldID = tableDataModel.fieldIdentifier.fieldID
        guard documentEditor.hasCellLogicDependents(fieldID: fieldID, editedColumnID: editedColumnID) else { return }
        guard let row = (elements ?? tableDataModel.valueToValueElements)?.first(where: { $0.id == rowId }) else { return }

        documentEditor.refreshDependentCellLogic(fieldID: fieldID, editedColumnID: editedColumnID, row: row)
    }

    func refreshDependentCellLogic(row: ValueElement, editedColumnID: String) {
        guard let documentEditor = tableDataModel.documentEditor else { return }
        let fieldID = tableDataModel.fieldIdentifier.fieldID
        guard documentEditor.hasCellLogicDependents(fieldID: fieldID, editedColumnID: editedColumnID) else { return }
        documentEditor.refreshDependentCellLogic(fieldID: fieldID, editedColumnID: editedColumnID, row: row)
    }
}

// MARK: - DocumentEditorDelegate methods
extension TableViewModel: DocumentEditorDelegate {
    
    func insertRow(for change: Change) {
        // Bulk create (v: 2) groups every created row under `change.rows`.
        if let rows = change.change?["rows"] as? [[String: Any]] {
            for row in rows {
                insertSingleRow(from: row)
            }
            return
        }
        // Single-row create (v: 1) carries the row directly under `change.row`.
        insertSingleRow(from: change.change ?? [:])
    }

    private func insertSingleRow(from rowChange: [String: Any]) {
        let newRowDict = rowChange["row"] as? [String : Any] ?? [:]
        let newRow = ValueElement(dictionary: newRowDict)
        let cellValues = newRow.cells ?? [:]
        let metadata = newRow.metadata
        guard let newRowID = newRow.id else { return }
        if let targetRowIndex = rowChange["targetRowIndex"] as? Int {
            addRowAtIndex(with: newRowID, and: cellValues, metadata: metadata, shouldSendEvent: false,  index: targetRowIndex)
        } else {
            addRow(with: newRowID, and: newRow.cells, metadata: metadata, shouldSendEvent: false)
        }
    }

    func deleteRow(for change: Change) {
        guard let rowID = change.change?["rowId"] as? String
        else {
            Log("RowID not found or no cached ValueElement", type: .error)
            return
        }
        deleteSelectedRow([rowID], shouldSendEvent: false)
    }
    
    func moveRow(for change: Change) {
        guard let rowID = change.change?["rowId"] as? String
        else {
            Log("RowID not found or no cached ValueElement", type: .error)
            return
        }
        
        guard let targetRowIndex = change.change?["targetRowIndex"] as? Int else { return }
        
        var nonDeletedElements = tableDataModel.valueToValueElements?.filter { $0.deleted != true }
        let rowOrder = tableDataModel.rowOrder
        nonDeletedElements?.sort { (rowA, rowB) -> Bool in
            guard let idA = rowA.id,
                  let idB = rowB.id,
                  let indexA = rowOrder.firstIndex(of: idA),
                  let indexB = rowOrder.firstIndex(of: idB) else {
                return false
            }
            return indexA < indexB
        }
        
        guard var rowIndex = nonDeletedElements?.firstIndex(where: { element in
            element.id == rowID
        }) else { return }
        
        if targetRowIndex > rowIndex {
            while targetRowIndex > rowIndex {
                rowIndex += 1
                moveDown(rowIDs: [rowID], shouldSendEvent: false)
            }
        } else if targetRowIndex < rowIndex {
            while targetRowIndex < rowIndex {
                rowIndex -= 1
                moveUP(rowIDs: [rowID], shouldSendEvent: false)
            }
        }
    }
    
    private func mergedRow(from change: Change, existingRow: ValueElement) -> ValueElement {
        var updatedRow = existingRow
        guard let rowDict = change.change?["row"] as? [String: Any] else {
            return updatedRow
        }
        if let cellsDict = rowDict["cells"] as? [String: Any] {
            for (key, value) in cellsDict {
                if updatedRow.cells == nil { updatedRow.cells = [:] }
                updatedRow.cells?[key] = ValueUnion(value: value)
            }
        }
        if let metadataDict = rowDict["metadata"] as? [String: Any] {
            updatedRow.metadata = Metadata(dictionary: metadataDict)
        }
        return updatedRow
    }
    
    private func updateUIModels(for rowID: String, using row: ValueElement) {
        let columns = tableDataModel.tableColumns
        let cellDataModels = tableDataModel.buildAllCellsForRow(tableColumns: columns, row)
        for cell in cellDataModels {
            let colIndex = columns.firstIndex(where: { $0.id == cell.id }) ?? 0
            tableDataModel.updateCellModelForNested(
                rowId: rowID,
                colIndex: colIndex,
                cellDataModel: cell,
                isBulkEdit: true
            )
            self.tableDataModel.valueToValueElements = cellDidChange(
                rowId: rowID,
                colIndex: colIndex,
                cellDataModel: cell,
                isNestedCell: false,
                callOnChange: false,
                metadata: row.metadata,
                isBulkEdit: true
            )
        }
    }
    
    func decoratorsDidChange() {
        guard let field = tableDataModel.documentEditor?.field(fieldID: tableDataModel.fieldIdentifier.fieldID) else { return }

        // Column decorators — refresh first so the row/cell maps below read fresh common column decorators
        if let freshColumns = field.tableColumns {
            for (i, col) in tableDataModel.tableColumns.enumerated() {
                if let freshCol = freshColumns.first(where: { $0.id == col.id }) {
                    tableDataModel.tableColumns[i].decorators = freshCol.decorators
                }
            }
        }

        // Row + cell decorator maps
        if field.fieldType == .table {
            tableDataModel.decorate = field.decorate ?? false
            tableDataModel.valueToValueElements = field.valueToValueElements
            refreshRowDecoratorMap()
        }
    }

    func applyRowEditChanges(change: Change) {
        guard let rowID = change.change?["rowId"] as? String else {
            Log("RowID not found or no cached ValueElement", type: .error)
            return
        }
        guard let existingRowIndex = tableDataModel.valueToValueElements?.firstIndex(where: {$0.id == rowID }) else {
            Log("RowID not found or no cached ValueElement", type: .error)
            return
        }
        // Merge payload into model
        guard let existingRow: ValueElement = tableDataModel.valueToValueElements?[existingRowIndex] else {
            Log("RowID not found or no cached ValueElement", type: .error)
            return
        }
        let merged = mergedRow(from: change, existingRow: existingRow)
        tableDataModel.valueToValueElements?[existingRowIndex] = merged
        // Update UI based on merged model
        updateUIModels(for: rowID, using: merged)
        uuid = UUID()
    }
    func cellVisibilityDidChange(columnIDs: Set<String>) {
        guard !columnIDs.isEmpty else { return }
        uuid = UUID()
    }
}

// MARK: - Formulas

extension TableViewModel {

    /// The evaluated result for one cell, or `nil` when it holds no formula.
    func formulaValue(columnID: String, rowID: String) -> CellFormulaValue? {
        tableDataModel.documentEditor?.cellFormulaValue(columnID: columnID,
                                                        fieldID: tableDataModel.fieldIdentifier.fieldID,
                                                        rowID: rowID)
    }

    /// Recomputes the formula cells of a row after one of its cells changed.
    func refreshFormulas(rowId: String, editedColumnID: String, in elements: [ValueElement]? = nil) {
        guard let row = (elements ?? tableDataModel.valueToValueElements)?.first(where: { $0.id == rowId })
        else { return }
        refreshFormulas(row: row, editedColumnID: editedColumnID)
    }

    func refreshFormulas(row: ValueElement, editedColumnID: String) {
        guard let documentEditor = tableDataModel.documentEditor else { return }
        documentEditor.refreshDependentCellFormulas(fieldID: tableDataModel.fieldIdentifier.fieldID,
                                                    editedColumnID: editedColumnID,
                                                    row: row)
    }
}
