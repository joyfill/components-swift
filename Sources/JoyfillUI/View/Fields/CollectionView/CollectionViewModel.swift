//
//  File.swift
//  Joyfill
//
//  Created by Vivek on 14/02/25.
//

import Foundation
import SwiftUI
import JoyfillModel

class CollectionViewModel: ObservableObject, TableDataViewModelProtocol {
    @Published var tableDataModel: TableDataModel
    
    @Published var shouldShowAddRowButton: Bool = false
    @Published var nestedTableCount: Int = 0
    @Published var collectionWidth: CGFloat = 0.0
    var rowToValueElementMap: [String: ValueElement] = [:]
    @Published var columnsMap: [String: FieldTableColumn] = [:]
    var parentToChildRowMap: [RowSchemaID : [String]] = [:] // RowSchemaID(rowID, SchemaID) To Child row ids
//    var rowIDToRowDataModelMap: [String: RowDataModel] = [:] // Row to rowDataModel Map
    @Published var isLoading: Bool = false
    @Published var isBulkLoading: Bool = false
    @Published var isSearching: Bool = false
    private var requiredColumnIds: [String] = []
    var rootSchemaKey: String = ""
    let dispatchQueue = DispatchQueue(label: "Collection", qos: .userInitiated)
    @Published var uuid = UUID()
    
    func showRowSelector(for tableDataModel: TableDataModel) -> Bool {
        return tableDataModel.mode == .fill
    }

    /// Selection is constrained to one parent and one schema, so the first selected row
    /// identifies the schema the whole selection belongs to.
    var selectionSchemaKey: String {
        guard let firstSelectedRowID = tableDataModel.selectedRows.first,
              let row = tableDataModel.getRowByID(rowID: firstSelectedRowID) else {
            return rootSchemaKey
        }
        let schemaKey = row.rowType.parentSchemaKey
        return schemaKey.isEmpty ? rootSchemaKey : schemaKey
    }

    func showRowDecorators(forSchemaKey schemaKey: String) -> Bool {
        return tableDataModel.hasAnyRowDecorators(schemaKey: schemaKey)
    }

    func getCollectionRowDecorators(forRowID rowID: String, schemaKey: String) -> [DecoratorLocal] {
        let rowSpecific = rowToValueElementMap[rowID]?
            .decorators?.all
            .filter({ $0.isDisplayable })
            .map(DecoratorLocal.init(from:)) ?? []
        if !rowSpecific.isEmpty { return rowSpecific }
        return tableDataModel.rowDecorators(forSchemaKey: schemaKey)
    }


    /// Live read — the cell views call this on every render, so there is no copy to keep in sync.
    /// An absent document editor shows the cell, matching `DocumentEditor.shouldShow(fieldID:)`.
    func shouldShowCell(columnID: String, rowID: String) -> Bool {
        guard let documentEditor = tableDataModel.documentEditor else { return true }
        return documentEditor.shouldShowCell(
            columnID: columnID,
            fieldID: tableDataModel.fieldIdentifier.fieldID,
            rowID: rowID
        )
    }

    func getCollectionCellDecorators(rowIds: [String], columnId: String, schemaKey: String) -> [DecoratorLocal] {
        let columnDecorators = columnsMap["\(schemaKey)_\(columnId)"]?
            .decorators?
            .filter({ $0.isDisplayable })
            .map(DecoratorLocal.init(from:)) ?? []
        if rowIds.count == 1, let singleID = rowIds.first {
            let cellSpecific = rowToValueElementMap[singleID]?
                .decorators?.cells[columnId]?
                .filter({ $0.isDisplayable })
                .map(DecoratorLocal.init(from:)) ?? []
            if !cellSpecific.isEmpty { return cellSpecific }
        }
        return columnDecorators
    }

    init(tableDataModel: TableDataModel) {
        self.tableDataModel = tableDataModel
        self.tableDataModel.schema.forEach { key, value in
            if value.root == true {
                self.rootSchemaKey = key
            }
        }
        self.isLoading = true
        self.initializeAsync(tableDataModel: tableDataModel)
    }
    
    func initializeAsync(tableDataModel: TableDataModel) {
        dispatchQueue.async {
            let columnsMap = self.getTableColumns(tableDataModel: tableDataModel)
            let rowToValueElementMap = self.getBuildRowToValueElementMap(tableDataModel: tableDataModel)
            let cellModels = self.getCellModels(tableDataModel: tableDataModel)
            let collectionWidth = self.getCollectionWidth(tableDataModel: tableDataModel)
//            let lastSchema = self.getOrderedSchemaKeys().last
//            let allCellModels = self.getAllCellModels(lastSchema ?? "")
            self.getparentToChildRowMap(tableDataModel: tableDataModel)

            DispatchQueue.main.async {
                self.columnsMap = columnsMap
                self.rowToValueElementMap = rowToValueElementMap
                self.tableDataModel.filteredcellModels = cellModels
                self.collectionWidth = collectionWidth
                
                
                self.shouldShowAddRowButton = self.tableDataModel.mode == .fill
                self.nestedTableCount = self.tableDataModel.childrens.count
                
                self.requiredColumnIds = self.tableDataModel.tableColumns
                    .filter { $0.required == true }
                    .compactMap { $0.id }
//                for rowDataModel in allCellModels {
//                    self.rowIDToRowDataModelMap[rowDataModel.rowID] = rowDataModel
//                }
                
                self.tableDataModel.documentEditor?.registerDelegate(self, for: self.tableDataModel.fieldIdentifier.fieldID)
                
                self.isLoading = false
            }
        }
    }
    
    func getparentToChildRowMap(tableDataModel: TableDataModel) {
        var map: [RowSchemaID: [String]] = [:]
        let valueElements = tableDataModel.valueToValueElements ?? []
        for valueElement in valueElements {
            populateChildRowsMap(from: valueElement, into: &map)
        }
        parentToChildRowMap = map
    }

    private func populateChildRowsMap(from element: ValueElement, into map: inout [RowSchemaID: [String]]) {
        guard let parentID = element.id else { return }
        if let childrens = element.childrens {
            for (schemaID, childGroup) in childrens {
                let childIDs = childGroup.valueToValueElements?.compactMap { $0.id } ?? []
                let rowSchemaID = RowSchemaID(rowID: parentID, schemaID: schemaID)
                map[rowSchemaID] = childIDs
                for child in childGroup.valueToValueElements ?? [] {
                    populateChildRowsMap(from: child, into: &map)
                }
            }
        }
    }
    
    func getTableColumns(tableDataModel: TableDataModel) -> [String : FieldTableColumn] {
        var map: [String: FieldTableColumn] = [:]
        for (key, _) in tableDataModel.schema {
            let tableColumns = tableDataModel.filterTableColumns(key: key)
            for column in tableColumns {
                if let id = column.id {
                    map["\(key)_\(id)"] = column
                }
            }
        }
        return map
    }
    
    func getOrderedSchemaKeys() -> [String] {
        return tableDataModel.schemaChainMap[rootSchemaKey] ?? []
    }
    
    func selectUpperRow() {
        guard let currentRowID = tableDataModel.selectedRows.first,
              let currentIndex = tableDataModel.filteredcellModels.firstIndex(where: { $0.rowID == currentRowID }) else {
            return
        }
        
        let currentRow = tableDataModel.filteredcellModels[currentIndex]
        
        for i in stride(from: currentIndex - 1, through: 0, by: -1) {
            let priviousRow = tableDataModel.filteredcellModels[i]
            switch priviousRow.rowType {
            case .row(index: _):
                if priviousRow.rowType.level == currentRow.rowType.level {
                    tableDataModel.selectedRows = [priviousRow.rowID]
                    return
                }
            case .nestedRow(level: _, index: _, parentID: _, parentSchemaKey: _):
                if priviousRow.rowType.level == currentRow.rowType.level {
                    tableDataModel.selectedRows = [priviousRow.rowID]
                    return
                }
            default:
                break
            }
        }
    }

    func selectBelowRow() {
        guard let currentRowID = tableDataModel.selectedRows.first,
              let currentIndex = tableDataModel.filteredcellModels.firstIndex(where: { $0.rowID == currentRowID }) else {
            return
        }
        
        let currentRow = tableDataModel.filteredcellModels[currentIndex]
        
        for i in (currentIndex + 1)..<tableDataModel.filteredcellModels.count {
            let nextRow = tableDataModel.filteredcellModels[i]
            switch nextRow.rowType {
            case .row(index: _):
                if nextRow.rowType.level == currentRow.rowType.level {
                    tableDataModel.selectedRows = [nextRow.rowID]
                    return
                }
            case .nestedRow(level: _, index: _, parentID: _, parentSchemaKey: _):
                if nextRow.rowType.level == currentRow.rowType.level {
                    tableDataModel.selectedRows = [nextRow.rowID]
                    return
                }
            default:
                break
            }
        }
    }
    
    func insertBelowFromBulkEdit() {
        if let newRowID = insertBelow() {
            tableDataModel.selectedRows = [newRowID]
        }
    }
    
    func getThreeRowsForQuickView() -> [RowDataModel] {
        return Array(tableDataModel.filteredcellModels.filter { $0.rowType.isRow }.prefix(3))
    }
    
    /// Find parent chain and expand all parents to make the target row visible
    func expandToRow(rowId: String) -> Bool {
        // Step 1: Build parent chain from target row to root
        var parentChain: [(parentRowId: String, schemaId: String)] = []
        var currentRowId = rowId
        
        // Traverse up to find all parents
        while true {
            var foundParent = false
            
            for (rowSchemaID, childRowIds) in parentToChildRowMap {
                if childRowIds.contains(currentRowId) {
                    // Found parent
                    parentChain.insert((rowSchemaID.rowID, rowSchemaID.schemaID), at: 0)
                    currentRowId = rowSchemaID.rowID
                    foundParent = true
                    break
                }
            }
            
            if !foundParent {
                // Reached root or row not found
                break
            }
        }
        
        // Step 2: Expand each parent in the chain
        for (parentRowId, _) in parentChain {
            // Find parent in filteredcellModels
            if let parentRow = tableDataModel.filteredcellModels.first(where: { $0.rowID == parentRowId }) {
                if !parentRow.isExpanded {
                    // Expand this parent - this will add its children to filteredcellModels
                    expandTables(rowDataModel: parentRow, level: parentRow.rowType.level)
                }
            }
        }
        
        // Check if target row is now visible in filteredcellModels
        return tableDataModel.filteredcellModels.contains(where: { $0.rowID == rowId })
    }
    
    func getTableColumnsForSelectedRows() -> [FieldTableColumn] {
        return getHeaderForSelectedRows().columns
    }

    func getHeaderForSelectedRows() -> (columns: [FieldTableColumn], schemaKey: String) {
        guard let firstSelectedRow = tableDataModel.selectedRows.first else {
            Log("No row selected", type: .error)
            return ([], rootSchemaKey)
        }
        
        let indexOfFirstSelectedRow = tableDataModel.filteredcellModels.firstIndex(where: { $0.rowID == firstSelectedRow } ) ?? 0
        let header = getHeaderByIndex(indexOfFirstSelectedRow)
        if !header.columns.isEmpty {
            return header
        }
        return (tableDataModel.tableColumns, rootSchemaKey)
    }
    
    func isRootSchemaValid() -> Bool {
        if tableDataModel.fieldRequired {
            let rows = tableDataModel.valueToValueElements ?? []
            let nonDeletedRows = rows.filter { !($0.deleted ?? false) }
            if nonDeletedRows.isEmpty {
                return false
            }
            return true
        } else {
            return true
        }
    }
    
    func isOnlySchemaValid(schemaID: String, rows: [String]) -> Bool {
        guard let schema = tableDataModel.schema[schemaID],
              let required = schema.required,
              required else {
            return true
        }
        
        if rows.isEmpty {
            return false
        }
        return true
    }
        
    func sortRowsIfNeeded() {
        guard tableDataModel.sortModel.order != .none else { return }
        guard tableDataModel.sortModel.colID != "" else { return }
        guard tableDataModel.sortModel.schemaKey != "" else { return }
        
        let columns = tableDataModel.filterTableColumns(key: tableDataModel.sortModel.schemaKey)
        guard let colIndex = columns.firstIndex(where: { $0.id == tableDataModel.sortModel.colID }) else { return }

        tableDataModel.filteredcellModels = tableDataModel.filteredcellModels.sorted { row1, row2 in
            
            let sameParent = row1.rowType.parentID?.rowID == row2.rowType.parentID?.rowID
            let sameSchema = row1.rowType.parentSchemaKey == row2.rowType.parentSchemaKey
            if sameParent && sameSchema {
                guard row1.cells.indices.contains(colIndex), row2.cells.indices.contains(colIndex) else {
                    return false
                }
                let cell1 = row1.cells[colIndex].data
                let cell2 = row2.cells[colIndex].data
                // Only compare if types match
                guard cell1.type == cell2.type else {
                    return false
                }

                switch cell1.type {
                case .text:
                    // Only a text column can hold a formula, so this is the one branch
                    // that sorts on a computed value rather than what is stored.
                    let text1 = tableDataModel.searchableText(rowID: row1.rowID, column: cell1)
                    let text2 = tableDataModel.searchableText(rowID: row2.rowID, column: cell2)
                    switch tableDataModel.sortModel.order {
                    case .ascending:
                        return text1 < text2
                    case .descending:
                        return text1 > text2
                    case .none:
                        return true
                    }
                case .dropdown:
                    switch tableDataModel.sortModel.order {
                    case .ascending:
                        return (cell1.selectedOptionText ?? "") < (cell2.selectedOptionText ?? "")
                    case .descending:
                        return (cell1.selectedOptionText ?? "") > (cell2.selectedOptionText ?? "")
                    case .none:
                        return true
                    }
                case .number:
                    switch tableDataModel.sortModel.order {
                    case .ascending:
                        return (cell1.number ?? 0) < (cell2.number ?? 0)
                    case .descending:
                        return (cell1.number ?? 0) > (cell2.number ?? 0)
                    case .none:
                        return true
                    }
                case .barcode:
                    switch tableDataModel.sortModel.order {
                    case .ascending:
                        return cell1.title < cell2.title
                    case .descending:
                        return cell1.title > cell2.title
                    case .none:
                        return true
                    }
                case .date:
                    switch tableDataModel.sortModel.order {
                    case .ascending:
                        return (cell1.date ?? -.infinity) < (cell2.date ?? -.infinity)
                    case .descending:
                        return (cell1.date ?? -.infinity) > (cell2.date ?? -.infinity)
                    case .none:
                        return true
                    }
                default:
                    return false
                }
            } else {
                return false
            }
        }
    }
        
    private func isRequiredColumnsValid(schemaID: String, valueElements: [ValueElement]) -> Bool {
        let validColumns = tableDataModel.filterTableColumns(key: schemaID)

        for column in validColumns {
            guard let columnID = column.id else { continue }
            let allRowsHaveValue = valueElements.allSatisfy { valueElement in
                guard let rowID = valueElement.id else { return false }
                guard isCellRequired(columnID: columnID, rowID: rowID, schemaKey: schemaID) else {
                    return true
                }
                if let cell = valueElement.cells?[columnID] {
                    switch column.type {
                    case .text, .dropdown, .barcode, .signature, .block:
                        return !(cell.text?.isEmpty ?? true)
                    case .number:
                        return cell.number != nil
                    case .date:
                        return cell.number != nil
                    case .multiSelect:
                        return !(cell.stringArray?.isEmpty ?? true)
                    case .image:
                        return !(cell.valueElements?.isEmpty ?? true)
                    default:
                        return false
                    }
                }
                return false
            }

            if !allRowsHaveValue {
                return false
            }
        }

        return true
    }
    
    func buildRowToValueElementMap() {
        rowToValueElementMap.removeAll()
        rowToValueElementMap = getBuildRowToValueElementMap(tableDataModel: tableDataModel)
    }
    
    func rowElement(forRowID rowID: String) -> ValueElement? {
        rowToValueElementMap[rowID]
    }

    func rowHasChildren(rowID: String) -> Bool {
        guard let children = rowElement(forRowID: rowID)?.childrens else { return false }
        return children.values.contains { $0.valueToValueElements?.isEmpty == false }
    }

    func getBuildRowToValueElementMap(tableDataModel: TableDataModel) -> [String: ValueElement] {
        var rowToValueElementMap: [String: ValueElement] = [:]
        let valueElements = tableDataModel.valueToValueElements ?? []
        for element in valueElements {
            populateRowMap(from: element, rowToValueElementMap: &rowToValueElementMap)
        }
        return rowToValueElementMap
    }

    private func populateRowMap(from element: ValueElement, rowToValueElementMap: inout [String: ValueElement]) {
        if let id = element.id {
            rowToValueElementMap[id] = element
        }
        if let childrens = element.childrens {
            for childGroup in childrens.values {
                for child in childGroup.valueToValueElements ?? [] {
                    populateRowMap(from: child, rowToValueElementMap: &rowToValueElementMap)
                }
            }
        }
    }
    
    /// Find schema ID for a given row ID
    func getSchemaForRow(rowId: String) -> String? {
        // Check if it's a root row
        let rootRows = tableDataModel.valueToValueElements ?? []
        if rootRows.contains(where: { $0.id == rowId }) {
            return rootSchemaKey
        }
        
        // Search in parentToChildRowMap for nested rows
        for (rowSchemaID, childRowIds) in parentToChildRowMap {
            if childRowIds.contains(rowId) {
                return rowSchemaID.schemaID
            }
        }
        
        return nil
    }
    
    func isRowValid(for rowID: String, parentSchemaID: String) -> Bool {
        var childsvalidities: [Bool] = []
        let schema = tableDataModel.schema[parentSchemaID]
        //check the all required columns are filled
        if let valueElement = rowToValueElementMap[rowID] {
            if !isRequiredColumnsValid(schemaID: parentSchemaID, valueElements: [valueElement]) {
                return false
            }
        }
        
        // Check required columns have at least one value across non-deleted rows
        for id in schema?.children ?? [] {
            let schemaID = id
            //IF a child is hiiden its valid
            let shouldShow = shouldShowSchema(rowID: rowID, schemaID: schemaID)
            if !shouldShow {
                childsvalidities.append(true)
                continue
            }

            let rowSchemaID = RowSchemaID(rowID: rowID, schemaID: schemaID)
            let childRows = parentToChildRowMap[rowSchemaID] ?? []
            if isOnlySchemaValid(schemaID: schemaID, rows: childRows) {
                //IF schema is valid then we need to check its nested rows is valid or not
                for row in childRows {
                    if !isRowValid(for: row, parentSchemaID: schemaID) {
                        childsvalidities.append(false)
                    }
                }
            } else {
                //IF schema id not valid means parent row is invalid just return(It doesnt have any row)
                return false
            }
        }
        return childsvalidities.allSatisfy{ $0 }
    }
    
    func shouldShowSchema(rowID: String, schemaID: String) -> Bool {
        let rowSchemaID = RowSchemaID(rowID: rowID, schemaID: schemaID)
        if let shouldShow = tableDataModel.documentEditor?.shouldShowSchema(for: tableDataModel.fieldIdentifier.fieldID, rowSchemaID: rowSchemaID) {
            return shouldShow
        }
        return true
    }
    
    func rowWidth(_ tableColumns: [FieldTableColumn], _ level: Int, _ schemaKey: String, tableDataModel: TableDataModel) -> CGFloat {
        return Utility.getWidthForExpanderRow(columns: tableColumns, showSelector: showRowSelector(for: tableDataModel), showSingleClickEdit: tableDataModel.canShowSingleClickEditColumn(forSchemaKey: schemaKey), showRowDecorators: tableDataModel.hasAnyRowDecorators(schemaKey: schemaKey), rowDecoratorsCellWidth: decoratorsCellWidth(for: tableDataModel)) + Utility.getTotalTableScrollWidth(level: level)
    }
    
    func getCollectionWidth(tableDataModel: TableDataModel) -> CGFloat {
        return tableDataModel.filteredcellModels
            .map { $0.rowWidth }
            .max() ?? 0
    }
    
    func updateCollectionWidth() {
        collectionWidth = getCollectionWidth(tableDataModel: tableDataModel)
    }
    
    func addNestedCellModel(rowID: String, index: Int, valueElement: ValueElement, columns: [FieldTableColumn], level: Int, rowType: RowType, schemaKey: String) {
        tableDataModel.documentEditor?.addCellLogicForNewRow(fieldID: tableDataModel.fieldIdentifier.fieldID, schemaID: schemaKey, row: valueElement)
        tableDataModel.documentEditor?.addFormulaValuesForNewRow(fieldID: tableDataModel.fieldIdentifier.fieldID, schemaID: schemaKey, row: valueElement)
        var rowCellModels = [TableCellModel]()
        let gridEditMode = tableDataModel.editModeForGrid(forSchemaKey: schemaKey)
        let rowDataModels = tableDataModel.buildAllCellsForNestedRow(tableColumns: columns, valueElement, schemaKey: schemaKey)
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
                    let columnIndex = columns.firstIndex(where: { column in
                        column.id == cellDataModel.id
                    })
                    self?.cellDidChange(rowId: rowID, colIndex: columnIndex ?? 0, cellDataModel: cellDataModel, isNestedCell: true)
                }
                rowCellModels.append(cellModel)
            }
        if self.tableDataModel.filteredcellModels.count > (index - 1) {
            let rowDataModel = RowDataModel(rowID: rowID,
                                            cells: rowCellModels,
                                            rowType: rowType,
                                            rowWidth: rowWidth(columns, level, schemaKey, tableDataModel: tableDataModel))

            self.tableDataModel.filteredcellModels.insert(rowDataModel, at: index)

        } else {
            self.tableDataModel.filteredcellModels.append(RowDataModel(rowID: rowID,
                                                               cells: rowCellModels,
                                                               rowType: rowType,
                                                               rowWidth: rowWidth(columns, level, schemaKey, tableDataModel: tableDataModel)))
        }
        tableDataModel.documentEditor?.updateSchemaVisibilityOnNewRow(collectionFieldID: tableDataModel.fieldIdentifier.fieldID, rowID: rowID, valueElement: rowToValueElementMap[rowID])
        updateCollectionWidth()
    }
    
    func isColumnFilled(columnId: String) -> Bool {
        for rowDataModel in tableDataModel.filteredcellModels {
            if let cellDataModel = rowDataModel.cells.first(where: { $0.data.id == columnId }) {
                if !cellDataModel.isFilled {
                    return false
                }
            }
        }
        return true
    }
    
    func setupCellModels() {
        tableDataModel.filteredcellModels = getCellModels(tableDataModel: tableDataModel)
    }
    
    func getCellModels(tableDataModel: TableDataModel) -> [RowDataModel] {
        var cellModels = [RowDataModel]()
        let rowDataMap = setupRows(tableDataModel: tableDataModel)
        let gridEditMode = tableDataModel.editModeForGrid(forSchemaKey: rootSchemaKey)
        tableDataModel.valueToValueElements?.forEach { valueElement in
            if valueElement.deleted ?? false { return }
            guard let rowID = valueElement.id else {
                Log("Could not find rowID for valueElement", type: .error)
                return
            }
            var rowCellModels = [TableCellModel]()
            tableDataModel.tableColumns.enumerated().forEach { colIndex, column in
                let columnModel = rowDataMap[rowID]?[colIndex]
                if let columnModel = columnModel {
                    let cellModel = TableCellModel(rowID: rowID,
                                                   timezoneId: valueElement.tz,
                                                   data: columnModel,
                                                   documentEditor: tableDataModel.documentEditor,
                                                   fieldIdentifier: tableDataModel.fieldIdentifier,
                                                   viewMode: .modalView,
                                                   editMode: gridEditMode,
                                                   didFocusBlur: { [weak self] action, cellDataModel in
                        self?.emitCellFocusBlur(action: action, rowID: rowID, columnID: cellDataModel.id)
                    }) { [weak self] cellDataModel in
                        self?.cellDidChange(rowId: rowID, colIndex: colIndex, cellDataModel: cellDataModel, isNestedCell: false)
                    }
                    rowCellModels.append(cellModel)
                }
            }
            cellModels.append(RowDataModel(rowID: rowID, cells: rowCellModels, rowType: .row(index: cellModels.count + 1), rowWidth: rowWidth(tableDataModel.tableColumns, 0, rootSchemaKey, tableDataModel: tableDataModel)))
        }
        return cellModels
    }
    
    fileprivate func getAllCellModels(_ targetSchema: String, tableDataModel: TableDataModel) -> [RowDataModel] {
        var result = [RowDataModel]()
        let rowDataMap = self.setupRows(tableDataModel: tableDataModel)
        let rootRows = tableDataModel.valueToValueElements?.filter { !($0.deleted ?? false) } ?? []
        let gridEditMode = tableDataModel.editModeForGrid(forSchemaKey: rootSchemaKey)
        var displayIndex = 1
        for valueElement in rootRows {
            guard let rowID = valueElement.id else {
                Log("Could not find rowID for valueElement", type: .error)
                continue
            }
            var rowCellModels = [TableCellModel]()
            tableDataModel.tableColumns.enumerated().forEach { colIndex, column in
                let columnModel = rowDataMap[rowID]?[colIndex]
                if let columnModel = columnModel {
                    let cellModel = TableCellModel(rowID: rowID,
                                                   timezoneId: valueElement.tz,
                                                   data: columnModel,
                                                   documentEditor: tableDataModel.documentEditor,
                                                   fieldIdentifier: tableDataModel.fieldIdentifier,
                                                   viewMode: .modalView,
                                                   editMode: gridEditMode,
                                                   didFocusBlur: { [weak self] action, cellDataModel in
                        self?.emitCellFocusBlur(action: action, rowID: rowID, columnID: cellDataModel.id)
                    }) { [weak self] cellDataModel in
                        self?.cellDidChange(rowId: rowID, colIndex: colIndex, cellDataModel: cellDataModel, isNestedCell: false)
                    }
                    rowCellModels.append(cellModel)
                }
            }
            
            let rootRowModel = RowDataModel(rowID: rowID,
                                            cells: rowCellModels,
                                            rowType: .row(index: displayIndex),
                                            isExpanded: targetSchema != rootSchemaKey ? true : false,
                                            rowWidth: self.rowWidth(tableDataModel.tableColumns, 0, rootSchemaKey, tableDataModel: tableDataModel))
            if self.shouldShowRowAccToFilters(schemaKey: rootSchemaKey, row: rootRowModel, tableDataModel: tableDataModel) {
                result.append(rootRowModel)
                displayIndex += 1
                // Add all nested rows for this root row
                if targetSchema != rootSchemaKey {
                    self.addAllSchemasRecursively(to: &result,
                                                  parentRowID: rowID,
                                                  level: 0,
                                                  parentSchemaKey: rootSchemaKey,
                                                  parentID: ("", rowID),
                                                  targetSchema: targetSchema,
                                                  tableDataModel: tableDataModel)
                }
            }
        }
        return result
    }
    
    @MainActor
    func setupAllCellModels(targetSchema: String) async {
        isSearching = true
        tableDataModel.emptySelection()
        tableDataModel.filteredcellModels = []
        
        let cellModels: [RowDataModel] = await withCheckedContinuation { cont in
            dispatchQueue.async { [tableDataModel] in
                
                let result = self.getAllCellModels(targetSchema, tableDataModel: tableDataModel)
                
                cont.resume(returning: result)
            }
        }
        
        tableDataModel.filteredcellModels = cellModels
        updateCollectionWidth()
        isSearching = false
    }
    
    fileprivate func addAllNestedRowsRecursively(_ childValueElements: [ValueElement], _ filteredTableColumns: [FieldTableColumn], _ childSchemaKey: String, _ level: Int, _ parentID: (columnID: String, rowID: String), _ targetSchema: String, _ cellModels: inout [RowDataModel], tableDataModel: TableDataModel) {
        // Add all nested rows for this schema
        let nonDeletedChildRows = childValueElements.filter { !($0.deleted ?? false) }
        let gridEditMode = tableDataModel.editModeForGrid(forSchemaKey: childSchemaKey)
        var displayIndex = 1
        for childRow in nonDeletedChildRows {
            guard let childRowID = childRow.id else { continue }
            guard let childValueElement = rowToValueElementMap[childRowID] else { continue }
            
            // Build cells for this nested row
            let cellDataModels = tableDataModel.buildAllCellsForNestedRow(tableColumns: filteredTableColumns,
                                                                          childValueElement,
                                                                          schemaKey: childSchemaKey)
            var nestedCells: [TableCellModel] = []
            for cellDataModel in cellDataModels {
                let cellModel = TableCellModel(rowID: childRowID,
                                               timezoneId: childRow.tz,
                                               data: cellDataModel,
                                               documentEditor: tableDataModel.documentEditor,
                                               fieldIdentifier: tableDataModel.fieldIdentifier,
                                               viewMode: .modalView,
                                               editMode: gridEditMode,
                                               didFocusBlur: { [weak self] action, cellDataModel in
                    self?.emitCellFocusBlur(action: action, rowID: childRowID, columnID: cellDataModel.id)
                }) { [weak self] cellDataModel in
                    let columnIndex = filteredTableColumns.firstIndex(where: { column in
                        column.id == cellDataModel.id
                    })
                    self?.cellDidChange(rowId: childRowID, colIndex: columnIndex ?? 0, cellDataModel: cellDataModel, isNestedCell: true)
                }
                nestedCells.append(cellModel)
            }
            
            // Create the nested row
            let nestedRowModel = RowDataModel(rowID: childRowID,
                                              cells: nestedCells,
                                              rowType: .nestedRow(level: level + 1,
                                                                  index: displayIndex,
                                                                  parentID: parentID,
                                                                  parentSchemaKey: childSchemaKey),
                                              isExpanded: targetSchema != childSchemaKey ? true : false,
                                              rowWidth: rowWidth(filteredTableColumns, level + 1, childSchemaKey, tableDataModel: tableDataModel))
            if shouldShowRowAccToFilters(schemaKey: childSchemaKey, row: nestedRowModel, tableDataModel: tableDataModel) {
                cellModels.append(nestedRowModel)
                displayIndex += 1
                // Recursively add nested rows for this child (if it has children)
                if targetSchema != childSchemaKey {
                    addAllSchemasRecursively(to: &cellModels,
                                             parentRowID: childRowID,
                                             level: level + 1,
                                             parentSchemaKey: childSchemaKey,
                                             parentID: ("", childRowID),
                                             targetSchema: targetSchema, tableDataModel: tableDataModel)
                }
            }
        }
    }
    
    /// Recursively adds all nested rows maintaining the proper hierarchical order
    private func addAllSchemasRecursively(to cellModels: inout [RowDataModel],
                                           parentRowID: String,
                                           level: Int,
                                           parentSchemaKey: String,
                                           parentID: (columnID: String, rowID: String),
                                           targetSchema: String,
                                           tableDataModel: TableDataModel) {

        // Get the schema for the parent to find its children
        guard let schema = tableDataModel.schema[parentSchemaKey],
              let childrenKeys = schema.children, !childrenKeys.isEmpty else {
            return
        }
        
        // Get the children data for the parent row
        let parentChildren = rowToValueElementMap[parentRowID]?.childrens ?? [:]
        
        // Process each child schema
        for childSchemaKey in childrenKeys {
            let rowSchemaID = RowSchemaID(rowID: parentRowID, schemaID: childSchemaKey)
            if let shouldShow = tableDataModel.documentEditor?.shouldShowSchema(for: tableDataModel.fieldIdentifier.fieldID, rowSchemaID: rowSchemaID), shouldShow {
                if tableDataModel.shouldShowSchemaAccToFilters(schemaID: childSchemaKey) {
                    guard let childSchema = tableDataModel.schema[childSchemaKey] else {
                        continue
                    }
                    
                    // Add table expander for this schema
                    let expanderRowID = UUID().uuidString
                    let filteredTableColumns = tableDataModel.filterTableColumns(key: childSchemaKey)
                    let expanderRow = RowDataModel(rowID: expanderRowID,
                                                   cells: [],
                                                   rowType: .tableExpander(schemaValue: (childSchemaKey, childSchema),
                                                                           level: level,
                                                                           parentID: parentID,
                                                                           rowWidth: Utility.getWidthForExpanderRow(columns: filteredTableColumns, showSelector: showRowSelector(for: tableDataModel), showSingleClickEdit: tableDataModel.canShowSingleClickEditColumn(forSchemaKey: childSchemaKey), showRowDecorators: tableDataModel.hasAnyRowDecorators(schemaKey: childSchemaKey), rowDecoratorsCellWidth: decoratorsCellWidth(for: tableDataModel))),
                                                   isExpanded: true, // Mark as expanded since we're showing content
                                                   rowWidth: rowWidth(filteredTableColumns, level, childSchemaKey, tableDataModel: tableDataModel))
                    cellModels.append(expanderRow)
                    
                    // Add header row for the nested table
                    let headerRowID = UUID().uuidString
                    let headerRow = RowDataModel(rowID: headerRowID,
                                                 cells: [],
                                                 rowType: .header(level: level + 1, tableColumns: filteredTableColumns, schemaKey: childSchemaKey),
                                                 rowWidth: rowWidth(filteredTableColumns, level + 1, childSchemaKey, tableDataModel: tableDataModel))
                    cellModels.append(headerRow)
                    
                    guard let childValueElements = parentChildren[childSchemaKey]?.valueToValueElements else {
                        continue
                    }

                    addAllNestedRowsRecursively(childValueElements, filteredTableColumns, childSchemaKey, level, parentID, targetSchema, &cellModels, tableDataModel: tableDataModel)
                }
            }
        }
    }

    private func setupRows(tableDataModel: TableDataModel) -> [String: [CellDataModel]] {
        guard let valueElements = tableDataModel.valueToValueElements, !valueElements.isEmpty else {
            return [:]
        }

        let nonDeletedRows = valueElements.filter { !($0.deleted ?? false) }
        let tableColumns = tableDataModel.tableColumns
        var rowToCellMap = [String: [CellDataModel]]()
        for row in nonDeletedRows {
            guard let rowID = row.id else {
                Log("rowID is nil", type: .error)
                continue
            }
            let cellRowModel = tableDataModel.buildAllCellsForNestedRow(tableColumns: tableColumns, row, schemaKey: rootSchemaKey)
            rowToCellMap[rowID] = cellRowModel
        }
        return rowToCellMap
    }

    private func setupRowsChildrens(tableDataModel: TableDataModel) -> [String: [String : Children]] {
        guard let valueElements = tableDataModel.valueToValueElements, !valueElements.isEmpty else {
            return [:]
        }

        let nonDeletedRows = valueElements.filter { !($0.deleted ?? false) }
        var rowToChildrenMap = [String: [String : Children]]()
        for row in nonDeletedRows {
            guard let rowID = row.id else {
                Log("rowID is nil", type: .error)
                continue
            }
            rowToChildrenMap[rowID] = row.childrens
        }
        return rowToChildrenMap
    }

    var rowTitle: String {
        "\(tableDataModel.selectedRows.count) " + (tableDataModel.selectedRows.count > 1 ? "rows": "row")
    }
        
    fileprivate func collapseATable(_ index: Int, _ rowDataModel: RowDataModel) {
        // Close all the nested rows for a particular row
        let indicesToRemoveArray: [Int] = tableDataModel.childrensForASpecificRow(index, rowDataModel)
        
        var rowIDsToRemove: Set<String> = []
        for i in indicesToRemoveArray {
            rowIDsToRemove.insert(tableDataModel.filteredcellModels[i].rowID)
        }

        for i in indicesToRemoveArray.reversed() {
//            tableDataModel.filteredcellModels.remove(at: i)
            tableDataModel.filteredcellModels.remove(at: i)
        }
        //Remove selections for the rows that are removed(Closed) from the table.
        tableDataModel.selectedRows.removeAll(where: { rowIDsToRemove.contains($0) })
    }
    
    func expendSpecificTable(rowDataModel: RowDataModel, parentID: (columnID: String, rowID: String), level: Int) {
        guard let index = tableDataModel.filteredcellModels.firstIndex(of: rowDataModel) else { return }
        if rowDataModel.isExpanded {
            collapseATable(index, rowDataModel)
        } else {
            var cellModels = [RowDataModel]()
            
            switch rowDataModel.rowType {
            case .tableExpander(schemaValue: let schemaValue, level: let level, parentID: let parentID, _):
                let filteredTableColumns = tableDataModel.filterTableColumns(key: schemaValue?.0 ?? "")
                let nestedRowWidth = rowWidth(filteredTableColumns, level + 1, schemaValue?.0 ?? "", tableDataModel: tableDataModel)
                cellModels.append(RowDataModel(rowID: UUID().uuidString,
                                               cells: [],
                                               rowType: .header(level: level + 1,
                                                                tableColumns: filteredTableColumns, schemaKey: schemaValue?.0 ?? ""),
                                               rowWidth: nestedRowWidth))
                let childrens = rowToValueElementMap[parentID?.rowID ?? ""]?.childrens ?? [:]
                let valueToValueElements = childrens[schemaValue?.0 ?? ""]?.valueToValueElements?.filter { valueElement in
                    !(valueElement.deleted ?? false)
                } ?? []
                let gridEditMode = tableDataModel.editModeForGrid(forSchemaKey: schemaValue?.0 ?? "")

                var displayIndex = 1
                for valueElement in valueToValueElements {
                    guard let row = rowToValueElementMap[valueElement.id ?? ""] else { continue }
                    let cellDataModels = tableDataModel.buildAllCellsForNestedRow(tableColumns: filteredTableColumns, row, schemaKey: schemaValue?.0 ?? "")
                    var subCells: [TableCellModel] = []
                    for cellDataModel in cellDataModels {
                        let cellModel = TableCellModel(rowID: row.id ?? "",
                                                       timezoneId: valueElement.tz,
                                                       data: cellDataModel,
                                                       documentEditor: tableDataModel.documentEditor,
                                                       fieldIdentifier: tableDataModel.fieldIdentifier,
                                                       viewMode: .modalView,
                                                       editMode: gridEditMode,
                                                       didFocusBlur: { [weak self] action, cellDataModel in
                            self?.emitCellFocusBlur(action: action, rowID: row.id ?? "", columnID: cellDataModel.id)
                        }) { [weak self] cellDataModel in
                            let columnIndex = filteredTableColumns.firstIndex(where: { column in
                                column.id == cellDataModel.id
                            })
                            self?.cellDidChange(rowId: row.id ?? "", colIndex: columnIndex ?? 0, cellDataModel: cellDataModel, isNestedCell: true)
                        }
                        subCells.append(cellModel)
                    }
                    let newRowDataModel = RowDataModel(rowID: row.id ?? "",
                                                       cells: subCells,
                                                       rowType: .nestedRow(level: level + 1,
                                                                           index: displayIndex,
                                                                           parentID: parentID,
                                                                           parentSchemaKey: schemaValue?.0 ?? ""),
                                                       rowWidth: nestedRowWidth
                    )
                    if shouldShowRowAccToFilters(schemaKey: schemaValue?.0 ?? "", row: newRowDataModel, tableDataModel: tableDataModel) {
                        cellModels.append(newRowDataModel)
                        displayIndex += 1
                   }
                }
            default:
                break
            }
            tableDataModel.filteredcellModels.insert(contentsOf: cellModels, at: index+1)
        }
        updateCollectionWidth()
    }
    
    fileprivate func collapseTables(_ index: Int, _ rowDataModel: RowDataModel, _ level: Int) {
        let indicesToRemove: [Int] = tableDataModel.childrensForRows(index, rowDataModel, level)
           
        var rowIDsToRemove: Set<String> = []
        for i in indicesToRemove {
            rowIDsToRemove.insert(tableDataModel.filteredcellModels[i].rowID)
        }
        
        for i in indicesToRemove.reversed() {
//            tableDataModel.filteredcellModels.remove(at: i)
            tableDataModel.filteredcellModels.remove(at: i)
        }
        //Remove selections for the rows that are removed from the table.
        tableDataModel.selectedRows.removeAll(where: { rowIDsToRemove.contains($0) })
    }
            
    func expandTables(rowDataModel: RowDataModel, level: Int) {
        guard let index = tableDataModel.filteredcellModels.firstIndex(of: rowDataModel) else { return }
        if rowDataModel.isExpanded {
            collapseTables(index, rowDataModel, level)
            tableDataModel.filteredcellModels[index].isExpanded.toggle()
        } else {
            var cellModels = [RowDataModel]()
            let parentSchemaKey = rowDataModel.rowType.isRow ? rootSchemaKey : rowDataModel.rowType.parentSchemaKey
            let ids = tableDataModel.schema[parentSchemaKey]?.children ?? []
            
            
            for id in ids {
                let rowSchemaID = RowSchemaID(rowID: rowDataModel.rowID, schemaID: id)
                if let shouldShowAccToLogic = tableDataModel.documentEditor?.shouldShowSchema(for: tableDataModel.fieldIdentifier.fieldID, rowSchemaID: rowSchemaID), shouldShowAccToLogic {
                    if tableDataModel.shouldShowSchemaAccToFilters(schemaID: id) {
                        
                        let newRowID = UUID().uuidString
                        if let schemaValue = tableDataModel.schema[id] {
                            let filteredTableColumns = tableDataModel.filterTableColumns(key: id)
                            var rowDataModel = RowDataModel(rowID: newRowID,
                                                            cells: rowDataModel.cells,
                                                            rowType: .tableExpander(schemaValue: (id, schemaValue),
                                                                                    level: level,
                                                                                    parentID: (columnID: "", rowID: rowDataModel.rowID),
                                                                                    rowWidth: Utility.getWidthForExpanderRow(columns: filteredTableColumns, showSelector: showRowSelector(for: tableDataModel), showSingleClickEdit: tableDataModel.canShowSingleClickEditColumn(forSchemaKey: id), showRowDecorators: tableDataModel.hasAnyRowDecorators(schemaKey: id), rowDecoratorsCellWidth: decoratorsCellWidth(for: tableDataModel))),
                                                            rowWidth: rowWidth(filteredTableColumns, level, id, tableDataModel: tableDataModel)
                            )
                            rowDataModel.isExpanded = false
                            cellModels.append(rowDataModel)
                            
                        }
                    }
                }
            }
            
            tableDataModel.filteredcellModels.insert(contentsOf: cellModels, at: index+1)
            for cellModel in cellModels {
                expendSpecificTable(rowDataModel: cellModel, parentID: (columnID: "", rowID: cellModel.rowID), level: level)
            }
            tableDataModel.filteredcellModels[index].isExpanded.toggle()
        }
//        sortRowsIfNeeded()
        updateCollectionWidth()
    }
    
    func deleteSelectedRow() {
        guard let firstSelectedRowID = tableDataModel.selectedRows.first else {
            Log("No row selected", type: .error)
            return
        }
        
        guard let firstSelectedRow = tableDataModel.filteredcellModels.first(where: { $0.rowID == firstSelectedRowID }) else {
            return
        }
        switch firstSelectedRow.rowType {
        case .row(index: _):
            deleteSelectedNestedRow(parentRowId: "", nestedKey: rootSchemaKey)
        case .nestedRow(level: _, index: _, parentID: let parentID, parentSchemaKey: let parentSchemaKey):
            deleteSelectedNestedRow(parentRowId: parentID?.rowID ?? "", nestedKey: parentSchemaKey)
        default:
            return
        }
        
        tableDataModel.emptySelection()
    }
    
    func deleteSelectedNestedRow(rowIDs: [String]? = nil, parentRowId: String, nestedKey: String, shouldSendEvent: Bool = true) {
        let selectedRows = rowIDs ?? tableDataModel.selectedRows
        let selectedRowSet = Set(selectedRows)
        let fieldID = tableDataModel.fieldIdentifier.fieldID
        let valueToValueElements = tableDataModel.documentEditor?.deleteNestedRows(rowIDs: selectedRows,
                                                                                   fieldIdentifier: tableDataModel.fieldIdentifier,
                                                                                   rootSchemaKey: rootSchemaKey,
                                                                                   nestedKey: nestedKey,
                                                                                   parentRowId: parentRowId,
                                                                                   shouldSendEvent: shouldSendEvent)
        self.tableDataModel.valueToValueElements = valueToValueElements
        buildRowToValueElementMap()
        
        var deletedRowLevel: Int?
        var deletedRowSchemaKey: String?
        if let firstSelectedRowID = selectedRows.first,
           let firstSelectedRow = tableDataModel.filteredcellModels.first(where: { $0.rowID == firstSelectedRowID }) {
            deletedRowLevel = firstSelectedRow.rowType.level
            deletedRowSchemaKey = firstSelectedRow.rowType.parentSchemaKey
        }
        
        // Bulk cleanup in one pass per map instead of one pass per deleted row.
        tableDataModel.documentEditor?.removeCellLogicForRows(fieldID: fieldID, rowIDs: selectedRowSet)
        tableDataModel.documentEditor?.removeFormulaValues(fieldID: fieldID, rowIDs: selectedRows)
        for rowID in selectedRows {
            if let index = tableDataModel.filteredcellModels.firstIndex(where: { $0.rowID == rowID }) {
                let currentRow = tableDataModel.filteredcellModels[index]
                if currentRow.isExpanded {
                    collapseTables(index, currentRow, currentRow.rowType.level)
                }
                tableDataModel.filteredcellModels.remove(at: index)
            }
            removeChild(rowID, to: parentRowId, schemaID: nestedKey)
        }
        
        if let level = deletedRowLevel, let schemaKey = deletedRowSchemaKey {
            for row in tableDataModel.filteredcellModels {
                if row.rowType.level == level &&
                   row.rowType.parentSchemaKey == schemaKey &&
                   (row.rowType.isRow || row.rowType.isNestedRow) {
                    reIndexingRows(rowDataModel: row)
                    break
                }
            }
        }
    }
    
    fileprivate func getTableColumnsByIndex(_ indexOfFirstSelectedRow: Int) -> [FieldTableColumn] {
        return getHeaderByIndex(indexOfFirstSelectedRow).columns
    }

    fileprivate func getHeaderByIndex(_ indexOfFirstSelectedRow: Int) -> (columns: [FieldTableColumn], schemaKey: String) {
        for indexOfCurrentRow in stride(from: indexOfFirstSelectedRow, through: 0, by: -1) {
            switch tableDataModel.filteredcellModels[indexOfCurrentRow].rowType {
            case .header(level: let level, tableColumns: let tableColumns, let schemaKey):
                if level == tableDataModel.filteredcellModels[indexOfFirstSelectedRow].rowType.level {
                    return (tableColumns, schemaKey)
                } else {
                    continue
                }
            default:
                continue
            }
        }
        return ([], rootSchemaKey)
    }
    
    func duplicateRow(rowID: String, quantity: Int = 1, includeChildren: Bool = false, insertAtEnd: Bool = false) {
        guard let row = tableDataModel.filteredcellModels.first(where: { $0.rowID == rowID }) else {
            Log("No row found to duplicate", type: .error)
            return
        }
        // Reject atomically when copying children would push any descendant table over its maxRows.
        if includeChildren,
           let source = findRowElement(id: rowID, in: tableDataModel.valueToValueElements),
           let overflow = overflowingDescendantSchema(of: source) {
            Log("Cannot duplicate row: copied child table for schema \(overflow) would exceed its maxRows limit in field \(tableDataModel.fieldIdentifier.fieldID)", type: .warning)
            return
        }
        switch row.rowType {
        case .row(index: _):
            guard canAddRows(max(quantity, 1), schemaKey: rootSchemaKey, parentRowID: nil) else {
                Log("Cannot duplicate row: would exceed maxRows limit for schema \(rootSchemaKey) in field \(tableDataModel.fieldIdentifier.fieldID)", type: .warning)
                return
            }
            duplicateNestedRow(rowID: rowID, parentID: ("",""), level: 0, isNested: false, tableColumns: tableDataModel.tableColumns, parentSchemaKey: rootSchemaKey, quantity: quantity, includeChildren: includeChildren, insertAtEnd: insertAtEnd)
        case .nestedRow(level: let level, index: _, parentID: let parentID, parentSchemaKey: let parentSchemaKey):
            guard canAddRows(max(quantity, 1), schemaKey: parentSchemaKey, parentRowID: parentID?.rowID) else {
                Log("Cannot duplicate row: would exceed maxRows limit for schema \(parentSchemaKey) in field \(tableDataModel.fieldIdentifier.fieldID)", type: .warning)
                return
            }
            let headerTableColumns = tableDataModel.filterTableColumns(key: parentSchemaKey)
            duplicateNestedRow(rowID: rowID, parentID: parentID, level: level, isNested: true, tableColumns: headerTableColumns, parentSchemaKey: parentSchemaKey, quantity: quantity, includeChildren: includeChildren, insertAtEnd: insertAtEnd)
        default:
            return
        }
        tableDataModel.emptySelection()
    }

    /// Returns the last row in `rowID`'s sibling group (same level, parent, and child-table schema) to anchor "add at the end" duplicates.
    private func lastSiblingRowID(forSourceRowID rowID: String, isNested: Bool, level: Int, parentRowID: String, parentSchemaKey: String) -> String? {
        var result: String?
        for model in tableDataModel.filteredcellModels {
            switch model.rowType {
            case .row:
                if !isNested { result = model.rowID }
            case .nestedRow(let rowLevel, _, let modelParentID, let modelParentSchemaKey):
                if isNested, rowLevel == level, modelParentID?.rowID == parentRowID, modelParentSchemaKey == parentSchemaKey {
                    result = model.rowID
                }
            default:
                break
            }
        }
        return result
    }

    func duplicateNestedRow(rowID: String, parentID: (columnID: String, rowID: String)?, level: Int, isNested: Bool, tableColumns: [FieldTableColumn], parentSchemaKey: String, quantity: Int = 1, includeChildren: Bool = false, insertAtEnd: Bool = false) {
        guard let result = tableDataModel.documentEditor?.duplicateNestedRows(selectedRowIds: [rowID],
                                                                              quantity: quantity,
                                                                              includeChildren: includeChildren,
                                                                              insertAtEnd: insertAtEnd,
                                                                              fieldIdentifier: tableDataModel.fieldIdentifier,
                                                                              rootSchemaKey: rootSchemaKey,
                                                                              nestedKey: parentSchemaKey,
                                                                              parentRowId: parentID?.rowID ?? "") else { return }
        
        self.tableDataModel.valueToValueElements = result.1
        buildRowToValueElementMap()
        getparentToChildRowMap(tableDataModel: tableDataModel)

        let sortedChanges = result.0.sorted { $0.key < $1.key }

        var anchorRowID = rowID
        if insertAtEnd {
            anchorRowID = lastSiblingRowID(forSourceRowID: rowID, isNested: isNested, level: level, parentRowID: parentID?.rowID ?? "", parentSchemaKey: parentSchemaKey) ?? rowID
        }
        for change in sortedChanges {
            guard let anchorIndex = tableDataModel.filteredcellModels.firstIndex(where: { $0.rowID == anchorRowID }) else { continue }
            let anchorRow = tableDataModel.filteredcellModels[anchorIndex]
            let atIndex = anchorIndex + 1 + tableDataModel.childrensForRows(anchorIndex, anchorRow, anchorRow.rowType.level).count
            let valueElement = change.value
            if isNested {
                addNestedCellModel(rowID: valueElement.id ?? "",
                                   index: atIndex,
                                   valueElement: valueElement,
                                   columns: tableColumns,
                                   level: level,
                                   rowType: .nestedRow(level: level,index: anchorRow.rowType.index + 1,parentID: parentID, parentSchemaKey: anchorRow.rowType.parentSchemaKey),
                                   schemaKey: parentSchemaKey)
            } else {
                addNestedCellModel(rowID: valueElement.id ?? "",
                                   index: atIndex,
                                   valueElement: valueElement,
                                   columns: tableColumns,
                                   level: level,
                                   rowType: .row(index: anchorRow.rowType.index + 1),
                                   schemaKey: parentSchemaKey)
            }
            setupDuplicatedChildRows(of: valueElement)
            anchorRowID = valueElement.id ?? anchorRowID
        }
        
        guard let rowDataModel = tableDataModel.filteredcellModels.first(where: { $0.rowID == rowID }) else {
            Log("Could not find rowDataModel", type: .error)
            return
        }
        reIndexingRows(rowDataModel: rowDataModel)
    }
            
    private func setupDuplicatedChildRows(of element: ValueElement) {
        guard let childrens = element.childrens else { return }
        let fieldID = tableDataModel.fieldIdentifier.fieldID
        for (schemaID, childGroup) in childrens {
            for child in childGroup.valueToValueElements ?? [] {
                guard let childID = child.id else { continue }
                tableDataModel.documentEditor?.addCellLogicForNewRow(fieldID: fieldID, schemaID: schemaID, row: child)
                tableDataModel.documentEditor?.addFormulaValuesForNewRow(fieldID: fieldID, schemaID: schemaID, row: child)
                tableDataModel.documentEditor?.updateSchemaVisibilityOnNewRow(collectionFieldID: fieldID, rowID: childID, valueElement: child)
                setupDuplicatedChildRows(of: child)
            }
        }
    }

    func reIndexingRows(rowDataModel: RowDataModel) {
        var localModels = tableDataModel.filteredcellModels
        // find upperMost item of this level
        var startingIndex = 0
        guard let currentIndex = localModels.firstIndex(of: rowDataModel) else {
            return
        }
        for i in stride(from: currentIndex, through: 0, by: -1) {
            let model = localModels[i]
            
            if model.rowType.level < rowDataModel.rowType.level {
                break
            }
            if model.rowType.level > rowDataModel.rowType.level {
                continue
            }
            startingIndex = i
        }
        
        var currentRowIndex = 1
        for i in startingIndex..<localModels.count {
            var model = localModels[i]
            //Stop if find another level of rows
            if model.rowType.level < rowDataModel.rowType.level {
                break
            }
            if model.rowType.level > rowDataModel.rowType.level {
                continue
            }
            switch model.rowType {
            case .row(index: _):
                model.rowType = .row(index: currentRowIndex)
                currentRowIndex += 1
            case .nestedRow(level: let level, index: _, parentID: let parentID, parentSchemaKey: let parentSchemaKey):
                model.rowType = .nestedRow(level: level, index: currentRowIndex, parentID: parentID, parentSchemaKey: parentSchemaKey)
                currentRowIndex += 1
            default:
                break
            }
            localModels[i] = model
        }

        // Single publish — replaces the array reference once instead of N times.
        tableDataModel.filteredcellModels = localModels
//        tableDataModel.filterCollectionRowsIfNeeded()
//        sortRowsIfNeeded()
    }
    
    func insertBelow() -> String? {
        guard let firstSelectedRowID = tableDataModel.selectedRows.first else {
            Log("No row selected", type: .error)
            return nil
        }
        
        guard let firstSelectedRow = tableDataModel.filteredcellModels.first(where: { $0.rowID == firstSelectedRowID }) else {
            return nil
        }
        switch firstSelectedRow.rowType {
        case .row(index: _):
           return insertRowBelow()
        case .nestedRow(level: _, index: _, parentID: let parentID, parentSchemaKey: let parentSchemaKey):
           return insertNestedBelow(parentRowID: parentID?.rowID ?? "", nestedKey: parentSchemaKey)
        default:
            return nil
        }
        // Unreachable: every case of the switch above returns.
//        tableDataModel.filterCollectionRowsIfNeeded()
//        sortRowsIfNeeded()
    }
    
    func insertRowBelow() -> String? {
        let cellValues = getCellValues(columns: tableDataModel.tableColumns)
        guard let result = tableDataModel.documentEditor?.insertBelowNestedRow(selectedRowID: tableDataModel.selectedRows[0],
                                                                               cellValues: cellValues,
                                                                               fieldIdentifier: tableDataModel.fieldIdentifier,
                                                                               childrenKeys: tableDataModel.schema[rootSchemaKey]?.children,
                                                                               rootSchemaKey: rootSchemaKey,
                                                                               nestedKey: rootSchemaKey,
                                                                               parentRowId: "",
                                                                               fieldData: tableDataModel.valueToValueElements ?? []) else { return nil }
        let valueElement = result.inserted
        self.tableDataModel.valueToValueElements = result.all
        buildRowToValueElementMap()
        //updateCellModels
        guard let selecteRowIndex = tableDataModel.filteredcellModels.firstIndex(where: { $0.rowID == tableDataModel.selectedRows[0] }) else {
            return nil
        }
        let selectedRow = tableDataModel.filteredcellModels[selecteRowIndex]
        let placeAtIndex = selecteRowIndex + tableDataModel.childrensForRows(selecteRowIndex, selectedRow, selectedRow.rowType.level).count + 1
        guard let newRowID = valueElement.id else {
            return nil
        }
        addNestedCellModel(rowID: newRowID,
                           index: placeAtIndex,
                           valueElement: valueElement,
                           columns: tableDataModel.tableColumns,
                           level: selectedRow.rowType.level,
                           rowType: .row(index: selecteRowIndex + 1),
                           schemaKey: rootSchemaKey)
        addNewRowInMap(newRowID: newRowID, schemaID: rootSchemaKey)
        reIndexingRows(rowDataModel: tableDataModel.filteredcellModels[selecteRowIndex])
        return newRowID
    }
    
    func insertNestedBelow(parentRowID: String, nestedKey: String) -> String? {
        guard let selecteRowIndex = tableDataModel.filteredcellModels.firstIndex(where: { $0.rowID == tableDataModel.selectedRows[0] }) else {
            return nil
        }
        
        let tableColumns = tableDataModel.filterTableColumns(key: nestedKey)
        let cellValues = getCellValues(columns: tableColumns)
        let selectedRow = tableDataModel.filteredcellModels[selecteRowIndex]
        
        guard let rowData = tableDataModel.documentEditor?.insertBelowNestedRow(selectedRowID: tableDataModel.selectedRows[0],
                                                                                cellValues: cellValues,
                                                                                fieldIdentifier: tableDataModel.fieldIdentifier,
                                                                                childrenKeys: tableDataModel.schema[selectedRow.rowType.parentSchemaKey]?.children,
                                                                                rootSchemaKey: rootSchemaKey,
                                                                                nestedKey: nestedKey,
                                                                                parentRowId: parentRowID,
                                                                                fieldData: tableDataModel.valueToValueElements ?? []) else { return nil }
        self.tableDataModel.valueToValueElements = rowData.all
        buildRowToValueElementMap()
                
        let placeAtIndex = selecteRowIndex + tableDataModel.childrensForRows(selecteRowIndex, selectedRow, selectedRow.rowType.level).count + 1
        
        guard let newRowID = rowData.inserted.id else {
            Log("Could not insert nested row", type: .error)
            return nil
        }
        addNestedCellModel(rowID: newRowID,
                           index: placeAtIndex,
                           valueElement: rowData.inserted,
                           columns: tableColumns,
                           level: selectedRow.rowType.level,
                           rowType: .nestedRow(level: selectedRow.rowType.level,
                                               index: selecteRowIndex + 1,
                                               parentID: selectedRow.rowType.parentID, parentSchemaKey: selectedRow.rowType.parentSchemaKey),
                           schemaKey: nestedKey)
        insertChild(newRowID, at: placeAtIndex, for: parentRowID, schemaID: nestedKey)
        reIndexingRows(rowDataModel: tableDataModel.filteredcellModels[selecteRowIndex])
        return newRowID
    }

    func moveUP(rowIDs: [String]? = nil, shouldSendEvent: Bool = true) {
        let selectedRows = rowIDs ?? tableDataModel.selectedRows
        guard let firstSelectedRowID = selectedRows.first else {
            Log("No row selected", type: .error)
            return
        }
        
        guard let firstSelectedRow = tableDataModel.filteredcellModels.first(where: { $0.rowID == firstSelectedRowID }) else {
            return
        }
        switch firstSelectedRow.rowType {
        case .row(index: _):
            moveNestedUP(rowIDs: selectedRows, parentRowId: "", nestedKey: rootSchemaKey, isNested: false, shouldSendEvent: shouldSendEvent)
        case .nestedRow(level: _, index: _, parentID: let parentID, parentSchemaKey: let parentSchemaKey):
            moveNestedUP(rowIDs: selectedRows, parentRowId: parentID?.rowID ?? "", nestedKey: parentSchemaKey, isNested: true, shouldSendEvent: shouldSendEvent)
        default:
            return
        }
        reIndexingRows(rowDataModel: firstSelectedRow)
    }
    
    func moveNestedUP(rowIDs: [String]? = nil, parentRowId: String, nestedKey: String, isNested: Bool, shouldSendEvent: Bool = true) {
        let selectedRows = rowIDs ?? tableDataModel.selectedRows
        guard let firstSelectedRowID = selectedRows.first else {
            Log("No row selected", type: .error)
            return
        }
        self.tableDataModel.valueToValueElements = tableDataModel.documentEditor?.moveNestedRowUp(rowID: firstSelectedRowID,
                                                                                                  fieldIdentifier: tableDataModel.fieldIdentifier,
                                                                                                  rootSchemaKey: rootSchemaKey,
                                                                                                  nestedKey: nestedKey,
                                                                                                  parentRowId: parentRowId,
                                                                                                  shouldSendEvent: shouldSendEvent)
        buildRowToValueElementMap()
        guard let lastRowIndex = tableDataModel.filteredcellModels.firstIndex(where: { $0.rowID == firstSelectedRowID }) else {
            Log("Could not find the row", type: .error)
            return
        }
        moveNestedUP(at: lastRowIndex, rowID: firstSelectedRowID, isNested: isNested)
        let rowSchemaID = RowSchemaID(rowID: parentRowId, schemaID: nestedKey)
        let childrowIDs = parentToChildRowMap[rowSchemaID]
        if let currentIndex = childrowIDs?.firstIndex(of: firstSelectedRowID) {
            moveChild(firstSelectedRowID, to: currentIndex - 1, for: parentRowId, schemaID: nestedKey)
        }
    }

    func moveDown(rowIDs: [String]? = nil, shouldSendEvent: Bool = true) {
        let selectedRows = rowIDs ?? tableDataModel.selectedRows
        guard let firstSelectedRowID = selectedRows.first else {
            Log("No row selected", type: .error)
            return
        }
        
        guard let firstSelectedRow = tableDataModel.filteredcellModels.first(where: { $0.rowID == firstSelectedRowID }) else {
            return
        }
        switch firstSelectedRow.rowType {
        case .row(index: _):
            moveNestedDown(rowIDs: selectedRows, parentRowId: "", nestedKey: rootSchemaKey, shouldSendEvent: shouldSendEvent)
        case .nestedRow(level: _, index: _, parentID: let parentID, parentSchemaKey: let parentSchemaKey):
            moveNestedDown(rowIDs: selectedRows, parentRowId: parentID?.rowID ?? "", nestedKey: parentSchemaKey, shouldSendEvent: shouldSendEvent)
        default:
            return
        }
        reIndexingRows(rowDataModel: firstSelectedRow)
    }
    
    func moveNestedDown(rowIDs: [String]? = nil, parentRowId: String, nestedKey: String, shouldSendEvent: Bool = true) {
        let selectedRows = rowIDs ?? tableDataModel.selectedRows

        guard let firstSelectedRowID = selectedRows.first else {
            Log("No row selected", type: .error)
            return
        }
        self.tableDataModel.valueToValueElements = tableDataModel.documentEditor?.moveNestedRowDown(rowID: firstSelectedRowID,
                                                                                                    fieldIdentifier: tableDataModel.fieldIdentifier,
                                                                                                    rootSchemaKey: rootSchemaKey,
                                                                                                    nestedKey: nestedKey,
                                                                                                    parentRowId: parentRowId,
                                                                                                    shouldSendEvent: shouldSendEvent)
        buildRowToValueElementMap()
        guard let lastRowIndex = tableDataModel.filteredcellModels.firstIndex(where: { $0.rowID == firstSelectedRowID }) else {
            Log("Unable to find row with ID: \(firstSelectedRowID)", type: .error)
            return
        }
        let rowSchemaID = RowSchemaID(rowID: parentRowId, schemaID: nestedKey)
        let childrowIDs = parentToChildRowMap[rowSchemaID]
        if let currentIndex = childrowIDs?.firstIndex(of: firstSelectedRowID) {
            moveChild(firstSelectedRowID, to: currentIndex + 1, for: parentRowId, schemaID: nestedKey)
        }
        moveNestedDown(at: lastRowIndex, rowID: firstSelectedRowID)
    }
    
    fileprivate func deleteRow(at index: Int, rowID: String, isNested: Bool) {
        let currentRow = tableDataModel.filteredcellModels[index]
        if currentRow.isExpanded {
            collapseTables(index, currentRow, currentRow.rowType.level)
        }
        self.tableDataModel.filteredcellModels.remove(at: index)
        tableDataModel.documentEditor?.removeCellLogicForRow(fieldID: tableDataModel.fieldIdentifier.fieldID, rowID: rowID)
        tableDataModel.documentEditor?.removeFormulaValues(fieldID: tableDataModel.fieldIdentifier.fieldID, rowIDs: [rowID])
//        tableDataModel.filterCollectionRowsIfNeeded()
//        sortRowsIfNeeded()
    }
    
    func getUpperRowIndex(startingIndex: Int) -> Int {
        var upperRowIndex = 0
        for i in stride(from: startingIndex, through: 0, by: -1) {
            switch tableDataModel.filteredcellModels[i].rowType {
            case .row:
                upperRowIndex = i
                break
            default:
                continue
            }
            break
        }
        return upperRowIndex
    }
    
    func getUpperNestedRowIndex(startingIndex: Int, level: Int) -> Int {
        var upperRowIndex = 0
        for i in stride(from: startingIndex, through: 0, by: -1) {
            switch tableDataModel.filteredcellModels[i].rowType {
            case .nestedRow(level: let nestedLevel, index: _, parentID: _, _):
                if nestedLevel != level {
                    continue
                } else {
                    upperRowIndex = i
                    break
                }
            default:
                continue
            }
            break
        }
        return upperRowIndex
    }
    
    fileprivate func moveNestedUP(at index: Int, rowID: String, isNested: Bool) {
        let currentRow = tableDataModel.filteredcellModels[index]
        var currentRowIndicesToMove: [Int] = []
        var upperRowIndicesToMove: [Int] = []
        //we need to count the upper row childrens if upper row is aslo expanded
        var upperRowIndex = 0
        
        if isNested {
            upperRowIndex = getUpperNestedRowIndex(startingIndex: index - 1, level: currentRow.rowType.level)
        } else {
            upperRowIndex = getUpperRowIndex(startingIndex: index - 1)
        }
        
        upperRowIndicesToMove = tableDataModel.childrensForRows(upperRowIndex, tableDataModel.filteredcellModels[upperRowIndex], tableDataModel.filteredcellModels[upperRowIndex].rowType.level)
        upperRowIndicesToMove.append(upperRowIndex)
        
        if currentRow.isExpanded {
            currentRowIndicesToMove = tableDataModel.childrensForRows(index, currentRow, currentRow.rowType.level)
            currentRowIndicesToMove.append(index)
            self.tableDataModel.filteredcellModels.moveItems(from: currentRowIndicesToMove.sorted(), to: upperRowIndicesToMove.sorted())
        } else {
            self.tableDataModel.filteredcellModels.moveItems(from: [index], to: upperRowIndicesToMove.sorted())
        }
//        tableDataModel.filterCollectionRowsIfNeeded()
//        sortRowsIfNeeded()
    }
    
    fileprivate func moveNestedDown(at index: Int, rowID: String) {
        let currentRow = tableDataModel.filteredcellModels[index]
        var currentRowIndicesToMove: [Int] = []
        var lowerRowIndicesToMove: [Int] = []
        
        currentRowIndicesToMove = tableDataModel.childrensForRows(index, currentRow, currentRow.rowType.level)
        currentRowIndicesToMove.append(index)
        
        let lowerRow = tableDataModel.filteredcellModels[index + currentRowIndicesToMove.count]
        lowerRowIndicesToMove = tableDataModel.childrensForRows(index + currentRowIndicesToMove.count, lowerRow, lowerRow.rowType.level)
        lowerRowIndicesToMove.append(index + currentRowIndicesToMove.count)
        
        if currentRow.isExpanded {
            self.tableDataModel.filteredcellModels.moveItems(from: lowerRowIndicesToMove.sorted(), to: currentRowIndicesToMove.sorted())
        } else {
            self.tableDataModel.filteredcellModels.moveItems(from: lowerRowIndicesToMove.sorted(), to: [index])
        }
//        tableDataModel.filterCollectionRowsIfNeeded()
//        sortRowsIfNeeded()
    }

    fileprivate func getChildrensBy(_ schemaKey: String) -> [String : Children] {
        var childrens: [String : Children] = [:]
        if let childrenKeys = tableDataModel.schema[schemaKey]?.children, !childrenKeys.isEmpty {
            for childrenKey in childrenKeys {
                childrens[childrenKey] = Children(dictionary: [:])
            }
        }
        return childrens
    }
    
    /// Non-deleted row count at a schema level: root value elements, or `parentRowID`'s children for a nested schema.
    private func rowCount(schemaKey: String, parentRowID: String? = nil) -> Int {
        if schemaKey == rootSchemaKey || parentRowID == nil || (parentRowID?.isEmpty ?? true) {
            return (tableDataModel.valueToValueElements ?? []).nonDeletedCount
        }
        guard let parentRowID = parentRowID,
              let parent = findRowElement(id: parentRowID, in: tableDataModel.valueToValueElements) else { return 0 }
        return (parent.childrens?[schemaKey]?.valueToValueElements ?? []).nonDeletedCount
    }

    /// Finds a row anywhere in the live value tree, independent of the asynchronously-built `rowToValueElementMap`.
    private func findRowElement(id: String, in elements: [ValueElement]?) -> ValueElement? {
        for element in elements ?? [] {
            if element.id == id { return element }
            for childGroup in (element.childrens ?? [:]).values {
                if let found = findRowElement(id: id, in: childGroup.valueToValueElements) { return found }
            }
        }
        return nil
    }

    /// Returns the first descendant schema whose copied rows would exceed its `maxRows`, or `nil` if the subtree fits.
    private func overflowingDescendantSchema(of element: ValueElement) -> String? {
        for (schemaKey, childGroup) in element.childrens ?? [:] {
            let rows = (childGroup.valueToValueElements ?? []).filter { !($0.deleted ?? false) }
            if let maxRows = tableDataModel.schema[schemaKey]?.maxRows, rows.count > maxRows {
                return schemaKey
            }
            for child in rows {
                if let overflow = overflowingDescendantSchema(of: child) {
                    return overflow
                }
            }
        }
        return nil
    }

    /// Rows the given schema level can still accept (`nil` = no limit).
    func remainingCapacity(schemaKey: String, parentRowID: String? = nil) -> Int? {
        rowCapacity(maxRows: tableDataModel.schema[schemaKey]?.maxRows,
                    count: rowCount(schemaKey: schemaKey, parentRowID: parentRowID))
    }

    /// Whether `count` more rows fit at the given schema level (always true when the schema has no `maxRows`).
    func canAddRows(_ count: Int = 1, schemaKey: String, parentRowID: String? = nil) -> Bool {
        (remainingCapacity(schemaKey: schemaKey, parentRowID: parentRowID) ?? .max) >= count
    }

    /// Schema level + parent row the current selection belongs to — gates Insert Below, the row-form "+" and the duplicate popover.
    var selectionLevel: (schemaKey: String, parentRowID: String?) {
        let schemaKey = selectionSchemaKey
        guard schemaKey != rootSchemaKey,
              let firstSelectedRowID = tableDataModel.selectedRows.first,
              let row = tableDataModel.getRowByID(rowID: firstSelectedRowID) else {
            return (schemaKey, nil)
        }
        return (schemaKey, row.rowType.parentID?.rowID)
    }

    func addRow(with rowID: String? = nil, and cellValues: [String: ValueUnion]? = nil, shouldSendEvent: Bool = true) {
        let id = rowID ?? generateObjectId()
        let cellValues = cellValues ?? getCellValues(columns: tableDataModel.tableColumns)
        
        if let rowData = tableDataModel.documentEditor?.insertRowWithFilter(id: id,
                                                                            cellValues: cellValues,
                                                                            fieldIdentifier: tableDataModel.fieldIdentifier,
                                                                            schemaKey: rootSchemaKey,
                                                                            childrenKeys: tableDataModel.schema[rootSchemaKey]?.children,
                                                                            rootSchemaKey: rootSchemaKey,
                                                                            shouldSendEvent: shouldSendEvent) {
            let index = tableDataModel.filteredcellModels.count
            tableDataModel.valueToValueElements = rowData.all
            buildRowToValueElementMap()
            let valueElement = rowData.inserted
            guard let newRowID = valueElement.id else {
                Log("Could not find id for new row", type: .error)
                return
            }
            let rowIndex = tableDataModel.filteredcellModels.filter({$0.rowType.isRow}).count + 1
            addNestedCellModel(rowID: newRowID,
                               index: index,
                               valueElement: valueElement,
                               columns: tableDataModel.tableColumns,
                               level: 0,
                               rowType: .row(index: rowIndex),
                               schemaKey: rootSchemaKey)
            addNewRowInMap(newRowID: newRowID, schemaID: rootSchemaKey)
//            self.tableDataModel.filterCollectionRowsIfNeeded()
//            sortRowsIfNeeded()
        }
    }
    
    func addRowWithIndex(with rowID: String? = nil, and cellValues: [String: ValueUnion]? = nil, metadata: Metadata? = nil, shouldSendEvent: Bool = true, index: Int?, nestedKey: String? = nil, parentRowID: String? = nil) {
        let id = rowID ?? generateObjectId()
        let cellValues = cellValues ?? getCellValues(columns: tableDataModel.tableColumns)
        if let rowData = tableDataModel.documentEditor?.insertRowWithFilterWithAnyIndex(id: id,
                                                                             cellValues: cellValues,
                                                                             metadata: metadata,
                                                                             fieldIdentifier: tableDataModel.fieldIdentifier,
                                                                             parentRowId: parentRowID,
                                                                             schemaKey: nestedKey,
                                                                             childrenKeys: tableDataModel.schema[rootSchemaKey]?.children,
                                                                             rootSchemaKey: rootSchemaKey,
                                                                             index: index) {
            tableDataModel.valueToValueElements = rowData.all
            buildRowToValueElementMap()
            let valueElement = rowData.inserted
            guard let newRowID = valueElement.id else {
                Log("Could not find id for new row", type: .error)
                return
            }
            let rowIndex = tableDataModel.filteredcellModels.filter({$0.rowType.isRow}).count + 1
            if let parentRowID = parentRowID, let nestedKey = nestedKey {
                tableDataModel.documentEditor?.addCellLogicForNewRow(fieldID: tableDataModel.fieldIdentifier.fieldID, schemaID: nestedKey, row: valueElement)
                tableDataModel.documentEditor?.addFormulaValuesForNewRow(fieldID: tableDataModel.fieldIdentifier.fieldID, schemaID: nestedKey, row: valueElement)
                refreshCollectionSchema(rowID: parentRowID)
                appendChild(newRowID, to: parentRowID, schemaID: nestedKey)
            } else {
                let insertAtIndex = calculateIndexForInsertRow(index: index ?? (tableDataModel.valueToValueElements?.count ?? 0))
                addNestedCellModel(rowID: newRowID,
                                   index: insertAtIndex,
                                   valueElement: valueElement,
                                   columns: tableDataModel.tableColumns,
                                   level: 0,
                                   rowType: .row(index: rowIndex),
                                   schemaKey: rootSchemaKey)
                addNewRowInMap(newRowID: newRowID, schemaID: rootSchemaKey)
                // Row may be appended past insertAtIndex; reindex the actual last row instead of crashing.
                let reindexAt = min(insertAtIndex, tableDataModel.filteredcellModels.count - 1)
                if tableDataModel.filteredcellModels.indices.contains(reindexAt) {
                    reIndexingRows(rowDataModel: tableDataModel.filteredcellModels[reindexAt])
                }
            }
//            sortRowsIfNeeded()
        }
    }
    
    func calculateIndexForInsertRow(index: Int) -> Int {
        var finalUIIndex = index
        var rootRowsCount: Int = 0
        for i in tableDataModel.filteredcellModels.indices {
            let rowDataModel = tableDataModel.filteredcellModels[i]
            if rowDataModel.isExpanded {
                finalUIIndex += tableDataModel.childrensForRows(i, rowDataModel, 0).count
            }
            
            if rowDataModel.rowType.isRow {
                rootRowsCount += 1
            }
            
            if rootRowsCount == index {
                break
            }
        }
        return finalUIIndex
    }
    
    func addNestedRow(schemaKey: String, level: Int, startingIndex: Int, parentID: (columnID: String, rowID: String)) {
        let id = generateObjectId()
        let filteredTableColumns = tableDataModel.filterTableColumns(key: schemaKey)
        let cellValues = getCellValues(columns: filteredTableColumns)
                
        if let rowData = tableDataModel.documentEditor?.insertRowWithFilter(id: id,
                                                                            cellValues: cellValues,
                                                                            fieldIdentifier: tableDataModel.fieldIdentifier,
                                                                            parentRowId: parentID.rowID,
                                                                            schemaKey: schemaKey,
                                                                            childrenKeys: tableDataModel.schema[schemaKey]?.children,
                                                                            rootSchemaKey: rootSchemaKey) {
            //Update valueToValueElements
            self.tableDataModel.valueToValueElements = rowData.all
            buildRowToValueElementMap()
            
            //Index where we append new row in tableDataModel.filteredcellModels
            let rowDataModel = tableDataModel.filteredcellModels[startingIndex]
            let placeAtIndex: Int = tableDataModel.childrensForASpecificRow(startingIndex, rowDataModel).count
            guard let newRowID = rowData.inserted.id else {
                Log("Could not get new row ID", type: .error)
                return
            }
            addNestedCellModel(rowID: newRowID,
                               index: placeAtIndex + startingIndex + 1,
                               valueElement: rowData.inserted,
                               columns: filteredTableColumns,
                               level: level + 1,
                               rowType: .nestedRow(level: level + 1,
                                                   index: 1,
                                                   parentID: parentID,
                                                   parentSchemaKey: schemaKey),
                               schemaKey: schemaKey)
            appendChild(newRowID, to: parentID.rowID, schemaID: schemaKey)
            let rowDataModelForIndexing = tableDataModel.filteredcellModels[startingIndex + 2]
            reIndexingRows(rowDataModel: rowDataModelForIndexing)
//            self.tableDataModel.filterCollectionRowsIfNeeded()
//            sortRowsIfNeeded()
        }
    }
    
    func getCellValues(columns: [FieldTableColumn]) -> [String: ValueUnion] {
        var cellValues: [String: ValueUnion] = [:]
        
        for filterModel in tableDataModel.filterModels {
            let change = filterModel.filterText
            let columnId = filterModel.colID
            
            if change.isEmpty {
                // No filter Applied, Extract default value if present
                if let column = columns.first(where: { $0.id == columnId }),
                   let defaultValue = column.value,
                   JoyfillDocContext.formulaSource(of: defaultValue.text) == nil {
                    // Round a number default to the column's limit so the new row isn't flagged invalid on create.
                    cellValues[columnId] = Utility.roundedCellValue(defaultValue, for: column)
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

    func cellDidChange(rowId: String, colIndex: Int, cellDataModel: CellDataModel, isNestedCell: Bool, callOnChange: Bool = true, metadata: Metadata? = nil, schemaKey: String? = nil) {
//        tableDataModel.updateCellModelForNested(rowId: rowId, colIndex: colIndex, cellDataModel: cellDataModel, isBulkEdit: false)
        
        let currentRowModel = tableDataModel.filteredcellModels.first(where: { $0.rowID == rowId })
        let derivedNestedKey = currentRowModel?.rowType.parentSchemaKey == "" ? rootSchemaKey : currentRowModel?.rowType.parentSchemaKey ?? rootSchemaKey
        let nestedKey = schemaKey ?? derivedNestedKey
        let rowMeta = metadata ?? rowToValueElementMap[rowId]?.metadata
        let result = tableDataModel.documentEditor?.nestedCellDidChange(rowId: rowId,
                                                                  cellDataModel: cellDataModel,
                                                                  fieldIdentifier: tableDataModel.fieldIdentifier,
                                                                  rootSchemaKey: rootSchemaKey,
                                                                        nestedKey: nestedKey,
                                                                        parentRowId: currentRowModel?.rowType.parentID?.rowID ?? "",
                                                                        callOnChange: callOnChange,
                                                                        valueElements: tableDataModel.valueToValueElements ?? [],
                                                                        isRootRow: currentRowModel?.rowType.isRow ?? false,
                                                                        metadata: rowMeta) ?? ([], nil)
        self.tableDataModel.valueToValueElements = result.0
        if let valueElement = result.1 {
            self.rowToValueElementMap[rowId] = valueElement
        }
        
        tableDataModel.documentEditor?.updateSchemaVisibilityOnCellChange(collectionFieldID: tableDataModel.fieldIdentifier.fieldID, columnID: cellDataModel.id, rowID: rowId, valueElement: rowToValueElementMap[rowId])
        refreshDependentCellLogic(rowId: rowId, schemaKey: nestedKey, editedColumnID: cellDataModel.id)
        refreshFormulas(rowId: rowId, schemaKey: nestedKey, editedColumnID: cellDataModel.id)
        if let shouldRefreshSchema = tableDataModel.documentEditor?.shouldRefreshSchema(for: tableDataModel.fieldIdentifier.fieldID, columnID: cellDataModel.id), shouldRefreshSchema {
            refreshCollectionSchema(rowID: rowId)
        }
    }
    
    func refreshCollectionSchema(rowID: String) {
        //Close and open the nested table to refresh
        guard let index = tableDataModel.filteredcellModels.firstIndex(where: { $0.rowID == rowID }) else {
            return
        }
        
        var rowDataModel = tableDataModel.filteredcellModels[index]
        
        if rowDataModel.isExpanded {
            expandTables(rowDataModel: rowDataModel, level: rowDataModel.rowType.level)
            rowDataModel.isExpanded = false
            expandTables(rowDataModel: rowDataModel, level: rowDataModel.rowType.level)
            rowDataModel.isExpanded = true
            
            tableDataModel.filteredcellModels[index] = rowDataModel
        }
//        tableDataModel.filterCollectionRowsIfNeeded()
//        sortRowsIfNeeded()
    }
    

    func refreshDependentCellLogic(rowId: String, schemaKey: String, editedColumnID: String) {
        guard let documentEditor = tableDataModel.documentEditor,
              let row = rowToValueElementMap[rowId] else { return }
        let fieldID = tableDataModel.fieldIdentifier.fieldID
        documentEditor.refreshDependentCellLogic(fieldID: fieldID, schemaID: schemaKey, editedColumnID: editedColumnID, row: row)
    }

    fileprivate func updateJSON(_ columnIDChanges: [String: [String : ValueUnion]], tableDataModel: TableDataModel) {
        var parentRowID = ""
        var nestedSchemaKey = ""
        var isRootRow: Bool = false
        
        if let firstSelectedRowID = tableDataModel.selectedRows.first {
            let rowIndex = tableDataModel.filteredcellModels.firstIndex(where: { $0.rowID == firstSelectedRowID }) ?? 0
            let rowDataModel = tableDataModel.filteredcellModels[rowIndex]
            
            isRootRow = rowDataModel.rowType.isRow
            parentRowID = rowDataModel.rowType.parentID?.rowID ?? ""
            nestedSchemaKey = rowDataModel.rowType.parentSchemaKey == "" ? rootSchemaKey : rowDataModel.rowType.parentSchemaKey
        }
        
        let result = tableDataModel.documentEditor?.bulkEditForNested(changes: columnIDChanges,
                                                                      selectedRows: tableDataModel.selectedRows,
                                                                      fieldIdentifier: tableDataModel.fieldIdentifier,
                                                                      parentRowId: parentRowID,
                                                                      nestedKey: nestedSchemaKey,
                                                                      rootSchemaKey: rootSchemaKey,
                                                                      isRootRow: isRootRow,
                                                                      fieldvalue: tableDataModel.valueToValueElements ?? [])
        DispatchQueue.main.sync {
            if let result = result {
                self.tableDataModel.valueToValueElements = result.0
                for (key, value) in result.1 {
                    self.rowToValueElementMap[key] = value
                }
            }
        }
    }
    
    fileprivate func makeChangeDict(_ newChanges: inout [String : [String : ValueUnion]], _ columnIDChanges: [String : ValueUnion], _ tableColumns: [FieldTableColumn], rowIndexMap: [String: Int], tableDataModel: TableDataModel) {
        for rowId in tableDataModel.selectedRows {
            guard let rowIndex = rowIndexMap[rowId] else { continue }
            let rowDataModel = tableDataModel.filteredcellModels[rowIndex]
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
    
    fileprivate func updateBulkLocalCellModels(_ tableColumns: [FieldTableColumn], _ newChanges: inout [String : [String : ValueUnion]], _ updatedCellModels: inout [RowDataModel], rowIndexMap: [String: Int], tableDataModel: TableDataModel) {

        for rowId in tableDataModel.selectedRows {
            guard let rowIndex = rowIndexMap[rowId] else { continue }
            guard rowIndex < updatedCellModels.count,
                  rowIndex < tableDataModel.filteredcellModels.count else {
                Log("updateBulkLocalCellModels: rowIndex \(rowIndex) out of bounds (rows: \(updatedCellModels.count)) for row \(rowId)", type: .warning)
                continue
            }
            var rowDataModel = tableDataModel.filteredcellModels[rowIndex]
            tableColumns.enumerated().forEach { colIndex, column in
                guard colIndex < rowDataModel.cells.count else {
                    Log("updateBulkLocalCellModels: column index \(colIndex) exceeds cell count \(rowDataModel.cells.count) for row \(rowId)", type: .warning)
                    return
                }
                var cellDataModel = rowDataModel.cells[colIndex].data
                guard let change = newChanges[rowId]?[column.id ?? ""] else { return }
                switch cellDataModel.type {
                case .dropdown:
                    cellDataModel.selectedOptionText =  cellDataModel.options?.filter { $0.id == change.text }.first?.value ?? ""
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
                rowDataModel.cells[colIndex].data = cellDataModel
                rowDataModel.cells[colIndex].id = UUID()
                updatedCellModels[rowIndex] = rowDataModel
            }
        }
    }
    
    @MainActor
    func bulkEdit(changes: [String: ValueUnion]) async {
        if changes.count == 0 { return }
        isBulkLoading = true
        let tableColumns = self.getTableColumnsForSelectedRows()
        // Snapshot on main thread so background block never reads @Published property off-thread.
        let tableDataModel = self.tableDataModel
        let updatedCellModels: [RowDataModel] = await withCheckedContinuation { (cont: CheckedContinuation<[RowDataModel], Never>) in
            dispatchQueue.async { [weak self] in
                guard let self else {
                    cont.resume(returning: [])
                    return
                }

                let rowIndexMap = Dictionary(uniqueKeysWithValues:
                    tableDataModel.filteredcellModels.enumerated().map { ($1.rowID, $0) }
                )

                var newChanges: [String: [String: ValueUnion]] = [:]
                self.makeChangeDict(&newChanges, changes, tableColumns, rowIndexMap: rowIndexMap, tableDataModel: tableDataModel)

                self.updateJSON(newChanges, tableDataModel: tableDataModel)

                var updatedCellModels = tableDataModel.filteredcellModels
                self.updateBulkLocalCellModels(tableColumns, &newChanges, &updatedCellModels, rowIndexMap: rowIndexMap, tableDataModel: tableDataModel)
                cont.resume(returning: updatedCellModels)
            }
        }
        
        self.tableDataModel.filteredcellModels = updatedCellModels
        refreshRowsOnLogic(tableColumns: tableColumns)
        isBulkLoading = false
//        sortRowsIfNeeded()
    }
    
    func refreshRowsOnLogic(tableColumns: [FieldTableColumn]) {
        let rowMap = Dictionary(uniqueKeysWithValues:
            tableDataModel.filteredcellModels.map { ($0.rowID, $0) }
        )
        
        for row in tableDataModel.selectedRows {
            guard let rowDataModel = rowMap[row] else { continue }
            let schemaKey = rowDataModel.rowType.parentSchemaKey == "" ? rootSchemaKey : rowDataModel.rowType.parentSchemaKey
            for tableColumn in tableColumns {
                guard let columnID = tableColumn.id else { continue }
                // Main thread only - the visibility map is read during SwiftUI body evaluation.
                tableDataModel.documentEditor?.updateSchemaVisibilityOnCellChange(collectionFieldID: tableDataModel.fieldIdentifier.fieldID, columnID: columnID, rowID: row, valueElement: rowToValueElementMap[row])
                refreshDependentCellLogic(rowId: row, schemaKey: schemaKey, editedColumnID: columnID)
                refreshFormulas(rowId: row, schemaKey: schemaKey, editedColumnID: columnID)
                if let shouldRefreshSchema = self.tableDataModel.documentEditor?.shouldRefreshSchema(for: self.tableDataModel.fieldIdentifier.fieldID, columnID: columnID), shouldRefreshSchema {
                    refreshCollectionSchema(rowID: row)
                }
            }
        }
    }
    
    func sendEventsIfNeeded() {
        if tableDataModel.mode == .fill {
            tableDataModel.documentEditor?.onChange(fieldIdentifier: tableDataModel.fieldIdentifier)
        }
        tableDataModel.documentEditor?.setOpenNavigationFieldID(nil)
    }
    
    func getFilteredColumns(for schemaKey: String) -> [FieldTableColumn] {
        let tableColumns = tableDataModel.filterTableColumns(key: schemaKey)
        return tableColumns.filter { column in
            switch column.type {
            case .text, .dropdown, .multiSelect, .number, .barcode, .date:
                return true
            default:
                return false
            }
        }
    }
    
    func shouldShowRowAccToFilters(schemaKey: String, row: RowDataModel, tableDataModel: TableDataModel) -> Bool {
        guard !tableDataModel.filterModels.noFilterApplied else {
            return true
        }
        
        let activeSchema = tableDataModel.getActiveFiltersSchemaID() ?? ""
        
        // If the current schema is the one being filtered, apply the filter directly
        if schemaKey == activeSchema {
            return tableDataModel.rowMatchesFilter(row, filters: tableDataModel.getActiveFilters())
        }

        if let chain = tableDataModel.schemaChainMap[activeSchema],
           let index = chain.firstIndex(of: activeSchema) {
            let rightSide = Array(chain[(index+1)...])
            if rightSide.contains(schemaKey) {
                return true
            }
        }
            
        // Otherwise, check if this schema contains the active schema in its descendant chain
        // and if any of its children rows pass the filter
        if let schemaChain = tableDataModel.schemaChainMap[schemaKey], schemaChain.contains(activeSchema) {
            // Look up children from this row and recursively check them
            for childSchemaKey in schemaChain where childSchemaKey != schemaKey {
                let rowSchemaID = RowSchemaID(rowID: row.rowID, schemaID: childSchemaKey)
                if let childRowIDs = parentToChildRowMap[rowSchemaID] {
                    let tableColumns = tableDataModel.filterTableColumns(key: childSchemaKey)
                    for (index, childID) in childRowIDs.enumerated() {
                        guard let childRow = rowToValueElementMap[childID] else { continue }
                        let cellDataModels = tableDataModel.buildAllCellsForNestedRow(tableColumns: tableColumns, childRow, schemaKey: childSchemaKey)
                        let cells: [TableCellModel] = cellDataModels.map { cellData in
                            TableCellModel(
                                rowID: childID,
                                timezoneId: childRow.tz,
                                data: cellData,
                                documentEditor: tableDataModel.documentEditor,
                                fieldIdentifier: tableDataModel.fieldIdentifier,
                                viewMode: .modalView,
                                editMode: tableDataModel.mode,
                                didFocusBlur: { _, _ in },
                                didChange: { _ in }
                            )
                        }
                        let childRowModel = RowDataModel(
                            rowID: childID,
                            cells: cells,
                            rowType: .nestedRow(level: 0, index: index, parentID: row.rowType.parentID, parentSchemaKey: childSchemaKey)
                        )
                        if let shouldShow = tableDataModel.documentEditor?.shouldShowSchema(for: tableDataModel.fieldIdentifier.fieldID, rowSchemaID: RowSchemaID(rowID: row.rowID, schemaID: childSchemaKey)), shouldShow {
                            if shouldShowRowAccToFilters(schemaKey: childSchemaKey, row: childRowModel, tableDataModel: tableDataModel) {
                                return true
                            }
                        }
                    }
                }
            }
            return false
        }

        // If schema is unrelated to the active filtered schema, do not show
        return false
    }
}

extension Array {
    mutating func moveItems(from sourceIndices: [Int], to destinationIndices: [Int]) {
        guard !sourceIndices.isEmpty,
              !destinationIndices.isEmpty,
              sourceIndices.allSatisfy({ 0 <= $0 && $0 < count }) else {
            return
        }

        let sortedSource = sourceIndices.sorted()
        let elements = sortedSource.map { self[$0] }

        for idx in sortedSource.reversed() {
            remove(at: idx)
        }

        let minCount = Swift.min(elements.count, destinationIndices.count)

        for i in 0..<minCount {
            let dest = destinationIndices[i]
            let safeDest = dest < count ? dest : count
            insert(elements[i], at: safeDest)
        }

        if elements.count > destinationIndices.count {

            var insertionIndex = destinationIndices[minCount - 1]
            if insertionIndex >= count { insertionIndex = count - 1 }

            for i in minCount..<elements.count {
                insertionIndex += 1
                if insertionIndex > count { insertionIndex = count }
                insert(elements[i], at: insertionIndex)
            }
        }
    }
}
extension CollectionViewModel {
    /// Merges the change payload into a cached ValueElement, returning the updated row.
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

    /// Updates UI models for a given ValueElement row.
    private func updateUIModels(for rowID: String, schemaID: String, using row: ValueElement) {
        let columns = tableDataModel.filterTableColumns(key: schemaID)
        let cellDataModels = tableDataModel.buildAllCellsForRow(tableColumns: columns, row)
        for cell in cellDataModels {
            let colIndex = columns.firstIndex(where: { $0.id == cell.id }) ?? 0
            tableDataModel.updateCellModelForNested(
                rowId: rowID,
                colIndex: colIndex,
                cellDataModel: cell,
                isBulkEdit: true
            )
            cellDidChange(
                rowId: rowID,
                colIndex: colIndex,
                cellDataModel: cell,
                isNestedCell: true,
                callOnChange: false,
                metadata: row.metadata,
                schemaKey: schemaID
            )
            
        }
    }
    
    func getParenthPath(rowId: String) -> (String, String) {
        let rowDataModel = tableDataModel.filteredcellModels.first { $0.rowID == rowId }
        let parentPath = tableDataModel.documentEditor?.computeParentPath(targetParentId: rowDataModel?.rowType.parentID?.rowID ?? "", nestedKey: rowDataModel?.rowType.parentSchemaKey ?? "", in: [rootSchemaKey : tableDataModel.valueToValueElements ?? []])
        let schemaKey = rowDataModel?.rowType.parentSchemaKey == "" ? rootSchemaKey : rowDataModel?.rowType.parentSchemaKey ?? ""
        return (parentPath ?? "", schemaKey)
    }

    private func makeCellFieldEvent(rowID: String, columnID: String) -> FieldIdentifier? {
        guard !rowID.isEmpty, !columnID.isEmpty else { return nil }
        var fieldEvent = tableDataModel.fieldIdentifier
        fieldEvent.rowIds = [rowID]
        fieldEvent.columnId = columnID
        let (parentPath, _) = getParenthPath(rowId: rowID)
        if !parentPath.isEmpty {
            fieldEvent.parentPath = parentPath
        }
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

}

// MARK: - DocumentEditorDelegate methods
extension CollectionViewModel: DocumentEditorDelegate {

    func decoratorsDidChange() {
        guard let field = tableDataModel.documentEditor?.field(fieldID: tableDataModel.fieldIdentifier.fieldID) else { return }

        // Refresh the entire schema so hasAnyRowDecorators and column decorators stay in sync
        tableDataModel.schema = field.schema ?? [:]
        tableDataModel.valueToValueElements = field.valueToValueElements
        // Row decorators per schema key (local DecoratorLocal cache)
        field.schema?.forEach { key, value in
            tableDataModel.setRowDecorators(value.rowDecorators?.filter { $0.isDisplayable }.map(DecoratorLocal.init(from:)) ?? [], forSchemaKey: key)
        }
        // Update columnsMap for decorators
        self.columnsMap = self.getTableColumns(tableDataModel: self.tableDataModel)
        
        // Update root-level tableColumns (mirrors root schema's columns)
        if let freshRootCols = field.schema?[rootSchemaKey]?.tableColumns {
            for (i, col) in tableDataModel.tableColumns.enumerated() {
                if let freshCol = freshRootCols.first(where: { $0.id == col.id }) {
                    tableDataModel.tableColumns[i].decorators = freshCol.decorators
                }
            }
        }
        buildRowToValueElementMap()
    }

    /// A field outside this collection changed. The maps were already re-resolved by the document editor,
    /// so this only has to invalidate the view — nothing else publishes on this path.
    func cellVisibilityDidChange(columnIDs: Set<String>) {
        guard !columnIDs.isEmpty else { return }
        uuid = UUID()
    }


    func applyRowEditChanges(change: Change) {
        guard let rowID = change.change?["rowId"] as? String,
              let existingRow = rowToValueElementMap[rowID] else {
            Log("RowID not found or no cached ValueElement", type: .warning)
            return
        }
        let associatedSchemaID: String = (change.change?["schemaId"] as? String) ?? ""
        // Merge payload into model
        let merged = mergedRow(from: change, existingRow: existingRow)
        rowToValueElementMap[rowID] = merged
        // Update UI based on merged model
        updateUIModels(for: rowID, schemaID: associatedSchemaID == "" ? rootSchemaKey : associatedSchemaID, using: merged)
        uuid = UUID()
    }

    func decodeParentPath(parentPath: String) -> String? {
        let parts = parentPath.split(separator: ".").map(String.init)
        
        guard parts.count >= 2, parts.count % 2 == 0 else {
            return nil
        }
        
        guard let rootIndex = Int(parts[0]) else {
            return nil
        }
        
        guard let rootElements = tableDataModel.valueToValueElements,
              rootIndex >= 0, rootIndex < rootElements.count else {
            return nil
        }
        
        var currentNode: ValueElement? = rootElements[rootIndex]

        for i in stride(from: 1, to: parts.count - 2, by: 2) {
            let schemaId = parts[i]
            guard let childIndex = Int(parts[i + 1]),
                  let childrenBranch = currentNode?.childrens?[schemaId],
                  childIndex >= 0,
                  let nextNode = childrenBranch.valueToValueElements?[childIndex] else {
                return nil
            }
            currentNode = nextNode
        }

        return currentNode?.id
    }
    
    func insertRow(for change: Change) {
        // Bulk create (v: 2) groups every created row under `change.rows`, with the
        // nested context (`parentPath`/`schemaId`) beside `rows` at the bulk level.
        if let rows = change.change?["rows"] as? [[String: Any]] {
            let schemaID = change.change?["schemaId"] as? String
            let parentPath = change.change?["parentPath"] as? String
            for row in rows {
                insertSingleRow(row: row["row"] as? [String: Any],
                                targetRowIndex: row["targetRowIndex"] as? Int,
                                schemaID: schemaID,
                                parentPath: parentPath)
            }
            return
        }
        // Single-row create (v: 1) carries the row and its context directly in `change`.
        insertSingleRow(row: change.change?["row"] as? [String: Any],
                        targetRowIndex: change.change?["targetRowIndex"] as? Int,
                        schemaID: change.change?["schemaId"] as? String,
                        parentPath: change.change?["parentPath"] as? String)
    }

    private func insertSingleRow(row: [String: Any]?, targetRowIndex: Int?, schemaID: String?, parentPath: String?) {
        let newRow = ValueElement(dictionary: row ?? [:])
        let cellValues = newRow.cells ?? [:]
        let meta = newRow.metadata
        guard let newRowID = newRow.id else { return }
        // Received rows are always applied so offline clients stay in sync; we only warn past maxRows.
        if let schemaID = schemaID, schemaID != "", schemaID != rootSchemaKey {
            let parentID = decodeParentPath(parentPath: parentPath ?? "")
            if !canAddRows(schemaKey: schemaID, parentRowID: parentID) {
                Log("Received row for schema \(schemaID) past its maxRows limit in field \(tableDataModel.fieldIdentifier.fieldID); applying it anyway to stay in sync", type: .warning)
            }
            addRowWithIndex(with: newRowID, and: cellValues, metadata: meta, shouldSendEvent: false, index: targetRowIndex, nestedKey: schemaID, parentRowID: parentID ?? "")
        } else {
            if !canAddRows(schemaKey: rootSchemaKey) {
                Log("Received row for root schema past its maxRows limit in field \(tableDataModel.fieldIdentifier.fieldID); applying it anyway to stay in sync", type: .warning)
            }
            addRowWithIndex(with: newRowID, and: cellValues, metadata: meta, shouldSendEvent: false, index: targetRowIndex)
        }
    }

    func deleteRow(for change: Change) {
        guard let rowID = change.change?["rowId"] as? String
        else {
            Log("RowID not found or no cached ValueElement", type: .error)
            return
        }
        deleteSelectedNestedRow(rowIDs: [rowID], parentRowId: "", nestedKey: "", shouldSendEvent: false)
    }
    
    fileprivate func moveNestedRows(_ targetRowIndex: Int, _ rowIndex: inout Int, _ rowID: String, _ schemaID: String, _ parentID: String) {
        if targetRowIndex > rowIndex {
            while targetRowIndex > rowIndex {
                rowIndex += 1
                self.tableDataModel.valueToValueElements = tableDataModel.documentEditor?.moveNestedRowDown(rowID: rowID,
                                                                                                            fieldIdentifier: tableDataModel.fieldIdentifier,
                                                                                                            rootSchemaKey: rootSchemaKey,
                                                                                                            nestedKey: schemaID,
                                                                                                            parentRowId: parentID,
                                                                                                            shouldSendEvent: false)
                buildRowToValueElementMap()
                if let rowDataModel = tableDataModel.filteredcellModels.first(where: { $0.rowID == parentID }) {
                    if rowDataModel.isExpanded {
                        refreshCollectionSchema(rowID: parentID)
                    }
                }
            }
        } else if targetRowIndex < rowIndex {
            while targetRowIndex < rowIndex {
                rowIndex -= 1
                self.tableDataModel.valueToValueElements = tableDataModel.documentEditor?.moveNestedRowUp(rowID: rowID,
                                                                                                          fieldIdentifier: tableDataModel.fieldIdentifier,
                                                                                                          rootSchemaKey: rootSchemaKey,
                                                                                                          nestedKey: schemaID,
                                                                                                          parentRowId: parentID,
                                                                                                          shouldSendEvent: false)
                buildRowToValueElementMap()
                if let rowDataModel = tableDataModel.filteredcellModels.first(where: { $0.rowID == parentID }) {
                    if rowDataModel.isExpanded {
                        refreshCollectionSchema(rowID: parentID)
                    }
                }
            }
        }
    }
    
    fileprivate func moveRootRows(_ targetRowIndex: Int, _ rowIndex: inout Int, _ rowID: String) {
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
    
    func moveRow(for change: Change) {
        guard let rowID = change.change?["rowId"] as? String else {
            Log("RowID not found or no cached ValueElement", type: .error)
            return
        }
        
        guard let targetRowIndex = change.change?["targetRowIndex"] as? Int else { return }
        
        let parentPath = change.change?["parentPath"] as? String ?? ""
        let parentID = decodeParentPath(parentPath: parentPath) ?? ""
        
        let targetElement = rowToValueElementMap[parentID]
        var rowIndex: Int?
        if let schemaID = change.change?["schemaId"] as? String, schemaID != "", schemaID != rootSchemaKey {
            rowIndex = targetElement?.childrens?[schemaID]?.valueToValueElements?.firstIndex(where: { $0.id == rowID })
            guard var rowIndex = rowIndex else { return }
            moveNestedRows(targetRowIndex, &rowIndex, rowID, schemaID, parentID)
        } else {
            rowIndex = tableDataModel.valueToValueElements?.firstIndex(where: { $0.id == rowID })
            guard var rowIndex = rowIndex else { return }
            moveRootRows(targetRowIndex, &rowIndex, rowID)
        }
    }
}

// `AnyObject` + `{ get set }` are required so clearFocusColumnIfNeeded() (below) can write tableDataModel back.
protocol TableDataViewModelProtocol: AnyObject {
    var tableDataModel: TableDataModel { get set }
    func getParenthPath(rowId: String) -> (String, String)
}

extension TableDataViewModelProtocol {
    
    func clearFocusColumnIfNeeded() {
        if tableDataModel.navigationIntent.focusColumnId != nil {
            tableDataModel.navigationIntent.focusColumnId = nil
        }
    }

    // Parameterless accessors read the @Published `tableDataModel` (main-thread only);
    // the `(for:)` variants take a snapshot and are safe on background queues.
    var decoratorConfig: DecoratorConfig {
        decoratorConfig(for: tableDataModel)
    }

    func decoratorConfig(for tableDataModel: TableDataModel) -> DecoratorConfig {
        tableDataModel.documentEditor?.decoratorConfig ?? DecoratorConfig() // use the parameter, not self.tableDataModel
    }

    func decoratorsCellWidth() -> CGFloat {
        decoratorsCellWidth(for: tableDataModel)
    }

    func decoratorsCellWidth(for tableDataModel: TableDataModel) -> CGFloat {
        DecoratorConfig.rowCellWidth(forVisibleLimit: decoratorConfig(for: tableDataModel).visibleLimitInRows)
    }
}

extension CollectionViewModel {
    //Helper Methods for parentToChildRowMap
    func appendChild(_ childID: String, to parentRowID: String, schemaID: String) {
        let key = RowSchemaID(rowID: parentRowID, schemaID: schemaID)
        var list = parentToChildRowMap[key] ?? []
        if !list.contains(childID) {
            list.append(childID)
            parentToChildRowMap[key] = list
        }
        addNewRowInMap(newRowID: childID, schemaID: schemaID)
    }
    
    func removeChild(_ childID: String, to parentRowID: String, schemaID: String) {
        let key = RowSchemaID(rowID: parentRowID, schemaID: schemaID)
        var list = parentToChildRowMap[key] ?? []
        if let idx = list.firstIndex(of: childID) {
            list.remove(at: idx)
            parentToChildRowMap[key] = list
        }
        removeRowFromMap(rowID: childID, schemaID: schemaID)
    }
    
    func removeRowFromMap(rowID: String, schemaID: String) {
        for id in tableDataModel.schema[schemaID]?.children ?? [] {
            let rowSchemaID = RowSchemaID(rowID: rowID, schemaID: id)
            parentToChildRowMap[rowSchemaID] = nil
        }
    }
    
    func addNewRowInMap(newRowID: String, schemaID: String) {
        for id in tableDataModel.schema[schemaID]?.children ?? [] {
            let rowSchemaID = RowSchemaID(rowID: newRowID, schemaID: id)
            parentToChildRowMap[rowSchemaID] = []
        }
    }
    
    /// Insert a child at a specific index (bounds are clamped)
    func insertChild(_ childID: String, at index: Int, for parentRowID: String, schemaID: String) {
        let key = RowSchemaID(rowID: parentRowID, schemaID: schemaID)
        var list = parentToChildRowMap[key] ?? []
        let clamped = max(0, min(index, list.count))
        list.insert(childID, at: clamped)
        parentToChildRowMap[key] = list
    }

    /// Move a child within its parent's list to a new index (bounds are clamped)
    func moveChild(_ childID: String, to newIndex: Int, for parentRowID: String, schemaID: String) {
        let key = RowSchemaID(rowID: parentRowID, schemaID: schemaID)
        guard var list = parentToChildRowMap[key], let currentIndex = list.firstIndex(of: childID) else { return }
        list.remove(at: currentIndex)
        let clamped = max(0, min(newIndex, list.count))
        list.insert(childID, at: clamped)
        parentToChildRowMap[key] = list
    }
}

// MARK: - Required logic
extension CollectionViewModel {
    func isCellRequired(columnID: String, rowID: String, schemaKey: String) -> Bool {
        guard let documentEditor = tableDataModel.documentEditor else {
            return columnsMap["\(schemaKey)_\(columnID)"]?.required ?? false
        }
        return documentEditor.isCellRequired(
            columnID: columnID,
            fieldID: tableDataModel.fieldIdentifier.fieldID,
            rowID: rowID
        )
    }

    func getProgress(rowId: String) -> (Int, Int) {
        guard let rowCells = tableDataModel.filteredcellModels
            .first(where: { $0.rowID == rowId })?.cells else {
            return (0,0)
        }

        let filledCount = rowCells.filter { cellModel in
            requiredColumnIds.contains(cellModel.data.id) && cellModel.isFilled
        }.count

        return (filledCount, requiredColumnIds.count)
    }
}

// MARK: - Formulas

extension CollectionViewModel {

    /// The evaluated result for one cell, or `nil` when it holds no formula.
    ///
    /// No schema: it is consumed when the value is written, where it picks the resolver,
    /// and row ids are unique across a collection's schemas.
    func formulaValue(columnID: String, rowID: String) -> CellFormulaValue? {
        tableDataModel.documentEditor?.cellFormulaValue(columnID: columnID,
                                                        fieldID: tableDataModel.fieldIdentifier.fieldID,
                                                        rowID: rowID)
    }

    /// Recomputes the formula cells of a row after one of its cells changed.
    func refreshFormulas(rowId: String, schemaKey: String, editedColumnID: String) {
        guard let documentEditor = tableDataModel.documentEditor,
              let row = rowToValueElementMap[rowId] else { return }
        documentEditor.refreshDependentCellFormulas(fieldID: tableDataModel.fieldIdentifier.fieldID,
                                                    schemaID: schemaKey,
                                                    editedColumnID: editedColumnID,
                                                    row: row)
    }
}
