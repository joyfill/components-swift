//
//  File.swift
//
//
//  Created by Vishnu Dutt on 05/12/24.
//

import Foundation
import JoyfillModel



// 1. Cache strcture build
// 2. Cache build in init
//   2.1 Wrte a function to check if schema needs to be shown
// 3. Call new API
// 4. Write logic to update the cache
//     on each cell change document editor will Check if needs to update the cache
//      if yes call the 2.1 to check if schema needs to be shown
//      update the cache


public struct RowSchemaID: Hashable {
    public let rowID: String
    public let schemaID: String
    
    public init(rowID: String, schemaID: String) {
        self.rowID = rowID
        self.schemaID = schemaID
    }
}

public struct ColumnSchemaID: Hashable {
    public let columnID: String
    public let schemaID: String?
    
    public init(columnID: String, schemaID: String? = nil) {
        self.columnID = columnID
        self.schemaID = schemaID
    }
}

public struct CollectionSchemaLogic {
    public var showSchemaMap = [RowSchemaID: Bool]()   // RowSchemaID : Bool
}

public struct ColumnLogic {
    public var showColumnMap = [ColumnSchemaID: Bool]()   // ColumnSchemaID : Bool
    public var requiredColumnMap = [ColumnSchemaID: Bool]()  // ColumnSchemaID : Bool
}

public struct CollectionDependency {
    public var columnDependencyMap = [String: Set<String>]() // columnID: Set of SchemaIDs
}

public struct CellID: Hashable {
    public let rowID: String
    public let columnID: String

    public init(rowID: String, columnID: String) {
        self.rowID = rowID
        self.columnID = columnID
    }
}

class ConditionalLogicHandler {
    weak var documentEditor: DocumentEditor!
    var showFieldMap = [String: Bool]()
    private var fieldConditionalDependencyMap = [String: Set<String>]()

    private var showCollectionSchemaMap = [String: CollectionSchemaLogic]() // CollectionFieldID : CollectionSchemaLogic
    private var collectionDependencyMap = [String: CollectionDependency]() // CollectionFieldID : CollectionDependency
    private var showColumnLogicMap = [String: ColumnLogic]() // Table/Collection fieldID : ColumnLogic

    private var cellVisibilityMap = [String: [CellID: Bool]]() // fieldID : (rowID + columnID) : isVisible
    private var cellDependencyMap = [String: [String: Set<String>]]() // fieldID : siblingColumnID : dependent columnIDs
    private var pageFieldCellDependencyMap = [String: [(tableFieldID: String, columnID: String, schemaID: String?)]]() // pageFieldID : dependent (tableFieldID, columnID, schemaID); schemaID is nil for tables
    
    // Is it required? — the answers the UI reads.
    private var requiredFieldMap = [String: Bool]()            // fieldID : isRequired
    private var cellRequiredMap = [String: [CellID: Bool]]()   // fieldID : (rowID + columnID) : isRequired
        
    // Guards all cache access. These maps are read by validate() (which consumers may call off the
    // main thread) and mutated by main-thread edits; concurrent Dictionary access corrupts storage.
    // Recursive so an entry point calling another entry point on the same thread does not deadlock.
    private let cacheLock = NSRecursiveLock()

    /// Thread-safe setter for the field-visibility cache, used by the formula layer.
    func setFieldVisibility(fieldID: String, hidden: Bool) {
        cacheLock.lock(); defer { cacheLock.unlock() }
        showFieldMap[fieldID] = hidden
    }

    init(documentEditor: DocumentEditor) {
        self.documentEditor = documentEditor
        documentEditor.allFields.forEach { field in
            guard let fieldID = field.id else {
                Log("Field ID not found", type: .error)
                return
            }
            showFieldMap[fieldID] = self.shouldShowLocal(fieldID: fieldID)
            requiredFieldMap[fieldID] = self.isRequiredLocal(fieldID: fieldID)

            if field.fieldType == .table {
                buildColumnLogicForTableField(field: field, fieldID: fieldID)
                buildCellLogicForTableField(field: field, fieldID: fieldID)
            } else if field.fieldType == .collection {
                buildDependencyMap(field: field)
                buildCollectionSchemaMap(field: field)
                buildColumnLogicForCollectionField(field: field, fieldID: fieldID)
                buildCellLogicForCollectionField(field: field, fieldID: fieldID)
            }
        }
    }

    private func buildColumnLogicForTableField(field: JoyDocField, fieldID: String) {
        guard let columns = field.tableColumns else { return }
        var columnLogic = ColumnLogic()
        var dependencyMap = [String: Set<String>]()
        for column in columns {
            guard let columnID = column.id else { continue }
            let columnSchemaID = ColumnSchemaID(columnID: columnID)
            columnLogic.showColumnMap[columnSchemaID] = shouldShowColumnLocal(column: column)
            columnLogic.requiredColumnMap[columnSchemaID] = isRequiredLocal(column: column)
            registerColumnDependencies(column: column, parentFieldID: fieldID, dependencyMap: &dependencyMap)
            cellDependencyMap[fieldID] = dependencyMap
        }
        showColumnLogicMap[fieldID] = columnLogic
    }

    private func buildColumnLogicForCollectionField(field: JoyDocField, fieldID: String) {
        guard let schema = field.schema else { return }
        var columnLogic = ColumnLogic()
        var dependencyMap = [String: Set<String>]()
        for (schemaKey, schemaValue) in schema {
            guard let columns = schemaValue.tableColumns else { continue }
            for column in columns {
                guard let columnID = column.id else { continue }
                let columnSchemaID = ColumnSchemaID(columnID: columnID, schemaID: schemaKey)
                columnLogic.showColumnMap[columnSchemaID] = shouldShowColumnLocal(column: column)
                columnLogic.requiredColumnMap[columnSchemaID] = isRequiredLocal(column: column)
                registerColumnDependencies(column: column, parentFieldID: fieldID, dependencyMap: &dependencyMap, schemaKey: schemaKey)
                cellDependencyMap[fieldID] = dependencyMap
            }
        }
        showColumnLogicMap[fieldID] = columnLogic
    }

    private func registerColumnDependencies(column: FieldTableColumn, parentFieldID: String, dependencyMap: inout [String: Set<String>], schemaKey: String? = nil) {
        var conditions = column.logic?.conditions ?? []
        conditions.append(contentsOf: column.requiredLogic?.conditions ?? [])
        conditions.append(contentsOf: column.cellRequiredLogic?.conditions ?? [])
        conditions.append(contentsOf: column.cellVisibilityLogic?.conditions ?? [])
        guard let columnID = column.id else { return }
        
        for condition in conditions {
            if let siblingColumnID = condition.column {
                dependencyMap[siblingColumnID, default: Set()].insert(columnID)
            } else if let dependentFieldID = condition.field {
                var set = fieldConditionalDependencyMap[dependentFieldID] ?? Set()
                set.insert(parentFieldID)
                fieldConditionalDependencyMap[dependentFieldID] = set
                pageFieldCellDependencyMap[dependentFieldID, default: []].append((tableFieldID: parentFieldID, columnID: columnID, schemaID: schemaKey))
            }
        }
    }
    
    private func buildDependencyMap(field: JoyDocField) {
        guard let schema = field.schema, let fieldID = field.id else { return }
        
        var dependencyLogic = CollectionDependency()
        
        for (schemaID, schemaDetails) in schema {
            if let logic = schemaDetails.logic,
               let conditions = logic.schemaConditions {
                
                for condition in conditions {
                    guard let columnID = condition.columnID else { continue }
                    
                    var dependentSchemas = dependencyLogic.columnDependencyMap[columnID] ?? Set<String>()
                    dependentSchemas.insert(schemaID)
                    dependencyLogic.columnDependencyMap[columnID] = dependentSchemas
                }
            }
        }
        
        collectionDependencyMap[fieldID] = dependencyLogic
    }
    
    func buildCollectionSchemaMap(field: JoyDocField) {
        let schema = field.schema ?? [:]
        let rootSchemaKey = schema.first { $0.value.root == true }?.key ?? ""
        let showSchemaMap = buildSchemaMap(valueElements: field.valueToValueElements ?? [], schema: schema, key: rootSchemaKey)
        let collectionSchemaLogic = CollectionSchemaLogic(showSchemaMap: showSchemaMap)
        guard let fieldID = field.id else {
            Log("Field ID not found", type: .error)
            return
        }
        showCollectionSchemaMap[fieldID] = collectionSchemaLogic
    }
    
    func buildSchemaMap(valueElements: [ValueElement], schema: [String: Schema], key: String) -> [RowSchemaID: Bool] {
        var map = [RowSchemaID: Bool]()

        for element in valueElements {
            guard let rowID = element.id else { continue }

            let childrens = element.childrens ?? [:]
            var schemaIDs = schema[key]?.children ?? []
            for childSchemaID in childrens.keys where !schemaIDs.contains(childSchemaID) {
                schemaIDs.append(childSchemaID)
            }

            for schemaID in schemaIDs {
                let rowSchemaID = RowSchemaID(rowID: rowID, schemaID: schemaID)
                map[rowSchemaID] = shouldShow(fullSchema: schema, schemaID: schemaID, valueElement: element)

                if let nested = childrens[schemaID]?.valueToValueElements {
                    let childMap = buildSchemaMap(valueElements: nested, schema: schema, key: schemaID)
                    map.merge(childMap) { (_, new) in new }
                }
            }
        }

        return map
    }

    public func shouldShow(fieldID: String?) -> Bool {
        cacheLock.lock(); defer { cacheLock.unlock() }
        guard let fieldID = fieldID else { return true }
        return showFieldMap[fieldID] ?? true
    }

    public func shouldShow(pageID: String?) -> Bool {
        cacheLock.lock(); defer { cacheLock.unlock() }
        guard let pageID = pageID else { return true }
        guard let page = documentEditor.pagesForCurrentView.first(where: { $0.id == pageID }) else { return true }
        return shouldShow(page: page)
    }
    
    public func shouldShow(columnID: String, fieldID: String, schemaKey: String? = nil) -> Bool {
        cacheLock.lock(); defer { cacheLock.unlock() }
        let columnSchemaID = ColumnSchemaID(columnID: columnID, schemaID: schemaKey)
        return showColumnLogicMap[fieldID]?.showColumnMap[columnSchemaID] ?? true
    }

    func fieldsNeedsToBeRefreshed(fieldID: String) -> [String] {
        cacheLock.lock(); defer { cacheLock.unlock() }
        var refreshFieldIDs = [String]()
        guard let dependentFields = fieldConditionalDependencyMap[fieldID] else { return []}
        // Refresh dependent fields if required
        for dependentFieldId in dependentFields {
            var needsRefresh = false
            if columnsNeedsToRefreshed(dependentFieldId: dependentFieldId) {
                needsRefresh = true
            }
            // Regular field: refresh when field visibility changed
            let shouldShow = shouldShowLocal(fieldID: dependentFieldId)
            if showFieldMap[dependentFieldId] != shouldShow {
                showFieldMap[dependentFieldId] = shouldShow
                needsRefresh = true
            }

            let isRequired = isRequiredLocal(fieldID: dependentFieldId)
            if requiredFieldMap[dependentFieldId] != isRequired {
                requiredFieldMap[dependentFieldId] = isRequired
                needsRefresh = true
            }

            if needsRefresh {
                refreshFieldIDs.append(dependentFieldId)
            }
        }
        return refreshFieldIDs
    }

    func columnsNeedsToRefreshed(dependentFieldId: String) -> Bool {
        guard let field = documentEditor.field(fieldID: dependentFieldId) else { return false }
        switch field.fieldType {
        case .table:
            var hasChange = false
            var columnLogic = showColumnLogicMap[dependentFieldId] ?? ColumnLogic()
            let tableColumns = field.tableColumns ?? []
            for tableColumn in tableColumns {
                guard let columnID = tableColumn.id else { continue }
                let columnSchemaID = ColumnSchemaID(columnID: columnID, schemaID: nil)
                let shouldShowColumn = shouldShowColumnLocal(column: tableColumn)
                if columnLogic.showColumnMap[columnSchemaID] != shouldShowColumn {
                    columnLogic.showColumnMap[columnSchemaID] = shouldShowColumn
                    hasChange = true
                }

                let isRequired = isRequiredLocal(column: tableColumn)
                if columnLogic.requiredColumnMap[columnSchemaID] != isRequired {
                    columnLogic.requiredColumnMap[columnSchemaID] = isRequired
                    hasChange = true
                }
            }
            if hasChange {
                showColumnLogicMap[dependentFieldId] = columnLogic
            }
            return hasChange
        case .collection:
            guard let schema = field.schema else { return false }
            var hasChange = false
            var columnLogic = showColumnLogicMap[dependentFieldId] ?? ColumnLogic()
            for (schemaKey, schemaValue) in schema {
                guard let tableColumns = schemaValue.tableColumns else { continue }
                for tableColumn in tableColumns {
                    guard let columnID = tableColumn.id else { continue }
                    let columnSchemaID = ColumnSchemaID(columnID: columnID, schemaID: schemaKey)
                    let shouldShowColumn = shouldShowColumnLocal(column: tableColumn)
                    if columnLogic.showColumnMap[columnSchemaID] != shouldShowColumn {
                        columnLogic.showColumnMap[columnSchemaID] = shouldShowColumn
                        hasChange = true
                    }

                    let isRequired = isRequiredLocal(column: tableColumn)
                    if columnLogic.requiredColumnMap[columnSchemaID] != isRequired {
                        columnLogic.requiredColumnMap[columnSchemaID] = isRequired
                        hasChange = true
                    }
                }
            }
            if hasChange {
                showColumnLogicMap[dependentFieldId] = columnLogic
            }
            return hasChange
        default:
            return false
        }
    }

    func shouldShow(page: Page?) -> Bool {
        cacheLock.lock(); defer { cacheLock.unlock() }
        guard let page = page else { return true }
        let model = conditionalLogicModel(page: page)
        let lastHiddenState = page.hidden
        guard let model = model, model.itemCount > 1 else {
            if documentEditor.pagesForCurrentView.count > 1 {
                return !(lastHiddenState ?? false)
            } else {
                return true
            }
        }
        return shouldShowItem(model: model, lastHiddenState: lastHiddenState)
    }

    public func shouldShowSchema(for collectionFieldID: String, rowSchemaID: RowSchemaID) -> Bool {
        cacheLock.lock(); defer { cacheLock.unlock() }
        return showCollectionSchemaMap[collectionFieldID]?.showSchemaMap[rowSchemaID] ?? true
    }

    private func shouldShow(fullSchema: [String : Schema]?, schemaID: String, valueElement: ValueElement?) -> Bool {
        guard let fullSchema = fullSchema else { return true }
        let model = conditionalLogicModel(fullSchema: fullSchema, schemaID: schemaID, valueElement: valueElement)
        let lastHiddenState = fullSchema[schemaID]?.hidden
        guard let model = model else {
            return !(lastHiddenState ?? false)
        }
        return shouldShowItem(model: model, lastHiddenState: lastHiddenState)
    }

    private func conditionalLogicModel(page: Page?) -> ConditionalLogicModel? {
        guard let page = page else { return nil }
        guard let logic = page.logic else { return nil }
        guard let conditions = logic.conditions else { return nil }

        let conditionModels = conditions.compactMap { condition ->  ConditionModel? in
            guard let conditionFieldID = condition.field else { return nil }
            guard let conditionField = documentEditor.field(fieldID: conditionFieldID) else { return nil }
            return ConditionModel(fieldValue: conditionField.value, fieldType: FieldTypes(conditionField.type), condition: condition.condition, value: condition.value)
        }
        let logicModel = LogicModel(id: logic.id, action: logic.action, eval: logic.eval, conditions: conditionModels)
        let conditionModel = ConditionalLogicModel(logic: logicModel, isItemHidden: page.hidden, itemCount: documentEditor.pagesForCurrentView.count)
        return conditionModel
    }
    
    private func conditionalLogicModel(column: FieldTableColumn?, isRequired: Bool = false) -> ConditionalLogicModel? {
        guard let column = column else { return nil }
        guard let logic = isRequired ? column.requiredLogic : column.logic else { return nil }
        guard let conditions = logic.conditions else { return nil }

        let conditionModels = conditions.compactMap { condition ->  ConditionModel? in
            guard let conditionFieldID = condition.field else { return nil }
            guard let conditionField = documentEditor.field(fieldID: conditionFieldID) else { return nil }
            return ConditionModel(fieldValue: conditionField.value, fieldType: FieldTypes(conditionField.type), condition: condition.condition, value: condition.value)
        }
        let logicModel = LogicModel(id: logic.id, action: logic.action, eval: logic.eval, conditions: conditionModels)
        let conditionModel = ConditionalLogicModel(logic: logicModel, isItemHidden: column.hidden, itemCount: 0)
        return conditionModel
    }
    
    private func conditionalLogicModel(fullSchema: [String : Schema]?, schemaID: String, valueElement: ValueElement?) -> ConditionalLogicModel? {
        guard let fullSchema = fullSchema else { return nil }
        guard let schema = fullSchema[schemaID] else { return nil }
        guard let logic = schema.logic else { return nil }
        guard let conditions = logic.schemaConditions else { return nil }
        

        let conditionModels = conditions.compactMap { condition ->  ConditionModel? in
            //here we dont have the field we have column id and parent schema key
            //from these we need to extract the cell value
            guard let columnID = condition.columnID else { return nil }
            guard let parentSchemaKey = condition.schema else { return nil }
            let cellType = fullSchema[parentSchemaKey]?.tableColumns?.first(where: { $0.id == columnID })?.type
            
            //here we need the value associated with the column id
            let cellValue = getCellValue(for: columnID, valueElement: valueElement)
            //here we need to pass the cell value and cell type , condition and condition value
            return ConditionModel(fieldValue: cellValue, fieldType: cellType?.toFieldType ?? .unknown, condition: condition.condition, value: condition.value)
        }
        let logicModel = LogicModel(id: logic.id, action: logic.action, eval: logic.eval, conditions: conditionModels)
        let conditionModel = ConditionalLogicModel(logic: logicModel, isItemHidden: schema.hidden, itemCount: 0)
        return conditionModel
    }
    
    private func getCellValue(for columnID: String, valueElement: ValueElement?) -> ValueUnion? {
        guard let valueElement = valueElement else { return nil }
        
        if let cell = valueElement.cells?.first(where: { $0.key == columnID })?.value {
            return cell
        }
        
        return nil
    }

    private func conditionalLogicModel(field: JoyDocField?, isRequired: Bool = false) -> ConditionalLogicModel? {
        guard let field = field else { return nil }
        guard let logic = isRequired ? field.requiredLogic : field.logic else { return nil }
        guard let conditions = logic.conditions else { return nil }

        let conditionModels = conditions.compactMap { condition -> ConditionModel?  in
            guard let fieldID = condition.field else { return nil }
            guard let dependentField = documentEditor.field(fieldID: fieldID) else { return nil }
            guard let dependentFieldID = dependentField.id else {
                Log("Could not find dependent field ID", type: .error)
                return nil
            }

            var allDependentFields: Set<String> = fieldConditionalDependencyMap[dependentFieldID] ?? []
            if !allDependentFields.contains(dependentFieldID) {
                guard let id = field.id else {
                    Log("Could not find field ID", type: .error)
                    return nil
                }
                allDependentFields.insert(id)
                fieldConditionalDependencyMap[dependentFieldID] = allDependentFields
            }
            return ConditionModel(fieldValue: dependentField.value, fieldType: FieldTypes(dependentField.type), condition: condition.condition, value: condition.value)
        }

        let logicModel = LogicModel(id: logic.id, action: logic.action, eval: logic.eval, conditions: conditionModels)
        let conditionModel = ConditionalLogicModel(logic: logicModel, isItemHidden: field.hidden, itemCount: documentEditor.fieldsCount)
        return conditionModel
    }

    private func shouldShowColumnLocal(column: FieldTableColumn) -> Bool {
        if let views = column.hiddenViews, views.contains(ViewType.mobile.rawValue) { return false }
        
        let model = conditionalLogicModel(column: column)
        guard let model = model else {
            return !(column.hidden ?? false)
        }
        return shouldShowItem(model: model, lastHiddenState: column.hidden)
    }

    /// Whether a column is hidden by `hidden`/column `logic` for duplicate-clearing, ignoring `hiddenViews`.
    func isColumnHiddenForDuplicate(column: FieldTableColumn) -> Bool {
        let model = conditionalLogicModel(column: column)
        guard let model = model else {
            return column.hidden ?? false
        }
        return !shouldShowItem(model: model, lastHiddenState: column.hidden)
    }

    private func shouldShowItem(model: ConditionalLogicModel, lastHiddenState: Bool?) -> Bool {
        guard let logic = model.logic else {
            return !(lastHiddenState ?? false)
        }

        if let hidden = lastHiddenState {
            //Hidden is not nil
            if hidden && logic.action == "show" {
                //Hidden is true and action is show
                return self.shoulTakeActionOnThisField(logic: logic)
            } else if !hidden && logic.action == "show" {
                //Hidden is false and action is show
                return true
            } else if hidden && logic.action != "show" {
                //Hidden is true and action is hide
                return false
            } else {
                return !self.shoulTakeActionOnThisField(logic: logic)
            }
        } else {
            //Hidden is nil
            if logic.action == "show" {
                return true
            } else {
                return !self.shoulTakeActionOnThisField(logic: logic)
            }
        }
    }

    private func compareValue(fieldValue: ValueUnion?, condition: ConditionModel, fieldType: FieldTypes) -> Bool {
        switch condition.condition {
        case "=":
            if fieldType == .multiSelect || fieldType == .dropdown {
                if let valueUnion = fieldValue,
                   let selectedArray = valueUnion.stringArray,
                   let conditionText = condition.value?.text {
                    return selectedArray.contains { $0 == conditionText }
                }
            }
            // For number comparison
            if fieldType == .number, let fieldNumber = fieldValue?.number, let conditionNumber = condition.value?.number {
                return fieldNumber == conditionNumber
            }
            // For text comparison
            if let fieldText = fieldValue?.text,
               let conditionText = condition.value?.text {
                return fieldText.lowercased() == conditionText.lowercased()
            }
            return fieldValue == condition.value
        case "!=":
            if fieldType == .multiSelect || fieldType == .dropdown {
                if let valueUnion = fieldValue,
                   let selectedArray = valueUnion.stringArray,
                   let conditionText = condition.value?.text {
                    return !selectedArray.contains { $0 == conditionText }
                }
            }
            // For number comparison
            if fieldType == .number, let fieldNumber = fieldValue?.number, let conditionNumber = condition.value?.number {
                return fieldNumber != conditionNumber
            }
            // For text comparison
            if let fieldText = fieldValue?.text,
               let conditionText = condition.value?.text {
                return fieldText.lowercased() != conditionText.lowercased()
            }
            return fieldValue != condition.value
        case "?=":
            guard let fieldValue = fieldValue else {
                return false
            }
            if let fieldValueText = fieldValue.text?.lowercased(),
               let conditionValueText = condition.value?.text?.lowercased() {
                return fieldValueText.contains(conditionValueText)
            } else {
                return false
            }
        case ">":
            guard let fieldValue = fieldValue else {
                return false
            }
            if let fieldValueNumber = fieldValue.number, let conditionValueNumber = condition.value?.number {
                return fieldValueNumber > conditionValueNumber
            } else {
                return false
            }
        case "<":
            guard let fieldValue = fieldValue else {
                return false
            }
            if let fieldValueNumber = fieldValue.number, let conditionValueNumber = condition.value?.number {
                return fieldValueNumber < conditionValueNumber
            } else {
                return false
            }
        case "null=":
            if fieldType == .multiSelect || fieldType == .dropdown {
                if let valueUnion = fieldValue,
                   let selectedArray = valueUnion.stringArray {
                    return selectedArray.isEmpty || selectedArray.allSatisfy { $0.isEmpty }
                }
            }
            if let fieldValueText = fieldValue?.text {
                return fieldValueText.isEmpty
            } else if fieldValue?.number == nil {
                return true
            } else {
                return false
            }
        case "*=":
            if fieldType == .multiSelect || fieldType == .dropdown {
                if let valueUnion = fieldValue,
                   let selectedArray = valueUnion.stringArray {
                    return !(selectedArray.isEmpty || selectedArray.allSatisfy { $0.isEmpty })
                }
            }
            if let fieldValueText = fieldValue?.text {
                return !fieldValueText.isEmpty
            } else if fieldValue?.number == nil{
                return false
            } else {
                return true
            }

        default:
            return false
        }
    }

    func shoulTakeActionOnThisField(logic: LogicModel) -> Bool {
        guard let conditions = logic.conditions else {
            return false
        }

        var conditionsResults: [Bool] = []

        for condition in conditions {
            let isValueMatching = compareValue(fieldValue: condition.fieldValue, condition: condition, fieldType: condition.fieldType)
            conditionsResults.append(isValueMatching)
        }
        if conditionsResults.isEmpty {
            return false
        }
        if logic.eval == "and" {
            return conditionsResults.allSatisfy { $0 }
        } else {
            return conditionsResults.contains { $0 }
        }
    }

    func shouldShowLocal(fieldID: String?) -> Bool {
        guard let fieldID = fieldID else { return true }
        guard let field = documentEditor.field(fieldID: fieldID) else { return true }
        if documentEditor.isFieldForceHiddenByView(field: field) {
            return false
        }
        let model = conditionalLogicModel(field: field)
        let lastHiddenState = field.hidden
        guard let model = model, model.itemCount > 1 else {
            return !(lastHiddenState ?? false)
        }
        return shouldShowItem(model: model, lastHiddenState: lastHiddenState)
    }

    func updateSchemaVisibility(collectionFieldID: String, columnID: String, rowID: String, valueElement: ValueElement?) {
        cacheLock.lock(); defer { cacheLock.unlock() }
        guard let dependencyLogic = collectionDependencyMap[collectionFieldID], let affectedSchemas = dependencyLogic.columnDependencyMap[columnID] else { return }
        
        guard let field = documentEditor.field(fieldID: collectionFieldID) else { return }
                
        for schemaID in affectedSchemas {
            let rowSchemaID = RowSchemaID(rowID: rowID, schemaID: schemaID)
            
            let newhiddenState = shouldShow(
                fullSchema: field.schema,
                schemaID: schemaID,
                valueElement: valueElement
            )
            
            let lastHiddenState = showCollectionSchemaMap[collectionFieldID]?.showSchemaMap[rowSchemaID]
            
            if lastHiddenState != newhiddenState {
                showCollectionSchemaMap[collectionFieldID]?.showSchemaMap[rowSchemaID] = newhiddenState
            }
        }
    }
    
    func updateShowCollectionSchemaMap(collectionFieldID: String, rowID: String, valueElement: ValueElement?) {
        cacheLock.lock(); defer { cacheLock.unlock() }
        var collectionLogic = showCollectionSchemaMap[collectionFieldID] ?? CollectionSchemaLogic()
        
        guard let field = documentEditor.field(fieldID: collectionFieldID) else { return }
        
        for (childSchemaID, _) in valueElement?.childrens ?? [:] {
            let rowSchemaID = RowSchemaID(rowID: rowID, schemaID: childSchemaID)
            let shouldBeShown = shouldShow(
                fullSchema: field.schema,
                schemaID: childSchemaID,
                valueElement: valueElement
            )
            collectionLogic.showSchemaMap[rowSchemaID] = shouldBeShown
        }
        
        showCollectionSchemaMap[collectionFieldID] = collectionLogic
    }
    
    func shouldRefreshSchema(for collectionFieldID: String, columnID: String) -> Bool {
        cacheLock.lock(); defer { cacheLock.unlock() }
        return collectionDependencyMap[collectionFieldID]?.columnDependencyMap.keys.contains(columnID) ?? false
    }
}

extension ColumnTypes {
    var toFieldType: FieldTypes {
        FieldTypes(rawValue: self.rawValue) ?? .unknown
    }
}

// MARK: - Cell logic (visibility + required)

extension ConditionalLogicHandler {
    func buildCellLogicForTableField(field: JoyDocField, fieldID: String) {
        guard let columns = field.tableColumns else { return }

        cellVisibilityMap[fieldID] = [:]
        for row in field.valueToValueElements ?? [] {
            updateCellLogicForRow(fieldID: fieldID, columns: columns, row: row)
        }
    }

    func buildCellLogicForCollectionField(field: JoyDocField, fieldID: String) {
        guard let schema = field.schema else { return }

        cellVisibilityMap[fieldID] = [:]
        let rootSchemaKey = schema.first { $0.value.root == true }?.key ?? ""
        buildCellLogicForSchemaRows(fieldID: fieldID, schema: schema, valueElements: field.valueToValueElements ?? [], schemaKey: rootSchemaKey)
    }

    private func buildCellLogicForSchemaRows(fieldID: String, schema: [String: Schema], valueElements: [ValueElement], schemaKey: String) {
        guard let columns = schema[schemaKey]?.tableColumns else { return }
        for element in valueElements {
            updateCellLogicForRow(fieldID: fieldID, columns: columns, row: element)
            for (childSchemaID, child) in element.childrens ?? [:] {
                buildCellLogicForSchemaRows(fieldID: fieldID, schema: schema, valueElements: child.valueToValueElements ?? [], schemaKey: childSchemaID)
            }
        }
    }

    func addCellLogicForNewRow(fieldID: String, schemaID: String? = nil, row: ValueElement) {
        cacheLock.lock(); defer { cacheLock.unlock() }
        guard let columns = tableColumns(fieldID: fieldID, schemaID: schemaID) else { return }
        updateCellLogicForRow(fieldID: fieldID, columns: columns, row: row)
    }

    private func tableColumns(fieldID: String, schemaID: String?) -> [FieldTableColumn]? {
        guard let field = documentEditor.field(fieldID: fieldID) else { return nil }
        if let schemaID = schemaID {
            return field.schema?[schemaID]?.tableColumns
        }
        return field.tableColumns
    }

    private func updateCellLogicForRow(fieldID: String, columns: [FieldTableColumn], row: ValueElement) {
        for column in columns {
            guard column.id != nil else { continue }
            updateCellVisibility(fieldID: fieldID, columns: columns, column: column, row: row)
            _ = updateCellRequired(fieldID: fieldID, columns: columns, column: column, row: row)
        }
    }

    /// The only place a cell's visibility is computed and stored in `cellVisibilityMap`;
    /// returns `true` if the value changed. When the column carries `cellVisibilityLogic` the logic's
    /// action decides per row (show -> visible when matched, hide -> visible when not matched); the
    /// static `cellsHidden` baseline applies only to columns without logic.
    @discardableResult
    private func updateCellVisibility(fieldID: String, columns: [FieldTableColumn], column: FieldTableColumn, row: ValueElement) -> Bool {
        guard let rowID = row.id, let columnID = column.id else { return false }
        let cellID = CellID(rowID: rowID, columnID: columnID)

        let newValue: Bool
        if let cellLogic = column.cellVisibilityLogic, let action = cellLogic.action {
            let model = cellLogicModel(logic: cellLogic, columns: columns, row: row)
            let matched = shoulTakeActionOnThisField(logic: model)
            newValue = (action == "hide") ? !matched : matched
        } else {
            newValue = !(column.cellsHidden ?? false)
        }

        let didChange = cellVisibilityMap[fieldID]?[cellID] != newValue
        cellVisibilityMap[fieldID, default: [:]][cellID] = newValue
        return didChange
    }

    func removeCellLogicForRow(fieldID: String, rowID: String) {
        cacheLock.lock(); defer { cacheLock.unlock() }
        cellVisibilityMap[fieldID] = cellVisibilityMap[fieldID]?.filter { $0.key.rowID != rowID }
        cellRequiredMap[fieldID] = cellRequiredMap[fieldID]?.filter { $0.key.rowID != rowID }
    }

    func removeCellLogicForRows(fieldID: String, rowIDs: Set<String>) {
        cacheLock.lock(); defer { cacheLock.unlock() }
        cellVisibilityMap[fieldID] = cellVisibilityMap[fieldID]?.filter { !rowIDs.contains($0.key.rowID) }
        cellRequiredMap[fieldID] = cellRequiredMap[fieldID]?.filter { !rowIDs.contains($0.key.rowID) }
    }

    func shouldShowCell(fieldID: String, columnID: String, rowID: String) -> Bool {
        cacheLock.lock(); defer { cacheLock.unlock() }
        let cellID = CellID(rowID: rowID, columnID: columnID)
        return cellVisibilityMap[fieldID]?[cellID] ?? true
    }

    func hasCellDependents(fieldID: String, editedColumnID: String) -> Bool {
        cacheLock.lock(); defer { cacheLock.unlock() }
        return cellDependencyMap[fieldID]?[editedColumnID] != nil
    }

    func refreshCellLogic(forChangedField fieldID: String) -> [String: Set<String>] {
        cacheLock.lock(); defer { cacheLock.unlock() }
        guard let refs = pageFieldCellDependencyMap[fieldID] else { return [:] }
        var changedColumnsByTable = [String: Set<String>]()
        for ref in refs {
            guard let field = documentEditor.field(fieldID: ref.tableFieldID) else { continue }
            if let schemaID = ref.schemaID {
                guard let columns = field.schema?[schemaID]?.tableColumns,
                      let column = columns.first(where: { $0.id == ref.columnID }) else { continue }
                for row in rowsForCollectionSchema(field: field, schemaID: schemaID) {
                    if updateCellVisibility(fieldID: ref.tableFieldID, columns: columns, column: column, row: row) {
                        changedColumnsByTable[ref.tableFieldID, default: []].insert(ref.columnID)
                    }
                    if updateCellRequired(fieldID: ref.tableFieldID, columns: columns, column: column, row: row) {
                        changedColumnsByTable[ref.tableFieldID, default: []].insert(ref.columnID)
                    }
                }
            } else {
                guard let columns = field.tableColumns,
                      let column = columns.first(where: { $0.id == ref.columnID }) else { continue }
                for row in field.valueToValueElements ?? [] {
                    if updateCellVisibility(fieldID: ref.tableFieldID, columns: columns, column: column, row: row) {
                        changedColumnsByTable[ref.tableFieldID, default: []].insert(ref.columnID)
                    }
                    if updateCellRequired(fieldID: ref.tableFieldID, columns: columns, column: column, row: row) {
                        changedColumnsByTable[ref.tableFieldID, default: []].insert(ref.columnID)
                    }
                }
            }
        }
        return changedColumnsByTable
    }

    private func rowsForCollectionSchema(field: JoyDocField, schemaID: String) -> [ValueElement] {
        guard let schema = field.schema else { return [] }
        let rootSchemaKey = schema.first { $0.value.root == true }?.key ?? ""
        var rows = [ValueElement]()
        collectRows(valueElements: field.valueToValueElements ?? [], schemaKey: rootSchemaKey, targetSchemaID: schemaID, into: &rows)
        return rows
    }

    private func collectRows(valueElements: [ValueElement], schemaKey: String, targetSchemaID: String, into rows: inout [ValueElement]) {
        for element in valueElements {
            if schemaKey == targetSchemaID {
                rows.append(element)
            }
            for (childSchemaID, child) in element.childrens ?? [:] {
                collectRows(valueElements: child.valueToValueElements ?? [], schemaKey: childSchemaID, targetSchemaID: targetSchemaID, into: &rows)
            }
        }
    }
}

extension ConditionalLogicHandler {
    // MARK: - Effective-required computation
    public func isFieldRequired(fieldID: String) -> Bool {
        cacheLock.lock(); defer { cacheLock.unlock() }
        return requiredFieldMap[fieldID] ?? false
    }

    public func isColumnRequired(columnID: String, fieldID: String, schemaKey: String? = nil) -> Bool {
        cacheLock.lock(); defer { cacheLock.unlock() }
        let columnSchemaID = ColumnSchemaID(columnID: columnID, schemaID: schemaKey)
        return showColumnLogicMap[fieldID]?.requiredColumnMap[columnSchemaID] ?? false
    }
    
    public func isCellRequired(columnID: String, fieldID: String, rowID: String) -> Bool {
        cacheLock.lock(); defer { cacheLock.unlock() }
        let cellID = CellID(rowID: rowID, columnID: columnID)
        return cellRequiredMap[fieldID]?[cellID] ?? false
    }

    private func isRequiredLocal(fieldID: String?) -> Bool {
        guard let fieldID = fieldID else { return true }
        guard let field = documentEditor.field(fieldID: fieldID) else { return true }
        let model = conditionalLogicModel(field: field, isRequired: true)
        let lastRequiredState = field.required ?? false
        guard let model = model, let logic = model.logic, let action = logic.action else {
            return lastRequiredState
        }
        return applyAction(action, matched: self.shoulTakeActionOnThisField(logic: logic), lastRequiredState: lastRequiredState)
    }

    private func isRequiredLocal(column: FieldTableColumn) -> Bool {
        let model = conditionalLogicModel(column: column, isRequired: true)
        let lastRequiredState = column.required ?? false
        
        guard let model = model, let logic = model.logic, let action = logic.action else {
            return lastRequiredState
        }
        
        return applyAction(action, matched: self.shoulTakeActionOnThisField(logic: logic), lastRequiredState: lastRequiredState)
    }

    private func applyAction(_ action: String, matched: Bool, lastRequiredState: Bool) -> Bool {
        switch action {
        case "enforce": return matched ? true : lastRequiredState
        case "unenforce": return matched ? false : lastRequiredState
        default: return lastRequiredState
        }
    }
    
    private func updateCellRequired(fieldID: String, columns: [FieldTableColumn], column: FieldTableColumn, row: ValueElement) -> Bool {
        guard let rowID = row.id, let columnID = column.id else { return false }
        let cellID = CellID(rowID: rowID, columnID: columnID)

        let columnRequired = isRequiredLocal(column: column)
        let newValue: Bool
        if let cellLogic = column.cellRequiredLogic, let action = cellLogic.action {
            let model = cellLogicModel(logic: cellLogic, columns: columns, row: row)
            newValue = applyAction(action, matched: shoulTakeActionOnThisField(logic: model), lastRequiredState: columnRequired)
        } else {
            newValue = columnRequired
        }

        let didChange = cellRequiredMap[fieldID]?[cellID] != newValue
        cellRequiredMap[fieldID, default: [:]][cellID] = newValue
        return didChange
    }
    
    private func cellLogicModel(logic: Logic, columns: [FieldTableColumn], row: ValueElement) -> LogicModel {
        let conditionModels = (logic.conditions ?? []).compactMap { condition -> ConditionModel? in
            if let siblingColumnID = condition.column {
                let columnType = columns.first(where: { $0.id == siblingColumnID })?.type?.toFieldType ?? .unknown
                let cellValue = row.cells?[siblingColumnID]
                return ConditionModel(fieldValue: cellValue, fieldType: columnType, condition: condition.condition, value: condition.value)
            } else if let conditionFieldID = condition.field,
                      let conditionField = documentEditor.field(fieldID: conditionFieldID) {
                return ConditionModel(fieldValue: conditionField.value, fieldType: FieldTypes(conditionField.type), condition: condition.condition, value: condition.value)
            }
            return nil
        }
        return LogicModel(id: logic.id, action: logic.action, eval: logic.eval, conditions: conditionModels)
    }
    
    func refreshDependentCellLogic(fieldID: String, schemaID: String? = nil, editedColumnID: String, row: ValueElement) {
        cacheLock.lock(); defer { cacheLock.unlock() }
        // either cell visibility changed or cell requiredness changed
        guard let dependentColumns = cellDependencyMap[fieldID]?[editedColumnID],
              let columns = tableColumns(fieldID: fieldID, schemaID: schemaID) else { return }
        for columnID in dependentColumns {
            guard let column = columns.first(where: { $0.id == columnID }) else { continue }
            updateCellVisibility(fieldID: fieldID, columns: columns, column: column, row: row)
            _ = updateCellRequired(fieldID: fieldID, columns: columns, column: column, row: row)
        }
    }
}
