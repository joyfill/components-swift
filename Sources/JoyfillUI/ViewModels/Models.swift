//
//  File.swift
//  
//
//  Created by Vishnu Dutt on 25/11/24.
//

import Foundation
import JoyfillModel

struct PageModel {
    let id: String
    var fields: [FieldListModel]
}

struct FieldListModel: Equatable {
    let fieldIdentifier: FieldIdentifier
    let fieldEditMode: Mode
    var model: FieldListModelType
}

struct RowDataModel: Equatable, Hashable {
    func hash(into hasher: inout Hasher) {
        hasher.combine(rowID)
    }

    static func == (lhs: RowDataModel, rhs: RowDataModel) -> Bool {
        lhs.rowID == rhs.rowID
    }

    let rowID: String
    var cells: [TableCellModel]
    var rowType: RowType
    var isExpanded: Bool = false
    var filledCellCount: Int {
        cells.filter { $0.isFilled }.count
    }
    var rowWidth: CGFloat
    
    init(rowID: String, cells: [TableCellModel], rowType: RowType, isExpanded: Bool = false, rowWidth: CGFloat = 0 ) {
        self.rowID = rowID
        self.cells = cells
        self.rowType = rowType
        self.isExpanded = isExpanded
        self.rowWidth = rowWidth
    }
}

/// Resolved form of a field's or schema's `editability` array.
struct EditabilityFlags {
    let inlineAllowed: Bool
    let formAllowed: Bool

    static let `default` = EditabilityFlags(inlineAllowed: true, formAllowed: true)

    /// An empty or absent array means both surfaces are allowed. Unrecognized values are ignored,
    /// and an array containing only unrecognized values falls back to the default.
    /// Matching is case-sensitive by design: the spec allows only lowercase `inline` and `form`.
    init(rawValues: [String]?) {
        guard let rawValues, !rawValues.isEmpty else {
            self = .default
            return
        }
        let inline = rawValues.contains("inline")
        let form = rawValues.contains("form")
        guard inline || form else {
            self = .default
            return
        }
        self.inlineAllowed = inline
        self.formAllowed = form
    }

    private init(inlineAllowed: Bool, formAllowed: Bool) {
        self.inlineAllowed = inlineAllowed
        self.formAllowed = formAllowed
    }
}

enum RowType: Equatable {
    case row(index: Int)
    case header(level: Int, tableColumns: [FieldTableColumn], schemaKey: String)
    case nestedRow(level: Int, index: Int, parentID: (columnID: String, rowID: String)? = nil, parentSchemaKey: String = "")
    case tableExpander(schemaValue: (String, Schema)? = nil, level: Int, parentID: (columnID: String, rowID: String)? = nil, rowWidth: CGFloat = 0)
    
    var level: Int {
        switch self {
        case .row:
            return 0
        case let .header(level, _, _):
            return level
        case let .nestedRow(level, _, _,_):
            return level
        case let .tableExpander(_, level, _, _):
            return level
        }
    }
    
    var parentSchemaKey: String {
        switch self {
        case .nestedRow(_, _, _, let parentSchemaKey):
            return parentSchemaKey
        default:
            return ""
        }
    }
    
    var width: CGFloat? {
        switch self {
        case .tableExpander(_, _, _, let rowWidth):
            return rowWidth
        default:
            return nil
        }
    }
    
    var parentID: (columnID: String, rowID: String)? {
        switch self {
        case let .nestedRow(_, _, parentID, _):                return parentID
        case let .tableExpander(_, _, parentID, _):            return parentID
        default:
            return nil
        }
    }
    
    var index: Int {
        switch self {
        case .nestedRow(_, index: let index, _, _): return index
        case .row(index: let index):
            return index
        case .header(level: _, tableColumns: _, _):
            return 0
        case .tableExpander(schemaValue: _, level: _, _, _):
            return 0
        }
    }
    
    var isRow: Bool {
        if case .row = self {
            return true
        }
        return false
    }
    
    var isNestedRow: Bool {
        if case .nestedRow = self {
            return true
        }
        return false
    }
    
    static func == (lhs: RowType, rhs: RowType) -> Bool {
        switch (lhs, rhs) {
        case (.row, .row),
             (.header, .header),
             (.nestedRow, .nestedRow),
             (.tableExpander, .tableExpander):
            return lhs.level == rhs.level
        default:
            return false
        }
    }
}

let supportedColumnTypes: [ColumnTypes] = [.text, .image, .dropdown, .block, .date, .number, .multiSelect, .progress, .barcode, .table, .signature]
let collectionSupportedColumnTypes: [ColumnTypes] = [.text, .image, .dropdown, .block, .date, .number, .multiSelect, .barcode, .signature]

extension Array where Element == ValueElement {
    /// Rows that are not soft-deleted — the count the `maxRows` limit is measured against.
    var nonDeletedCount: Int {
        filter { !($0.deleted ?? false) }.count
    }
}

/// Rows that still fit under `maxRows` (`nil` = no limit); `count` is an autoclosure so it's only counted when a limit exists.
func rowCapacity(maxRows: Int?, count: @autoclosure () -> Int) -> Int? {
    guard let maxRows = maxRows else { return nil }
    return max(maxRows - count(), 0)
}


extension FieldTableColumn {
    func getFormat(from tableColumns: [TableColumn]?) -> DateFormatType? {
        return tableColumns?.first(where: { $0.id == self.id })?.format
    }
}

struct TableDataModel {
    let fieldHeaderModel: FieldHeaderModel?
    let mode: Mode
    weak var documentEditor: DocumentEditor?
    let fieldIdentifier: FieldIdentifier
    var decorate: Bool
    let title: String?
    let fieldType: FieldTypes
    var fieldRequired: Bool = false
    var rowOrder: [String]
    var valueToValueElements: [ValueElement]?
    /// Maximum rows allowed for this field. Absent means no limit.
    let maxRows: Int?
    var tableColumns = [FieldTableColumn]()
    var requiredColumnIDs: Set<String> = [] // Table only
    var childrens = [String]()
    var schema: [String : Schema] = [:]
    var fieldPositionSchema: [String : FieldPositionSchema] = [:]
    let fieldPositionTableColumns: [TableColumn]?
    var columnIdToColumnMap: [String: CellDataModel] = [:]
    var schemaChainMap: [String: [String]] = [:]
    /// Keyed by schema key for collections. Tables resolve editability from the field data directly.
    private(set) var collectionEditabilityMap: [String: EditabilityFlags] = [:]
    var tableRowDecorators: [String: [DecoratorLocal]] = [:] // Both Row specific and common row decorators are combined
    var tableCellDecorators: [String: [DecoratorLocal]] = [:] // Both Cell specific and common column decorators are combined
    var tableCommonCellDecorators: [String: [DecoratorLocal]] = [:] // columnId
    private(set) var commonRowDecorators: [String: [DecoratorLocal]] = [:]
    var selectedRows = [String]()
    var cellModels = [RowDataModel]()
    var filteredcellModels = [RowDataModel]()
    var filterModels = [FilterModel]()
    var sortModel = SortModel()
    private(set) var id: String = ""
    var showResetSelectionAlert: Bool = false
    var singleClickRowEdit: Bool = false
    var enableRowDuplicates: Bool = false
    var navigationIntent = NavigationIntent.none
    private var pendingRowID: [String]?
    
    var viewMoreText: String {
        rowOrder.count > 1 ? "+\(rowOrder.count)" : ""
    }
    
    var collectionRowsCount: String {
        nondeletedRowsCount > 1 ? "+\(nondeletedRowsCount)" : ""
    }
    
    var nondeletedRowsCount: Int {
        (valueToValueElements ?? []).nonDeletedCount
    }

    /// Rows that may still be added before hitting `maxRows` (`nil` = no limit).
    var remainingRowCapacity: Int? {
        rowCapacity(maxRows: maxRows, count: nondeletedRowsCount)
    }

    /// Whether `count` more rows fit under `maxRows` (always true when there's no limit).
    func canAddRows(_ count: Int = 1) -> Bool {
        (remainingRowCapacity ?? .max) >= count
    }

    init?(fieldHeaderModel: FieldHeaderModel?,
         mode: Mode,
         documentEditor: DocumentEditor,
         fieldIdentifier: FieldIdentifier) {
        guard let fieldData = documentEditor.field(fieldID: fieldIdentifier.fieldID) else {
            Log("Missing field data for fieldID: \(fieldIdentifier.fieldID)", type: .error)
            return nil
        }
        
        guard let fieldPosition = documentEditor.fieldPosition(fieldID: fieldIdentifier.fieldID) else {
            Log("Missing field position for fieldID: \(fieldIdentifier.fieldID)", type: .error)
            return nil
        }
        self.fieldHeaderModel = fieldHeaderModel
        self.mode = mode
        self.documentEditor = documentEditor
        self.title = fieldData.title
        self.fieldIdentifier = fieldIdentifier
        self.decorate = fieldData.decorate ?? false
        self.rowOrder = fieldData.rowOrder ?? []
        self.valueToValueElements = fieldData.valueToValueElements
        self.maxRows = fieldData.maxRows
        self.fieldPositionTableColumns = fieldPosition.tableColumns
        self.fieldType = fieldData.fieldType
        self.singleClickRowEdit = documentEditor.singleClickRowEdit
        self.enableRowDuplicates = documentEditor.enableRowDuplicates
        self.cleanUpRowOrder()
        if fieldData.fieldType == .collection {
            self.schema = fieldData.schema ?? [:]
            buildFullSchemaChainMap()
            self.fieldPositionSchema = fieldPosition.schema ?? [:]
            fieldData.schema?.forEach { key, value in
                self.collectionEditabilityMap[key] = EditabilityFlags(rawValues: value.editability)
                self.setRowDecorators(value.rowDecorators?.filter { $0.isDisplayable }.map(DecoratorLocal.init(from:)) ?? [], forSchemaKey: key)
                if value.root == true {
                    //Only top level columns
                    self.tableColumns = filterTableColumns(key: key)
                    self.childrens = value.children ?? []
                }
                for (colIndex, column) in filterTableColumns(key: key).enumerated() {
                    let filterModel = FilterModel(colIndex: colIndex, colID: column.id ?? "", type: column.type ?? .unknown, schemaKey: key)
                    self.filterModels.append(filterModel)
                }
            }
            self.fieldRequired = documentEditor.isFieldRequired(fieldID: fieldIdentifier.fieldID)
        } else {
            fieldData.tableColumnOrder?.enumerated().forEach() { colIndex, colID in
                let column = fieldData.tableColumns?.first { $0.id == colID }
                guard documentEditor.shouldShowColumn(columnID: colID, fieldID: fieldIdentifier.fieldID, schemaKey: nil) else { return }
                guard let column = column else { return }
                let filterModel = FilterModel(colIndex: colIndex, colID: colID, type: column.type ?? .unknown)
                self.filterModels.append(filterModel)
                if let columnType = column.type {
                    if supportedColumnTypes.contains(columnType) {
                        tableColumns.append(column)
                        if documentEditor.isColumnRequired(columnID: colID, fieldID: fieldIdentifier.fieldID) {
                            requiredColumnIDs.insert(colID)
                        }
                    }
                }
            }
        }
        setupColumns()
        filterRowsIfNeeded()
        self.id = fieldIdentifier.fieldID + ":" + filterModels.map { $0.colID }.sorted().joined(separator: ",")
        self.setTableRowDecorators(rowDecorators: fieldData.rowDecorators, rows: valueToValueElements ?? [])
    }
    
    mutating func buildFullSchemaChainMap() {
        func dfs(currentKey: String, currentPath: [String], map: inout [String: [String]]) {
            let pathToCurrent = currentPath + [currentKey]
            var result = pathToCurrent

            let children = schema[currentKey]?.children ?? []
            for child in children {
                result.append(child)
                dfs(currentKey: child, currentPath: pathToCurrent, map: &map)
                if let childChain = map[child] {
                    result += childChain.filter { !result.contains($0) }
                }
            }

            map[currentKey] = result
        }

        for (key, value) in schema where value.root == true {
            dfs(currentKey: key, currentPath: [], map: &schemaChainMap)
        }
    }
    
    mutating func cleanUpRowOrder() {
        guard let elements = valueToValueElements, !elements.isEmpty else {
            rowOrder.removeAll()
            return
        }
        
        var existingRowIds = Set<String>()
        existingRowIds.reserveCapacity(elements.count)
        
        for element in elements {
            if element.deleted != true, let id = element.id {
                existingRowIds.insert(id)
            }
        }
        
        rowOrder = rowOrder.filter { existingRowIds.contains($0) }
    }
    
    func shouldShowSchemaAccToFilters(schemaID: String) -> Bool {
        guard !filterModels.noFilterApplied else {
            return true
        }
        let activeFilterSchemaID = getActiveFiltersSchemaID() ?? ""

        // If the current schema is the same as the filter schema, allow
        if schemaID == activeFilterSchemaID {
            return true
        }

        // Check if the schema is in the path of the active filter schema
        if let pathToRoot = schemaChainMap[activeFilterSchemaID] {
            return pathToRoot.contains(schemaID)
        }

        // If no path found, assume not visible
        return false
    }
    
    func filterTableColumns(key: String) -> [FieldTableColumn] {
        // filter TableColumns Based On Supported TableColumn and shouldShowColumn (position hidden + hiddenViews)
        guard let columns = schema[key]?.tableColumns else { return [] }

        return columns.filter { column in
            guard let columnType = column.type,
                  collectionSupportedColumnTypes.contains(columnType),
                  let columnID = column.id else {
                return false
            }
            return documentEditor?.shouldShowColumn(columnID: columnID, fieldID: fieldIdentifier.fieldID, schemaKey: key) ?? true
        }
    }
        
    mutating func filterRowsIfNeeded() {
        if fieldType == .table {
            filteredcellModels = cellModels
        }
        guard !filterModels.noFilterApplied else {
            return
        }
        
        var newFiltered = [RowDataModel]()
        var i = 0
        while i < filteredcellModels.count {
            let row = filteredcellModels[i]
            if row.rowType.isRow {
                let passesFilter = rowMatchesFilter(row, filters: filterModels)
                if passesFilter {
                    newFiltered.append(row)
                    i += 1
                    // Include all nested rows until the next top-level row.
                    while i < filteredcellModels.count, !filteredcellModels[i].rowType.isRow {
                        newFiltered.append(filteredcellModels[i])
                        i += 1
                    }
                } else {
                    // skip this row and all of its nested rows
                    i += 1
                    while i < filteredcellModels.count, !filteredcellModels[i].rowType.isRow {
                        i += 1
                    }
                }
            } else {
                i += 1
            }
        }
        
        filteredcellModels = newFiltered
    }
    
    func getActiveFilters() ->[FilterModel] {
        return filterModels.filter { !$0.filterText.isEmpty }
    }
    
    func getActiveFiltersSchemaID() -> String? {
        return getActiveFilters().first?.schemaKey
    }
    /// Checks if the given schema is the root schema
    private func isRootSchema(_ schemaKey: String) -> Bool {
        return schema[schemaKey]?.root == true
    }
    
    func getTableRowDecorators(forRowID id: String) -> [DecoratorLocal] {
        return tableRowDecorators[id] ?? []
    }
    
    func getTableCellDecorators(rowIds: [String], columnId: String) -> [DecoratorLocal] {
        if rowIds.isEmpty { return [] }
        if rowIds.count == 1, let singleID = rowIds.first {
            let key = "\(singleID)/\(columnId)"
            return tableCellDecorators[key] ?? []
        } else {
            return tableCommonCellDecorators[columnId] ?? []
        }
    }
    
    // Hide decorators in bulk edit if showInBulkForm is false
    func filterDecoratorsForBulkEdit(_ decorators: [DecoratorLocal], selectedRowCount: Int, decoratorConfig: DecoratorConfig) -> [DecoratorLocal] {
        if selectedRowCount > 1 && !decoratorConfig.showInBulkForm {
            return []
        }
        return decorators
    }

    fileprivate mutating func setTableCellDecorators(_ row: ValueElement, _ id: String) {
        for column in tableColumns {
            guard let columnID = column.id else { continue }
            let cellCommonDecorators = column.decorators?.filter({ $0.isDisplayable }).map(DecoratorLocal.init(from:)) ?? []
            let cellSpecificDecorators = row.decorators?.cells[columnID]?
                .filter({ $0.isDisplayable })
                .map(DecoratorLocal.init(from:)) ?? []
            self.tableCommonCellDecorators[columnID] = cellCommonDecorators
            let key = "\(id)/\(columnID)"
            if cellSpecificDecorators.isEmpty {
                self.tableCellDecorators[key] = cellCommonDecorators
            } else {
                self.tableCellDecorators[key] = cellSpecificDecorators
            }
        }
    }
    
    mutating func setTableRowDecorators(rowDecorators: [Decorator]?, rows: [ValueElement]) {
        guard fieldType == .table else { return }
        tableRowDecorators.removeAll()
        tableCellDecorators.removeAll()
        tableCommonCellDecorators.removeAll()

        let nonDeleteRows = rows.filter { !($0.deleted ?? false) }
        for row in nonDeleteRows {
            updateTableRowDecorators(for: row, fieldRowDecorators: rowDecorators)
        }
    }

    mutating func updateTableRowDecorators(for row: ValueElement, fieldRowDecorators: [Decorator]?) {
        guard fieldType == .table, let id = row.id, !(row.deleted ?? false) else { return }
        let rowCommonDecorators = fieldRowDecorators?.filter({ $0.isDisplayable }).map(DecoratorLocal.init(from:)) ?? []
        let rowSpecificDecorators = row.decorators?.all.filter({ $0.isDisplayable }).map(DecoratorLocal.init(from:)) ?? []
        if rowSpecificDecorators.isEmpty {
            self.tableRowDecorators[id] = rowCommonDecorators
        } else {
            self.tableRowDecorators[id] = rowSpecificDecorators
        }
        self.setTableCellDecorators(row, id)
    }
    
    /// Row decorators for the given schema. Table: always returns field-level rowDecorators. Collection: returns cached decorators per schema key (built in init).
    func rowDecorators(forSchemaKey schemaKey: String) -> [DecoratorLocal] {
        if fieldType == .table {
            return []
        }
        return commonRowDecorators[schemaKey] ?? []
    }

    mutating func setRowDecorators(_ decorators: [DecoratorLocal], forSchemaKey schemaKey: String) {
        commonRowDecorators[schemaKey] = decorators
    }

    func hasAnyRowDecorators(schemaKey: String) -> Bool {
        return schema[schemaKey]?.decorate == true
    }

    func editability(forSchemaKey schemaKey: String? = nil) -> EditabilityFlags {
        if fieldType == .collection {
            return collectionEditabilityMap[schemaKey ?? ""] ?? .default
        }
        return EditabilityFlags(rawValues: documentEditor?.field(fieldID: fieldIdentifier.fieldID)?.editability)
    }

    func editModeForGrid(forSchemaKey schemaKey: String? = nil) -> Mode {
        guard mode == .fill else { return .readonly }
        return editability(forSchemaKey: schemaKey).inlineAllowed ? .fill : .readonly
    }

    func canShowSingleClickEditColumn(forSchemaKey schemaKey: String? = nil) -> Bool {
        return singleClickRowEdit && editability(forSchemaKey: schemaKey).formAllowed
    }

    func canShowDuplicateRowMenuItem(forSchemaKey schemaKey: String? = nil) -> Bool {
        return enableRowDuplicates && mode == .fill && editability(forSchemaKey: schemaKey).inlineAllowed
    }

    func canShowEditRowsMenuItem(forSchemaKey schemaKey: String? = nil) -> Bool {
        let flags = editability(forSchemaKey: schemaKey)
        return selectedRows.count == 1 ? flags.formAllowed : flags.inlineAllowed
    }

    /// The text filtering and sorting match against: the evaluated result for a formula
    /// cell, the stored text for every other.
    func searchableText(rowID: String, column: CellDataModel) -> String {
        documentEditor?.cellFormulaValue(columnID: column.id,
                                         fieldID: fieldIdentifier.fieldID,
                                         rowID: rowID)?.text ?? column.title
    }

    func rowMatchesFilter(_ row: RowDataModel, filters: [FilterModel]) -> Bool {
        for filter in filters {
            if filter.filterText.isEmpty {
                continue
            }
            guard row.cells.indices.contains(filter.colIndex) else { continue }
            let column = row.cells[filter.colIndex].data
            let match: Bool
            switch column.type {
            case .text:
                match = searchableText(rowID: row.rowID, column: column).localizedCaseInsensitiveContains(filter.filterText)
            case .dropdown:
                match = (column.defaultDropdownSelectedId ?? "") == filter.filterText
            case .number:
                if let number = column.number, String(number).hasPrefix(filter.filterText) {
                    match = true
                } else {
                    match = false
                }
            case .multiSelect:
                match = column.multiSelectValues?.contains(filter.filterText) ?? false
            case .barcode:
                match = column.title.localizedCaseInsensitiveContains(filter.filterText)
            case .date:
                if filter.filterText == FilterModel.emptyDateSentinel {
                    match = column.date == nil      // empty filter → only rows with no date
                } else if let date = column.date,
                          let filterDate = Double(filter.filterText) {
                    match = date == filterDate
                } else {
                    match = false
                }
            default:
                match = false
            }
            
            if !match {
                return false
            }
        }
        return true
    }

    
    mutating private func setupColumns() {
        guard documentEditor?.field(fieldID: fieldIdentifier.fieldID) != nil else { return }
        
        for fieldTableColumn in self.tableColumns {
            guard let columnId = fieldTableColumn.id else {
                Log("Column ID is missing", type: .error)
                continue
            }
            let optionsLocal = fieldTableColumn.options?.map { option in
                OptionLocal(id: option.id, deleted: option.deleted, value: option.value, color: option.color)
            }
            let optionsMap: [String: OptionLocal] = fieldTableColumn.options?.reduce(into: [String: OptionLocal]()) { dict, option in
                if let id = option.id {
                    dict[id] = OptionLocal(id: option.id, deleted: option.deleted, value: option.value, color: option.color)
                }
            } ?? [:]
            
            let fieldTableColumnLocal = CellDataModel(
                id: columnId,
                defaultDropdownSelectedId: fieldTableColumn.defaultDropdownSelectedId,
                options: optionsLocal,
                optionsMap: optionsMap,
                valueElements: fieldTableColumn.images ?? [],
                type: fieldTableColumn.type,
                title: fieldTableColumn.title,
                number: fieldTableColumn.number,
                decimalPlaces: fieldTableColumn.decimalPlaces,
                date: fieldTableColumn.date,
                format: fieldTableColumn.getFormat(from: fieldPositionTableColumns),
                multiSelectValues: fieldTableColumn.multiSelectValues,
                multi: fieldTableColumn.multi,
                columnFormula: JoyfillDocContext.formulaSource(of: fieldTableColumn.value?.text).map { "=" + $0 })
            columnIdToColumnMap[columnId] = fieldTableColumnLocal
        }
    }
    
    func getDateFormatFromFieldPosition(key: String, columnID: String) -> DateFormatType? {
        let schema = fieldPositionSchema[key]
        return schema?.tableColumns?.first(where: { $0.id == columnID })?.format
    }
    
    
    
    func buildAllCellsForNestedRow(tableColumns: [FieldTableColumn], _ row: ValueElement, schemaKey: String) -> [CellDataModel] {
        var cells: [CellDataModel] = []
        for columnData in tableColumns {
            guard let columnID = columnData.id else {
                Log("Column ID is missing", type: .error)
                continue
            }
            let optionsLocal = columnData.options?.map { option in
                OptionLocal(id: option.id, deleted: option.deleted, value: option.value, color: option.color)
            }
            let valueUnion = row.cells?.first(where: { $0.key == columnID })?.value
            let defaultDropdownSelectedId = valueUnion?.dropdownValue
//            var dateFormat: DateFormatType = .empty
//            if columnData.type == .date {
//                dateFormat = getDateFormatFromFieldPosition(key: schemaKey, columnID: columnData.id ?? "") ?? .empty
//            }
            let optionsMap: [String: OptionLocal] = columnData.options?.reduce(into: [String: OptionLocal]()) { dict, option in
                if let id = option.id {
                    dict[id] = OptionLocal(id: option.id, deleted: option.deleted, value: option.value, color: option.color)
                }
            } ?? [:]
            let selectedOptionText = optionsLocal?.filter{ $0.id == defaultDropdownSelectedId }.first?.value ?? ""
            let columnDataLocal = CellDataModel(id: columnID,
                                                defaultDropdownSelectedId: columnData.defaultDropdownSelectedId,
                                                options: optionsLocal,
                                                optionsMap: optionsMap,
                                                valueElements: columnData.images ?? [],
                                                type: columnData.type,
                                                title: columnData.title,
                                                number: columnData.number,
                                                decimalPlaces: columnData.decimalPlaces,
                                                selectedOptionText: selectedOptionText,
                                                date: columnData.date,
                                                format: DateFormatType(rawValue: columnData.format ?? ""),
                                                multiSelectValues: columnData.multiSelectValues,
                                                multi: columnData.multi,
                                                columnFormula: JoyfillDocContext.formulaSource(of: columnData.value?.text).map { "=" + $0 })
            if let cell = buildCell(data: columnDataLocal, row: row, column: columnID) {
                cells.append(cell)
            }
        }
        return cells
    }

    func buildAllCellsForRow(tableColumns: [FieldTableColumn], _ row: ValueElement) -> [CellDataModel] {
        var cells: [CellDataModel] = []
        for columnData in tableColumns {
            guard let columnID = columnData.id else {
                Log("Column ID is missing in buildAllCellsForRow", type: .error)
                continue
            }
            
            let optionsLocal = columnData.options?.map { option in
                OptionLocal(id: option.id, deleted: option.deleted, value: option.value, color: option.color)
            }
            let optionsMap: [String: OptionLocal] = columnData.options?.reduce(into: [String: OptionLocal]()) { dict, option in
                if let id = option.id {
                    dict[id] = OptionLocal(id: option.id, deleted: option.deleted, value: option.value, color: option.color)
                }
            } ?? [:]
            let valueUnion = row.cells?.first(where: { $0.key == columnID })?.value
            let defaultDropdownSelectedId = valueUnion?.dropdownValue
            
            let selectedOptionText = optionsLocal?.filter{ $0.id == defaultDropdownSelectedId }.first?.value ?? ""
            let columnDataLocal = CellDataModel(id: columnID,
                                                defaultDropdownSelectedId: columnData.defaultDropdownSelectedId,
                                                options: optionsLocal,
                                                optionsMap: optionsMap,
                                                valueElements: columnData.images ?? [],
                                                type: columnData.type,
                                                title: columnData.title,
                                                number: columnData.number,
                                                decimalPlaces: columnData.decimalPlaces,
                                                selectedOptionText: selectedOptionText,
                                                date: columnData.date,
                                                format: columnData.getFormat(from: fieldPositionTableColumns),
                                                multiSelectValues: columnData.multiSelectValues,
                                                multi: columnData.multi,
                                                columnFormula: JoyfillDocContext.formulaSource(of: columnData.value?.text).map { "=" + $0 })
            if let cell = buildCell(data: columnDataLocal, row: row, column: columnID) {
                cells.append(cell)
            }
        }
        return cells
    }
    
    private func buildCell(data: CellDataModel?, row: ValueElement, column: String) -> CellDataModel? {
        var cell = data
        let valueUnion = row.cells?.first(where: { $0.key == column })?.value
        
        switch data?.type {
        case .text:
            cell?.title = valueUnion?.text ?? ""
        case .dropdown:
            cell?.defaultDropdownSelectedId = valueUnion?.dropdownValue
        case .image:
            cell?.valueElements = valueUnion?.valueElements ?? []
        case .block:
            cell?.title = valueUnion?.text ?? ""
        case .date:
            cell?.date = valueUnion?.number
        case .number:
            cell?.number = valueUnion?.number
        case .multiSelect:
            cell?.multiSelectValues = valueUnion?.stringArray
        case .progress:
            cell?.title = valueUnion?.text ?? ""
        case .barcode:
            cell?.title = valueUnion?.text ?? ""
        case .table:
            cell?.multiSelectValues = valueUnion?.stringArray
        case .signature:
            cell?.title = valueUnion?.text ?? ""
        default:
            return nil
        }
        return cell
    }

    mutating func updateCellModel(rowIndex: Int, rowId: String, colIndex: Int, cellDataModel: CellDataModel, isBulkEdit: Bool) {
        var cellModel = cellModels[rowIndex].cells[colIndex]
        cellModel.data = cellDataModel
        cellModels[rowIndex].cells[colIndex] = cellModel
        if isBulkEdit {
            cellModels[rowIndex].cells[colIndex].id = UUID()
        }
    }
    
    mutating func updateCellModelForNested(rowId: String, colIndex: Int, cellDataModel: CellDataModel, isBulkEdit: Bool) {
        // colIndex is ignored; the target cell is resolved by its column id instead.
        guard let index = filteredcellModels.firstIndex(where: { $0.rowID == rowId }),
              let colIndex = filteredcellModels[index].cells.firstIndex(where: { $0.data.id == cellDataModel.id }) else {
            return
        }
        var cellModel = filteredcellModels[index].cells[colIndex]
        cellModel.data = cellDataModel
        filteredcellModels[index].cells[colIndex] = cellModel
        if isBulkEdit {
            filteredcellModels[index].cells[colIndex].id = UUID()
        }
    }
    
    func childrensForRows(_ index: Int, _ rowDataModel: RowDataModel, _ level: Int) -> [Int] {
        var indices: [Int] = []
        for i in index + 1..<filteredcellModels.count {
            let nextRow = filteredcellModels[i]
            
            if nextRow.rowType.level < rowDataModel.rowType.level {
                break
            }
            
            if rowDataModel.rowType == .nestedRow(level: level, index: rowDataModel.rowType.index) {
                //Stop at same level but next index of current nested row
                if nextRow.rowType == .nestedRow(level: rowDataModel.rowType.level, index: rowDataModel.rowType.index + 1) {
                    break
                }
                //Stop if there is an tableExpander of low level
                if nextRow.rowType == .tableExpander(level: rowDataModel.rowType.level - 1) {
                    break
                }
                switch nextRow.rowType {
                case .header, .tableExpander:
                    indices.append(i)
                case .nestedRow(level: let nestedLevel, index: _, _, _):
                    let level = rowDataModel.rowType.level
                    if nestedLevel < level {
                        break
                    } else {
                        indices.append(i)
                    }
                case .row:
                    break
                }
            } else {
                if nextRow.rowType == .row(index: index + 1) {
                    break
                }
                switch nextRow.rowType {
                case .header, .nestedRow, .tableExpander:
                    indices.append(i)
                case .row:
                    break
                }
            }
        }
        return indices
    }
    
    func childrensForASpecificRow(_ index: Int, _ rowDataModel: RowDataModel) -> [Int] {
        var indices: [Int] = []
        
        for i in index + 1..<filteredcellModels.count {
            let nextRow = filteredcellModels[i]
            
            //Stop if find another table expander of same level
            if nextRow.rowType == .tableExpander(level: rowDataModel.rowType.level) {
                break
            }
            //Stop if find nested row of same level
            if nextRow.rowType == .nestedRow(level: rowDataModel.rowType.level, index: rowDataModel.rowType.index) {
                break
            }
            
            if nextRow.rowType.level < rowDataModel.rowType.level {
                break
            }
            
            switch nextRow.rowType {
            case .header, .tableExpander:
                indices.append(i)
            case .nestedRow(level: let nestedLevel, index: _, _, _):
                let level = rowDataModel.rowType.level
                if nestedLevel < level {
                    break
                } else {
                    indices.append(i)
                }
            case .row:
                break
            }
        }
        
        return indices
    }

    var lastRowSelected: Bool {
        let filteredcellModels = self.filteredcellModels.filter({ $0.rowType.isRow })
        return !selectedRows.isEmpty && selectedRows.last == filteredcellModels.last?.rowID
    }
    
    var firstRowSelected: Bool {
        let filteredcellModels = self.filteredcellModels.filter({ $0.rowType.isRow })
        return !selectedRows.isEmpty && selectedRows.first == filteredcellModels.first?.rowID
    }
    
    var firstNestedRowSelected: Bool {
        return !selectedRows.isEmpty && isFirstNestedRow
    }
    
    var isFirstNestedRow: Bool {
        guard let selectedRowID = selectedRows.first, let index = filteredcellModels.firstIndex(where: { $0.rowID == selectedRowID }), index > 0 else {
            return false
        }
        let currentRow = filteredcellModels[index]
        let previousRow = filteredcellModels[index - 1]
        switch previousRow.rowType {
        case .header(level: let level, tableColumns: _, _):
            if level == currentRow.rowType.level {
                return true
            } else {
                return false
            }
            
        default:
            return false
        }
    }
    
    var lastNestedRowSelected: Bool {
        return !selectedRows.isEmpty && isLastNestedRow
    }
    
    var isLastNestedRow: Bool {
        guard let selectedRowID = selectedRows.first,
              let index = filteredcellModels.firstIndex(where: { $0.rowID == selectedRowID }) else {
            return false
        }
        
        let selectedRow = filteredcellModels[index]
        switch selectedRow.rowType {
        case .row(index: _):
            return false
        default:
            break
        }
        let childrenIndices = childrensForRows(index, selectedRow, selectedRow.rowType.level)
        
        // The next row after the current block is at:
        let nextIndex = index + childrenIndices.count + 1
        
        // If there's no next row, then this is the last row.
        guard nextIndex < filteredcellModels.count else {
            return true
        }
        
        let nextRow = filteredcellModels[nextIndex]
        
        switch nextRow.rowType {
        case .nestedRow(level: let nestedLevel, index: _, parentID: _, _):
            return !(nestedLevel == selectedRow.rowType.level)
        default:
            return true
        }
    }
    
    var shouldDisableMoveUp: Bool {
        firstRowSelected || !filterModels.noFilterApplied || sortModel.order != .none || firstNestedRowSelected
    }
    
    var shouldDisableMoveDown: Bool {
        lastRowSelected || !filterModels.noFilterApplied || sortModel.order != .none || lastNestedRowSelected
    }
    
    var shouldDisableMoveUpFilterActive: Bool {
        firstRowSelected || firstNestedRowSelected
    }
    
    var shouldDisableMoveDownFilterActive: Bool {
        lastRowSelected || lastNestedRowSelected
    }
    
    mutating func updateCellModel(rowIndex: Int, colIndex: Int, value: String) {
        var cellModel = cellModels[rowIndex].cells[colIndex]
        cellModel.data.title  = value
        cellModels[rowIndex].cells[colIndex] = cellModel
    }
    
    func getDummyCell(col: Int, selectedOptionText: String = "", empty: Bool) -> CellDataModel? {
        var dummyCell = cellModels.first?.cells[col].data
        dummyCell?.selectedOptionText = selectedOptionText
        if empty {
            dummyCell?.title = ""
            dummyCell?.defaultDropdownSelectedId = nil
            dummyCell?.valueElements = []
            dummyCell?.number = nil
            dummyCell?.date = nil
            dummyCell?.multiSelectValues = nil
        }
        return dummyCell
    }
    
    func getDummyCellForCollectionFilter(column: FieldTableColumn) -> CellDataModel? {
        guard let columnId = column.id else {
            Log("Column ID is missing", type: .error)
            return nil
        }
        let optionsLocal = column.options?.map { option in
            OptionLocal(id: option.id, deleted: option.deleted, value: option.value, color: option.color)
        }
        let optionsMap: [String: OptionLocal] = column.options?.reduce(into: [String: OptionLocal]()) { dict, option in
            if let id = option.id {
                dict[id] = OptionLocal(id: option.id, deleted: option.deleted, value: option.value, color: option.color)
            }
        } ?? [:]
        
        return CellDataModel(
            id: columnId,
            defaultDropdownSelectedId: column.defaultDropdownSelectedId,
            options: optionsLocal,
            optionsMap: optionsMap,
            valueElements: column.images ?? [],
            type: column.type,
            title: column.title,
            number: column.number,
            decimalPlaces: column.decimalPlaces,
            date: column.date,
            format: DateFormatType(rawValue: column.format ?? ""),
            multiSelectValues: column.multiSelectValues,
            multi: column.multi)
    }
    
    func getDummyNestedCell(col: Int, isBulkEdit: Bool, rowID: String) -> CellDataModel? {
        // Find the selected row
        guard let selectedRow = filteredcellModels.first(where: { $0.rowID == rowID }) else {
            Log("getDummyNestedCell: Row not found with ID \(rowID)", type: .warning)
            return nil
        }
        
        // Validate column index to prevent crash
        guard col >= 0, col < selectedRow.cells.count else {
            Log("getDummyNestedCell: Invalid column index \(col) for row \(rowID). Row has \(selectedRow.cells.count) cells but tried to access index \(col)", type: .error)
            return nil
        }
        
        var cell = selectedRow.cells[col].data
        
        if isBulkEdit {
            cell.title = ""
            cell.defaultDropdownSelectedId = nil
            cell.valueElements = []
            cell.number = nil
            cell.date = nil
            cell.multiSelectValues = nil
        }
        
        return cell
    }
    
    func getQuickFieldTableColumn(row: String, col: Int) -> CellDataModel? {
        if rowOrder.isEmpty {
            let columnData = tableColumns
            let column = columnData[col]
            var optionsLocal: [OptionLocal] = []
            for option in column.options ?? []{
                optionsLocal.append(OptionLocal(id: option.id, deleted: option.deleted, value: option.value, color: option.color))
            }
            let optionsMap: [String: OptionLocal] = column.options?.reduce(into: [String: OptionLocal]()) { dict, option in
                if let id = option.id {
                    dict[id] = OptionLocal(id: option.id, deleted: option.deleted, value: option.value, color: option.color)
                }
            } ?? [:]
            guard let columnID = column.id else {
                Log("ColumnID not found", type: .error)
                return nil
            }
            return CellDataModel(id: columnID,
                                 defaultDropdownSelectedId: column.defaultDropdownSelectedId,
                                 options: optionsLocal,
                                 optionsMap: optionsMap,
                                 valueElements: column.images ?? [],
                                 type: column.type,
                                 title: column.title,
                                 number: column.number,
                                 decimalPlaces: column.decimalPlaces,
                                 selectedOptionText: optionsLocal.filter { $0.id == column.defaultDropdownSelectedId }.first?.value ?? "",
                                 date: column.date,
                                 format: column.getFormat(from: fieldPositionTableColumns),
                                 multiSelectValues: column.multiSelectValues,
                                 multi: column.multi)
        }
        guard let rowIndex = rowOrder.firstIndex(of: row) else {
            Log("RowIndex not found", type: .error)
            return nil
        }
        let topLevelCellModelsOnly = cellModels.filter { rowDataModel in
            rowDataModel.rowType.isRow
        }
        guard rowIndex < topLevelCellModelsOnly.count,
              col < topLevelCellModelsOnly[rowIndex].cells.count else {
            Log("Index out of range", type: .error)
            return nil
        }
        return topLevelCellModelsOnly[rowIndex].cells[col].data
    }
    
    
    func getColumnTitle(columnId: String) -> String {
        return columnIdToColumnMap[columnId]?.title ?? ""
    }
    
    func getColumnType(columnId: String) -> ColumnTypes? {
        return columnIdToColumnMap[columnId]?.type
    }
    
    func getColumnFormat(columnId: String) -> DateFormatType? {
        return columnIdToColumnMap[columnId]?.format
    }
    
    mutating func toggleSelectionForCollection(rowID: String) {
        guard let currentRow = filteredcellModels.first(where: { $0.rowID == rowID }) else {
            return
        }
        
        // If no rows are selected yet, simply add the rowID.
        guard let firstSelectedRowID = selectedRows.first, let firstSelectedRow = getRowByID(rowID: firstSelectedRowID) else {
            selectedRows.append(rowID)
            return
        }
        
        // Check if the current row has the same parentID and parentSchemaKey as the first selected row.
        let sameParent = currentRow.rowType.parentID?.rowID == firstSelectedRow.rowType.parentID?.rowID
        let sameSchema = currentRow.rowType.parentSchemaKey == firstSelectedRow.rowType.parentSchemaKey
        
        guard sameParent, sameSchema else {
            // Show alert
            pendingRowID = [rowID]
            showResetSelectionAlert = true
            return
        }
        
        if let index = selectedRows.firstIndex(of: rowID) {
            selectedRows.remove(at: index)
        } else {
            selectedRows.append(rowID)
        }
    }
    
    var hasActiveFilters: Bool {
        return !filterModels.allSatisfy { $0.filterText.isEmpty } || sortModel.order != .none
    }
    
    mutating func toggleSelection(rowID: String) {
        guard let currentRow = filteredcellModels.first(where: { $0.rowID == rowID }) else {
            return
        }
        
        // If no rows are selected yet, simply add the rowID.
        guard let firstSelectedRowID = selectedRows.first, let firstSelectedRow = getRowByID(rowID: firstSelectedRowID) else {
            selectedRows.append(rowID)
            return
        }
        
        // Check if the current row has the same parentID and parentSchemaKey as the first selected row.
        let sameParent = currentRow.rowType.parentID?.rowID == firstSelectedRow.rowType.parentID?.rowID
        let sameSchema = currentRow.rowType.parentSchemaKey == firstSelectedRow.rowType.parentSchemaKey
        
        guard sameParent, sameSchema else {
            // Show alert
            pendingRowID = [rowID]
            showResetSelectionAlert = true
            return
        }
        
        if let index = selectedRows.firstIndex(of: rowID) {
            selectedRows.remove(at: index)
        } else {
            selectedRows.append(rowID)
        }
    }

    
    mutating func confirmResetSelection() {
        if let newRow = pendingRowID {
            selectedRows = newRow
        }
        pendingRowID = nil
        showResetSelectionAlert = false
    }
    
    mutating  func cancelResetSelection() {
        pendingRowID = nil
        showResetSelectionAlert = false
    }
    
    func getRowByID(rowID: String) -> RowDataModel? {
        return filteredcellModels.first { rowDataModel in
            rowDataModel.rowID == rowID
        }
    }
    
    mutating func selectAllRows() {
        let rows = filteredcellModels.filter { $0.rowType.isRow }.compactMap { $0.rowID }
        selectAllRows(rows: rows)
    }
    
    mutating func selectAllRows(rows: [String]) {
        // If no rows are currently selected, simply select all nested rows.
        guard let firstSelectedRowID = selectedRows.first,
              let selectedRow = getRowByID(rowID: firstSelectedRowID) else {
            selectedRows = rows
            return
        }
        
        guard let firstNestedRowID = rows.first,
              let nestedRow = getRowByID(rowID: firstNestedRowID) else {
            selectedRows = rows
            return
        }
        
        let sameParent = nestedRow.rowType.parentID?.rowID == selectedRow.rowType.parentID?.rowID
        let sameSchema = nestedRow.rowType.parentSchemaKey == selectedRow.rowType.parentSchemaKey
        
        if sameParent && sameSchema {
            selectedRows = rows
        } else {
            pendingRowID = rows
            showResetSelectionAlert = true
        }
    }
        
    mutating func selectAllNestedRows(rowID: String) {
        let nestedRows = getAllNestedRowsForRow(rowID: rowID)
        selectAllRows(rows: nestedRows)
    }
    
    func getAllNestedRowsForRow(rowID: String) -> [String] {
        var indices: [String] = []
        if let rowDataModel = getRowByID(rowID: rowID) {
            guard let index = filteredcellModels.firstIndex(of: rowDataModel) else {
                Log(" Could not find row \(rowID) in filteredcellModels", type: .error)
                return []
            }
            
            for i in index..<filteredcellModels.count {
                let nextRow = filteredcellModels[i]
                if nextRow.rowType.isRow {
                    break
                }
                
                if nextRow.rowType.level < rowDataModel.rowType.level {
                    break
                }
                
                switch nextRow.rowType {
                case .header, .tableExpander:
                    break
                case .nestedRow(level: let nestedLevel, index: _, _, _):
                    let level = rowDataModel.rowType.level
                    if nestedLevel != level {
                        break
                    } else {
                        if indices.count > 0 {
                            if nextRow.rowType.parentID?.rowID == getRowByID(rowID: indices[0])?.rowType.parentID?.rowID {
                                if nextRow.rowType.parentSchemaKey == getRowByID(rowID: indices[0])?.rowType.parentSchemaKey  {
                                    indices.append(nextRow.rowID)
                                }
                            }
                        } else {
                            indices.append(nextRow.rowID)
                        }
                    }
                case .row:
                    break
                }
            }
        }
        return indices
    }
    
    mutating func emptySelection() {
        selectedRows = []
    }
    
    var allRowSelected: Bool {
        let validRows = filteredcellModels.filter { $0.rowType.isRow }.compactMap { $0.rowID }
        return !selectedRows.isEmpty && Set(selectedRows) == Set(validRows)
    }

    
    func allNestedRowSelected(rowID: String) -> Bool {
        let nestedRows = getAllNestedRowsForRow(rowID: rowID)
        
        return !selectedRows.isEmpty && Set(nestedRows) == Set(selectedRows)
    }
}

struct CellDataModel: Hashable, Equatable {
    static func == (lhs: CellDataModel, rhs: CellDataModel) -> Bool {
        lhs.uuid == rhs.uuid
    }
    let uuid = UUID()
    let id: String
    var defaultDropdownSelectedId: String?
    let options: [OptionLocal]?
    let optionsMap: [String: OptionLocal]
    var valueElements: [ValueElement]
    let type: ColumnTypes?
    var title: String
    var number: Double?
    var decimalPlaces: Int?
    var selectedOptionText: String?
    var date: Double?
    var format: DateFormatType?
    var multiSelectValues: [String]?
    var multi: Bool?
    var columnFormula: String?

    func hash(into hasher: inout Hasher) {
        hasher.combine(uuid)
    }
    
    var isCellFilled: Bool {
        guard let type = type else { return false }
        switch type {
        case .text, .block, .barcode, .signature:
            return !title.isEmpty || title != ""
        case .number:
            return number != nil
        case .dropdown:
            return !(selectedOptionText?.isEmpty ?? true)
        case .multiSelect:
            return !(multiSelectValues?.isEmpty ?? true)
        case .date:
            return date != nil
        case .image:
            return valueElements.count > 0
        case .progress, .unknown, .table:
            // TODO: Handle it for nested table
            return false
        }
    }
}

struct OptionLocal: Identifiable {
    var id: String?
    var deleted: Bool?
    var value: String?
    var color: String?
}

struct DecoratorLocal {
    var icon: String?
    var label: String?
    var color: String?
    var action: String?

    var isDisplayable: Bool {
        let hasIcon = !(icon?.isEmpty ?? true)
        let hasLabel = !(label?.isEmpty ?? true)
        return hasIcon || hasLabel
    }

    init(icon: String? = nil, label: String? = nil, color: String? = nil, action: String? = nil) {
        self.icon = icon
        self.label = label
        self.color = color
        self.action = action
    }

    init(from decorator: Decorator) {
        self.icon = decorator.icon
        self.label = decorator.label
        self.color = decorator.color
        self.action = decorator.action
    }
}

struct ChartDataModel {
    var fieldIdentifier: FieldIdentifier
    var valueElements: [ValueElement]?
    var chartCoordinates: ChartAxisConfiguration?
    var mode: Mode
    weak var documentEditor: DocumentEditor?
    var fieldHeaderModel: FieldHeaderModel?
}

struct DateTimeDataModel {
    var fieldIdentifier: FieldIdentifier
    var value: ValueUnion?
    var format: DateFormatType?
    var timezoneId: String?
    var fieldHeaderModel: FieldHeaderModel?
}

struct DisplayTextDataModel {
    var displayText: String?
    var fontSize: Double?
    var fontWeight: String?
    var fontColor: String?
    var fontStyle: String?
    var textAlign: String?
    var textDecoration: String?
    var textTransform: String?
    var backgroundColor: String?
    var borderColor: String?
    var borderWidth: Double?
    var borderRadius: Double?
    var padding: Double?
}

struct DropdownDataModel {
    var fieldIdentifier: FieldIdentifier
    var dropdownValue: String?
    var options: [Option]?
    var fieldHeaderModel: FieldHeaderModel?
}

struct ImageDataModel {
    var fieldIdentifier: FieldIdentifier
    var multi: Bool?
    var primaryDisplayOnly: Bool?
    var valueElements: [ValueElement]?
    var mode: Mode
    var fieldHeaderModel: FieldHeaderModel?
}

struct MultiLineDataModel {
    var fieldIdentifier: FieldIdentifier
    var multilineText: String?
    var mode: Mode
    var fieldHeaderModel: FieldHeaderModel?
}

struct MultiSelectionDataModel {
    var fieldIdentifier: FieldIdentifier
    var multi: Bool?
    var options: [Option]?
    var multiSelector: [String]?
    var fieldHeaderModel: FieldHeaderModel?
}

struct NumberDataModel {
    var fieldIdentifier: FieldIdentifier
    var number: Double?
    var decimalPlaces: Int?
    var mode: Mode
    var fieldHeaderModel: FieldHeaderModel?
}

struct RichTextDataModel {
    var text: String?
    var fieldHeaderModel: FieldHeaderModel?
}

struct SignatureDataModel {
    var fieldIdentifier: FieldIdentifier
    var signatureURL: String?
    var fieldHeaderModel: FieldHeaderModel?
    weak var documentEditor: DocumentEditor?
}

struct TextDataModel {
    var fieldIdentifier: FieldIdentifier
    var text: String?
    var mode: Mode
    var fieldHeaderModel: FieldHeaderModel?
}
