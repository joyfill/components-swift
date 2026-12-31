import Foundation
import JoyfillModel
import JoyfillFormulas

/// Protocol that provides access to JoyDoc data without direct dependency
protocol JoyDocProvider: AnyObject {
    func field(fieldID: String?) -> JoyDocField?
    func allFormulsFields() -> [JoyDocField]
    var allFields: [JoyDocField] { get }
    func allFormulas() -> [Formula]
    func updateValue(for identifier: String, value: ValueUnion)
    func setFieldHidden(_ hidden: Bool, for identifier: String)
}

/// Application-level implementation of EvaluationContext that resolves references against a JoyDoc
/// This implementation handles the requirements outlined in the Reference Resolution PRD.
class JoyfillDocContext: EvaluationContext {
    private weak var docProvider: JoyDocProvider?
    private var temporaryVariables: [String: FormulaValue] = [:]
    
    // Add shared UTC date formatter
    private lazy var utcDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        return formatter
    }()
    
    /// Formulas by id, built once per context; assumes the context is recreated whenever document.formulas changes (page duplication does).
    private lazy var formulasByID: [String: Formula] = {
        var map: [String: Formula] = [:]
        for formula in docProvider?.allFormulas() ?? [] {
            if let id = formula.id, map[id] == nil { map[id] = formula }
        }
        return map
    }()

    // Properties for formula dependencies
    private var formulaCache: [String: FormulaValue] = [:]
    private var dependencyGraph: [String: Set<String>] = [:]  // field -> fields it depends on
    private var evaluationInProgress: Set<String> = []  // For circular dependency detection
    private let parser = Parser()
    private let evaluator = Evaluator()

    // MARK: Table cell formulas (see the extension at the end of this file)

    /// Per-table column metadata, built once from the column definitions.
    internal var tableSetups: [String: TableCellFormulaSetup] = [:]
    /// Cells currently being evaluated, so a cell that reads itself is caught rather than
    /// recursing forever. Same idea as `evaluationInProgress`, one level down.
    internal var cellsInProgress: Set<CellID> = []
    /// Cell results for the current `store` pass, with the cells each read; `nil` outside one.
    internal var cellValuesInPass: [CellID: (result: Result<FormulaValue, FormulaError>, reads: Set<CellID>)]?
    /// Cells read by each evaluation in progress, innermost last.
    internal var cellReadsInProgress: [Set<CellID>] = []
    /// Table-cell evaluator; adds the single-read text-to-number function.
    private let cellEvaluator = Evaluator(functionRegistry: JoyfillDocContext.cellFunctionRegistry())
    /// Parsed cell formulas, keyed by field and formula text. The key is the text
    /// itself, so this can never go stale — it only avoids re-parsing the same string.
    internal var cellASTs: [String: [String: ASTNode]] = [:]

    /// Evaluated cell results, per field. Row ids are unique across a collection's
    /// schemas, so a read needs no schema — only a write, which picks the resolver.
    private var cellResults: [String: [CellID: CellFormulaValue]] = [:]

    /// Initialize with a JoyDocProvider instance
    /// - Parameter docProvider: The provider to resolve references against
    init(docProvider: JoyDocProvider) {
        self.docProvider = docProvider
        buildDependencyGraph()
        evaluateAllFormulas()
        buildTableFormulaCache()
    }

    /// Builds the column metadata and evaluates every formula cell, so a result is there
    /// before anything asks for it — including rows nothing has built cells for yet, such
    /// as a collapsed nested table.
    ///
    /// Doing it here is also what keeps the document off the background queue a collection
    /// builds its cells on: afterwards `tableSetup` is a pure cache read.
    private func buildTableFormulaCache() {
        for field in docProvider?.allFields ?? []
        where field.fieldType == .table || field.fieldType == .collection {
            guard let fieldID = field.id else { continue }
            // Cell formulas are Wisdom-only. Without `formulaEngine: "wisdom"`, skip the
            // setup entirely so legacy Excel-style cells are never evaluated — leaving
            // `tableSetup` absent also no-ops every incremental store/refresh path.
            guard field.formulaEngine?.lowercased() == "wisdom" else { continue }
            // Table columns are displayed in tableColumnOrder, which can differ from
            // their storage order. Use that same order for spreadsheet references.
            let columns = field.tableColumns
            let orderedColumns = field.tableColumnOrder.map { order in
                order.compactMap { columnID in
                    columns?.first(where: { $0.id == columnID })
                }
            } ?? columns
            cacheTableSetup(fieldID: fieldID, schemaID: nil, columns: orderedColumns)
            for (schemaID, schema) in field.schema ?? [:] {
                cacheTableSetup(fieldID: fieldID, schemaID: schemaID, columns: schema.tableColumns)
            }
            let rootSchemaID = field.schema?.first(where: { $0.value.root == true })?.key
            evaluateRows(field.valueToValueElements ?? [], fieldID: fieldID, schemaID: rootSchemaID)
        }
    }

    /// Rebuilds one field's results. The cache is otherwise kept a row at a time, so a
    /// whole-value replacement would leave old rows stale and new ones empty.
    func rebuildFormulaValues(fieldID: String) {
        guard let field = docProvider?.field(fieldID: fieldID),
              field.fieldType == .table || field.fieldType == .collection else { return }
        cellResults[fieldID] = nil
        let rootSchemaID = field.schema?.first(where: { $0.value.root == true })?.key
        evaluateRows(field.valueToValueElements ?? [], fieldID: fieldID, schemaID: rootSchemaID)
    }

    /// A collection nests rows under a schema key per level, so this recurses.
    private func evaluateRows(_ rows: [ValueElement], fieldID: String, schemaID: String?) {
        for row in rows where !(row.deleted ?? false) {
            storeFormulaValues(fieldID: fieldID, schemaID: schemaID, row: row)
            for (childSchemaID, children) in row.childrens ?? [:] {
                evaluateRows(children.valueToValueElements ?? [], fieldID: fieldID, schemaID: childSchemaID)
            }
        }
    }

    /// Column letters are positional, so every schema needs its own resolver and key.
    private func setupKey(fieldID: String, schemaID: String?) -> String {
        schemaID.map { "\(fieldID)\u{1}\($0)" } ?? fieldID
    }

    /// Resolve a reference string against the JoyDoc
    /// - Parameter name: Reference string (e.g., "fieldIdentifier", "fruits[0]", "user.name")
    /// - Returns: Result containing the resolved FormulaValue or an error
    public func resolveReference(_ name: String) -> Result<FormulaValue, FormulaError> {
        // First check temporary variables (for lambda parameters)
        if let tempValue = resolveTemporaryVariable(name) {
            return .success(tempValue)
        }
        
        // Detect if this is a complex reference by checking for dots or brackets
        let isComplexReference = name.contains(".") || name.contains("[")
        
        if isComplexReference {
            // Complex reference like "fruits[selectedIndex]", "user.name", "matrix[row][col]"
            let pathComponents = name.split(separator: ".").map(String.init)
            return resolveComplexFieldReference(pathComponents)
        } else {
            // Simple reference like "fieldName", "self", "current", "this"
            return resolveSimpleFieldReference(name)
        }
    }
    
    /// Provides access to cached formula values for introspection
    /// - Parameter identifier: Field identifier
    /// - Returns: Cached formula value if available
    public func getCachedFormulaValue(for identifier: String) -> FormulaValue? {
        return formulaCache[identifier]
    }
    
    /// Clears formula cache to force re-evaluation
    public func clearFormulaCache() {
        formulaCache.removeAll()
    }
    
    /// Clears cached value for specific field and its dependents
    /// - Parameter identifier: Field identifier whose cache should be cleared
    public func clearCacheForField(_ identifier: String) {
        // Clear the field's own cache
        formulaCache.removeValue(forKey: identifier)
        
        // Clear cache for all fields that depend on this field
        for (dependentField, dependencies) in dependencyGraph {
            if dependencies.contains(identifier) {
                formulaCache.removeValue(forKey: dependentField)
            }
        }
    }
    
    /// Updates the value of a field and clears related caches
    /// - Parameters:
    ///   - identifier: Field identifier
    ///   - value: New value for the field
    public func updateFieldValue(identifier: String, value: ValueUnion) {
        // Update the field value through the provider
        docProvider?.updateValue(for: identifier, value: value)
        
        // Clear related caches
        clearCacheForField(identifier)
    }
    
    /// Gets all field identifiers that have dependencies
    /// - Returns: Array of field identifiers with formula dependencies
    public func getFieldsWithDependencies() -> [String] {
        return Array(dependencyGraph.keys)
    }
    
    /// Gets direct dependencies of a field
    /// - Parameter identifier: Field identifier
    /// - Returns: Set of field identifiers that this field depends on
    public func getDependencies(for identifier: String) -> Set<String> {
        return dependencyGraph[identifier] ?? Set()
    }

    /// Creates a new context with added temporary variable
    /// - Parameters:
    ///   - name: Variable name
    ///   - value: Variable value
    /// - Returns: A new context with the variable added
    public func contextByAdding(variable name: String, value: FormulaValue) -> EvaluationContext {
        // Create a lightweight wrapper instead of a new JoyfillDocContext to avoid infinite recursion
        return TemporaryVariableContext(
            baseContext: self,
            additionalVariables: [name: value]
        )
    }
    
    // MARK: - Private Helper Methods
    
    private func resolveTemporaryVariable(_ name: String) -> FormulaValue? {
        // Check if name has braces
        let key = name.hasPrefix("{") && name.hasSuffix("}") 
                  ? String(name.dropFirst().dropLast()) 
                  : name
        
        return temporaryVariables[key]
    }
    
    /// Gets the applied formula for a field, if it exists
    private func getFormulaForField(_ field: JoyDocField) -> (formulaString: String, key: String)? {
        // Check if this field has any applied formulas
        guard let appliedFormulas = field.formulas, !appliedFormulas.isEmpty else {
            return nil
        }
        
        // Get the first applied formula (we assume one formula per field for now)
        let appliedFormula = appliedFormulas[0]
        
        // Get the formula ID and key
        guard let formulaId = appliedFormula.formula, let key = appliedFormula.key else {
            return nil
        }
        
        // Look up the actual formula by ID
        guard let formula = formulasByID[formulaId] else {
            return nil
        }
        
        // Return the formula string and the target key
        return (formulaString: formula.expression ?? "", key: key)
    }
    
    private func resolveSimpleFieldReference(_ identifier: String) -> Result<FormulaValue, FormulaError> {
        // Handle special self-reference keywords
        if identifier == "self" || identifier == "current" || identifier == "this" {
            // Map self-reference keywords to specific field patterns
            let fieldName = identifier + "Value"
            
            guard let field = docProvider?.field(fieldID: fieldName) else {
                return .failure(.invalidReference("Field with identifier '\(fieldName)' not found for '\(identifier)' reference"))
            }
            
            let result = convertFieldValueToFormulaValue(field.resolvedValue)
            return result
        }
        
        // Search the fields for a matching identifier
        guard let field = docProvider?.field(fieldID: identifier) else {
            return .failure(.invalidReference("Field with identifier '\(identifier)' not found"))
        }
        
        // Check if it's a formula field
        if let formulaInfo = getFormulaForField(field) {
            // Check for cached value
            if let cachedValue = formulaCache[identifier] {
                return .success(cachedValue)
            }
            
            // Check for circular dependency
            if evaluationInProgress.contains(identifier) {
                return .failure(.circularReference("Circular dependency detected for field '\(identifier)'"))
            }

            // Mark this field as currently being evaluated
            evaluationInProgress.insert(identifier)
            
            // Evaluate the formula
            let parseResult = parser.parse(formula: formulaInfo.formulaString)
            
            switch parseResult {
            case .success(let ast):
                let result = evaluator.evaluate(node: ast, context: self)
                // Remove from in-progress set
                evaluationInProgress.remove(identifier)
                
                // Cache the result if successful
                if case .success(let value) = result {
                    formulaCache[identifier] = value
                    return result
                } else {
                    let defaultValue = getDefaultFormulaValue(for: field.fieldType)
                    formulaCache[identifier] = defaultValue
                    return .success(defaultValue)
                }
            case .failure(let error):
                // Remove from in-progress set
                evaluationInProgress.remove(identifier)
                return .failure(error)
            }
        }
        
        // Not a formula field, handle based on field type
        if field.fieldType == JoyfillModel.FieldTypes.collection {
            // For collection fields, use our specialized resolution that adds children property
            return resolveCollectionReference(field, pathComponents: [])
        } else if field.fieldType == JoyfillModel.FieldTypes.chart {
            // For chart fields, use our specialized resolution that structures lines and points
            return resolveChartReference(field, pathComponents: [])
        } else {
            // For other field types, return the stored value
            let result = convertFieldValueToFormulaValue(field.resolvedValue)
            return result
        }
    }

    private func resolveComplexFieldReference(_ pathComponents: [String]) -> Result<FormulaValue, FormulaError> {
        // Parsing logic for complex field references
        // Starting point is usually a field identifier
        let firstComponent = pathComponents[0]

        // Check if the first component contains array indexing syntax
        var fieldIdentifier = firstComponent
        let remainingPath = Array(pathComponents.dropFirst())

        // If the first component has array indexing like "fruits[0]" or "matrix[1][2]"
        if firstComponent.contains("[") && firstComponent.contains("]") {
            // Extract the base field name from something like "fruits[0]" or "matrix[1][2]"
            if let bracketIndex = firstComponent.firstIndex(of: "[") {
                fieldIdentifier = String(firstComponent[..<bracketIndex])

                // Extract and split multiple array index parts like [1][2]
//                let indexComponents = splitArrayIndexes(indexPart)
//                remainingPath = indexComponents + remainingPath
            }
        }

        guard let field = docProvider?.field(fieldID: fieldIdentifier) else {
            return .failure(.invalidReference("Field with identifier '\(fieldIdentifier)' not found"))
        }

        // Handle different reference patterns based on the field type
        if field.fieldType == JoyfillModel.FieldTypes.table {
            // Handle table-specific reference patterns
            return resolveTableReference(field, pathComponents: remainingPath)
        } else if field.fieldType == JoyfillModel.FieldTypes.collection {
            // Handle collection-specific reference patterns with nested children support
            return resolveCollectionReference(field, pathComponents: remainingPath)
        } else if field.fieldType == JoyfillModel.FieldTypes.chart {
            // Handle chart-specific reference patterns with lines and points
            return resolveChartReference(field, pathComponents: remainingPath)
        } else if !remainingPath.isEmpty {
            // This could be a property access or array index reference

            // First, resolve the base field value
            let baseValueUnion = field.resolvedValue
            let baseValue = convertFieldValueToFormulaValue(baseValueUnion)
            
            guard case .success(let formulaValue) = baseValue else {
                return baseValue
            }

            // Process the remainder of the path
            return resolvePathOnValue(formulaValue, path: remainingPath)
        }

        // For single component without indexing, fallback to simple resolution
        return resolveSimpleFieldReference(fieldIdentifier)
    }

    private func parseComplexReference(_ name: String) -> (baseFieldId: String, remainingPath: [String]) {
        var baseFieldId = ""
        var remainingPath: [String] = []
        
        // Handle different types of complex references
        if name.contains("[") {
            // Array access like "fruits[selectedIndex]" or "matrix[row][col]"
            if let firstBracket = name.firstIndex(of: "[") {
                baseFieldId = String(name[..<firstBracket])
                let indexPart = String(name[firstBracket...])
                remainingPath = parseArrayIndexes(indexPart)
            }
        } else if name.contains(".") {
            // Property access like "user.name" or "user.address.city"
            let components = name.split(separator: ".").map(String.init)
            baseFieldId = components[0]
            remainingPath = Array(components.dropFirst())
        }
        
        return (baseFieldId, remainingPath)
    }
    
    private func parseArrayIndexes(_ indexString: String) -> [String] {
        var components: [String] = []
        var current = indexString
        
        while !current.isEmpty {
            if let startIndex = current.firstIndex(of: "["),
               let endIndex = current.firstIndex(of: "]") {
                // Extract the content between brackets
                let nextIndex = current.index(after: startIndex)
                let indexContent = String(current[nextIndex..<endIndex])
                components.append("[\(indexContent)]")
                
                // Move past this bracket pair
                let afterBracket = current.index(after: endIndex)
                current = afterBracket < current.endIndex ? String(current[afterBracket...]) : ""
            } else {
                break // No more brackets
            }
        }
        
        return components
    }
    
    /// Resolves a path on a value (for property access and array indexing)
    private func resolvePathOnValue(_ value: FormulaValue, path: [String]) -> Result<FormulaValue, FormulaError> {
        var currentValue = value
        
        for component in path {
            // Check if this is a pure array index reference: [index] (without property name)
            if component.hasPrefix("[") && component.hasSuffix("]") {
                // Extract index from [index]
                let indexStr = String(component.dropFirst().dropLast()) // Remove [ and ]
                
                // Parse the index
                if let index = Int(indexStr) {
                    // Access array by index
                    guard case .array(let array) = currentValue else {
                        return .failure(.invalidReference("Cannot index a non-array value"))
                    }
                    
                    guard index >= 0 && index < array.count else {
                        return .failure(.invalidReference("Array index out of bounds: \(index)"))
            }
                    
                    currentValue = array[index]
                } else {
                    // Try to resolve it as a dynamic index reference
                    let dynamicIndexResult = resolveReference(indexStr)
                    
                    guard case .success(let indexValue) = dynamicIndexResult,
                          case .number(let indexNumber) = indexValue,
              indexNumber.truncatingRemainder(dividingBy: 1) == 0 else {
                        return .failure(.invalidReference("Invalid array index: \(indexStr)"))
        }
        
                    let index = Int(indexNumber)
                    
                    guard case .array(let array) = currentValue else {
                        return .failure(.invalidReference("Cannot index a non-array value"))
                    }
                    
                    guard index >= 0 && index < array.count else {
                        return .failure(.invalidReference("Array index out of bounds: \(index)"))
            }
                    
                    currentValue = array[index]
                }
            }
            // Check if this is an array index reference with property: component[index]
            else if component.contains("[") && component.hasSuffix("]") {
                let parts = component.split(separator: "[", maxSplits: 1)
                if parts.count == 2 {
                    let arrayName = String(parts[0])
                    var indexStr = String(parts[1])
                    indexStr.removeLast() // Remove the closing "]"
                    
                    // If we're accessing a property first
                    if !arrayName.isEmpty {
                        // Access the property
                        guard case .dictionary(let dict) = currentValue,
                              let propValue = dict[arrayName] else {
                            return .failure(.invalidReference("Property '\(arrayName)' not found"))
                }
                        currentValue = propValue
                    }
                    
                    // Parse the index
                    if let index = Int(indexStr) {
                        // Access array by index
                        guard case .array(let array) = currentValue else {
            return .failure(.invalidReference("Cannot index a non-array value"))
        }
                        
                        guard index >= 0 && index < array.count else {
                            return .failure(.invalidReference("Array index out of bounds: \(index)"))
                        }
                        
                        currentValue = array[index]
                    } else {
                        // Try to resolve it as a dynamic index reference
                        let dynamicIndexResult = resolveReference(indexStr)
                        
                        guard case .success(let indexValue) = dynamicIndexResult,
                              case .number(let indexNumber) = indexValue,
                              indexNumber.truncatingRemainder(dividingBy: 1) == 0 else {
                            return .failure(.invalidReference("Invalid array index: \(indexStr)"))
        }
        
                        let index = Int(indexNumber)
                        
                        guard case .array(let array) = currentValue else {
                            return .failure(.invalidReference("Cannot index a non-array value"))
                        }
                        
                        guard index >= 0 && index < array.count else {
                            return .failure(.invalidReference("Array index out of bounds: \(index)"))
                        }
                        
                        currentValue = array[index]
                    }
                } else {
                    return .failure(.invalidReference("Invalid array index syntax: \(component)"))
        }
            } else {
                // Check if it's a plain numeric index (e.g., "0", "1", "2")
                if let index = Int(component) {
                    // Access array by index
                    guard case .array(let array) = currentValue else {
                        return .failure(.invalidReference("Cannot index a non-array value with index '\(component)'"))
                    }
                    
                    guard index >= 0 && index < array.count else {
                        return .failure(.invalidReference("Array index out of bounds: \(index)"))
                    }
                    
                    currentValue = array[index]
                } else {
                    // Regular property access
                    guard case .dictionary(let dict) = currentValue,
                          let propValue = dict[component] else {
                        return .failure(.invalidReference("Property '\(component)' not found"))
                    }
                    currentValue = propValue
                }
            }
        }
        
        return .success(currentValue)
    }
    
    private func resolveTableReference(_ field: JoyDocField, pathComponents: [String]) -> Result<FormulaValue, FormulaError> {
        // Get the resolved value (already filtered for deleted rows and with proper defaults)
        guard let resolvedValueUnion = field.resolvedValue else {
            return .failure(.invalidReference("Field '\(field.id ?? "unknown")' has no value"))
        }
        
        let resolvedValue = convertValueUnionToFormulaValue(resolvedValueUnion)
        guard case .array(let valueElements) = resolvedValue else {
            return .failure(.invalidReference("Field '\(field.id ?? "unknown")' is not a valid table"))
        }
        
        // If no further path components, return the entire collection
        if pathComponents.isEmpty {
            // Data is already filtered and processed in resolvedValue
            return .success(.array(valueElements))
        }
        
        // The next component could be:
        // 1. A numeric index (for specific row) - supports products.0.price syntax
        // 2. A column name/ID (for all values in that column) - supports products.price syntax
        
        let nextComponent = pathComponents[0]
        
        // Check if it's a numeric index (e.g., products.0.price)
        if let index = Int(nextComponent), index >= 0, index < valueElements.count {
            // Handle {fieldName.index} or {fieldName.index.columnName}
            if pathComponents.count == 1 {
                // Return the entire row as a dictionary: products.0
                return .success(valueElements[index])
            } else if pathComponents.count >= 2 {
                // Handle: products.0.price or products.0.tags.0
                let columnIdentifier = pathComponents[1]
                
                guard case .dictionary(let rowDict) = valueElements[index] else {
                    return .failure(.invalidReference("Row at index \(index) is not a valid dictionary"))
                }
                
                // First try to find by exact column ID match
                if let cellValue = rowDict[columnIdentifier] {
                    // If we have more path components (e.g., products.0.tags.0), handle nested access
                    if pathComponents.count > 2 {
                        let remainingPath = Array(pathComponents.dropFirst(2))
                        return resolvePathOnValue(cellValue, path: remainingPath)
                    } else {
                        // Simple cell access: products.0.price
                        return .success(cellValue)
                    }
                } else {
                    // Try to find by column title
                    if let matchingColumn = field.tableColumns?.first(where: { column in
                        column.title.lowercased() == columnIdentifier.lowercased()
                    }),
                    let columnId = matchingColumn.id,
                    let cellValue = rowDict[columnId] {
                        if pathComponents.count > 2 {
                            let remainingPath = Array(pathComponents.dropFirst(2))
                            return resolvePathOnValue(cellValue, path: remainingPath)
                        } else {
                            return .success(cellValue)
                        }
                    }
                    
                    // Cell not found, return default value based on column type
                    if let tableColumn = field.tableColumns?.first(where: { $0.id == columnIdentifier || $0.title.lowercased() == columnIdentifier.lowercased() }),
                       let columnType = tableColumn.type {
                        return .success(getDefaultFormulaValue(for: columnType))
                    } else {
                        // Column definition not found, return string default
                        return .success(.string(""))
                    }
                }
            }
        }
        
        // Check if it's a column name/ID (for all values in that column) - e.g., products.price
        let columnIdentifier = nextComponent
        
        // Find the column by ID or title
        var foundColumnId: String? = nil
        
        // First, check if it's a direct column ID match
        if field.tableColumns?.contains(where: { $0.id == columnIdentifier }) == true {
            foundColumnId = columnIdentifier
        } else {
            // Try to find by column title
            foundColumnId = field.tableColumns?.first(where: { column in
                column.title.lowercased() == columnIdentifier.lowercased()
            })?.id
        }
        
        guard let columnId = foundColumnId else {
            // Column not found, return appropriate default value
            // Since we don't know the column type, return empty string as a reasonable default
            return .success(.string(""))
        }

        if pathComponents.count == 1 {
            // Get all values from this column: products.price
            var columnValues: [FormulaValue] = []
            
            // Process all elements (deleted rows already filtered out in resolvedValue)
            for element in valueElements {
                guard case .dictionary(let rowDict) = element else {
                    // If row is not a dictionary, use default value
                    if let tableColumn = field.tableColumns?.first(where: { $0.id == columnId }),
                       let columnType = tableColumn.type {
                        columnValues.append(getDefaultFormulaValue(for: columnType))
                    } else {
                        columnValues.append(.string(""))
                    }
                    continue
                }
                
                if let cellValue = rowDict[columnId] {
                    columnValues.append(cellValue)
                } else {
                    // If column doesn't exist in this row, use default value based on column type
                    if let tableColumn = field.tableColumns?.first(where: { $0.id == columnId }),
                       let columnType = tableColumn.type {
                        columnValues.append(getDefaultFormulaValue(for: columnType))
                    } else {
                        // Column definition not found, use string default
                        columnValues.append(.string(""))
                    }
                }
            }
            
            return .success(.array(columnValues))
        }
        
        // If we get here, it's an unsupported reference pattern
        return .failure(.invalidReference("Unable to resolve table reference path: \(pathComponents.joined(separator: ".")) in table '\(field.id ?? "unknown")'"))
    }
    
    private func resolveCollectionReference(_ field: JoyDocField, pathComponents: [String]) -> Result<FormulaValue, FormulaError> {
        // Get the resolved value (already filtered for deleted rows and converted for collections)
        guard let resolvedValueUnion = field.resolvedValue else {
            return .failure(.invalidReference("Field '\(field.id ?? "unknown")' has no value"))
        }
        
        // Extract ValueElement array directly and convert each element properly with children support
        guard let valueElementArray = resolvedValueUnion.valueElements else {
            // A collection whose rows were all deleted decodes as an empty array (not a valueElementArray);
            // treat it as an empty collection so dependent formulas clear, rather than failing as invalid.
            if resolvedValueUnion.isEmpty {
                return .success(.array([]))
            }
            return .failure(.invalidReference("Field '\(field.id ?? "unknown")' is not a valid collection"))
        }
        
        // Convert each ValueElement to FormulaValue with proper children handling
        let valueElements = valueElementArray.map { element -> FormulaValue in
            return convertCollectionElementToFormulaValue(element, field: field)
        }
        
        // If no further path components, return the entire collection
        if pathComponents.isEmpty {
            // Data is already filtered and processed in resolvedValue
            return .success(.array(valueElements))
        }
        
        let nextComponent = pathComponents[0]
        
        // Check if it's a numeric index (e.g., collection1.0.text1 or collection1.0.children.schemaDepth2.0.text1)
        if let index = Int(nextComponent), index >= 0, index < valueElements.count {
            let element = valueElements[index]
            
            if pathComponents.count == 1 {
                // Return the entire row as a dictionary: collection1.0
                return .success(element)
            } else if pathComponents.count >= 2 {
                let secondComponent = pathComponents[1]
                
                // Check if we're accessing children: collection1.0.children.schemaDepth2
                if secondComponent == "children" && pathComponents.count >= 3 {
                    let schemaId = pathComponents[2]
                    
                    // Get the children for this schema from the FormulaValue dictionary structure
                    guard case .dictionary(let elementDict) = element,
                          let childrenValue = elementDict["children"],
                          case .dictionary(let childrenDict) = childrenValue,
                          let schemaArray = childrenDict[schemaId],
                          case .array(let childElements) = schemaArray else {
                        return .failure(.invalidReference("Schema '\(schemaId)' not found in children of row at index \(index) in collection '\(field.id ?? "unknown")'"))
                    }
                    
                    if pathComponents.count == 3 {
                        // Return all children for this schema: collection1.0.children.schemaDepth2
                        // Children are already filtered and converted in resolvedValue
                        return .success(.array(childElements))
                    } else if pathComponents.count >= 4 {
                        // Further navigation into children: collection1.0.children.schemaDepth2.0.text1
                        let remainingPath = Array(pathComponents.dropFirst(3))
                        
                        // Check if next component is an index
                        if let childIndex = Int(remainingPath[0]), childIndex >= 0, childIndex < childElements.count {
                            let childElement = childElements[childIndex]
                            
                            if remainingPath.count == 1 {
                                // Return the entire child row: collection1.0.children.schemaDepth2.0
                                return .success(childElement)
                            } else if remainingPath.count >= 2 {
                                let childColumnId = remainingPath[1]
                                
                                // Check if we're accessing nested children again
                                if childColumnId == "children" && remainingPath.count >= 3 {
                                    let nestedSchemaId = remainingPath[2]
                                    
                                    // Access nested children from FormulaValue dictionary structure
                                    guard case .dictionary(let childElementDict) = childElement,
                                          let nestedChildrenValue = childElementDict["children"],
                                          case .dictionary(let nestedChildrenDict) = nestedChildrenValue,
                                          let nestedSchemaArray = nestedChildrenDict[nestedSchemaId],
                                          case .array(let nestedChildElements) = nestedSchemaArray else {
                                        return .failure(.invalidReference("Nested schema '\(nestedSchemaId)' not found in children of row at child index \(childIndex) in collection '\(field.id ?? "unknown")'"))
                                    }
                                    
                                    if remainingPath.count == 3 {
                                        // Return all nested children: collection1.0.children.schemaDepth2.0.children.schemaDepth3
                                        // Children are already filtered and converted in resolvedValue
                                        return .success(.array(nestedChildElements))
                                    } else if remainingPath.count >= 4 {
                                        // Further navigation: collection1.0.children.schemaDepth2.0.children.schemaDepth3.0.text1
                                        let nestedRemainingPath = Array(remainingPath.dropFirst(3))
                                        
                                        if let nestedChildIndex = Int(nestedRemainingPath[0]), nestedChildIndex >= 0, nestedChildIndex < nestedChildElements.count {
                                            let nestedChildElement = nestedChildElements[nestedChildIndex]
                                            
                                            if nestedRemainingPath.count == 1 {
                                                // Return the entire nested child row
                                                return .success(nestedChildElement)
                                            } else if nestedRemainingPath.count == 2 {
                                                let nestedColumnId = nestedRemainingPath[1]
                                                
                                                // Access cell value in nested child from FormulaValue dictionary
                                                guard case .dictionary(let nestedChildDict) = nestedChildElement else {
                                                    return .failure(.invalidReference("Nested child element is not a valid dictionary"))
                                                }
                                                
                                                if let cellValue = nestedChildDict[nestedColumnId] {
                                                    return .success(cellValue)
                                                } else {
                                                    return .failure(.invalidReference("Column '\(nestedColumnId)' not found in nested child row at index \(nestedChildIndex)"))
                                                }
                                            }
                                        } else {
                                            return .failure(.invalidReference("Invalid nested child index in path: \(remainingPath.joined(separator: "."))"))
                                        }
                                    }
                                } else {
                                    // Access cell value in child row: collection1.0.children.schemaDepth2.0.text1
                                    guard case .dictionary(let childElementDict) = childElement else {
                                        return .failure(.invalidReference("Child element is not a valid dictionary"))
                                    }
                                    
                                    if let cellValue = childElementDict[childColumnId] {
                                        return .success(cellValue)
                                    } else {
                                        return .failure(.invalidReference("Column '\(childColumnId)' not found in child row at index \(childIndex)"))
                                    }
                                }
                            }
                        } else {
                            return .failure(.invalidReference("Invalid child index in path: \(remainingPath.joined(separator: "."))"))
                        }
                    }
                } else {
                    // Direct column access: collection1.0.text1
                    guard case .dictionary(let elementDict) = element else {
                        return .failure(.invalidReference("Element at index \(index) is not a valid dictionary"))
                    }
                    
                    if let cellValue = elementDict[secondComponent] {
                        return .success(cellValue)
                    } else {
                        return .failure(.invalidReference("Column '\(secondComponent)' not found in row at index \(index) of collection '\(field.id ?? "unknown")'"))
                    }
                }
            }
        } else {
            // Check if it's a column name/ID (for all values in that column) - e.g., collection1.text1
            let columnIdentifier = nextComponent
            
            // Find the column by ID or title in the root schema
            var foundColumnId: String? = nil
            
            // Get the root schema columns
            if let schema = field.schema {
                for (_, schemaInfo) in schema {
                    if schemaInfo.root == true {
                        // Check direct column ID match
                        if schemaInfo.tableColumns?.contains(where: { $0.id == columnIdentifier }) == true {
                            foundColumnId = columnIdentifier
                            break
                        } else {
                            // Try to find by column title
                            foundColumnId = schemaInfo.tableColumns?.first(where: { column in
                                column.title.lowercased() == columnIdentifier.lowercased()
                            })?.id
                            if foundColumnId != nil {
                                break
                            }
                        }
                    }
                }
            }
            
            guard let columnId = foundColumnId else {
                return .failure(.invalidReference("Column '\(columnIdentifier)' not found in collection '\(field.id ?? "unknown")'"))
            }

            if pathComponents.count == 1 {
                // Get all values from this column: collection1.text1
                var columnValues: [FormulaValue] = []
                
                for element in valueElements {
                    guard case .dictionary(let elementDict) = element else {
                        // If element is not a dictionary, use null
                        columnValues.append(.null)
                        continue
                    }
                    
                    if let cellValue = elementDict[columnId] {
                        columnValues.append(cellValue)
                    } else {
                        // If column doesn't exist in this row, use null
                        columnValues.append(.null)
                    }
                }
                
                return .success(.array(columnValues))
            }
        }
        
        // If we get here, it's an unsupported reference pattern
        return .failure(.invalidReference("Unable to resolve collection reference path: \(pathComponents.joined(separator: ".")) in collection '\(field.id ?? "unknown")'"))
    }
    
    /// Converts a collection element (row) to a FormulaValue dictionary, including children
    private func convertCollectionElementToFormulaValue(_ element: ValueElement, field: JoyDocField) -> FormulaValue {
        var dict: [String: FormulaValue] = [:]
        
        // Expose the row's own id so a document formula can use it as a stable row key (e.g. `s._id`).
        if let rowID = element.id {
            dict["_id"] = .string(rowID)
        }

        // Add all cell values with dropdown/multiselect resolution
        if let cells = element.cells {
            for (key, value) in cells {
                dict[key] = convertValueUnionToFormulaValue(value)
            }
        }

        // Always add children property (even if empty) so lambda functions can access it
        var childrenDict: [String: FormulaValue] = [:]
        
        if let childrens = element.childrens, !childrens.isEmpty {
            for (schemaId, children) in childrens {
                if let childElements = children.valueToValueElements {
                    // Drop deleted child rows at every level, the way the root rows are filtered upstream,
                    // so a deleted child never flattens into a dependent formula's output.
                    let childArray = childElements
                        .filter { $0.deleted != true }
                        .map { childElement -> FormulaValue in
                            return convertCollectionElementToFormulaValue(childElement, field: field)
                        }
                    childrenDict[schemaId] = .array(childArray)
                } else {
                    childrenDict[schemaId] = .array([])
                }
            }
        } else {
            // Even if no children exist, we need to add empty arrays for all possible schemas
            // This ensures lambda functions can always access row.children.schemaName
            if let schemas = field.schema {
                for (schemaId, schemaInfo) in schemas {
                    if schemaInfo.root != true { // Only add non-root schemas as children
                        childrenDict[schemaId] = .array([])
                    }
                }
            }
        }
        
        dict["children"] = .dictionary(childrenDict)
        
        return .dictionary(dict)
    }
    
    /// Resolves chart field references with support for line and point access
    private func resolveChartReference(_ field: JoyDocField, pathComponents: [String]) -> Result<FormulaValue, FormulaError> {
        // Get the chart field value
        guard let chartValueUnion = field.resolvedValue else {
            return .failure(.invalidReference("Field '\(field.id ?? "unknown")' has no value"))
        }
        
        let chartValue = convertValueUnionToFormulaValue(chartValueUnion)
        guard case .array(let lines) = chartValue else {
            return .failure(.invalidReference("Chart field '\(field.id ?? "unknown")' does not contain an array of lines"))
        }
        
        // If no further path components, return the entire chart (array of lines)
        if pathComponents.isEmpty {
            // Convert each line to properly structured FormulaValue with line properties
            let structuredLines = lines.map { line -> FormulaValue in
                return convertChartLineToFormulaValue(line)
            }
            return .success(.array(structuredLines))
        }
        
        let nextComponent = pathComponents[0]
        
        // Check if it's a numeric index for line access (e.g., chart1.0 or chart1.1.points.0.y)
        if let lineIndex = Int(nextComponent), lineIndex >= 0, lineIndex < lines.count {
            let line = convertChartLineToFormulaValue(lines[lineIndex])
            
            if pathComponents.count == 1 {
                // Return the entire line: chart1.0
                return .success(line)
            } else if pathComponents.count >= 2 {
                let secondComponent = pathComponents[1]
                
                // Handle line property access: chart1.0.title, chart1.0.points, etc.
                guard case .dictionary(let lineDict) = line else {
                    return .failure(.invalidReference("Line at index \(lineIndex) is not properly structured"))
                }
                
                if secondComponent == "points" {
                    // Accessing points array: chart1.0.points
                    guard let points = lineDict["points"] else {
                        return .failure(.invalidReference("Points not found in line at index \(lineIndex)"))
                    }
                    
                    if pathComponents.count == 2 {
                        // Return all points: chart1.0.points
                        return .success(points)
                    } else if pathComponents.count >= 3 {
                        // Point index access: chart1.0.points.0.y
                        guard case .array(let pointsArray) = points,
                              let pointIndex = Int(pathComponents[2]),
                              pointIndex >= 0, pointIndex < pointsArray.count else {
                            return .failure(.invalidReference("Invalid point index \(pathComponents[2]) in line \(lineIndex)"))
                        }
                        
                        let point = pointsArray[pointIndex]
                        
                        if pathComponents.count == 3 {
                            // Return entire point: chart1.0.points.0
                            return .success(point)
                        } else if pathComponents.count == 4 {
                            // Point property access: chart1.0.points.0.y
                            let pointProperty = pathComponents[3]
                            
                            guard case .dictionary(let pointDict) = point,
                                  let propertyValue = pointDict[pointProperty] else {
                                return .failure(.invalidReference("Property '\(pointProperty)' not found in point at index \(pointIndex)"))
                            }
                            
                            return .success(propertyValue)
                        }
                    }
                } else {
                    // Direct line property access: chart1.0.title, chart1.0.description
                    guard let propertyValue = lineDict[secondComponent] else {
                        return .failure(.invalidReference("Property '\(secondComponent)' not found in line at index \(lineIndex)"))
                    }
                    
                    return .success(propertyValue)
                }
            }
        }
        
        // If we get here, it's an unsupported reference pattern
        return .failure(.invalidReference("Unable to resolve chart reference path: \(pathComponents.joined(separator: ".")) in chart '\(field.id ?? "unknown")'"))
    }
    

    
    /// Converts a chart line to a properly structured FormulaValue
    private func convertChartLineToFormulaValue(_ line: FormulaValue) -> FormulaValue {
        // If it's already a dictionary, ensure it has the right structure
        if case .dictionary(let lineDict) = line {
            var structuredLine: [String: FormulaValue] = [:]
            
            // Preserve existing properties
            structuredLine["_id"] = lineDict["_id"] ?? .null
            structuredLine["title"] = lineDict["title"] ?? .null
            structuredLine["description"] = lineDict["description"] ?? .null
            structuredLine["deleted"] = lineDict["deleted"] ?? .boolean(false)
            
            // Ensure points is properly structured
            if let points = lineDict["points"] {
                if case .array(let pointsArray) = points {
                    let structuredPoints = pointsArray.map { point -> FormulaValue in
                        return convertChartPointToFormulaValue(point)
                    }
                    structuredLine["points"] = .array(structuredPoints)
                } else {
                    structuredLine["points"] = .array([])
                }
            } else {
                structuredLine["points"] = .array([])
            }
            
            return .dictionary(structuredLine)
        } else {
            // If not a dictionary, create a minimal structure
            return .dictionary([
                "_id": .null,
                "title": .null,
                "description": .null,
                "deleted": .boolean(false),
                "points": .array([])
            ])
        }
    }
    
    /// Converts a chart point to a properly structured FormulaValue
    private func convertChartPointToFormulaValue(_ point: FormulaValue) -> FormulaValue {
        if case .dictionary(let pointDict) = point {
            var structuredPoint: [String: FormulaValue] = [:]
            
            structuredPoint["_id"] = pointDict["_id"] ?? .null
            structuredPoint["label"] = pointDict["label"] ?? .null
            structuredPoint["x"] = pointDict["x"] ?? .number(0)
            structuredPoint["y"] = pointDict["y"] ?? .number(0)
            
            return .dictionary(structuredPoint)
        } else {
            // If not a dictionary, create a minimal structure
            return .dictionary([
                "_id": .null,
                "label": .null,
                "x": .number(0),
                "y": .number(0)
            ])
        }
    }

    // MARK: - Conversion Methods
    
    private func convertFieldValueToFormulaValue(_ value: ValueUnion?) -> Result<FormulaValue, FormulaError> {
        guard let value = value else {
            return .success(.null)
        }
        
        return .success(convertValueUnionToFormulaValue(value))
    }
    
    private func convertValueUnionToFormulaValue(_ value: ValueUnion) -> FormulaValue {
        switch value {
        case .double(let doubleVal):
            // Handle timestamp values - check if it's likely milliseconds or seconds
            if doubleVal > 1000000000000 { // Likely a millisecond timestamp (> year 2001 in milliseconds)
                let date = Date(timeIntervalSince1970: doubleVal / 1000.0)
                return .date(date)
            } else if doubleVal > 1000000000 { // Likely a second timestamp (> year 2001 in seconds)
                let date = Date(timeIntervalSince1970: doubleVal)
                return .date(date)
            }
            return .number(doubleVal)
        case .int(let intVal):
            // Handle timestamp values - check if it's likely milliseconds or seconds
            if intVal > 1000000000000 { // Likely a millisecond timestamp
                let date = Date(timeIntervalSince1970: Double(intVal) / 1000.0)
                return .date(date)
            } else if intVal > 1000000000 { // Likely a second timestamp
                let date = Date(timeIntervalSince1970: Double(intVal))
                return .date(date)
            }
            return .number(Double(intVal))
        case .string(let stringVal):
            // Try to parse as timestamp first - check if it's likely milliseconds or seconds
            if let timestamp = Double(stringVal) {
                if timestamp > 1000000000000 { // Likely milliseconds
                    let date = Date(timeIntervalSince1970: timestamp / 1000.0)
                    return .date(date)
                } else if timestamp > 1000000000 { // Likely seconds
                let date = Date(timeIntervalSince1970: timestamp)
                return .date(date)
                }
            }
            // Try to parse as date string using UTC formatter
            if let date = utcDateFormatter.date(from: stringVal) {
                return .date(date)
            }
            // Try to parse JSON strings if not a timestamp or date
            if let jsonData = stringVal.data(using: .utf8) {
                do {
                    let jsonObject = try JSONSerialization.jsonObject(with: jsonData, options: [])
                    return convertJsonObjectToFormulaValue(jsonObject)
                } catch {
                    // If JSON parsing fails, return as regular string
                    return .string(stringVal)
                }
            }
            return .string(stringVal)
        case .bool(let boolVal):
            return .boolean(boolVal)
        case .array(let stringArray):
            return .array(stringArray.map { FormulaValue.string($0) })
        case .valueElementArray(let elements):
            // Convert value elements to dictionaries
            return .array(elements.map { element -> FormulaValue in
                var dict: [String: FormulaValue] = [:]
                
                // Try cells first (for collection fields)
                if let cells = element.cells {
                    for (key, cellValue) in cells {
                        dict[key] = convertValueUnionToFormulaValue(cellValue)
                    }
                }
                // Use dictionary (for chart field lines) - always available
                else {
                    for (key, cellValue) in element.dictionary {
                        dict[key] = convertValueUnionToFormulaValue(cellValue)
                    }
                }
                
                return .dictionary(dict)
            })
        case .dictionary(let dictValues):
            // Convert each dictionary value
            var result: [String: FormulaValue] = [:]
            for (key, dictValue) in dictValues {
                result[key] = convertValueUnionToFormulaValue(dictValue)
            }
            return .dictionary(result)
        case .null:
            return .null
//        case .date(let date):
//            // Convert Date to timestamp in milliseconds
//            let timestamp = date.timeIntervalSince1970 * 1000.0
//            return .double(timestamp)
//        case .error:
//            // For error values, return null
//            return .null
//        case .lambda(_, _):
//            // For lambda values, return null (can't be represented in ValueUnion)
//            return .null
        }
    }
    
    /// Converts a JSON object to a FormulaValue
    private func convertJsonObjectToFormulaValue(_ jsonObject: Any) -> FormulaValue {
        if let dict = jsonObject as? [String: Any] {
            var result: [String: FormulaValue] = [:]
            for (key, value) in dict {
                result[key] = convertJsonObjectToFormulaValue(value)
            }
            return .dictionary(result)
        } else if let array = jsonObject as? [Any] {
            let result = array.map { convertJsonObjectToFormulaValue($0) }
            return .array(result)
        } else if let string = jsonObject as? String {
            return .string(string)
        } else if let number = jsonObject as? NSNumber {
            if CFBooleanGetTypeID() == CFGetTypeID(number) {
                // It's a boolean
                return .boolean(number.boolValue)
            } else {
                // It's a number
            return .number(number.doubleValue)
            }
        } else if jsonObject is NSNull {
            return .null
        } else {
            // Fallback to string representation
            return .string(String(describing: jsonObject))
        }
    }
    
    // MARK: - Formula Dependency Methods
    
    /// Builds a dependency graph for formula fields
    private func buildDependencyGraph() {
        // Get all formula fields
        guard let docProvider else {
            return
        }
        let formulaFields = docProvider.allFormulsFields()
        
        for field in formulaFields {
            if let identifier = field.id, let formulaInfo = getFormulaForField(field) {
                // Extract references from the formula
                let dependencies = extractReferences(from: formulaInfo.formulaString)
                dependencyGraph[identifier] = Set(dependencies)
            }
        }
        
        // Check for circular dependencies
        detectCircularDependencies()
    }
    
    /// Extracts field references from a formula string
    /// - Parameter formula: The formula string
    /// - Returns: An array of field identifiers that the formula references
    private func extractReferences(from formula: String) -> [String] {
        var references: [String] = []
        
        // Parse the formula
        let parseResult = parser.parse(formula: formula)
        
        if case .success(let ast) = parseResult {
            // Extract reference nodes from the AST
            extractReferencesFromNode(ast, references: &references)
        }
        
        // For chart fields specifically, add known field dependencies manually
        if formula.contains("line1Label") || formula.contains("point1") || formula.contains("point2") {
            let chartFields = ["line1Label", "line2Label", "point1Label", "point2Label",
                             "point1X", "point1Y", "point2X", "point2Y", "line2"]
            for field in chartFields {
                if formula.contains(field) && !references.contains(field) {
                    references.append(field)
                }
            }
        }
        
        return references
    }
    

    
    /// Recursively extracts references from an AST node
    /// - Parameters:
    ///   - node: The AST node to examine
    ///   - references: Array to collect references
    private func extractReferencesFromNode(_ node: ASTNode, references: inout [String]) {
        // Safety check to prevent infinite recursion
        guard references.count < 100 else { return }
        
        switch node {
        case .reference(let name):
            // Handle both braced references {fieldName} and bare references
            if name.hasPrefix("{") && name.hasSuffix("}") {
                // Braced reference like {fieldName} or {fruits[{selectedIndex}]}
                let content = String(name.dropFirst().dropLast())
                
                // First, add the base field identifier (part before any '[' or '.')
                var baseIdentifier = content
                if let firstBracket = content.firstIndex(of: "[") {
                    baseIdentifier = String(content[..<firstBracket])
                } else if let firstDot = content.firstIndex(of: ".") {
                    baseIdentifier = String(content[..<firstDot])
                }
                
                if !baseIdentifier.isEmpty {
                    references.append(baseIdentifier)
                }
                
                // Now extract any nested references from array indexing: [...]
                extractNestedReferencesFromString(content, references: &references)
            } else {
                // Bare reference - could be field names or special keywords
                if name == "self" || name == "current" || name == "this" {
                    let fieldName = name + "Value"
                    references.append(fieldName)
                } else if name == "row" {
                    // Skip 'row' as it's a lambda parameter, not a field reference
                    // Do nothing
                } else if !name.isEmpty {
                    // Other bare references - treat as field identifiers
                    // These are likely field names in object literal formulas
                    references.append(name)
                }
            }
            
        case .infixOperation(operator: _, left: let left, right: let right):
            extractReferencesFromNode(left, references: &references)
            extractReferencesFromNode(right, references: &references)
            
        case .functionCall(name: _, arguments: let args):
            for arg in args {
                extractReferencesFromNode(arg, references: &references)
            }
            
        case .prefixOperation(operator: _, operand: let operand):
            extractReferencesFromNode(operand, references: &references)
            
        case .arrayLiteral(let elementNodes):
            for elementNode in elementNodes {
                extractReferencesFromNode(elementNode, references: &references)
            }
        case .lambda(_, let body):
            // Extract references from lambda body
            extractReferencesFromNode(body, references: &references)
        case .literal:
            // Literals don't contain references
            break
        case .arrayAccess(array: let arrayNode, index: let indexNode):
            // Extract references from both the array expression and the index expression
            extractReferencesFromNode(arrayNode, references: &references)
            extractReferencesFromNode(indexNode, references: &references)
        case .propertyAccess(object: let objectNode, property: _):
            // Extract references from the object expression
            // Property names are strings, not references
            extractReferencesFromNode(objectNode, references: &references)
        case .objectLiteral(let properties):
            // Extract references from object literal property values
            for (_, valueNode) in properties {
                extractReferencesFromNode(valueNode, references: &references)
            }
        @unknown default:
            // Handle any unknown cases gracefully to prevent crashes
            break
        }
    }
    
    /// Extracts nested references from a string like "fruits[{selectedIndex}]" or "matrix[{row}][{col}]"
    private func extractNestedReferencesFromString(_ content: String, references: inout [String]) {
        var remaining = content
        
        while let startBracket = remaining.firstIndex(of: "[") {
            // Find the matching closing bracket
            let afterStart = remaining.index(after: startBracket)
            var braceCount = 0
            var bracketCount = 1
            var endBracket: String.Index? = nil
            var currentIndex = afterStart
            
            while currentIndex < remaining.endIndex && bracketCount > 0 {
                let char = remaining[currentIndex]
                switch char {
                case "[":
                    bracketCount += 1
                case "]":
                    bracketCount -= 1
                    if bracketCount == 0 {
                        endBracket = currentIndex
                    }
                case "{":
                    braceCount += 1
                case "}":
                    braceCount -= 1
                default:
                    break
                }
                currentIndex = remaining.index(after: currentIndex)
            }
            
            guard let closeBracket = endBracket else {
                break // Malformed bracket, stop processing
            }
            
            // Extract the content between brackets
            let bracketContent = String(remaining[afterStart..<closeBracket])
            
            // Look for references within the bracket content
            extractReferencesFromBracketContent(bracketContent, references: &references)
            
            // Move past this bracket pair
            remaining = String(remaining[remaining.index(after: closeBracket)...])
        }
    }
    
    /// Extracts references from bracket content like "{selectedIndex}" or "someField.property"
    private func extractReferencesFromBracketContent(_ content: String, references: inout [String]) {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        
        // If it's a braced reference like {selectedIndex}
        if trimmed.hasPrefix("{") && trimmed.hasSuffix("}") {
            let innerContent = String(trimmed.dropFirst().dropLast())
            let baseField = innerContent.split(separator: ".").first.map(String.init) ?? ""
            if !baseField.isEmpty {
                references.append(baseField)
            }
            
            // Recursively check for more nested references
            extractNestedReferencesFromString(innerContent, references: &references)
        }
        // If it's a simple field reference without braces
        else if !trimmed.isEmpty && !trimmed.contains(where: { "0123456789".contains($0) }) {
            // Only add if it doesn't look like a numeric index
            let baseField = trimmed.split(separator: ".").first.map(String.init) ?? ""
            if !baseField.isEmpty {
                references.append(baseField)
            }
        }
    }
    
    /// Detects circular dependencies in the dependency graph
    private func detectCircularDependencies() {
        for field in dependencyGraph.keys {
            var visited: Set<String> = []
            var path: [String] = []
            
            if hasCycle(field, visited: &visited, path: &path) {
                Log("Warning: Circular dependency detected for field '\(field)': \(path)", type: .warning)
            }
        }
    }
    
    /// Checks if a specific field has a circular dependency
    /// - Parameter fieldId: The field identifier to check
    /// - Returns: True if the field has a circular dependency
    private func hasCircularDependency(for fieldId: String) -> Bool {
        var visited: Set<String> = []
        var path: [String] = []
        return hasCycle(fieldId, visited: &visited, path: &path)
    }
    
    /// Checks if a field has a circular dependency
    /// - Parameters:
    ///   - field: The field to check
    ///   - visited: Set of visited fields
    ///   - path: Current dependency path
    /// - Returns: True if a cycle is detected
    private func hasCycle(_ field: String, visited: inout Set<String>, path: inout [String]) -> Bool {
        // Mark the current field as visited and add to path
        visited.insert(field)
        path.append(field)
        
        // Check all dependencies of this field
        if let dependencies = dependencyGraph[field] {
            for dependency in dependencies {
                if !visited.contains(dependency) {
                    if hasCycle(dependency, visited: &visited, path: &path) {
                        return true
                    }
                } else if path.contains(dependency) {
                    // If the dependency is already in the path, we have a cycle
                    path.append(dependency)
                    return true
                }
            }
        }
        
        // Remove the field from path when backtracking
        path.removeLast()
        return false
    }
    
    /// Invalidates the cache for a specific field and all fields that directly or indirectly depend on it
    /// - Parameter identifier: The identifier of the field to invalidate
    /// - Returns: The number of cache entries that were invalidated
    @discardableResult
    public func invalidateCache(for identifier: String) -> Int {
        return invalidateCache(forFieldIdentifier: identifier)
    }
    
    /// Invalidates the cache for a specific field and all fields that directly or indirectly depend on it
    /// - Parameter identifier: The identifier of the field to invalidate
    /// - Returns: The number of cache entries that were invalidated
    @discardableResult
    public func invalidateCache(forFieldIdentifier identifier: String) -> Int {
        // Track how many cache entries we invalidate
        var invalidatedCount = 0
        
        // If this field has a cached value, remove it
        if formulaCache.removeValue(forKey: identifier) != nil {
            invalidatedCount += 1
        }
        
        // Find all fields that depend on this one (directly or indirectly)
        let dependentFields = findDependentFields(for: identifier)
        
        // Clear the cache entries for all dependent fields
        for field in dependentFields {
            if formulaCache.removeValue(forKey: field) != nil {
                invalidatedCount += 1
            }
        }
        
        return invalidatedCount
    }
    
    /// Invalidates the cache for multiple fields and all their dependents
    /// - Parameter identifiers: The identifiers of the fields to invalidate
    /// - Returns: The number of cache entries that were invalidated
    @discardableResult
    public func invalidateCache(forFieldIdentifiers identifiers: [String]) -> Int {
        // Use a set to avoid duplicate invalidation
        var fieldsToInvalidate = Set(identifiers)
        
        // Add all dependent fields
        for identifier in identifiers {
            fieldsToInvalidate.formUnion(findDependentFields(for: identifier))
        }
        
        // Track invalidation count
        var invalidatedCount = 0
        
        // Clear the cache entries
        for field in fieldsToInvalidate {
            if formulaCache.removeValue(forKey: field) != nil {
                invalidatedCount += 1
            }
        }
        
        return invalidatedCount
    }
    
    /// Finds all fields that directly or indirectly depend on the specified field
    /// - Parameter identifier: The field identifier to find dependents for
    /// - Returns: A set of field identifiers that depend on the specified field
    private func findDependentFields(for identifier: String) -> Set<String> {
        var result = Set<String>()
        
        // Helper function for DFS traversal
        func findDependents(of field: String, visited: inout Set<String>) {
            // Mark as visited
            visited.insert(field)
            
            // For each field in the dependency graph
            for (dependentField, dependencies) in dependencyGraph {
                // If this field depends on our target and we haven't visited it yet
                if dependencies.contains(field) && !visited.contains(dependentField) {
                    // Add to result
                    result.insert(dependentField)
                    // Recursively find fields that depend on this field
                    findDependents(of: dependentField, visited: &visited)
                }
            }
        }
        
        // Start DFS
        var visited = Set<String>()
        findDependents(of: identifier, visited: &visited)
        
        return result
    }
    
    /// Invalidates the cache for all fields that depend on fields with the specified identifiers
    /// - Parameter joyDocIdentifiers: The identifiers of the JoyDoc fields that were modified
    /// - Returns: The number of cache entries that were invalidated
    @discardableResult
    public func invalidateCacheForModifiedFields(_ joyDocIdentifiers: [String]) -> Int {
        return invalidateCache(forFieldIdentifiers: joyDocIdentifiers)
    }
    
    /// Updates all formula fields that depend on the specified field
    /// - Parameter identifier: The identifier of the field that was updated
    /// - Returns: The number of fields that were updated
    @discardableResult
    public func updateDependentFormulas(forFieldIdentifier identifier: String) -> Int {
        // First invalidate the cache for the changed field
        invalidateCache(for: identifier)
        
        // Find all fields that depend on this field
        let dependentFields = findDependentFields(for: identifier)
        
        // If no dependent fields, return early
        if dependentFields.isEmpty {
            return 0
        }
        
        // Sort dependent fields to ensure proper evaluation order
        let sortedDependentFields = topologicalSortFieldIdentifiers(Array(dependentFields))
        
        var updatedCount = 0
        
        // Evaluate each dependent field
        for fieldId in sortedDependentFields {
            if let field = docProvider?.field(fieldID: fieldId), let formulaInfo = getFormulaForField(field) {
                // Parse and evaluate the formula
                let parseResult = parser.parse(formula: formulaInfo.formulaString)
                
                switch parseResult {
                case .success(let ast):
                    let result = evaluator.evaluate(node: ast, context: self)
                    
                    if case .success(let value) = result {
                        // Cache the result
                        formulaCache[fieldId] = value
                        
                        // Update the field value in the document
                        updateFieldWithFormulaResult(identifier: fieldId, value: value, key: formulaInfo.key)
                        updatedCount += 1
                    } else {
                        // Handle evaluation failure
                        Log("🔧 Formula evaluation failed for field \(fieldId): \(result)", type: .warning)

                        
                        // Get field to determine appropriate default value
                        if let field = docProvider?.field(fieldID: fieldId) {
                            let defaultValue = getDefaultFormulaValue(for: field.fieldType)
                            updateFieldWithFormulaResult(identifier: fieldId, value: defaultValue, key: formulaInfo.key, isDefaultFallback: true)
                            // Clear the cached value
                            formulaCache[fieldId] = defaultValue
                            updatedCount += 1
                        }
                    }
                    
                case .failure(let error):
                    Log("Error evaluating formula for field \(fieldId): \(error)", type: .warning)
                    
                    // Get field to determine appropriate default value
                    if let field = docProvider?.field(fieldID: fieldId) {
                        let defaultValue = getDefaultFormulaValue(for: field.fieldType)
                        updateFieldWithFormulaResult(identifier: fieldId, value: defaultValue, key: formulaInfo.key, isDefaultFallback: true)
                        // Clear the cached value
                        formulaCache[fieldId] = defaultValue
                        updatedCount += 1
                    }
                }
            }
        }
        
        return updatedCount
    }
    
    /// Updates all formula fields that depend on the specified fields
    /// - Parameter identifiers: The identifiers of the fields that were updated
    /// - Returns: The number of fields that were updated
    @discardableResult
    public func updateDependentFormulas(forFieldIdentifiers identifiers: [String]) -> Int {
        // Collect all dependent fields for all identifiers
        var allDependentFields = Set<String>()
        
        for identifier in identifiers {
            // Invalidate cache for the current field
            invalidateCache(for: identifier)
            
            // Add its dependents to the set
            allDependentFields.formUnion(findDependentFields(for: identifier))
        }
        
        // If no dependent fields, return early
        if allDependentFields.isEmpty {
            return 0
        }
        
        // Sort dependent fields to ensure proper evaluation order
        let sortedDependentFields = topologicalSortFieldIdentifiers(Array(allDependentFields))
        
        var updatedCount = 0
        
        // Evaluate each dependent field
        for fieldId in sortedDependentFields {
            if let field = docProvider?.field(fieldID: fieldId), let formulaInfo = getFormulaForField(field) {
                // Parse and evaluate the formula
                let parseResult = parser.parse(formula: formulaInfo.formulaString)
                
                switch parseResult {
                case .success(let ast):
                    let result = evaluator.evaluate(node: ast, context: self)
                    
                    if case .success(let value) = result {
                        // Cache the result
                        formulaCache[fieldId] = value
                        
                        // Update the field value in the document
                        updateFieldWithFormulaResult(identifier: fieldId, value: value, key: formulaInfo.key)
                        updatedCount += 1
                    } else {
                        // Handle evaluation failure
                        Log("🔧 Formula evaluation failed for field \(fieldId): \(result)", type: .warning)


                        // Get field to determine appropriate default value
                        if let field = docProvider?.field(fieldID: fieldId) {
                            let defaultValue = getDefaultFormulaValue(for: field.fieldType)
                            updateFieldWithFormulaResult(identifier: fieldId, value: defaultValue, key: formulaInfo.key, isDefaultFallback: true)
                            // Clear the cached value
                            formulaCache[fieldId] = defaultValue
                            updatedCount += 1
                        }
                    }

                case .failure(let error):
                    Log("Error evaluating formula for field \(fieldId): \(error)", type: .warning)
                    
                    // Get field to determine appropriate default value
                    if let field = docProvider?.field(fieldID: fieldId) {
                        let defaultValue = getDefaultFormulaValue(for: field.fieldType)
                        updateFieldWithFormulaResult(identifier: fieldId, value: defaultValue, key: formulaInfo.key, isDefaultFallback: true)
                        // Clear the cached value
                        formulaCache[fieldId] = defaultValue
                        updatedCount += 1
                    }
                }
            }
        }
        
        return updatedCount
    }
    
    /// Performs a topological sort on field identifiers based on their dependencies
    /// - Parameter identifiers: Array of field identifiers to sort
    /// - Returns: Sorted array of identifiers
    private func topologicalSortFieldIdentifiers(_ identifiers: [String]) -> [String] {
        var result: [String] = []
        var visited: Set<String> = []
        var temporaryMarks: Set<String> = []
        
        // Helper function for depth-first search
        func visit(_ identifier: String) {
            // Skip if already visited
            if visited.contains(identifier) {
                return
            }
            
            // Check for circular dependency
            if temporaryMarks.contains(identifier) {
                // Handle circular dependency by skipping
                Log("Warning: Circular dependency detected for field \(identifier)", type: .warning)
                return
            }
            
            // Mark node as temporary visited
            temporaryMarks.insert(identifier)
            
            // Visit all dependencies first
            if let dependencies = dependencyGraph[identifier] {
                for dependency in dependencies {
                    if identifiers.contains(dependency) {
                        visit(dependency)
                    }
                }
            }
            
            // Mark as visited and add to result
            temporaryMarks.remove(identifier)
            visited.insert(identifier)
            result.append(identifier)
        }
        
        // Perform topological sort
        for identifier in identifiers {
            if !visited.contains(identifier) {
                visit(identifier)
            }
        }
        
        return result
    }
    
    /// Evaluates all formula fields and updates their values
    public func evaluateAllFormulas() {
        Log("🚀 evaluateAllFormulas started", type: .debug)
        
        // Get all formula fields
        guard let docProvider else {
            return
        }
        let formulaFields = docProvider.allFormulsFields()
        Log("🚀 Found \(formulaFields.count) formula fields", type: .debug)
        
        // Debug: List all formula fields
        for field in formulaFields {
            Log("🚀 Formula field found: \(field.id ?? "no identifier") with formulas: \(field.formulas?.count ?? 0)", type: .debug)
        }
        
        // Create a topologically sorted list of fields based on dependencies
        let sortedFields = topologicalSortFormulaFields(formulaFields)
        
        // Evaluate each field in dependency order
        for field in sortedFields {
            if let identifier = field.id, let formulaInfo = getFormulaForField(field) {
                
                // Check for circular dependency before evaluating
                if hasCircularDependency(for: identifier) {
                    Log("🔧 Skipping evaluation for field \(identifier) due to circular dependency - using default value", type: .warning)
                    
                    // Get field to determine appropriate default value
                    let defaultValue = getDefaultFormulaValue(for: field.fieldType)
                    updateFieldWithFormulaResult(identifier: identifier, value: defaultValue, key: formulaInfo.key, isDefaultFallback: true)
                    formulaCache[identifier] = defaultValue
                    continue
                }
                
                Log("🚀 Evaluating formula for field \(identifier): \(formulaInfo.formulaString)", type: .debug)
                
                // Evaluate the formula
                let parseResult = parser.parse(formula: formulaInfo.formulaString)
                
                switch parseResult {
                case .success(let ast):
                    let result = evaluator.evaluate(node: ast, context: self)
                    
                    if case .success(let value) = result {
                        Log("🚀 Formula evaluation successful for \(identifier): \(value)", type: .debug)
                        // Cache the result
                        formulaCache[identifier] = value
                        
                        // Update the field's value in the document
                        updateFieldWithFormulaResult(identifier: identifier, value: value, key: formulaInfo.key)
                    } else {
                        Log("🔧 Formula evaluation failed for field \(identifier): \(result)", type: .warning)

                        // Get field to determine appropriate default value
                        let defaultValue = getDefaultFormulaValue(for: field.fieldType)
                        updateFieldWithFormulaResult(identifier: identifier, value: defaultValue, key: formulaInfo.key, isDefaultFallback: true)
                        // Clear the cached value
                        formulaCache[identifier] = defaultValue
                    }

                case .failure(let error):
                    Log("🔧 Formula parsing failed for field \(identifier): \(error)", type: .warning)

                    
                    // Get field to determine appropriate default value
                    let defaultValue = getDefaultFormulaValue(for: field.fieldType)
                    updateFieldWithFormulaResult(identifier: identifier, value: defaultValue, key: formulaInfo.key, isDefaultFallback: true)
                    // Clear the cached value
                    formulaCache[identifier] = defaultValue
                }
            }
        }
        
        Log("🚀 evaluateAllFormulas completed", type: .debug)
    }
    
    /// Creates a topologically sorted list of formula fields based on their dependencies
    /// - Parameter fields: The list of formula fields to sort
    /// - Returns: A list of fields ordered so that dependencies are evaluated before dependent fields
    private func topologicalSortFormulaFields(_ fields: [JoyDocField]) -> [JoyDocField] {
        var result: [JoyDocField] = []
        var visited: Set<String> = []
        var temporaryMarks: Set<String> = []
        
        // Create a map of identifiers to fields for easy lookup
        var fieldMap: [String: JoyDocField] = [:]
        for field in fields {
            if let identifier = field.id {
                fieldMap[identifier] = field
            }
        }
        
        // Helper function for depth-first search
        func visit(_ identifier: String) {
            // Skip if already visited
            if visited.contains(identifier) {
                return
            }
            
            // Check for circular dependency
            if temporaryMarks.contains(identifier) {
                // Handle circular dependency by skipping
                Log("Warning: Circular dependency detected for field \(identifier)", type: .warning)
                return
            }
            
            // Mark node as temporary visited
            temporaryMarks.insert(identifier)
            
            // Visit all dependencies first
            if let dependencies = dependencyGraph[identifier] {
                for dependency in dependencies {
                    visit(dependency)
                }
            }
            
            // Mark as visited and add to result
            temporaryMarks.remove(identifier)
            visited.insert(identifier)
            
            // Add the field to the result if it exists
            if let field = fieldMap[identifier] {
                result.append(field)
            }
        }
        
        // Perform topological sort
        for field in fields {
            if let identifier = field.id, !visited.contains(identifier) {
                visit(identifier)
            }
        }
        
        return result
    }
    
    
    /// Returns the appropriate default FormulaValue for a given field type
    /// - Parameter fieldType: The type of the field
    /// - Returns: A FormulaValue representing the default value for that field type
    private func getDefaultFormulaValue(for fieldType: JoyfillModel.FieldTypes) -> FormulaValue {
        switch fieldType {
        case .text, .textarea, .dropdown, .richText, .block:
            return .string("")
        case .number:
            return .number(0)
        case .multiSelect:
            return .array([])
        case .table, .collection, .chart:
            return .array([])
        case .date:
            // For date fields, return null as empty date makes more sense than current date
            return .null
        case .signature, .image:
            // For signature and image fields, null is appropriate as they cant have meaningful defaults
            return .null
        case .unknown:
            return .null
        }
    }
    
    /// Returns the appropriate default FormulaValue for a given column type
    /// - Parameter columnType: The column type to get default value for
    /// - Returns: A FormulaValue representing the default value for that column type
    internal func getDefaultFormulaValue(for columnType: JoyfillModel.ColumnTypes) -> FormulaValue {
        switch columnType {
        case .text, .dropdown, .block:
            return .string("")
        case .number:
            return .number(0)
        case .multiSelect:
            return .array([])
        case .date:
            return .null
        case .image, .signature:
            return .null
        case .table:
            return .array([])
        case .progress, .barcode:
            return .string("")
        case .unknown:
            return .null
        }
    }
    
    /// True when the field's table formula produced fewer rows than its source holds, i.e. a MAP item was
    /// dropped by a failure (not an intentional removal, which never reaches this path). MAP is 1:1, so a
    /// shorter result means failures; FLATMAP(MAP(...)) compares against the total inner-source rows. Only the
    /// feature's own shapes are recognised — anything else returns false (no preserve), matching prior behaviour.
    private func tableFormulaDroppedRows(field: JoyDocField, result value: FormulaValue) -> Bool {
        guard case .array(let resultRows) = value,
              let formulaInfo = getFormulaForField(field),
              case .success(let ast) = parser.parse(formula: formulaInfo.formulaString),
              case .functionCall(let name, let arguments) = ast,
              let sourceNode = arguments.first else { return false }

        if name.uppercased() == "MAP" {
            guard case .success(.array(let source)) = evaluator.evaluate(node: sourceNode, context: self) else { return false }
            return resultRows.count < source.count
        }

        // FLATMAP(source, (s) -> MAP(s.<nested>, ...)): expected rows = sum of each outer item's inner source.
        if name.uppercased() == "FLATMAP", arguments.count >= 2,
           case .lambda(let params, let body) = arguments[1], let outerParam = params.first,
           case .functionCall(let innerName, let innerArgs) = body, innerName.uppercased() == "MAP",
           let innerSourceNode = innerArgs.first,
           case .success(.array(let outer)) = evaluator.evaluate(node: sourceNode, context: self) {
            var expected = 0
            for item in outer {
                let itemContext = contextByAdding(variable: outerParam, value: item)
                if case .success(.array(let innerSource)) = evaluator.evaluate(node: innerSourceNode, context: itemContext) {
                    expected += innerSource.count
                }
            }
            return resultRows.count < expected
        }
        return false
    }

    /// Updates a field's value based on a formula evaluation result
    /// - Parameters:
    ///   - identifier: The field identifier
    ///   - value: The formula result value
    ///   - key: The field property to update (e.g., "value", "hidden", etc.)
    private func updateFieldWithFormulaResult(identifier: String, value: FormulaValue, key: String = "value", isDefaultFallback: Bool = false) {
        Log("🔧 updateFieldWithFormulaResult called for \(identifier) with value: \(value) and key: \(key)", type: .debug)
        
        // Get the field to determine its type for proper conversion
        guard let docProvider else {
            return
        }
        guard let field = docProvider.field(fieldID: identifier) else {
            Log("⚠️ Field \(identifier) not found for formula result update", type: .warning)
            return
        }
        
        // Convert FormulaValue to ValueUnion with field type context
        let valueUnion = convertFormulaValueToValueUnion(value, fieldType: field.fieldType)
        Log("🔧 Converted to ValueUnion: \(valueUnion)", type: .debug)
        
        // Update the field value in the document
        // Note: Currently this only handles the "value" property
        // In the future, this would need to be extended to handle other properties like "hidden", "valid", etc.
        if key == "value" {
            // Writing into a collection (nested rows/schemas) isn't supported; it stays read-only for formulas.
            if field.fieldType == .collection {
                Log("⚠️ Field type 'collection' does not support formula write operations", type: .warning)
                return
            }
            // A document formula on a table populates its rows from the result by merging (not replacing).
            if field.fieldType == .table {
                // A failed/defaulted eval must never wipe a formula-managed table.
                if isDefaultFallback {
                    Log("🧮 Table '\(identifier)' formula skipped: failed/empty result would not merge", type: .debug)
                    return
                }
                // On a MAP failure, preserve the rows (and manual cells) a dropped item would otherwise delete.
                let droppedRows = tableFormulaDroppedRows(field: field, result: value)
                guard let mergedTableValue = mergeFormulaResultIntoTableRows(value, field: field, preserveDroppedRows: droppedRows) else { return }
                docProvider.updateValue(for: identifier, value: mergedTableValue)
                return
            }
            // Number only: dropdown and multiSelect writes convert text to option ids, so equal text still needs the write.
            if field.fieldType == .number, isSameValue(field.value, valueUnion) { return }
            Log("🔧 Calling docProvider.updateValue for \(identifier)", type: .debug)
            docProvider.updateValue(for: identifier, value: valueUnion)
        } else if (key == "hidden") {
            docProvider.setFieldHidden(value.boolValue, for: identifier)
        } else {
            // TODO: Handle other field properties like hidden, valid, etc.
            Log("Warning: Updating field property '\(key)' not implemented yet", type: .warning)
        }
    }
    
    /// Merges a formula's row-object array into the table's rows. Each row's id is derived deterministically
    /// as `<fieldId>_<key>` (key = `_key`, else the row's `_id`, else positional `rowN`), matching Kotlin, so a
    /// recompute reuses the stored row and keeps its unmapped cells; returns nil to skip a malformed result.
    private func mergeFormulaResultIntoTableRows(_ result: FormulaValue, field: JoyDocField, preserveDroppedRows: Bool = false) -> ValueUnion? {
        guard case .array(let formulaRows) = result else {
            Log("⚠️ Table formula result for \(field.id ?? "?") is not an array of rows; skipping write", type: .warning)
            return nil
        }
        let containsRowObject = formulaRows.contains { if case .dictionary = $0 { return true } else { return false } }
        if !formulaRows.isEmpty && !containsRowObject {
            Log("⚠️ Table formula result for \(field.id ?? "?") has no row objects; skipping write", type: .warning)
            return nil
        }

        let columns = field.tableColumns ?? []
        func columnMatching(key: String) -> FieldTableColumn? {
            columns.first(where: { $0.id == key })
                ?? columns.first(where: { $0.identifier == key })
                ?? columns.first(where: { $0.title == key })
        }
        // Encodes a row key to match Kotlin: percent-encode `% / : . ~`; nil for an empty or non-scalar key.
        func encodedKey(from value: FormulaValue?) -> String? {
            let raw: String
            switch value {
            case .string(let text): raw = text
            case .number(let number): raw = String(number)
            default: return nil
            }
            guard !raw.isEmpty else { return nil }
            // Encode `%` first so an existing percent sign isn't confused with the escapes added below.
            return raw
                .replacingOccurrences(of: "%", with: "%25")
                .replacingOccurrences(of: "/", with: "%2F")
                .replacingOccurrences(of: ":", with: "%3A")
                .replacingOccurrences(of: ".", with: "%2E")
                .replacingOccurrences(of: "~", with: "%7E")
        }

        let fieldPrefix = field.id ?? ""
        let existingRows = (field.value?.valueElements ?? []).filter { $0.deleted != true }
        var existingRowsByID: [String: ValueElement] = [:]
        for row in existingRows { if let id = row.id { existingRowsByID[id] = row } }

        var mergedRows: [ValueElement] = []
        var scopedIDUseCount: [String: Int] = [:]
        for (index, formulaRow) in formulaRows.enumerated() {
            guard case .dictionary(let rowObject) = formulaRow else {
                Log("⚠️ Table formula row \(index) for \(field.id ?? "?") is not an object; skipping row", type: .warning)
                continue
            }
            // Row id = <fieldId>_<value>: `_id`, else `_key` when `_id` is blank, else generated positional `~N`.
            let keyValue = encodedKey(from: rowObject["_id"]) ?? encodedKey(from: rowObject["_key"]) ?? "~\(index + 1)"
            let baseID = "\(fieldPrefix)_\(keyValue)"
            // A repeated key gets a `~2`, `~3`… suffix so duplicate rows keep distinct identities.
            let priorUses = scopedIDUseCount[baseID, default: 0]
            scopedIDUseCount[baseID] = priorUses + 1
            let rowID = priorUses == 0 ? baseID : "\(baseID)~\(priorUses + 1)"

            // Reuse the stored row (and its manual cells) when the computed id already exists; else start fresh.
            var mergedRow = existingRowsByID[rowID] ?? ValueElement(dictionary: ["_id": rowID])

            var cells = mergedRow.cells ?? [:]
            for (columnKey, rawCellValue) in rowObject {
                if columnKey == "_id" || columnKey == "_key" || columnKey == "children" { continue }
                guard let matchedColumn = columnMatching(key: columnKey), let columnID = matchedColumn.id else {
                    Log("⚠️ Table formula column '\(columnKey)' not found on \(field.id ?? "?"); dropping", type: .warning)
                    continue
                }
                cells[columnID] = tableCellValue(from: rawCellValue, for: matchedColumn)
            }
            mergedRow.cells = cells
            mergedRow.id = rowID
            mergedRow.deleted = false
            mergedRows.append(mergedRow)
        }
        if preserveDroppedRows {
            // A MAP item failed, so keep every stored row the result dropped (with its manual cells) rather than
            // delete it; a genuine removal never reaches here because its result count is not short of the source.
            let mergedIDs = Set(mergedRows.compactMap { $0.id })
            for row in existingRows where !mergedIDs.contains(row.id ?? "") {
                mergedRows.append(row)
            }
        }
        Log("🧮 Table '\(field.id ?? "?")' formula merge: \(mergedRows.count) row(s) from \(formulaRows.count) formula row(s)", type: .debug)
        return .valueElementArray(mergedRows)
    }

    /// Converts one formula value into a table cell value for the given column, mapping dropdown and
    /// multiSelect display text back to option ids the way a manual edit would store them.
    private func tableCellValue(from value: FormulaValue, for column: FieldTableColumn) -> ValueUnion {
        switch column.type {
        case .dropdown:
            if case .string(let text) = value,
               let optionID = column.options?.first(where: { $0.value == text })?.id {
                return .string(optionID)
            }
        case .multiSelect:
            if case .array(let items) = value {
                let optionIDs = items.compactMap { item -> String? in
                    if case .string(let text) = item {
                        return column.options?.first(where: { $0.value == text })?.id
                    }
                    return nil
                }
                if !optionIDs.isEmpty { return .array(optionIDs) }
            }
        default:
            break
        }
        return convertFormulaValueToValueUnion(value)
    }

    /// True when writing `new` would not change the stored value; ValueUnion's `==` ignores `.int`, so numbers are compared here.
    /// An int/double mismatch counts as different so the write still normalizes the stored type.
    private func isSameValue(_ current: ValueUnion?, _ new: ValueUnion) -> Bool {
        switch (current, new) {
        case (.int(let a)?, .int(let b)): return a == b
        case (.double(let a)?, .double(let b)): return a == b
        case (.string(let a)?, .string(let b)): return a == b
        case (.bool(let a)?, .bool(let b)): return a == b
        default: return false
        }
    }

    /// Converts a FormulaValue to a ValueUnion
    /// - Parameters:
    ///   - value: The FormulaValue to convert
    ///   - fieldType: Optional field type for specialized conversion (e.g., chart fields)
    /// - Returns: A ValueUnion representation of the value
    private func convertFormulaValueToValueUnion(_ value: FormulaValue, fieldType: JoyfillModel.FieldTypes? = nil) -> ValueUnion {
        switch value {
        case .number(let number):
            // Check if it's an integer
            if number.truncatingRemainder(dividingBy: 1) == 0 && number <= Double(Int64.max) && number >= Double(Int64.min) {
                return .int(Int64(number))
            } else {
                return .double(number)
            }
        case .string(let string):
            return .string(string)
        case .boolean(let bool):
            return .bool(bool)
        case .array(let array):
            // Special handling for chart fields
            if let fieldType = fieldType, fieldType == .chart {
                return convertChartArrayToValueUnion(array)
            }
            let stringElements = array.map { formulaValue -> String in
                switch formulaValue {
                case .number(let number):
                    return "\(number)"
                case .string(let string):
                    return "\(string)"
                default:
                    return "\(formulaValue)" // Convert other types to string
                }
            }
            // For free-text display fields, render a non-empty array result as a
            // bracketed string (e.g. "[8.0, 12.0]") to match cross-platform rendering.
            if let fieldType = fieldType,
               fieldType == .text || fieldType == .textarea || fieldType == .richText || fieldType == .block {
                return .string(stringElements.isEmpty ? "" : "[" + stringElements.joined(separator: ", ") + "]")
            }
            return .array(stringElements)
        case .dictionary(let dict):
            var result: [String: ValueUnion] = [:]
            for (key, value) in dict {
                result[key] = convertFormulaValueToValueUnion(value, fieldType: fieldType)
            }
            return .dictionary(result)
        case .null:
            return .null
        case .date(let date):
            // Convert Date to timestamp in milliseconds
            let timestamp = date.timeIntervalSince1970 * 1000.0
            return .double(timestamp)
        case .error:
            // For error values, return null
            return .null
        case .lambda(_, _):
            // For lambda values, return null (can't be represented in ValueUnion)
            return .null
        case .undefined:
            return .null
        }
    }
    
    /// Converts a FormulaValue array to ValueUnion for chart fields with proper structure and validation
    /// - Parameter array: Array of chart lines from formula result
    /// - Returns: ValueUnion valueElementArray representation for chart field
    private func convertChartArrayToValueUnion(_ array: [FormulaValue]) -> ValueUnion {
        Log("📊 Converting chart array with \(array.count) lines to ValueUnion", type: .debug)
        
        var chartLines: [ValueElement] = []
        
        for (lineIndex, lineValue) in array.enumerated() {
            if case .dictionary(let lineDict) = lineValue {
                var elementDict: [String: ValueUnion] = [:]
                
                // Auto-generate line ID if not provided
                if let lineId = lineDict["_id"] {
                    elementDict["_id"] = convertFormulaValueToValueUnion(lineId)
                } else {
                    elementDict["_id"] = .string(UUID().uuidString)
                }
                
                // Handle line properties with type validation according to write requirements
                elementDict["deleted"] = .bool(false) // Default to false
                
                // String properties - convert non-strings to proper string equivalent
                if let title = lineDict["title"] {
                    elementDict["title"] = convertToStringValueUnion(title)
                }
                
                if let description = lineDict["description"] {
                    elementDict["description"] = convertToStringValueUnion(description)
                }
                
                // Handle points array
                if let pointsValue = lineDict["points"], case .array(let pointsArray) = pointsValue {
                    var convertedPoints: [ValueElement] = []
                    
                    for (pointIndex, pointValue) in pointsArray.enumerated() {
                        if case .dictionary(let pointDict) = pointValue {
                            var pointElementDict: [String: ValueUnion] = [:]
                            
                            // Auto-generate point ID if not provided
                            if let pointId = pointDict["_id"] {
                                pointElementDict["_id"] = convertFormulaValueToValueUnion(pointId)
                            } else {
                                pointElementDict["_id"] = .string(UUID().uuidString)
                            }
                            
                            // String properties - convert non-strings to proper string equivalent
                            if let label = pointDict["label"] {
                                pointElementDict["label"] = convertToStringValueUnion(label)
                            }
                            
                            // Number properties - default to 0 if null, string, or non-number
                            pointElementDict["x"] = convertToNumberValueUnion(pointDict["x"])
                            pointElementDict["y"] = convertToNumberValueUnion(pointDict["y"])
                            
                            let pointElement = ValueElement(dictionary: [:])
                            var mutablePointElement = pointElement
                            mutablePointElement.dictionary = pointElementDict
                            convertedPoints.append(mutablePointElement)
                            Log("📍 Converted point \(pointIndex): x=\(pointElementDict["x"] ?? .null), y=\(pointElementDict["y"] ?? .null)", type: .debug)
                        } else {
                            Log("⚠️ Point \(pointIndex) in line \(lineIndex) is not a dictionary, skipping", type: .warning)
                        }
                    }
                    
                    elementDict["points"] = .valueElementArray(convertedPoints)
                    Log("📈 Converted line \(lineIndex) with \(convertedPoints.count) points", type: .debug)
                } else {
                    // Default to empty points array if not provided or invalid
                    elementDict["points"] = .valueElementArray([])
                    Log("📈 Line \(lineIndex) has no valid points, defaulting to empty array", type: .debug)
                }
                
                let lineElement = ValueElement(dictionary: [:])
                var mutableLineElement = lineElement
                mutableLineElement.dictionary = elementDict
                chartLines.append(mutableLineElement)
            } else {
                Log("⚠️ Line \(lineIndex) is not a dictionary, skipping", type: .warning)
            }
        }
        
        Log("📊 Successfully converted chart with \(chartLines.count) lines", type: .debug)
        return .valueElementArray(chartLines)
    }
    
    /// Converts any FormulaValue to a string ValueUnion
    /// - Parameter value: The FormulaValue to convert
    /// - Returns: A string ValueUnion representation
    private func convertToStringValueUnion(_ value: FormulaValue) -> ValueUnion {
        switch value {
        case .string(let str):
            return .string(str)
        case .number(let num):
            // Convert numbers to strings maintaining decimal precision
            if num.truncatingRemainder(dividingBy: 1) == 0 {
                return .string(String(Int(num)))
            } else {
                return .string(String(num))
            }
        case .boolean(let bool):
            return .string(bool ? "true" : "false")
        case .null:
            return .string("")
        default:
            return .string("")
        }
    }
    
    /// Converts any FormulaValue to a number ValueUnion
    /// - Parameter value: The FormulaValue to convert (optional)
    /// - Returns: A number ValueUnion representation (defaults to 0 for invalid inputs)
    private func convertToNumberValueUnion(_ value: FormulaValue?) -> ValueUnion {
        guard let value = value else { return .int(0) }
        
        switch value {
        case .number(let num):
            // Check if it's an integer
            if num.truncatingRemainder(dividingBy: 1) == 0 && num <= Double(Int64.max) && num >= Double(Int64.min) {
                return .int(Int64(num))
            } else {
                return .double(num)
            }
        case .string(let str):
            // Try to parse string as number
            if let intValue = Int64(str) {
                return .int(intValue)
            } else if let doubleValue = Double(str) {
                return .double(doubleValue)
            } else {
                return .int(0) // Default to 0 for invalid strings
            }
        case .boolean(let bool):
            return .int(bool ? 1 : 0)
        case .null:
            return .int(0)
        default:
            return .int(0)
        }
    }
    
    /// Converts a FormulaValue array to a readable string representation
    /// - Parameter array: The array of FormulaValue to convert
    /// - Returns: A string representation of the array
    private func arrayToString(_ array: [FormulaValue]) -> String {
        let stringElements = array.map { value -> String in
            switch value {
            case .string(let str):
                return str
            case .number(let num):
                // Format numbers without unnecessary decimal places
                if num.truncatingRemainder(dividingBy: 1) == 0 {
                    return String(Int(num))
                } else {
                    return String(num)
                }
            case .boolean(let bool):
                return bool ? "true" : "false"
            case .array(let nestedArray):
                return "[\(arrayToString(nestedArray))]"
            case .dictionary(let dict):
                let dictString = dict.map { key, value in
                    return "\(key): \(formulaValueToString(value))"
                }.joined(separator: ", ")
                return "{\(dictString)}"
            case .null:
                return "null"
            case .date(let date):
                return String(date.timeIntervalSince1970 * 1000.0)
            case .error:
                return "error"
            case .lambda(_, _):
                return "lambda"
            case .undefined:
                return "null"
            }
        }
        return "[\(stringElements.joined(separator: ", "))]"
    }
    
    /// Converts a single FormulaValue to its string representation
    /// - Parameter value: The FormulaValue to convert
    /// - Returns: String representation of the value
    private func formulaValueToString(_ value: FormulaValue) -> String {
        switch value {
        case .string(let str):
            return str
        case .number(let num):
            if num.truncatingRemainder(dividingBy: 1) == 0 {
                return String(Int(num))
            } else {
                return String(num)
            }
        case .boolean(let bool):
            return bool ? "true" : "false"
        case .array(let array):
            return arrayToString(array)
        case .dictionary(let dict):
            let dictString = dict.map { key, value in
                return "\(key): \(formulaValueToString(value))"
            }.joined(separator: ", ")
            return "{\(dictString)}"
        case .null:
            return "null"
        case .date(let date):
            return String(date.timeIntervalSince1970 * 1000.0)
        case .error:
            return "error"
        case .lambda(_, _):
            return "lambda"
        case .undefined:
            return "null"
        }
    }
}

/// A lightweight context wrapper that adds temporary variables without triggering expensive initialization
/// This prevents infinite recursion when array functions like find() need to create new contexts
private class TemporaryVariableContext: EvaluationContext {
    private let baseContext: JoyfillDocContext
    private let additionalVariables: [String: FormulaValue]
    
    init(baseContext: JoyfillDocContext, additionalVariables: [String: FormulaValue]) {
        self.baseContext = baseContext
        self.additionalVariables = additionalVariables
    }
    
    func resolveReference(_ name: String) -> Result<FormulaValue, FormulaError> {
        // First check additional variables (temporary lambda parameters)
        // Lambda parameters are stored without braces, so check both versions
        let cleanName = name.hasPrefix("{") && name.hasSuffix("}") 
                       ? String(name.dropFirst().dropLast()) 
                       : name
        
        // Handle property access on temporary variables (e.g., "row.price")
        if cleanName.contains(".") {
            let pathComponents = cleanName.split(separator: ".").map(String.init)
            if pathComponents.count >= 2 {
                let objectName = pathComponents[0]
                let propertyPath = Array(pathComponents.dropFirst())
                
                // Check if the object is in our temporary variables
                if let objectValue = additionalVariables[objectName] {
                    // Perform nested property access on the temporary variable
                    return resolveNestedPropertyAccess(on: objectValue, path: propertyPath, objectName: objectName)
                } else {
                    return .failure(.invalidReference("Temporary variable '\(objectName)' not found"))
                }
            }
        }
        
        // Check for the clean name (without braces) first
        if let value = additionalVariables[cleanName] {
            return .success(value)
        }
        
        // Also check the original name in case it was stored with braces
        if let value = additionalVariables[name] {
            return .success(value)
        }
        
        // Delegate to base context for all other references
        return baseContext.resolveReference(name)
    }
    
    func contextByAdding(variable name: String, value: FormulaValue) -> EvaluationContext {
        // Create a new lightweight context with the additional variable
        var newVariables = self.additionalVariables
        
        // Lambda parameters are passed without braces, so store them as-is
        // This ensures they can be resolved correctly by resolveReference
        newVariables[name] = value
        
        return TemporaryVariableContext(
            baseContext: self.baseContext,
            additionalVariables: newVariables
        )
    }
    
    /// Resolves nested property access on a FormulaValue (e.g., "children.schemaDepth2.0.text1")
    private func resolveNestedPropertyAccess(on value: FormulaValue, path: [String], objectName: String) -> Result<FormulaValue, FormulaError> {
        var currentValue = value
        
        for component in path {
            switch currentValue {
            case .dictionary(let dict):
                if let nextValue = dict[component] {
                    currentValue = nextValue
                } else {
                    // Missing property → null (like the array branch and JS/Kotlin): collection reads omit
                    // keys for empty cells, so a blank cell maps to null instead of being dropped by map().
                    return .success(.null)
                }
            case .array(let array):
                // Check if component is a numeric index
                if let index = Int(component), index >= 0, index < array.count {
                    currentValue = array[index]
                } else {
                    // Extract property from each item in array
                    var extractedValues: [FormulaValue] = []
                    for item in array {
                        if case .dictionary(let dict) = item {
                            if let value = dict[component] {
                                extractedValues.append(value)
                            } else {
                                extractedValues.append(.null)
                            }
                        } else {
                            return .failure(.typeMismatch(expected: "Array of dictionaries for property access", actual: "Array containing non-dictionary"))
                        }
                    }
                    currentValue = .array(extractedValues)
                }
            default:
                return .failure(.typeMismatch(expected: "Dictionary or Array for property access", actual: "Cannot access property '\(component)' on \(currentValue)"))
            }
        }
        
        return .success(currentValue)
    }
} 

extension JoyDocField {
    
    /// Recursively resolves dropdown/multiselect options in a collection element and its children
    /// This function determines the correct schema for each level and resolves options accordingly
    private func resolveCollectionElementWithSchemas(_ element: ValueElement, schemas: [String: Schema], isRootLevel: Bool = true) -> ValueElement {
        var resolvedElement = element
        
        // Determine which schema to use for this level
        let schemaToUse: Schema?
        if isRootLevel {
            // For root level, find the schema with root: true
            schemaToUse = schemas.values.first { $0.root == true }
        } else {
            // For nested levels, we need to determine which schema based on the context
            // Since we don't have direct schema context here, we'll use a fallback approach
            // This is a limitation of the current approach - we might need to pass schema context
            schemaToUse = schemas.values.first
        }
        
        // Build columns to resolve for this schema level
        var columnsToResolve: [String: (fieldType: ColumnTypes, options: [Option]?)] = [:]
        if let schema = schemaToUse, let tableColumns = schema.tableColumns {
            for column in tableColumns {
            if column.type == .dropdown || column.type == .multiSelect {
                    if let columnId = column.id, let columnType = column.type {
                        columnsToResolve[columnId] = (fieldType: columnType, options: column.options)
                    }
                }
            }
        }
        
        // Resolve dropdown/multiselect values in the element's cells
        if let cells = element.cells {
            var resolvedCells: [String: ValueUnion] = [:]
            
            for (columnId, cellValue) in cells {
                if let columnInfo = columnsToResolve[columnId] {
                    switch columnInfo.fieldType {
                    case .dropdown:
                        // Convert option ID to option value
                        if let optionId = cellValue.text,
                           let option = columnInfo.options?.first(where: { $0.id == optionId }) {
                            resolvedCells[columnId] = .string(option.value ?? "")
                        } else {
                            resolvedCells[columnId] = cellValue
                        }
                    case .multiSelect:
                        // Convert array of option IDs to array of option values
                        if let optionIds = cellValue.stringArray {
                            let optionValues = optionIds.compactMap { optionId in
                                columnInfo.options?.first(where: { $0.id == optionId })?.value
                            }
                            resolvedCells[columnId] = .array(optionValues)
                        } else {
                            resolvedCells[columnId] = cellValue
                        }
                    default:
                        resolvedCells[columnId] = cellValue
                    }
                } else {
                    resolvedCells[columnId] = cellValue
                }
            }
            
            resolvedElement.cells = resolvedCells
        }
        
        // Recursively resolve children with their specific schemas
        if let childrens = element.childrens {
            var resolvedChildrens: [String: Children] = [:]
            
            for (schemaId, childrenValue) in childrens {
                if let childElements = childrenValue.valueToValueElements {
                    let resolvedChildElements = childElements.map { childElement in
                        // For children, we need to use the specific schema for this schemaId
                        return resolveCollectionElementForSchema(childElement, schemas: schemas, schemaId: schemaId)
                    }
                    var resolvedChildren = Children()
                    resolvedChildren.value = ValueUnion.valueElementArray(resolvedChildElements)
                    resolvedChildrens[schemaId] = resolvedChildren
                } else {
                    resolvedChildrens[schemaId] = childrenValue
                }
            }
            
            resolvedElement.childrens = resolvedChildrens
        }
        
        return resolvedElement
    }
    
    /// Resolves a collection element using a specific schema
    private func resolveCollectionElementForSchema(_ element: ValueElement, schemas: [String: Schema], schemaId: String) -> ValueElement {
        var resolvedElement = element
        
        // Get the specific schema for this level
        guard let schema = schemas[schemaId], let tableColumns = schema.tableColumns else {
            // If no schema found, still process children recursively
            if let childrens = element.childrens {
                var resolvedChildrens: [String: Children] = [:]
                
                for (childSchemaId, childrenValue) in childrens {
                    if let childElements = childrenValue.valueToValueElements {
                        let resolvedChildElements = childElements.map { childElement in
                            return resolveCollectionElementForSchema(childElement, schemas: schemas, schemaId: childSchemaId)
                        }
                        var resolvedChildren = Children()
                        resolvedChildren.value = ValueUnion.valueElementArray(resolvedChildElements)
                        resolvedChildrens[childSchemaId] = resolvedChildren
                    } else {
                        resolvedChildrens[childSchemaId] = childrenValue
                    }
                }
                
                resolvedElement.childrens = resolvedChildrens
            }
            return resolvedElement
        }
        
        // Build columns to resolve for this specific schema
        var columnsToResolve: [String: (fieldType: ColumnTypes, options: [Option]?)] = [:]
        for column in tableColumns {
            if column.type == .dropdown || column.type == .multiSelect {
                if let columnId = column.id, let columnType = column.type {
                    columnsToResolve[columnId] = (fieldType: columnType, options: column.options)
                }
            }
        }
        
        // Resolve dropdown/multiselect values in the element's cells
        if let cells = element.cells {
            var resolvedCells: [String: ValueUnion] = [:]
            
            for (columnId, cellValue) in cells {
                if let columnInfo = columnsToResolve[columnId] {
                    switch columnInfo.fieldType {
                    case .dropdown:
                        // Convert option ID to option value
                        if let optionId = cellValue.text,
                           let option = columnInfo.options?.first(where: { $0.id == optionId }) {
                            resolvedCells[columnId] = .string(option.value ?? "")
                        } else {
                            resolvedCells[columnId] = cellValue
                        }
                    case .multiSelect:
                        // Convert array of option IDs to array of option values
                        if let optionIds = cellValue.stringArray {
                            let optionValues = optionIds.compactMap { optionId in
                                columnInfo.options?.first(where: { $0.id == optionId })?.value
                            }
                            resolvedCells[columnId] = .array(optionValues)
                        } else {
                            resolvedCells[columnId] = cellValue
                        }
                    default:
                        resolvedCells[columnId] = cellValue
                    }
                } else {
                    resolvedCells[columnId] = cellValue
                }
            }
            
            resolvedElement.cells = resolvedCells
        }
        
        // Recursively resolve children
        if let childrens = element.childrens {
            var resolvedChildrens: [String: Children] = [:]
            
            for (childSchemaId, childrenValue) in childrens {
                if let childElements = childrenValue.valueToValueElements {
                    let resolvedChildElements = childElements.map { childElement in
                        return resolveCollectionElementForSchema(childElement, schemas: schemas, schemaId: childSchemaId)
                    }
                    var resolvedChildren = Children()
                    resolvedChildren.value = ValueUnion.valueElementArray(resolvedChildElements)
                    resolvedChildrens[childSchemaId] = resolvedChildren
                } else {
                    resolvedChildrens[childSchemaId] = childrenValue
                }
            }
            
            resolvedElement.childrens = resolvedChildrens
        }
        
        return resolvedElement
    }
    
    public var resolvedValue: ValueUnion? {
        switch fieldType {
        case .multiSelect:
            guard let selectedOptions = value?.stringArray else { return value }
            let options = options?.filter { selectedOptions.contains($0.id!)}.map { $0.value! } ?? []
            return .array(options)
        case .text:
            return value ?? .string("")
        case .number:
            return value ?? .double(0)
        case .dropdown:
            let text = value?.text
            let option = options?.first { $0.id == text }
            return .string(option?.value ?? "")
        case .table:
            // Get original value elements and filter deleted rows
            guard let allValueElements = value?.valueElements else { return value }
            
            // Filter out deleted rows (requirement #2)
            var nonDeletedElements = allValueElements.filter { $0.deleted != true }
           
            if let rowOrder = self.rowOrder {
                nonDeletedElements.sort { (rowA, rowB) -> Bool in
                    guard let idA = rowA.id,
                          let idB = rowB.id,
                          let indexA = rowOrder.firstIndex(of: idA),
                          let indexB = rowOrder.firstIndex(of: idB) else {
                        return false
                    }
                    return indexA < indexB
                }
            }
            
            // Process table elements with proper default values and dropdown resolution
            let processedElements = nonDeletedElements.map { element -> ValueElement in
                var processedElement = element
                
                // Process each column and add default values for missing cells (requirement #3)
                if let columns = tableColumns {
                    var cells = element.cells ?? [:]
                    
                    for column in columns {
                        guard let columnId = column.id else { continue }
                        
                        if cells[columnId] == nil {
                            // Cell is missing/empty - provide default based on column type
                            switch column.type {
                            case .text, .dropdown, .block:
                                cells[columnId] = .string("")
                            case .number:
                                cells[columnId] = .double(0)
                            case .multiSelect:
                                cells[columnId] = .array([])
                            case .date, .signature, .image:
                                cells[columnId] = .null
                            default:
                                cells[columnId] = .string("")
                            }
                        } else {
                            // Handle dropdown/multiselect option resolution
                            if let cellValue = cells[columnId] {
                                switch column.type {
                                case .dropdown:
                                    let rawValue = cellValue.text
                                    if let optionValue = column.options?.first(where: { $0.id == rawValue })?.value {
                                        cells[columnId] = .string(optionValue)
                                    }
                                case .multiSelect:
                                    let rawArray = cellValue.stringArray ?? []
                                    let resolvedOptions = rawArray.compactMap { rawId in
                                        return column.options?.first(where: { $0.id == rawId })?.value
                                    }
                                    cells[columnId] = .array(resolvedOptions)
                                default:
                                    break
                                }
                            }
                        }
                    }
                    
                    processedElement.cells = cells
                }
                
                return processedElement
            }
            
            return .valueElementArray(processedElements)
            
        case .collection:
            // Handle collection fields with dropdown/multiselect option resolution
            guard let allValueElements = value?.valueElements else { return value }
            
            // Filter out deleted rows
            let nonDeletedElements = allValueElements.filter { $0.deleted != true }
            
            // Check if we have any schemas with dropdown/multiselect columns
            guard let schemas = schema else { 
                return .valueElementArray(nonDeletedElements)
            }
            
            // Process all value elements (rows) and their nested children
            let resolvedValueElements = nonDeletedElements.map { element in
                return resolveCollectionElementWithSchemas(element, schemas: schemas)
            }
            
            return .valueElementArray(resolvedValueElements)
            
        default:
            return value
        }
    }
}

// MARK: - Table cell formulas

/// Maps the identifiers written inside a column formula onto canonical column IDs.
///
/// Resolution priority, highest first:
/// 1. column `id` — the one handle guaranteed unique and never reassigned
/// 2. column `title`
/// 3. spreadsheet letter derived from the column's position (`A` … `Z`, `AA`, …)
///
/// A column's `identifier` field plays no part here — only `id`, `title` and letter resolve.
///
/// Matching is case-insensitive throughout, so `=A+B` and `=a+b` are the same formula.
/// Within a single tier the left-most column wins, so a duplicated title never
/// silently re-points an existing formula when a column is appended.
struct ColumnReferenceResolver {
    private let nameMap: [String: String]
    private let letterMap: [String: String]

    /// - Parameter columns: the table's columns, in display order. Position determines
    ///   the spreadsheet letter, so the order matters.
    init(columns: [FieldTableColumn]) {
        var names: [String: String] = [:]
        var letters: [String: String] = [:]

        // id claims first: it is the only one of these that is always unique and stable.
        for column in columns {
            guard let id = column.id else { continue }
            Self.insertIfAbsent(&names, key: id, value: id)
        }
        for (index, column) in columns.enumerated() {
            guard let id = column.id else { continue }
            Self.insertIfAbsent(&letters, key: Self.columnLetter(forIndex: index), value: id)
        }
        // Titles are a lower-confidence match than id, so they only claim a key once
        // every id has had its turn.
        for column in columns {
            guard let id = column.id else { continue }
            Self.insertIfAbsent(&names, key: column.title, value: id)
        }

        self.nameMap = names
        self.letterMap = letters
    }

    /// Resolves a formula token to a canonical column ID, or `nil` when the token
    /// names something outside this table (a document field, for instance).
    func columnID(for token: String) -> String? {
        let key = Self.normalize(token)
        guard !key.isEmpty else { return nil }
        return nameMap[key] ?? letterMap[key]
    }

    // MARK: - Spreadsheet letters

    /// Bijective base-26 column letter for a zero-based index: 0 → `A`, 25 → `Z`, 26 → `AA`.
    static func columnLetter(forIndex index: Int) -> String {
        guard index >= 0 else { return "" }
        var remaining = index
        var letters = ""
        repeat {
            let scalar = UnicodeScalar(UInt8(65 + remaining % 26))
            letters = String(Character(scalar)) + letters
            remaining = remaining / 26 - 1
        } while remaining >= 0
        return letters
    }

    // MARK: - Private

    private static func normalize(_ token: String) -> String {
        token.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private static func insertIfAbsent(_ map: inout [String: String], key: String?, value: String) {
        guard let key = key else { return }
        let normalized = normalize(key)
        guard !normalized.isEmpty, map[normalized] == nil else { return }
        map[normalized] = value
    }
}


/// Column metadata for one table, built once from its column definitions.
struct TableCellFormulaSetup {
    /// Identifies the field and schema this setup describes. Anything derived from it —
    /// notably parsed formulas, whose escaping depends on this schema's column ids —
    /// must be cached under the same key, never under the field id alone.
    let cacheKey: String
    /// Maps a token in a formula to a canonical column id, by id → name → letter.
    let resolver: ColumnReferenceResolver
    /// Column id → its declared type, so a cell is read as what it is rather than guessed.
    let types: [String: ColumnTypes]
    /// Column id → (option id → label), for dropdown and multiSelect columns.
    let optionLabels: [String: [String: String]]
    /// Column id → a formula declared on the column, applying to every row that has
    /// not overridden it. Never copied into a cell; evaluated per row.
    let columnFormulas: [String: String]
    /// Column id → the formula columns to recompute when it changes, chains included.
    /// Comes from the column definitions, so no cell edit can invalidate it.
    let columnDependents: [String: Set<String>]
}

/// What the view model gets back for a single cell.
struct CellFormulaValue {
    /// Text to display: the evaluated result, or `"Error"`.
    let text: String
    let isError: Bool
}

/// Excel-style formulas for table cells.
///
/// Built on the same machinery as field formulas rather than beside it: the same parser,
/// the same evaluator, the same 46 functions, and the same recursive resolution with an
/// in-progress set for cycles that `resolveSimpleFieldReference` uses. A cell formula
/// reads its own row only: anything that is not one of its columns is an error.
///
/// Nothing is cached and nothing is written back: a cell's stored value is the formula the
/// author typed, and the result is computed on demand and only displayed.
///
/// The rule for what counts as a formula, in one place: a **cell** whose value starts with
/// `=` owns its formula; otherwise the **column**'s default applies; a cell holding real
/// data is a literal and is never computed.
extension JoyfillDocContext {

    // MARK: Queries used by the view model

    // MARK: Evaluation

    /// Evaluates a cell, or returns `nil` when it holds no formula.
    ///
    /// The row arrives from the view model that owns it, so nothing here has to find it.
    /// Recursion is how a formula reading another computed column gets a fresh value:
    /// `RowCellContext` calls back in here per column reference, and `cellsInProgress`
    /// stops that recursion becoming a loop.
    func evaluateCell(fieldID: String,
                      setup: TableCellFormulaSetup,
                      row: ValueElement,
                      columnID: String) -> Result<FormulaValue, FormulaError>? {
        guard let rowID = row.id,
              let body = activeFormula(setup: setup, row: row, columnID: columnID) else { return nil }

        let cellID = CellID(rowID: rowID, columnID: columnID)
        noteCellReads([cellID])
        // Reusable unless it, or a cell it read, is mid-evaluation now.
        if let cached = cellValuesInPass?[cellID],
           !cellsInProgress.contains(cellID), cached.reads.isDisjoint(with: cellsInProgress) {
            noteCellReads(cached.reads)
            return cached.result
        }
        guard !cellsInProgress.contains(cellID) else {
            return .failure(.circularReference("Circular reference at column '\(columnID)'"))
        }
        cellsInProgress.insert(cellID)
        defer { cellsInProgress.remove(cellID) }
        cellReadsInProgress.append([])

        let result: Result<FormulaValue, FormulaError>
        if let ast = parsedCellFormula(body: body, setup: setup) {
            let context = RowCellContext(document: self, setup: setup, fieldID: fieldID, row: row)
            let evaluated = cellEvaluator.evaluate(node: ast, context: context)
            // An engine-level `.error` value is an error to the caller.
            if case .success(.error(let error)) = evaluated {
                result = .failure(error)
            } else {
                result = evaluated
            }
        } else {
            result = .failure(.syntaxError("Invalid formula '=\(body)'"))
        }

        let reads = cellReadsInProgress.removeLast()
        // Cacheable when nothing it read was already in progress above it.
        if reads.isDisjoint(with: cellsInProgress.subtracting([cellID])) {
            cellValuesInPass?[cellID] = (result, reads)
        }
        noteCellReads(reads)
        return result
    }

    /// Adds `cells` to the reads of the evaluation that is asking, if any.
    private func noteCellReads(_ cells: Set<CellID>) {
        guard !cellReadsInProgress.isEmpty else { return }
        cellReadsInProgress[cellReadsInProgress.count - 1].formUnion(cells)
    }

    /// Reads a cell as data: its literal value, or its result when it holds a formula.
    func cellInputValue(setup: TableCellFormulaSetup,
                        fieldID: String,
                        row: ValueElement,
                        columnID: String) -> FormulaValue {
        if let result = evaluateCell(fieldID: fieldID, setup: setup, row: row, columnID: columnID) {
            switch result {
            case .success(let value):
                return value
            case .failure(let error):
                // Surface the failure as a value so it propagates rather than silently
                // reading as zero — this is what makes a cycle visible.
                return .error(error)
            }
        }
        return storedCellValue(row.cells?[columnID], setup: setup, columnID: columnID)
    }

    // MARK: Reading and displaying cells

    /// Converts a stored cell into the value a formula should see.
    ///
    /// Driven by the column's declared type rather than the value's shape, so a large
    /// number in a number column stays a number — `convertValueUnionToFormulaValue`
    /// would read it as a date. Blanks come from the SDK's own `getDefaultFormulaValue`,
    /// so an empty numeric cell is `0` and `=A+C` over two blanks is `0`, not a type error.
    func storedCellValue(_ value: ValueUnion?,
                         setup: TableCellFormulaSetup,
                         columnID: String) -> FormulaValue {
        let type = setup.types[columnID] ?? .unknown
        guard let value = value, !isBlankCell(value) else {
            return getDefaultFormulaValue(for: type)
        }

        switch type {
        case .number, .progress:
            if let number = value.number { return .number(number) }
            if case .string(let text) = value, let number = Double(text) { return .number(number) }
            return getDefaultFormulaValue(for: type)

        case .date:
            guard let millis = value.number else { return .null }
            return .date(Date(timeIntervalSince1970: millis / 1000))

        case .dropdown:
            guard let id = value.text else { return .string("") }
            return .string(setup.optionLabels[columnID]?[id] ?? id)

        case .multiSelect:
            let ids = value.multiSelector ?? []
            let labels = setup.optionLabels[columnID] ?? [:]
            return .array(ids.map { .string(labels[$0] ?? $0) })

        default:
            // Text stays text. Reading it as a number would change the value for every
            // consumer, not just arithmetic — `00123` would reach CONCAT as `123`, and the
            // same goes for postcodes, part numbers and anything else that is digits but
            // not a quantity. Arithmetic on a text cell asks for TONUMBER.
            return value.text.map(FormulaValue.string) ?? .null
        }
    }

    /// Renders a computed value as the text the grid should show.
    func cellDisplayText(_ value: FormulaValue,
                         setup: TableCellFormulaSetup?,
                         columnID: String) -> String {
        switch value {
        case .null, .undefined:
            return ""
        case .string(let text):
            // A result may come back as an option id; show its label.
            return setup?.optionLabels[columnID]?[text] ?? text
        case .boolean(let flag):
            return flag ? "true" : "false"
        case .number(let number):
            if setup?.types[columnID] == .date {
                return ValueUnion.double(number).dateTime(format: .empty) ?? ""
            }
            // Whole numbers lose the trailing .0, so `=1+1` reads as `2`.
            if number.rounded() == number, let whole = Int(exactly: number.rounded()) {
                return String(whole)
            }
            return number.trimmedDisplayText
        case .date(let date):
            return ValueUnion.double(date.timeIntervalSince1970 * 1000).dateTime(format: .empty) ?? ""
        case .array(let elements):
            return elements.map { cellDisplayText($0, setup: setup, columnID: columnID) }.joined(separator: ", ")
        case .dictionary, .lambda, .error:
            return ""
        }
    }

    /// `true` when a stored cell holds no meaningful value.
    ///
    /// Deliberately not `ValueUnion.nullOrEmpty`, whose `.bool` case returns the boolean
    /// itself and whose numeric cases can never be true. A real `0` or `false` is data.
    func isBlankCell(_ value: ValueUnion) -> Bool {
        switch value {
        case .null:                         return true
        case .string(let text):             return text.isEmpty
        case .array(let items):             return items.isEmpty
        case .valueElementArray(let items): return items.isEmpty
        case .dictionary(let items):        return items.isEmpty
        case .double, .int, .bool:          return false
        }
    }

    // MARK: Formula lookup

    /// A value is a formula only when it starts with `=`. The single rule, applied
    /// identically to a cell's value and to a column's default.
    static func formulaSource(of raw: String?) -> String? {
        guard let raw = raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.first == "=" else { return nil }
        let body = String(trimmed.dropFirst()).trimmingCharacters(in: .whitespacesAndNewlines)
        return body.isEmpty ? nil : body
    }

    /// Parses a formula with the shared parser, escaping column ids the lexer cannot read.
    func parsedCellFormula(body: String, setup: TableCellFormulaSetup) -> ASTNode? {
        // Keyed by the setup, not the field: escaping a digit-leading column id depends
        // on this schema's columns, so two schemas can compile the same text differently.
        if let ast = cellASTs[setup.cacheKey]?[body] { return ast }
        guard case .success(let parsed) = parser.parse(formula: body) else { return nil }
        let ast = JoyfillDocContext.coerceTextCellsForArithmetic(parsed, setup: setup)
        cellASTs[setup.cacheKey, default: [:]][body] = ast
        return ast
    }

    /// `SUM`/`MIN`/`MAX`/`AVG`/etc., and the arithmetic operators `+`/`-`/`*`/`/`, are a type
    /// error on text columns otherwise — text cells stay `.string` by design (see
    /// `storedCellValue`). One rule for the whole family rather than a per-function patch.
    /// `+` means addition here, not concatenation — use `CONCAT()` for joining text.
    private static let numericFunctionNames: Set<String> =
        ["SUM", "MIN", "MAX", "AVG", "AVERAGE", "ROUND", "CEIL", "FLOOR", "SQRT", "MOD", "POW", "ABS"]
    private static let arithmeticOperators: Set<String> = ["+", "-", "*", "/"]
    /// Types left unwrapped: numbers need no TONUMBER, and TONUMBER would reject a
    /// multi-select array or a date — both of which the evaluator already handles itself.
    private static let alreadyNumericTypes: Set<ColumnTypes> = [.number, .progress, .multiSelect, .date]
    /// Internal name of the text-to-number function the rewrite inserts.
    private static let textCellNumberFunction = "__TEXT_CELL_NUMBER"

    /// Default functions plus `textCellNumberFunction`: one read, blank → 0, else TONUMBER.
    static func cellFunctionRegistry() -> FunctionRegistry {
        let registry = FunctionRegistry()
        guard let toNumber = registry.lookup(name: "TONUMBER") else { return registry }
        registry.register(name: textCellNumberFunction) { args, context, evaluator in
            guard args.count == 1 else { return toNumber(args, context, evaluator) }
            switch evaluator.evaluate(node: args[0], context: context) {
            case .failure(let error), .success(.error(let error)):
                return .failure(error)
            case .success(.string("")):
                return .success(.number(0))
            case .success(let value):
                return toNumber([.literal(value)], context, evaluator)
            }
        }
        return registry
    }

    /// `boundNames` holds the parameters of every enclosing lambda. They shadow columns at
    /// evaluation time (`RowCellContext` checks variables first, by exact name), so a
    /// reference to one is a local value, never a text cell to coerce.
    private static func coerceTextCellsForArithmetic(_ node: ASTNode,
                                                     setup: TableCellFormulaSetup,
                                                     boundNames: Set<String> = []) -> ASTNode {
        func recurse(_ node: ASTNode) -> ASTNode {
            coerceTextCellsForArithmetic(node, setup: setup, boundNames: boundNames)
        }
        // A bare reference is coerced directly; anything else (a nested call or operation)
        // is walked instead, so e.g. `ROUND(text2/text1, 2)` still reaches the division.
        func operand(_ node: ASTNode) -> ASTNode {
            guard case .reference(let token) = node else { return recurse(node) }
            guard !boundNames.contains(token),
                  let columnID = setup.resolver.columnID(for: token),
                  let type = setup.types[columnID],
                  !alreadyNumericTypes.contains(type)
            else { return node }
            return .functionCall(name: textCellNumberFunction, arguments: [node])
        }

        switch node {
        case .functionCall(let name, let arguments) where numericFunctionNames.contains(name.uppercased()):
            return .functionCall(name: name, arguments: arguments.map(operand))
        case .functionCall(let name, let arguments):
            return .functionCall(name: name, arguments: arguments.map(recurse))
        case .infixOperation(let op, let left, let right) where arithmeticOperators.contains(op):
            return .infixOperation(operator: op, left: operand(left), right: operand(right))
        case .infixOperation(let op, let left, let right):
            return .infixOperation(operator: op, left: recurse(left), right: recurse(right))
        case .prefixOperation(let op, let operand):
            return .prefixOperation(operator: op, operand: recurse(operand))
        case .arrayLiteral(let elements):
            return .arrayLiteral(elements.map(recurse))
        case .objectLiteral(let pairs):
            return .objectLiteral(pairs.map { ($0.0, recurse($0.1)) })
        case .lambda(let parameters, let body):
            let body = coerceTextCellsForArithmetic(body, setup: setup,
                                                    boundNames: boundNames.union(parameters))
            return .lambda(parameters: parameters, body: body)
        case .arrayAccess(let array, let index):
            return .arrayAccess(array: recurse(array), index: recurse(index))
        case .propertyAccess(let object, let property):
            return .propertyAccess(object: recurse(object), property: property)
        case .literal, .reference:
            return node
        }
    }

    /// The formula that applies to a cell, or `nil` when it holds none.
    ///
    /// Priority, and how each case persists:
    ///
    /// 1. the **cell**'s own value starts with `=` — the user typed it, and it is stored
    ///    on the cell in the JSON;
    /// 2. the cell holds any other real value — a plain entry, left exactly as it is;
    /// 3. the cell is empty and the **column** declares a formula — it applies to this
    ///    row, and the cell stays `null`. Neither the formula nor its result is written
    ///    to the cell, so a column-driven table persists as nulls.
    func activeFormula(setup: TableCellFormulaSetup, row: ValueElement, columnID: String) -> String? {
        // Only formula-capable columns (text and label/block) carry a formula; `=1+1` in a barcode cell is text.
        guard let type = setup.types[columnID],
              JoyfillDocContext.formulaCapableTypes.contains(type) else { return nil }
        let cell = row.cells?[columnID]
        if let body = JoyfillDocContext.formulaSource(of: cell?.text) {
            return body
        }
        if let cell = cell, !isBlankCell(cell) {
            return nil
        }
        return setup.columnFormulas[columnID]
    }

    // MARK: Table setup

    /// Reads what `buildTableFormulaSetups` cached in `init`. Never touches the document,
    /// so it is safe from the background queue a collection builds its cells on.
    func tableSetup(fieldID: String, schemaID: String?) -> TableCellFormulaSetup? {
        return tableSetups[setupKey(fieldID: fieldID, schemaID: schemaID)]
    }

    private func cacheTableSetup(fieldID: String, schemaID: String?, columns: [FieldTableColumn]?) {
        let key = setupKey(fieldID: fieldID, schemaID: schemaID)
        guard let columns = columns, !columns.isEmpty else { return }

        var types: [String: ColumnTypes] = [:]
        var optionLabels: [String: [String: String]] = [:]
        var columnFormulas: [String: String] = [:]

        for column in columns {
            guard let columnID = column.id else { continue }
            types[columnID] = column.type ?? .unknown
            if let body = JoyfillDocContext.formulaSource(of: column.value?.text) {
                columnFormulas[columnID] = body
            }
            if column.type == .dropdown || column.type == .multiSelect {
                var labels: [String: String] = [:]
                for option in column.options ?? [] {
                    if let id = option.id { labels[id] = option.value ?? "" }
                }
                optionLabels[columnID] = labels
            }
        }

        // Parsing needs this schema's resolver, so build the setup before its map.
        let base = TableCellFormulaSetup(cacheKey: key,
                                         resolver: ColumnReferenceResolver(columns: columns),
                                         types: types,
                                         optionLabels: optionLabels,
                                         columnFormulas: columnFormulas,
                                         columnDependents: [:])
        let setup = TableCellFormulaSetup(cacheKey: key,
                                          resolver: base.resolver,
                                          types: types,
                                          optionLabels: optionLabels,
                                          columnFormulas: columnFormulas,
                                          columnDependents: columnDependents(for: base))
        tableSetups[key] = setup
    }

    // MARK: Stored results

    /// Column types that can carry a formula: text and label (`block`) columns in v1.
    static let formulaCapableTypes: Set<ColumnTypes> = [.text, .block]

    /// The evaluated result for one cell, or `nil` when it holds no formula.
    /// The single read for everything that displays, filters or sorts a formula cell.
    func cellFormulaValue(columnID: String, fieldID: String, rowID: String) -> CellFormulaValue? {
        return cellResults[fieldID]?[CellID(rowID: rowID, columnID: columnID)]
    }

    /// Evaluates every formula cell of a row. Called as rows are built, so a row has its
    /// values before anything asks for them.
    func storeFormulaValues(fieldID: String, schemaID: String?, row: ValueElement) {
        guard let setup = tableSetup(fieldID: fieldID, schemaID: schemaID), let rowID = row.id,
              hasFormulaWork(setup: setup, fieldID: fieldID, row: row) else { return }
        store(Array(setup.types.keys), fieldID: fieldID, setup: setup, row: row, rowID: rowID)
    }

    /// All three matter: a cleared cell formula still leaves a result to drop, and a cell
    /// can carry a formula in a table whose columns declare none.
    private func hasFormulaWork(setup: TableCellFormulaSetup, fieldID: String, row: ValueElement) -> Bool {
        if !setup.columnFormulas.isEmpty { return true }
        if !(cellResults[fieldID]?.isEmpty ?? true) { return true }
        return row.cells?.values.contains { JoyfillDocContext.formulaSource(of: $0.text) != nil } ?? false
    }

    /// Recomputes the cells of one row after a change to `editedColumnID`.
    ///
    /// References are same-row, so only this row can be affected. The set starts with the
    /// edited column itself, because clearing a cell hands the row back to its column
    /// formula, and with every cell carrying a formula of its own — those belong to the
    /// row, so a map built from the column definitions cannot see them. It then closes
    /// over `columnDependents`, which is what picks up a column formula reading either.
    func refreshDependentCellFormulas(fieldID: String, schemaID: String? = nil, editedColumnID: String, row: ValueElement) {
        guard let setup = tableSetup(fieldID: fieldID, schemaID: schemaID), let rowID = row.id else { return }

        guard hasFormulaWork(setup: setup, fieldID: fieldID, row: row) else { return }

        var columns: Set<String> = [editedColumnID]
        for (columnID, value) in row.cells ?? [:]
        where JoyfillDocContext.formulaSource(of: value.text) != nil {
            columns.insert(columnID)
        }

        // One pass is enough. `columnDependents` is already transitive across column
        // formulas, and a chain can only leave it through a cell formula — whose column
        // is in the seed already, so whatever reads it is one lookup away.
        for columnID in Array(columns) {
            columns.formUnion(setup.columnDependents[columnID] ?? [])
        }
        store(Array(columns), fieldID: fieldID, setup: setup, row: row, rowID: rowID)
    }

    /// Drops the results of rows that no longer exist.
    func removeFormulaValues(fieldID: String, rowIDs: [String]) {
        guard let field = cellResults[fieldID] else { return }
        let dropped = Set(rowIDs)
        cellResults[fieldID] = field.filter { !dropped.contains($0.key.rowID) }
    }

    /// True when the value is, or holds, an evaluation error. Checked on the value rather
    /// than its rendered text, so user text that merely looks like `#DIV/0!` stays text.
    private static func containsFormulaError(_ value: FormulaValue) -> Bool {
        switch value {
        case .error: return true
        case .array(let items): return items.contains(where: containsFormulaError)
        case .dictionary(let dict): return dict.values.contains(where: containsFormulaError)
        default: return false
        }
    }

    /// Evaluates the given columns of one row and writes the results. A column with no
    /// formula is cleared rather than skipped, so deleting a formula drops its result.
    private func store(_ columns: [String],
                       fieldID: String,
                       setup: TableCellFormulaSetup,
                       row: ValueElement,
                       rowID: String) {
        cellValuesInPass = [:]
        defer { cellValuesInPass = nil }

        let requested = Set(columns)
        for columnID in evaluationOrder(columns, setup: setup, row: row) {
            // Read-only dependency: compute it for the cache, don't store it.
            guard requested.contains(columnID) else {
                _ = evaluateCell(fieldID: fieldID, setup: setup, row: row, columnID: columnID)
                continue
            }
            let cell = CellID(rowID: rowID, columnID: columnID)
            guard let type = setup.types[columnID],
                  JoyfillDocContext.formulaCapableTypes.contains(type),
                  let result = evaluateCell(fieldID: fieldID, setup: setup, row: row, columnID: columnID) else {
                cellResults[fieldID]?[cell] = nil
                continue
            }
            switch result {
            case .failure:
                cellResults[fieldID, default: [:]][cell] = CellFormulaValue(text: "Error", isError: true)
            case .success(let value):
                cellResults[fieldID, default: [:]][cell] = Self.containsFormulaError(value)
                    ? CellFormulaValue(text: "Error", isError: true)
                    : CellFormulaValue(text: cellDisplayText(value, setup: setup, columnID: columnID),
                                       isError: false)
            }
        }
    }

    /// `columns` with their dependencies first, so long chains don't recurse deeply.
    private func evaluationOrder(_ columns: [String],
                                 setup: TableCellFormulaSetup,
                                 row: ValueElement) -> [String] {
        var order: [String] = []
        var seen: Set<String> = []
        var pending: [(columnID: String, readsDone: Bool)] = columns.reversed().map { ($0, false) }
        while let (columnID, readsDone) = pending.popLast() {
            if readsDone {
                order.append(columnID)
                continue
            }
            guard seen.insert(columnID).inserted else { continue }
            pending.append((columnID, true))
            guard let body = activeFormula(setup: setup, row: row, columnID: columnID),
                  let ast = parsedCellFormula(body: body, setup: setup) else { continue }
            var references: [String] = []
            extractReferencesFromNode(ast, references: &references)
            for reference in references {
                if let read = setup.resolver.columnID(for: reference), !seen.contains(read) {
                    pending.append((read, false))
                }
            }
        }
        return order
    }

    // MARK: Column dependencies

    /// Inverts the column formulas into that map, following chains; `visited` guards cycles.
    /// Cell-level formulas belong to a row, not the schema, so they are not in here.
    private func columnDependents(for setup: TableCellFormulaSetup) -> [String: Set<String>] {
        var reads: [String: Set<String>] = [:]
        for (columnID, body) in setup.columnFormulas {
            guard let ast = parsedCellFormula(body: body, setup: setup) else { continue }
            var references: [String] = []
            extractReferencesFromNode(ast, references: &references)
            reads[columnID] = Set(references.compactMap { setup.resolver.columnID(for: $0) })
        }

        var dependents: [String: Set<String>] = [:]
        for columnID in reads.keys {
            var visited: Set<String> = [columnID]
            var pending = Array(reads[columnID] ?? [])
            while let next = pending.popLast() {
                guard visited.insert(next).inserted else { continue }
                dependents[next, default: []].insert(columnID)
                pending.append(contentsOf: reads[next] ?? [])
            }
        }
        return dependents
    }
}

private extension Double {
    /// `%.15g` drops the binary-float tail — a double carries about 15 usable significant
    /// digits — so `1.1 * 3` reads as `3.3` rather than `3.3000000000000003`.
    var trimmedDisplayText: String {
        isFinite ? String(format: "%.15g", self) : String(self)
    }
}

/// Row scope for a cell formula.
///
/// Layered over `JoyfillDocContext` exactly as `TemporaryVariableContext` is, but it
/// answers for the row's own columns and refuses everything else — a formula reads its
/// row, never the wider document.
private struct RowCellContext: EvaluationContext {
    let document: JoyfillDocContext
    let setup: TableCellFormulaSetup
    let fieldID: String
    let row: ValueElement
    var variables: [String: FormulaValue] = [:]

    func resolveReference(_ name: String) -> Result<FormulaValue, FormulaError> {
        // Lambda parameters shadow columns.
        if let variable = variables[name] {
            return .success(variable)
        }
        // Resolution happens here rather than at parse time: id -> name -> letter.
        if let columnID = setup.resolver.columnID(for: name) {
            return .success(document.cellInputValue(setup: setup, fieldID: fieldID, row: row, columnID: columnID))
        }
        // A cell formula reads its own row and nothing else. Falling through to the
        // document would make `=A * taxRate` evaluate once and then never again: results
        // are cached per row and nothing registers a dependency from a field back to a
        // table, so the cell would keep showing — and filtering and sorting on — a value
        // computed from a field that has since changed.
        return .failure(.invalidReference("'\(name)' is not a column of this row"))
    }

    func contextByAdding(variable name: String, value: FormulaValue) -> EvaluationContext {
        var copy = self
        copy.variables[name] = value
        return copy
    }
}
