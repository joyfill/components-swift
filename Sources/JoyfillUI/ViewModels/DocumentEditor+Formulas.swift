//
//  DocumentEditor+Formulas.swift
//  Joyfill
//
//  Created by Vishnu Dutt on 21/04/25.
//
import JoyfillModel

extension DocumentEditor: JoyDocProvider {
    func allFormulas() -> [JoyfillModel.Formula] {
        document.formulas
    }

    func allFormulsFields() -> [JoyfillModel.JoyDocField] {
        allFields.filter { $0.formulas != nil }
    }

    func setFieldHidden(_ hidden: Bool, for identifier: String) {
        guard let field = fieldMap[identifier] else {
            return
        }
        conditionalLogicHandler.setFieldVisibility(fieldID: field.id!, hidden: hidden)
        refreshField(fieldId: field.id!)
    }

    public func updateValue(for identifier: String, value: JoyfillModel.ValueUnion) {
        guard let field = fieldMap[identifier] else {
            return
        }
        var value = value
        if field.fieldType == .dropdown {
            if let optionID = field.options?.first(where: { $0.value == value.text })?.id {
                value = .string(optionID)
            }
        }
        if field.fieldType == .multiSelect {
            if let multiselectValues = value.multiSelector {
                var optionIDs: [String] = []
                for value in multiselectValues {
                    if let optionID = field.options?.first(where: { $0.value == value })?.id {
                        optionIDs.append(optionID)
                    }
                }
                if !optionIDs.isEmpty {
                    value = .array(optionIDs)
                }
            }
        }
        updateValue(for: identifier, value: value, shouldCallOnChange: true)
    }
    
    func updateValue(for identifier: String, value: JoyfillModel.ValueUnion? = nil, shouldCallOnChange: Bool, chartData: ChartData? = nil) {
        guard var field = fieldMap[identifier] else {
            return
        }
        guard let fieldID = field.id else { return }
        if let value = value {
            field.value = value
        }
        if let chartData = chartData {
            if let v = chartData.xTitle { field.xTitle = v }
            if let v = chartData.yTitle { field.yTitle = v }
            if let v = chartData.xMin   { field.xMin   = v }
            if let v = chartData.xMax   { field.xMax   = v }
            if let v = chartData.yMin   { field.yMin   = v }
            if let v = chartData.yMax   { field.yMax   = v }
        }
        // Sync rowOrder from the result so the table renders in the formula's output order.
        // A cleared table has no rows, so drop the stale order instead of keeping it (the grid rebuilds from it).
        if value != nil, field.fieldType == .table {
            if let elements = field.value?.valueElements {
                field.rowOrder = elements.compactMap { $0.id }
            } else if field.value?.isEmpty ?? false {
                field.rowOrder = []
            }
        }
        fieldMap[fieldID] = field
        // A whole-value replacement invalidates every row's result.
        if value != nil, field.fieldType == .table || field.fieldType == .collection {
            joyDocContext?.rebuildFormulaValues(fieldID: fieldID)
        }
        refreshField(fieldId: fieldID)
        refreshDependent(for: fieldID)
        // refreshField rebuilds the model but not the live view model, so push the new rows to the grid.
        if value != nil, field.fieldType == .table || field.fieldType == .collection {
            // Initialize cell-visibility for the formula's new rows so a cellsHidden column doesn't leak onto them.
            if field.fieldType == .table {
                conditionalLogicHandler.buildCellLogicForTableField(field: field, fieldID: fieldID)
            }
            delegateMap[fieldID]?.value?.reloadFromModel()
        }

        if shouldCallOnChange {
            handleFieldsOnChange(fieldIdentifier: getFieldIdentifier(for: fieldID), currentField: field)
        }

        if joyDocContext != nil {
            self.joyDocContext.updateDependentFormulas(forFieldIdentifier: identifier)
        }
    }
}
