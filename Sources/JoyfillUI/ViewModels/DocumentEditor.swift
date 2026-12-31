//
//  File.swift
//
//
//  Created by Vishnu Dutt on 21/11/24.
//

import Foundation
import JoyfillModel
import JSONSchema
import Combine

private enum ChangeTargetType: String {
    case fieldUpdate = "field.update"

    case fieldValueRowCreate = "field.value.rowCreate"
    case fieldValueBulkRowCreate = "field.value.bulkRowCreate"
    case fieldValueRowUpdate = "field.value.rowUpdate"
    case fieldValueRowDelete = "field.value.rowDelete"
    case fieldValueRowMove = "field.value.rowMove"
    case fieldValueBulkRowUpdate = "field.value.bulkRowUpdate"
    case fieldValueBulkRowDelete = "field.value.bulkRowDelete"

    case unknown
}

// Weak wrapper to hold multiple delegates without causing retain cycles
public class WeakDocumentEditorDelegate {
    weak var value: DocumentEditorDelegate?
    init(_ value: DocumentEditorDelegate) { self.value = value }
}

public protocol DocumentEditorDelegate: AnyObject {
    func applyRowEditChanges(change: Change)
    func insertRow(for change: Change)
    func deleteRow(for change: Change)
    func moveRow(for change: Change)
    func decoratorsDidChange()
    func cellVisibilityDidChange(columnIDs: Set<String>)
    func reloadFromModel()
}

public extension DocumentEditorDelegate {
    /// Default no-op so external conformers don't break. TableViewModel provides the real
    /// implementation, reloading its rows after a document formula replaces the whole table value.
    func reloadFromModel() {}

    /// Default no-op so external conformers don't break when the SDK adds
    /// decorator-cache refresh hooks. Internal view models (TableViewModel,
    /// CollectionViewModel) provide real implementations.
    func decoratorsDidChange() {}

    /// Default no-op. TableViewModel refreshes the given columns' cell visibility when a page field
    /// that drives their cellVisibilityLogic changes.
    func cellVisibilityDidChange(columnIDs: Set<String>) {}
}

public struct PageConfig: Equatable, Sendable {
    public var navigation: Bool          // was `navigation`
    public var enableDuplicates: Bool    // was `isPageDuplicateEnabled`
    public var enableDeletes: Bool       // was `isPageDeleteEnabled`
    public var currentPageID: String?    // was `pageID`

    public init(navigation: Bool = true,
                enableDuplicates: Bool = false,
                enableDeletes: Bool = false,
                currentPageID: String? = nil) {
        self.navigation = navigation
        self.enableDuplicates = enableDuplicates
        self.enableDeletes = enableDeletes
        self.currentPageID = currentPageID
    }
}

/// Host-configurable gate shown before deleting table/collection rows.
///
/// Single-row deletes use `title`/`description`/`submitText`; multi-row deletes use the `bulk*`
/// variants. Any `nil` field falls back to the matching default below. `{count}` in any resolved
/// string is replaced with the number of selected rows.
public struct RowDeleteConfirmationConfig: Equatable, Sendable {
    public var isEnabled: Bool
    public var title: String?
    public var description: String?
    public var submitText: String?
    public var cancelText: String?
    public var bulkTitle: String?
    public var bulkDescription: String?
    public var bulkSubmitText: String?

    public init(isEnabled: Bool = false,
                title: String? = nil,
                description: String? = nil,
                submitText: String? = nil,
                cancelText: String? = nil,
                bulkTitle: String? = nil,
                bulkDescription: String? = nil,
                bulkSubmitText: String? = nil) {
        self.isEnabled = isEnabled
        self.title = title
        self.description = description
        self.submitText = submitText
        self.cancelText = cancelText
        self.bulkTitle = bulkTitle
        self.bulkDescription = bulkDescription
        self.bulkSubmitText = bulkSubmitText
    }
}

extension RowDeleteConfirmationConfig {
    public enum Defaults {
        public static let title = "Delete 1 row?"
        public static let description = "This action cannot be undone."
        public static let submitText = "Delete"
        public static let cancelText = "Cancel"
        public static let bulkTitle = "Delete {count} rows?"
        public static let bulkDescription = "This action cannot be undone."
        public static let bulkSubmitText = "Delete"
    }

    /// Fully resolved copy for a confirmation prompt covering `count` rows.
    public struct Resolved: Equatable {
        public let title: String
        public let description: String
        public let submitText: String
        public let cancelText: String
    }

    /// Resolves config + defaults for `count` rows, substituting the `{count}` token.
    public func resolved(count: Int) -> Resolved {
        let isBulk = count > 1
        func sub(_ string: String) -> String {
            string.replacingOccurrences(of: "{count}", with: "\(count)")
        }
        let title = isBulk ? (bulkTitle ?? Defaults.bulkTitle) : (title ?? Defaults.title)
        let description = isBulk ? (bulkDescription ?? Defaults.bulkDescription) : (description ?? Defaults.description)
        let submit = isBulk ? (bulkSubmitText ?? Defaults.bulkSubmitText) : (submitText ?? Defaults.submitText)
        return Resolved(title: sub(title),
                        description: sub(description),
                        submitText: sub(submit),
                        cancelText: sub(cancelText ?? Defaults.cancelText))
    }
}

public struct DisplayConfig: Equatable, Sendable {
    public var singleClickRowEdit: Bool         // was `singleClickRowEdit`
    public var decorators: DecoratorConfig      // was `decoratorConfig`
    public var enableRowDuplicates: Bool        // SDK-level opt-in for row duplication
    public var clearHiddenColumnsOnDuplicate: Bool // SDK-level opt-in: when duplicating a row, blank the copied cells of fully-hidden columns
    public var fullWidthGrid: Bool              // SDK-level opt-in: table/collection grid runs edge-to-edge by ignoring horizontal safe-area insets
    public var hideFooterInRowForm: Bool        // SDK-level opt-in: hide the form footer inside the row-form modal sheet

    public init(singleClickRowEdit: Bool = false,
                decorators: DecoratorConfig = DecoratorConfig(),
                enableRowDuplicates: Bool = false,
                clearHiddenColumnsOnDuplicate: Bool = false,
                fullWidthGrid: Bool = false,
                hideFooterInRowForm: Bool = false) {
        self.singleClickRowEdit = singleClickRowEdit
        self.decorators = decorators
        self.enableRowDuplicates = enableRowDuplicates
        self.clearHiddenColumnsOnDuplicate = clearHiddenColumnsOnDuplicate
        self.fullWidthGrid = fullWidthGrid
        self.hideFooterInRowForm = hideFooterInRowForm
    }
}

public struct DocumentEditorConfig {
    public var mode: Mode
    public var license: String?
    public var validateSchema: Bool
    public var page: PageConfig
    public var display: DisplayConfig
    public var events: FormChangeEvent?
    public var rowDeleteConfirmation: RowDeleteConfirmationConfig

    public init(mode: Mode = .fill,
                events: FormChangeEvent? = nil,
                license: String? = nil,
                validateSchema: Bool = true,
                page: PageConfig = .init(),
                display: DisplayConfig = .init(),
                rowDeleteConfirmation: RowDeleteConfirmationConfig = .init()) {
        self.mode = mode
        self.license = license
        self.validateSchema = validateSchema
        self.page = page
        self.display = display
        self.events = events
        self.rowDeleteConfirmation = rowDeleteConfirmation
    }
}

public class DocumentEditor: ObservableObject {
    private(set) public var document: JoyDoc
    public var schemaError: SchemaValidationError?
    @Published public var currentPageID: String {
        didSet {
            handlePageChange(from: oldValue, to: currentPageID)
        }
    }
    @Published var currentPageOrder: [String] = []
    @Published var navigationFocusFieldId: String?
    let navigationPublisher = PassthroughSubject<NavigationTarget, Never>()
    let dismissNavigationPublisher = PassthroughSubject<String, Never>()
    public private(set) var openedNavigationFieldID: String? = nil
    var pendingNavigationTarget: NavigationTarget? = nil
    public private(set) var isCollectionFieldEnabled: Bool = false

    public var mode: Mode = .fill
    public var isPageDuplicateEnabled: Bool = true
    public var isPageDeleteEnabled: Bool = true
    @Published public internal(set) var showPageNavigationView: Bool = true
    @Published var showPageSelectionSheet: Bool = false

    /// Not `@Published` — the activate/deactivate methods below publish manually, only when it matters.
    private(set) var pageSheetHostStack: [UUID] = []
    public var singleClickRowEdit: Bool = false
    public var enableRowDuplicates: Bool = false
    @Published public internal(set) var clearHiddenColumnsOnDuplicate: Bool = false
    @Published public internal(set) var fullWidthGrid: Bool = false
    @Published public internal(set) var hideFooterInRowForm: Bool = false
    /// Seeded from `DocumentEditorConfig` at init; runtime-settable, e.g.
    /// `documentEditor.rowDeleteConfirmation = .init(isEnabled: true, description: "…")`.
    public var rowDeleteConfirmation: RowDeleteConfirmationConfig = RowDeleteConfirmationConfig()
    public var delegateMap: [String: WeakDocumentEditorDelegate] = [:]
    
    var fieldMap = [String: JoyDocField]() {
        didSet {
            document.fields = allFields
        }
    }
    
    @Published var pageFieldModels = [String: PageModel]()
    private var fieldPositionMap = [String: FieldPosition]()
    private var fieldIndexMap = [String: String]()
    public var events: FormChangeEvent?
    private(set) public var decoratorConfig: DecoratorConfig
    
    private var validationHandler: ValidationHandler!
    var conditionalLogicHandler: ConditionalLogicHandler!
    internal var joyDocContext: JoyfillDocContext!

    public init(document: JoyDoc,
                config: DocumentEditorConfig = DocumentEditorConfig()) {
        // Perform schema validation first
        if config.validateSchema {
            // Check for schema validation errors
            let schemaManager = JoyfillSchemaManager()
            if let schemaError = schemaManager.validateSchema(document: document) {
                // Schema validation failed - store error and return early
                self.schemaError = schemaError
                // Set empty document
                self.document = JoyDoc()
                self.mode = config.mode
                self.isPageDuplicateEnabled = config.page.enableDuplicates
                self.isPageDeleteEnabled = config.page.enableDeletes
                self.showPageNavigationView = config.page.navigation
                self.singleClickRowEdit = config.display.singleClickRowEdit
                self.enableRowDuplicates = config.display.enableRowDuplicates
                self.clearHiddenColumnsOnDuplicate = config.display.clearHiddenColumnsOnDuplicate
                self.fullWidthGrid = config.display.fullWidthGrid
                self.hideFooterInRowForm = config.display.hideFooterInRowForm
                self.currentPageID = ""
                self.events = config.events
                self.decoratorConfig = config.display.decorators
                self.rowDeleteConfirmation = config.rowDeleteConfirmation

                // Trigger onError callback if events handler is available
                config.events?.onError(error: .schemaValidationError(error: schemaError))
                return
            }
        }
        
        // Schema validation passed - proceed with normal initialization
        self.document = document
        self.mode = config.mode
        self.isPageDuplicateEnabled = config.mode == .readonly ? false : config.page.enableDuplicates
        self.isPageDeleteEnabled = config.mode == .readonly ? false : config.page.enableDeletes
        self.showPageNavigationView = config.page.navigation
        self.singleClickRowEdit = config.display.singleClickRowEdit
        self.enableRowDuplicates = config.display.enableRowDuplicates
        self.clearHiddenColumnsOnDuplicate = config.display.clearHiddenColumnsOnDuplicate
        self.fullWidthGrid = config.display.fullWidthGrid
        self.hideFooterInRowForm = config.display.hideFooterInRowForm
        self.currentPageID = ""
        self.events = config.events
        self.rowDeleteConfirmation = config.rowDeleteConfirmation
        // Set feature flags from license
        self.isCollectionFieldEnabled = LicenseValidator.isCollectionEnabled(licenseToken: config.license)
        self.decoratorConfig = config.display.decorators
        updateFieldMap()
        updateFieldPositionMap()
        self.conditionalLogicHandler = ConditionalLogicHandler(documentEditor: self)
        guard let firstFile = files.first, let fileID = firstFile.id else {
            return
        }

        for page in document.pagesForCurrentView {
            guard let pageID = page.id else { return }
            updatePageFieldModels(page, pageID, fileID)
        }
        self.validationHandler = ValidationHandler(documentEditor: self)
        self.currentPageID = document.firstValidPageID(for: config.page.currentPageID, conditionalLogicHandler: conditionalLogicHandler)
        self.joyDocContext = Joyfill.JoyfillDocContext(docProvider: self)
        self.currentPageOrder = document.pageOrderForCurrentView
    }
    
    @available(*, deprecated, message: "Use init(document:config:) with DocumentEditorConfig instead.")
    public convenience init(document: JoyDoc,
                            mode: Mode = .fill,
                            events: FormChangeEvent? = nil,
                            pageID: String? = nil,
                            navigation: Bool = true,
                            isPageDuplicateEnabled: Bool = false,
                            isPageDeleteEnabled: Bool = false,
                            validateSchema: Bool = true,
                            license: String? = nil,
                            singleClickRowEdit: Bool = false,
                            decoratorConfig: DecoratorConfig = DecoratorConfig()) {
        self.init(document: document,
                  config: DocumentEditorConfig(
                    mode: mode,
                    events: events,
                    license: license,
                    validateSchema: validateSchema,
                    page: PageConfig(navigation: navigation,
                                     enableDuplicates: isPageDuplicateEnabled,
                                     enableDeletes: isPageDeleteEnabled,
                                     currentPageID: pageID),
                    display: DisplayConfig(singleClickRowEdit: singleClickRowEdit,
                                           decorators: decoratorConfig)))
    }

    public func registerDelegate(_ delegate: DocumentEditorDelegate, for fieldID: String) {
        delegateMap[fieldID] = WeakDocumentEditorDelegate(delegate)
    }
    
    public func updateFieldMap() {
        // Build locally and assign once so fieldMap's didSet doesn't rebuild document.fields per field.
        var map = fieldMap
        document.fields.forEach { field in
            guard let fieldID = field.id else { return }
            var f = field
            _ = normalizeDecorateFlag(field: &f)
            map[fieldID] = f
        }
        fieldMap = map
    }
    
    public func updateFieldPositionMap() {
        mapWebViewToMobileViewIfNeeded(fieldPositions: document.fieldPositionsForCurrentView, isMobileViewActive: isMobileViewActive).forEach { fieldPosition in
            guard let fieldID = fieldPosition.field else { return }
            self.fieldPositionMap[fieldID] =  fieldPosition
        }
    }
    
    public func validate() -> Validation {
        return validationHandler.validate()
    }

    /// Validates based on a path string, returning a result scoped to the path depth.
    /// - `""` (or only whitespace): validates all pages and fields → `.page(Validation)`
    /// - `"pageId"`: validates all fields on the given page → `.page(Validation)`
    /// - `"pageId/fieldPositionId"`: validates the specific field → `.field(FieldValidity)` only when `pageId` matches the page that contains that field position; otherwise falls back to `.page` for `pageId`.
    /// - `"pageId/fieldPositionId/rowId"`: validates a specific row for table/collection fields → `.row(RowValidity)`; if row is not found → `.notFound`.
    /// - `"pageId/fieldPositionId/rowId/columnId"`: validates a specific row cell for table/collection fields → `.cell(CellValidity)`; if cell is not found → `.notFound`.
    /// - If `fieldPositionId` is provided but not found on the given page → `.notFound`.
    /// - Parameter path: Leading, trailing, and segment-adjacent whitespace (per segment) are ignored; other characters must match ids exactly.
    public func validate(path: String) -> ComponentValidity {
        return validationHandler.validate(path: path)
    }
    
    public func shouldShow(fieldID: String?) -> Bool {
        return conditionalLogicHandler.shouldShow(fieldID: fieldID)
    }
    
    public func shouldShowColumn(columnID: String, fieldID: String, schemaKey: String? = nil) -> Bool {
        return conditionalLogicHandler.shouldShow(columnID: columnID, fieldID: fieldID, schemaKey: schemaKey)
    }

    public func shouldShowCell(columnID: String, fieldID: String, rowID: String) -> Bool {
        return conditionalLogicHandler.shouldShowCell(fieldID: fieldID, columnID: columnID, rowID: rowID)
    }
    
    func refreshDependentCellLogic(fieldID: String, schemaID: String? = nil, editedColumnID: String, row: ValueElement) {
        conditionalLogicHandler.refreshDependentCellLogic(fieldID: fieldID, schemaID: schemaID, editedColumnID: editedColumnID, row: row)
    }

    func addCellLogicForNewRow(fieldID: String, schemaID: String? = nil, row: ValueElement) {
        conditionalLogicHandler.addCellLogicForNewRow(fieldID: fieldID, schemaID: schemaID, row: row)
    }

    func removeCellLogicForRow(fieldID: String, rowID: String) {
        conditionalLogicHandler.removeCellLogicForRow(fieldID: fieldID, rowID: rowID)
    }

    func removeCellLogicForRows(fieldID: String, rowIDs: Set<String>) {
        conditionalLogicHandler.removeCellLogicForRows(fieldID: fieldID, rowIDs: rowIDs)
    }
    
    /// Returns true if the field is force-hidden for the current view via hiddenViews. Takes precedence over conditional logic.
    public func isFieldForceHiddenByView(field: JoyDocField) -> Bool {
        guard let views = field.hiddenViews, !views.isEmpty else { return false }
        return views.contains(ViewType.mobile.rawValue)
    }
    
    public func shouldShow(pageID: String?) -> Bool {
        return conditionalLogicHandler.shouldShow(pageID: pageID)
    }
    
    public func shouldShow(page: Page?) -> Bool {
        return conditionalLogicHandler.shouldShow(page: page)
    }
    
    public func shouldShowSchema(for collectionFieldID: String, rowSchemaID: RowSchemaID) -> Bool {
        return conditionalLogicHandler.shouldShowSchema(for: collectionFieldID, rowSchemaID: rowSchemaID)
    }

    // Required-logic reads and cache hooks live in DocumentEditor+RequiredLogic.swift.

    public func change(changes: [Change]) {
        for change in changes {
            guard let targetValue = change.target,
                  let target = ChangeTargetType(rawValue: targetValue) else {
                logChangeError(for: change)
                continue
            }
            
            switch target {
            case .fieldUpdate:
                handleFieldUpdate(for: change)
                
            case .fieldValueRowCreate, .fieldValueBulkRowCreate:
                handleFieldValueRowCreate(for: change)
                
            case .fieldValueRowUpdate:
                handleFieldValueRowUpdate(for: change)
                
            case .fieldValueRowDelete:
                handleFieldValueRowDelete(for: change)
                
            case .fieldValueRowMove:
                handleFieldValueRowMove(for: change)
                
            case .fieldValueBulkRowUpdate, .fieldValueBulkRowDelete:
                break

            case .unknown:
                break
            }
        }
    }
    
    private func handleFieldValueRowUpdate(for change: Change) {
        guard let fieldID = change.fieldId,
              let field = fieldMap[fieldID] else {
            logChangeError(for: change)
            return
        }
        switch field.fieldType {
        case .table, .collection:
            DispatchQueue.main.async {
                guard let valueDelegate = self.valueDelegate(for: fieldID, fieldType: field.fieldType) else {
                    return
                }
                valueDelegate.applyRowEditChanges(change: change)
                self.refreshField(fieldId: fieldID)
                self.refreshDependent(for: fieldID)
                self.refreshFormulaDependents(for: fieldID)
            }
        default:
            break
        }
    }
    
    /// Whether a table field has reached its field-level `maxRows` limit. Collections are excluded:
    /// they enforce `maxRows` per schema level inside `CollectionViewModel.insertRow(for:)`.
    func isRowLimitReached(fieldID: String) -> Bool {
        guard let field = fieldMap[fieldID], field.fieldType == .table else { return false }
        return rowCapacity(maxRows: field.maxRows, count: field.valueToValueElements?.nonDeletedCount ?? 0) == 0
    }

    private func handleFieldValueRowCreate(for change: Change) {
        guard let fieldID = change.fieldId,
              let field = fieldMap[fieldID]
        else {
            logChangeError(for: change)
            return
        }
        // Received rows are always applied so offline clients stay in sync; we only warn past maxRows.
        if isRowLimitReached(fieldID: fieldID) {
            Log("Received row for field \(fieldID) past its maxRows limit; applying it anyway to stay in sync", type: .warning)
        }
        switch field.fieldType {
        case  .table, .collection:
            if let valueDelegate = valueDelegate(for: fieldID, fieldType: field.fieldType) {
                valueDelegate.insertRow(for: change)
                refreshField(fieldId: fieldID)
                refreshDependent(for: fieldID)
                refreshFormulaDependents(for: fieldID)
            }
        default:
            break
        }
    }
    
    private func createViewModel(for fieldID: String, fieldType: FieldTypes) -> DocumentEditorDelegate? {
        if let fieldPosition = fieldPosition(fieldID: fieldID) {
            let fieldIdentifier = getFieldIdentifier(for: fieldID)
            if let tableDataModel = getFieldModel(fieldPosition: fieldPosition, fieldIdentifier: fieldIdentifier).tableDataModel {
                switch fieldType {
                case .table:
                    return TableViewModel(tableDataModel: tableDataModel)
                case .collection:
                    return CollectionViewModel(tableDataModel: tableDataModel)
                default:
                    break
                }
            }
        }
        return nil
    }

    func valueDelegate(for fieldID: String, fieldType: FieldTypes) -> DocumentEditorDelegate? {
        if let delegate = delegateMap[fieldID]?.value {
            return delegate
        }
        guard let newDelegate = createViewModel(for: fieldID, fieldType: fieldType) else {
            return nil
        }
        delegateMap[fieldID] = WeakDocumentEditorDelegate(newDelegate)
        return newDelegate
    }

    private func handleFieldValueRowDelete(for change: Change) {
        guard let fieldID = change.fieldId,
              let field = fieldMap[fieldID]
        else {
            logChangeError(for: change)
            return
        }
        switch field.fieldType {
        case .table, .collection:
            if let valueDelegate = valueDelegate(for: fieldID, fieldType: field.fieldType) {
                valueDelegate.deleteRow(for: change)
                refreshField(fieldId: fieldID)
                refreshDependent(for: fieldID)
                refreshFormulaDependents(for: fieldID)
            }
        default:
            break
        }
    }
    
    private func handleFieldValueRowMove(for change: Change) {
        guard let fieldID = change.fieldId,
              let field = fieldMap[fieldID] else {
            logChangeError(for: change)
            return
        }
        switch field.fieldType {
        case .table, .collection:
            if let valueDelegate = valueDelegate(for: fieldID, fieldType: field.fieldType) {
                valueDelegate.moveRow(for: change)
                refreshField(fieldId: fieldID)
                refreshDependent(for: fieldID)
                refreshFormulaDependents(for: fieldID)
            }
        default:
            break
        }
    }
    
    private func handleFieldUpdate(for change: Change) {
        guard let fieldID = change.fieldId else {
            logChangeError(for: change)
            return
        }
        let chartData: ChartData? = {
            let hasAxisData = change.change?.keys.contains(where: { ["xTitle","yTitle","xMin","xMax","yMin","yMax"].contains($0) }) == true
            guard hasAxisData else { return nil }
            return ChartData(
                xTitle: change.change?["xTitle"] as? String,
                yTitle: change.change?["yTitle"] as? String,
                xMax: (change.change?["xMax"] as? NSNumber)?.doubleValue,
                xMin: (change.change?["xMin"] as? NSNumber)?.doubleValue,
                yMax: (change.change?["yMax"] as? NSNumber)?.doubleValue,
                yMin: (change.change?["yMin"] as? NSNumber)?.doubleValue
            )
        }()
        
        if let value = change.change?["value"],
           let valueUnion = ValueUnion(value: value) {
            updateValue(for: fieldID, value: valueUnion, shouldCallOnChange: false, chartData: chartData)
        } else if let chartData = chartData {
            updateValue(for: fieldID, shouldCallOnChange: false, chartData: chartData)
        }
        if let metadataDict = change.change?["metadata"] as? [String: Any],
           let meta = Metadata(dictionary: metadataDict),
           var field = fieldMap[fieldID] {
            field.metadata = meta
            updateField(field: field)
            refreshField(fieldId: fieldID)
            refreshDependent(for: fieldID)
        }
    }
    
    private func logChangeError(for change: Change) {
        guard let targetValue = change.target else {
            return logEventForNilObject(message: "Change target not found")
        }
        
        guard let changeId = change.id else {
            return logEventForNilObject(message: "Change id not found")
        }
        
        guard let fieldId = change.fieldId else {
            return logEventForNilObject(message: "fieldID not found for change: \(changeId)")
        }
        
        let target = ChangeTargetType(rawValue: targetValue) ?? .unknown
        
        switch target {
        case .fieldUpdate:
            logEventForNilObject(change.change?["value"], message: "value not found for change: \(changeId)")
        case .fieldValueRowCreate, .fieldValueBulkRowCreate:
            break
        case .fieldValueRowUpdate:
            logEventForNilObject(fieldMap[fieldId], message: "field not found for change: \(changeId)")
        case .fieldValueRowDelete:
            break
        case .fieldValueRowMove:
            break
        case .fieldValueBulkRowUpdate, .fieldValueBulkRowDelete:
            break
        case .unknown:
            break
        }
    }
    
    private func logEventForNilObject(_ object: Any? = nil, message: String) {
        if object == nil {
            return Log(message)
        }
    }
}

fileprivate extension JoyDoc {
    func firstValidPageID(for pageID: String?, conditionalLogicHandler: ConditionalLogicHandler) -> String {
        guard let id = pageID else {
            return firstValidPageID(conditionalLogicHandler: conditionalLogicHandler) ?? ""
        }
        
        if id.isEmpty {
            return firstValidPageID(conditionalLogicHandler: conditionalLogicHandler) ?? ""
        }
        
        guard let pageOrder = files.first?.pageOrder else {
            return firstValidPageID(conditionalLogicHandler: conditionalLogicHandler) ?? ""
        }
        
        if !pageOrder.contains(id) {
            return firstValidPageID(conditionalLogicHandler: conditionalLogicHandler) ?? ""
        }
        
        if !conditionalLogicHandler.shouldShow(pageID: id) {
            return firstValidPageID(conditionalLogicHandler: conditionalLogicHandler) ?? ""
        }
        return id
    }
    
    func firstValidPageID(conditionalLogicHandler: ConditionalLogicHandler) -> String? {
        for page in pagesForCurrentView {
            if conditionalLogicHandler.shouldShow(page: page) {
                return page.id
            }
        }
        return pagesForCurrentView.first?.id
    }
}

extension DocumentEditor {
    public var documentID: String? {
        document.id
    }
    
    public var documentIdentifier: String? {
        document.identifier
    }
    
    public var files: [File] {
        document.files
    }
    
    public var pagesForCurrentView: [Page] {
        document.pagesForCurrentView
    }
    
    func updateField(field: JoyDocField?) {
        guard let fieldID = field?.id else { return }
        fieldMap[fieldID] = field
    }
    
    public func field(fieldID: String?) -> JoyDocField? {
        guard let fieldID = fieldID else { return nil }
        return fieldMap[fieldID]
    }
    
    // NOTE: matches JoyDocField.identifier, not field.id — don't confuse with field(fieldID:) call sites in the formula engine that name their param "identifier" but mean field.id.
    public func field(identifier: String?) -> JoyDocField? {
        guard let identifier = identifier else { return nil }
        return fieldMap.values.first(where: { $0.identifier == identifier })
    }

    public func field(title: String?) -> JoyDocField? {
        guard let title = title else { return nil }
        return fieldMap.values.first(where: { $0.title?.caseInsensitiveCompare(title) == .orderedSame })
    }

    public var allFields: [JoyDocField] {
        return fieldMap.map { $1 }
    }
    
    public var allFieldPositions: [FieldPosition] {
        return fieldPositionMap.map { $1 }
    }
    
    public var fieldsCount: Int {
        return fieldMap.count
    }
    
    public func fieldPosition(fieldID: String?) -> FieldPosition? {
        guard let fieldID = fieldID else { return nil }
        return fieldPositionMap[fieldID]
    }
    
    public var firstPage: Page? {
        let pages = document.pagesForCurrentView
        guard pages.count > 1 else {
            return pages.first
        }
        return pages.first(where: shouldShow)
    }
    
    public var firstPageId: String? {
        return self.firstPage?.id
    }
    
    public var isMobileViewActive: Bool {
        return files.first?.views?.contains(where: { $0.type == "mobile" }) ?? false
    }
    
    public func firstValidPageFor(currentPageID: String) -> Page? {
        return document.pagesForCurrentView.first { currentPage in
            currentPage.id == currentPageID && shouldShow(page: currentPage)
        } ?? firstPage
    }
    
    public func firstPageFor(currentPageID: String) -> Page? {
        return document.pagesForCurrentView.first { currentPage in
            currentPage.id == currentPageID
        }
    }
    
    /// Opens or closes the page picker, and works while the built-in navigation button is hidden.
    public func presentPageSelectionSheet(_ present: Bool) {
        runOnMain { self.showPageSelectionSheet = present }
    }

    /// Registers a `presentsPageSelectionSheet` host as the topmost one — called from that
    /// modifier's `onAppear`. See `pageSheetHostStack`.
    func activatePageSheetHost(_ id: UUID) {
        let previousTop = pageSheetHostStack.last
        pageSheetHostStack.removeAll { $0 == id }
        pageSheetHostStack.append(id)

        guard previousTop != id, showPageSelectionSheet else { return }

        if previousTop == nil {
            objectWillChange.send()
        } else {
            showPageSelectionSheet = false
        }
    }

    /// Un-registers a `presentsPageSelectionSheet` host — called from that modifier's
    /// `onDisappear`. Whatever host is left on top regains the picker automatically.
    func deactivatePageSheetHost(_ id: UUID) {
        let previousTop = pageSheetHostStack.last
        pageSheetHostStack.removeAll { $0 == id }
        if pageSheetHostStack.last != previousTop, showPageSelectionSheet {
            objectWillChange.send()
        }
    }

    /// Shows or hides the built-in page navigation button without affecting the page picker.
    public func setPageNavigationVisible(_ visible: Bool) {
        runOnMain { self.showPageNavigationView = visible }
    }

    /// Runs the table/collection grid edge-to-edge (ignoring horizontal safe-area insets) when `true`.
    public func setFullWidthGrid(_ fullWidth: Bool) {
        runOnMain { self.fullWidthGrid = fullWidth }
    }

    /// Hides the form footer inside the row-form modal sheet when `true`. The footer still renders on all other screens.
    public func setHideFooterInRowForm(_ hidden: Bool) {
        runOnMain { self.hideFooterInRowForm = hidden }
    }

    /// Blanks copied cells of fully-hidden columns when duplicating a row (columns can opt out via `keepOnDuplicate`).
    public func setClearHiddenColumnsOnDuplicate(_ clear: Bool) {
        runOnMain { self.clearHiddenColumnsOnDuplicate = clear }
    }

    public func getFieldIdentifier(for fieldID: String) -> FieldIdentifier {
        let field = field(fieldID: fieldID)
        let fileID = field?.file
        let fieldIdentifier = field?.identifier
        for page in pagesForCurrentView {
            if let position = page.fieldPositions?.first(where: { $0.field == fieldID }) {
                return FieldIdentifier(_id: documentID, identifier: documentIdentifier, fieldID: fieldID, fieldIdentifier: fieldIdentifier, pageID: page.id, fileID: fileID, fieldPositionId: position.id)
            }
        }

        return FieldIdentifier(_id: documentID, identifier: documentIdentifier, fieldID: fieldID, fieldIdentifier: fieldIdentifier, fileID: fileID)
    }

    public func getFieldIdentifier(forFieldPositionID fieldPositionID: String) -> FieldIdentifier? {
        for page in pagesForCurrentView {
            if let position = page.fieldPositions?.first(where: { $0.id == fieldPositionID }),
               let fieldID = position.field {
                let field = field(fieldID: fieldID)
                return FieldIdentifier(_id: documentID, identifier: documentIdentifier, fieldID: fieldID, fieldIdentifier: field?.identifier, pageID: page.id, fileID: field?.file, fieldPositionId: position.id)
            }
        }
        return nil
    }
}

extension DocumentEditor {
    func updateSchemaVisibilityOnCellChange(collectionFieldID: String, columnID: String, rowID: String, valueElement: ValueElement?) {
        conditionalLogicHandler.updateSchemaVisibility(collectionFieldID: collectionFieldID, columnID: columnID, rowID: rowID, valueElement: valueElement)
    }
    
    func updateSchemaVisibilityOnNewRow(collectionFieldID: String, rowID: String, valueElement: ValueElement?) {
        conditionalLogicHandler.updateShowCollectionSchemaMap(collectionFieldID: collectionFieldID, rowID: rowID, valueElement: valueElement)
    }
    
    func shouldRefreshSchema(for collectionFieldID: String, columnID: String) -> Bool {
        return conditionalLogicHandler.shouldRefreshSchema(for: collectionFieldID, columnID: columnID)
    }
    
    fileprivate func updateTimeZoneIfNeeded(_ field: inout JoyDocField) {
        if field.fieldType == .date {
            if let timeZoneString = field.tz {
                if timeZoneString.isEmpty || TimeZone(identifier: timeZoneString) == nil {
                    field.tz = TimeZone.current.identifier
                }
            } else {
                field.tz = TimeZone.current.identifier
            }
        }
    }
    
    public func updateField(event: FieldChangeData) {
        if var field = field(fieldID: event.fieldIdentifier.fieldID) {
            field.value = event.updateValue
            if let chartData = event.chartData {
                field.xMin = chartData.xMin
                field.yMin = chartData.yMin
                field.xMax = chartData.xMax
                field.yMax = chartData.yMax
                field.xTitle = chartData.xTitle
                field.yTitle = chartData.yTitle
            }
            updateTimeZoneIfNeeded(&field)
            updateField(field: field)
            refreshField(fieldId: event.fieldIdentifier.fieldID)
            refreshDependent(for: event.fieldIdentifier.fieldID)
            if let identifier = field.id {
                self.joyDocContext.updateDependentFormulas(forFieldIdentifier: identifier)
            }
        }
    }
    
    private func fieldIndexMapValue(pageID: String, index: Int) -> String {
        return "\(pageID)|\(index)"
    }
    
    public func mapWebViewToMobileViewIfNeeded(fieldPositions: [FieldPosition], isMobileViewActive: Bool) -> [FieldPosition] {
        var uniqueFields = Set<String>()
        var resultFieldPositions = [FieldPosition]()
        resultFieldPositions.reserveCapacity(fieldPositions.count)
        
        for fp in fieldPositions {
            if let field = fp.field, !uniqueFields.contains(field) {
                uniqueFields.insert(field)
                var modifiableFP = fp
                if !isMobileViewActive {
                    modifiableFP.titleDisplay = "inline"
                }
                resultFieldPositions.append(modifiableFP)
            }
        }
        
        return resultFieldPositions.sorted { fp1, fp2 in
            guard let y1 = fp1.y, let y2 = fp2.y, let x1 = fp1.x, let x2 = fp2.x else {
                return false
            }
            if Int(y1) == Int(y2) {
                return Int(x1) < Int(x2)
            } else {
                return Int(y1) < Int(y2)
            }
        }
    }
    
    private func pageIDAndIndex(key: String) -> (String, Int)? {
        let components = key.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
        guard let pageID = components.first.map(String.init),
              let lastComponent = components.last.map(String.init),
              let index = Int(lastComponent) else {
            return nil
        }
        return (pageID, index)
    }
    
    func refreshField(fieldId: String) {
        guard let pageIDIndexValue = fieldIndexMap[fieldId] else {
            Log("Could not find pageIDIndexValue for field \(fieldId)", type: .error)
            return
        }
        guard let (pageID, index) = pageIDAndIndex(key: pageIDIndexValue) else {
            Log("Could not find pageID and index for field \(fieldId)")
            return
        }
        guard let fieldPosition = self.fieldPositionMap[fieldId] else {
            Log("Could not find fieldPosition for field \(fieldId)", type: .error)
            return
        }
        guard let identifier = pageFieldModels[pageID]?.fields[index].fieldIdentifier else {
            Log("Could not find fieldIdentifier for field \(fieldId)", type: .error)
            return
        }
        let dataModelType = getFieldModel(fieldPosition: fieldPosition, fieldIdentifier: identifier)
        pageFieldModels[pageID]?.fields[index].model = dataModelType
    }
    
    private func valueElements(fieldID: String) -> [ValueElement]? {
        return field(fieldID: fieldID)?.valueToValueElements
    }
    
    func refreshDependent(for fieldID: String) {
        let refreshFields = Set(conditionalLogicHandler.fieldsNeedsToBeRefreshed(fieldID: fieldID))
        for fieldId in refreshFields {
            refreshField(fieldId: fieldId)
        }
        for (tableFieldID, columnIDs) in conditionalLogicHandler.refreshCellLogic(forChangedField: fieldID) {
            if let fieldType = field(fieldID: tableFieldID)?.fieldType {
                valueDelegate(for: tableFieldID, fieldType: fieldType)?.cellVisibilityDidChange(columnIDs: columnIDs)
            }
        }
    }

    /// Re-evaluates document formulas that read this field after one of its rows/cells changes, so a
    /// table populated from a source collection updates on row edits (whole-value changes already do).
    func refreshFormulaDependents(for fieldID: String) {
        guard let identifier = fieldMap[fieldID]?.id else { return }
        joyDocContext?.updateDependentFormulas(forFieldIdentifier: identifier)
    }
    
    func getFieldModel(fieldPosition: FieldPosition, fieldIdentifier: FieldIdentifier) -> FieldListModelType {
        guard let fieldPositionFieldID = fieldPosition.field else {
            Log("Could not find fieldPositionFieldID", type: .error)
            return .none
        }
        let fieldData = fieldMap[fieldPositionFieldID]
        var dataModelType: FieldListModelType = .none
        let fieldEditMode: Mode = ((fieldData?.disabled == true) || (mode == .readonly) ? .readonly : .fill)
        let decorators = fieldData?.decorators?.filter({ $0.isDisplayable }).map(DecoratorLocal.init(from:)) ?? []
        
        let showTitle = (fieldPosition.titleDisplay == nil || fieldPosition.titleDisplay != "none")
        
        let fieldHeaderModel = FieldHeaderModel(title: showTitle ? fieldData?.title : nil, required: conditionalLogicHandler.isFieldRequired(fieldID: fieldPositionFieldID), tipDescription: fieldData?.tipDescription, tipTitle: fieldData?.tipTitle, tipVisible: fieldData?.tipVisible, decorators: decorators, mode: fieldEditMode, visibleLimitInFields: decoratorConfig.visibleLimitInFields)
        
        switch fieldPosition.type {
        case .text:
            let model = TextDataModel(fieldIdentifier: fieldIdentifier,
                                      text: fieldData?.value?.text ?? "",
                                      mode: fieldEditMode,
                                      fieldHeaderModel: fieldHeaderModel)
            dataModelType = .text(model)
        case .block:
            let model = DisplayTextDataModel(
                displayText: fieldData?.value?.text,
                fontSize: fieldPosition.fontSize,
                fontWeight: fieldPosition.fontWeight,
                fontColor: fieldPosition.fontColor,
                fontStyle: fieldPosition.fontStyle,
                textAlign: fieldPosition.textAlign,
                textDecoration: fieldPosition.textDecoration,
                textTransform: fieldPosition.textTransform,
                backgroundColor: fieldPosition.backgroundColor,
                borderColor: fieldPosition.borderColor,
                borderWidth: fieldPosition.borderWidth,
                borderRadius: fieldPosition.borderRadius,
                padding: fieldPosition.padding
            )
            dataModelType = .block(model)
        case .multiSelect:
            let model = MultiSelectionDataModel(fieldIdentifier: fieldIdentifier,
                                                multi: fieldData?.multi,
                                                options: fieldData?.options,
                                                multiSelector: fieldData?.value?.multiSelector,
                                                fieldHeaderModel: fieldHeaderModel)
            dataModelType = .multiSelect(model)
        case .dropdown:
            let model = DropdownDataModel(fieldIdentifier: fieldIdentifier,
                                          dropdownValue: fieldData?.value?.dropdownValue,
                                          options: fieldData?.options,
                                          fieldHeaderModel: fieldHeaderModel)
            dataModelType = .dropdown(model)
        case .textarea:
            let model = MultiLineDataModel(fieldIdentifier: fieldIdentifier,
                                           multilineText: fieldData?.value?.multilineText,
                                           mode: fieldEditMode,
                                           fieldHeaderModel: fieldHeaderModel)
            dataModelType = .textarea(model)
        case .date:
            let normalizedDateValue = fieldData?.value?.normalizedNumericValue
            let model = DateTimeDataModel(fieldIdentifier: fieldIdentifier,
                                          value: normalizedDateValue,
                                          format: fieldPosition.format,
                                          timezoneId: fieldData?.tz,
                                          fieldHeaderModel: fieldHeaderModel)
            dataModelType = .date(model)
        case .signature:
            let model = SignatureDataModel(fieldIdentifier: fieldIdentifier,
                                           signatureURL: fieldData?.value?.signatureURL ?? "",
                                           fieldHeaderModel: fieldHeaderModel,
                                           documentEditor: self)
            dataModelType = .signature(model)
        case .number:
            let model = NumberDataModel(fieldIdentifier: fieldIdentifier,
                                        number: fieldData?.value?.number,
                                        mode: fieldEditMode,
                                        fieldHeaderModel: fieldHeaderModel)
            
            dataModelType = .number(model)
        case .chart:
            let chartCoordinates = ChartAxisConfiguration(
                yTitle: fieldData?.yTitle,
                yMax: fieldData?.yMax,
                yMin: fieldData?.yMin,
                xTitle: fieldData?.xTitle,
                xMax: fieldData?.xMax,
                xMin: fieldData?.xMin
            )
            let model = ChartDataModel(fieldIdentifier: fieldIdentifier,
                                       valueElements: fieldData?.value?.valueElements,
                                       chartCoordinates: chartCoordinates,
                                       mode: fieldEditMode,
                                       documentEditor: self,
                                       fieldHeaderModel: fieldHeaderModel)
            dataModelType = .chart(model)
        case .richText:
            let model = RichTextDataModel(text: fieldData?.value?.text,
                                          fieldHeaderModel: fieldHeaderModel)
            dataModelType = .richText(model)
        case .table:
            if let model = TableDataModel(fieldHeaderModel: fieldHeaderModel,
                                          mode: fieldEditMode,
                                          documentEditor: self,
                                          fieldIdentifier: fieldIdentifier) {
                dataModelType = .table(model)
            }
        case .collection:
            if let model = TableDataModel(fieldHeaderModel: fieldHeaderModel,
                                          mode: fieldEditMode,
                                          documentEditor: self,
                                          fieldIdentifier: fieldIdentifier) {
                dataModelType = .collection(model)
            }
        case .image:
            let model = ImageDataModel(fieldIdentifier: fieldIdentifier,
                                       multi: fieldData?.multi,
                                       primaryDisplayOnly: fieldPosition.primaryDisplayOnly,
                                       valueElements: fieldData?.value?.valueElements,
                                       mode: fieldEditMode,
                                       fieldHeaderModel: fieldHeaderModel)
            dataModelType = .image(model)
        case .none:
            dataModelType = .none
        case .some(.unknown):
            dataModelType = .none
        }
        return dataModelType
    }
    
    func runOnMain(_ block: @escaping () -> Void) {
        if Thread.isMainThread {
            block()
        } else {
            DispatchQueue.main.async { block() }
        }
    }

    func setOpenNavigationFieldID(_ fieldID: String?) {
        runOnMain {
            self.openedNavigationFieldID = fieldID
            if fieldID == nil {
                self.dispatchPendingNavigationIfNeeded()
            }
        }
    }
}

extension ValueUnion {
    /// Returns a `Double` representation for numeric-backed values.
    /// Useful when backend may send numbers as either `Int` or `Double`.
    var doubleValue: Double? {
        switch self {
        case .double(let value):
            return value
        case .int(let value):
            return Double(value)
        case .string(let value):
            return Double(value)
        default:
            return nil
        }
    }

    /// Normalizes numeric values so callers can rely on `Double`-backed numbers.
    /// - Converts `.int` -> `.double`
    /// - Converts numeric `.string` -> `.double`
    /// - Leaves non-numeric values unchanged
    var normalizedNumericValue: ValueUnion {
        if let d = doubleValue {
            return .double(d)
        }
        return self
    }
}

extension DocumentEditor {
    fileprivate func updatePageFieldModels(_ duplicatedPage: Page, _ newPageID: String, _ fileId: String?) {
        var fieldListModels = [FieldListModel]()
        let fieldPositions = mapWebViewToMobileViewIfNeeded(fieldPositions: duplicatedPage.fieldPositions ?? [], isMobileViewActive: isMobileViewActive)
        for fieldPosition in fieldPositions {
            guard let fieldPositionFieldID = fieldPosition.field else {
                Log("FieldPositions has nil FieldID", type: .error)
                continue
            }
            let fieldData = fieldMap[fieldPositionFieldID]
            if fieldData?.fieldType == .collection && !isCollectionFieldEnabled {
                continue
            }
            let fieldIdentifier = FieldIdentifier(_id: documentID, identifier: documentIdentifier, fieldID: fieldPositionFieldID, fieldIdentifier: fieldData?.identifier, pageID: newPageID, fileID: fileId, fieldPositionId: fieldPosition.id)
            var dataModelType: FieldListModelType = .none
            let fieldEditMode: Mode = ((fieldData?.disabled == true) || (mode == .readonly) ? .readonly : .fill)

            dataModelType = getFieldModel(fieldPosition: fieldPosition, fieldIdentifier: fieldIdentifier)
            fieldListModels.append(FieldListModel(fieldIdentifier: fieldIdentifier, fieldEditMode: fieldEditMode, model: dataModelType))
            let index = fieldListModels.count - 1
            fieldIndexMap[fieldPositionFieldID] = fieldIndexMapValue(pageID: newPageID, index: index)
        }
        pageFieldModels[newPageID] = PageModel(id: newPageID, fields: fieldListModels)
    }
    
    /// Remaps conditional logic conditions for duplicated fields, including field-level, tableColumn-level, and schema tableColumn-level logic.
    fileprivate func remapConditionalLogic(fields: inout [JoyDocField], fieldMapping: [String: String], origPageID: String?, newPageID: String) {
        for i in 0..<fields.count {
            // 1. Remap field-level logic
            if var logic = fields[i].logic, var conditions = logic.conditions {
                remapConditions(&conditions, fieldMapping: fieldMapping, origPageID: origPageID, newPageID: newPageID)
                logic.conditions = conditions
                fields[i].logic = logic
            }
            
            // 2. Remap tableColumns logic (for table fields)
            if fields[i].fieldType == .table, var tableColumns = fields[i].tableColumns {
                remapTableColumnsLogic(&tableColumns, fieldMapping: fieldMapping, origPageID: origPageID, newPageID: newPageID)
                fields[i].tableColumns = tableColumns
            }
            
            // 3. Remap schema tableColumns logic (for collection fields)
            if fields[i].fieldType == .collection, var schema = fields[i].schema {
                for (key, var schemaEntry) in schema {
                    if var schemaColumns = schemaEntry.tableColumns {
                        remapTableColumnsLogic(&schemaColumns, fieldMapping: fieldMapping, origPageID: origPageID, newPageID: newPageID)
                        schemaEntry.tableColumns = schemaColumns
                        schema[key] = schemaEntry
                    }
                }
                fields[i].schema = schema
            }
        }
    }
    
    /// Remaps conditions array to point to new duplicated field IDs and page ID.
    private func remapConditions(_ conditions: inout [Condition], fieldMapping: [String: String], origPageID: String?, newPageID: String) {
        for j in conditions.indices {
            if let origPage = origPageID, conditions[j].page == origPage {
                conditions[j].page = newPageID
            }
            if let origFieldRef = conditions[j].field,
               let newFieldRef = fieldMapping[origFieldRef] {
                conditions[j].field = newFieldRef
            }
        }
    }
    
    /// Remaps logic conditions inside an array of FieldTableColumn.
    /// Covers every logic slot a column can carry, not just column show/hide: `cellVisibilityLogic`,
    /// `requiredLogic` and `cellRequiredLogic` all support `field` conditions that point at a
    /// page-level field.
    private func remapTableColumnsLogic(_ tableColumns: inout [FieldTableColumn], fieldMapping: [String: String], origPageID: String?, newPageID: String) {
        func remapped(_ logic: Logic?) -> Logic? {
            guard var logic = logic, var conditions = logic.conditions else { return logic }
            remapConditions(&conditions, fieldMapping: fieldMapping, origPageID: origPageID, newPageID: newPageID)
            logic.conditions = conditions
            return logic
        }

        for k in tableColumns.indices {
            tableColumns[k].logic = remapped(tableColumns[k].logic)
            tableColumns[k].cellVisibilityLogic = remapped(tableColumns[k].cellVisibilityLogic)
            tableColumns[k].requiredLogic = remapped(tableColumns[k].requiredLogic)
            tableColumns[k].cellRequiredLogic = remapped(tableColumns[k].cellRequiredLogic)
        }
    }
    
    fileprivate func addFieldAndFieldPositionForWeb(_ originalPage: Page, _ fieldMapping: inout [String : String], _ newFields: inout [JoyDocField], _ newFieldPositions: inout [FieldPosition], _ newPageID: String) {
        for var fieldPos in originalPage.fieldPositions ?? [] {
            guard let origFieldID = fieldPos.field else { continue }
            if let origField = field(fieldID: origFieldID) {
                if fieldMapping[origFieldID] != nil {
                    fieldPos.field = fieldMapping[origFieldID]
                    newFieldPositions.append(fieldPos)
                    continue
                }
                var duplicateField = origField
                let newFieldID = "field_\(generateObjectId())"
                fieldMapping[origFieldID] = newFieldID
                
                duplicateField.id = newFieldID
                newFields.append(duplicateField)
                fieldPos.field = newFieldID
                newFieldPositions.append(fieldPos)
            }
        }
        // apply conditional logic here
        remapConditionalLogic(fields: &newFields, fieldMapping: fieldMapping, origPageID: originalPage.id, newPageID: newPageID)
    }
    
    /// Duplicates formulas and updates field references for duplicated page
    /// - Parameters:
    ///   - newFields: Array of duplicated fields
    ///   - fieldMapping: Mapping of old field IDs to new field IDs
    /// - Returns: Mapping of old formula IDs to new formula IDs
    fileprivate func duplicateFormulasForPage(_ newFields: inout [JoyDocField], fieldMapping: [String: String]) -> [String: String] {
        var formulaMapping: [String: String] = [:]
        var newFormulas: [Formula] = []
        
        // Step 1: Collect all formula IDs referenced by duplicated fields
        var referencedFormulaIDs = Set<String>()
        for field in newFields {
            if let appliedFormulas = field.formulas {
                for appliedFormula in appliedFormulas {
                    if let formulaID = appliedFormula.formula {
                        referencedFormulaIDs.insert(formulaID)
                    }
                }
            }
        }
        
        // Step 2: Duplicate each referenced formula
        let existingFormulas = document.formulas
        for originalFormulaID in referencedFormulaIDs {
            guard let originalFormula = existingFormulas.first(where: { $0.id == originalFormulaID }) else {
                continue
            }
            
            // Create a copy of the formula
            var duplicatedFormula = originalFormula
            let newFormulaID = generateObjectId()
            duplicatedFormula.id = newFormulaID
            formulaMapping[originalFormulaID] = newFormulaID
            
            // Step 3: Update field IDs in the expression using regex
            if let originalExpression = originalFormula.expression {
                var updatedExpression = originalExpression
                
                Log("🔄 Duplicating formula \(originalFormulaID) -> \(newFormulaID)", type: .debug)
                Log("   Original expression: \(originalExpression)", type: .debug)
                
                // Sort field IDs by length (longest first) to avoid partial replacements
                // This ensures that "number11" is replaced before "number1" if both exist
                let sortedFieldMappings = fieldMapping.sorted { $0.key.count > $1.key.count }
                
                // Replace each old field ID with new field ID using negative lookahead/lookbehind
                // This ensures we only match complete identifiers, not partial matches
                for (oldFieldID, newFieldID) in sortedFieldMappings {
                    // Escape the field ID for use in regex
                    let escapedFieldID = NSRegularExpression.escapedPattern(for: oldFieldID)
                    
                    // Escape the replacement field ID to prevent regex interpretation
                    let escapedNewFieldID = newFieldID.replacingOccurrences(of: "\\", with: "\\\\")
                                                       .replacingOccurrences(of: "$", with: "\\$")
                    
                    // Pattern explanation:
                    // (?<![a-zA-Z0-9_]) = negative lookbehind: not preceded by alphanumeric or underscore
                    // (fieldID) = the actual field ID
                    // (?![a-zA-Z0-9_]) = negative lookahead: not followed by alphanumeric or underscore
                    // This prevents "number1" from matching in "number11" or "thenumber1"
                    let pattern = "(?<![a-zA-Z0-9_])\(escapedFieldID)(?![a-zA-Z0-9_])"
                    
                    if let regex = try? NSRegularExpression(pattern: pattern, options: []) {
                        let range = NSRange(updatedExpression.startIndex..., in: updatedExpression)
                        let beforeReplace = updatedExpression
                        updatedExpression = regex.stringByReplacingMatches(
                            in: updatedExpression,
                            options: [],
                            range: range,
                            withTemplate: escapedNewFieldID
                        )
                        
                        if beforeReplace != updatedExpression {
                            Log("   Replaced '\(oldFieldID)' with '\(newFieldID)'", type: .debug)
                        }
                    }
                }
                
                Log("   Updated expression: \(updatedExpression)", type: .debug)
                duplicatedFormula.expression = updatedExpression
            }
            
            newFormulas.append(duplicatedFormula)
        }
        
        // Step 4: Add new formulas to document
        if !newFormulas.isEmpty {
            var allFormulas = document.formulas
            allFormulas.append(contentsOf: newFormulas)
            document.formulas = allFormulas
        }
        
        // Step 5: Update field.formulas references to point to new formula IDs
        for i in 0..<newFields.count {
            if var appliedFormulas = newFields[i].formulas {
                for j in 0..<appliedFormulas.count {
                    if let oldFormulaID = appliedFormulas[j].formula,
                       let newFormulaID = formulaMapping[oldFormulaID] {
                        appliedFormulas[j].formula = newFormulaID
                        // Also update the applied formula's own ID
                        appliedFormulas[j].id = generateObjectId()
                    }
                }
                newFields[i].formulas = appliedFormulas
            }
        }
        
        return formulaMapping
    }
    
    public func duplicatePage(pageID: String, copyWithValues: Bool = true, name: String? = nil) {
        guard var firstFile = document.files.first else {
            Log("No file found in document.", type: .error)
            return
        }
        let originalPage: Page
        if let mainPage = firstFile.pages?.first(where: { $0.id == pageID }) {
            originalPage = mainPage
        } else {
            Log("Page with id \(pageID) not found in views or pages.", type: .error)
            return
        }

        let newPageID = generateObjectId()
        
        // A caller-supplied name (rename-on-copy) wins; otherwise the copy keeps the source name.
        let resolvedName = name?.trimmingCharacters(in: .whitespacesAndNewlines)

        var duplicatedPage = originalPage
        duplicatedPage.id = newPageID
        // A duplicate is always deletable so an accidental copy can be removed.
        // copyable is kept exactly from the source page, including a copy of a copy.
        // Missing or invalid copyable stays unresolved here and reads as [.withValues].
        duplicatedPage.deletable = true
        if let resolvedName, !resolvedName.isEmpty {
            duplicatedPage.name = resolvedName
        }
        
        var fieldMapping: [String: String] = [:]
        var newFields: [JoyDocField] = []
        var newFieldPositions: [FieldPosition] = []
        
        // duplicate views page
        if let altViews = firstFile.views, !altViews.isEmpty {
            var altView = altViews[0]
            if let originalAlternatePageIndex = altView.pages?.firstIndex(where: { $0.id == pageID }) {
                var originalAltPage = altView.pages![originalAlternatePageIndex]
                let originalAltPageID = originalAltPage.id
                originalAltPage.id = duplicatedPage.id
                originalAltPage.deletable = true
                // Mobile view follows the main page's name and resolved copyable.
                if let resolvedName, !resolvedName.isEmpty {
                    originalAltPage.name = resolvedName
                }
                originalAltPage.copyable = duplicatedPage.copyable
                
                var alternateFieldMapping: [String: String] = [:]
                var alternateNewFields: [JoyDocField] = []
                var alternateNewFieldPositions: [FieldPosition] = []
                
                for var fieldPos in originalAltPage.fieldPositions ?? [] {
                    guard let origFieldID = fieldPos.field else { continue }
                        if let origField = field(fieldID: origFieldID) {
                            var duplicateField = origField
                            let newFieldID = "field_\(generateObjectId())"
                            alternateFieldMapping[origFieldID] = newFieldID
                            
                            duplicateField.id = newFieldID
                            alternateNewFields.append(duplicateField)
                            fieldPos.field = newFieldID
                        }
                    alternateNewFieldPositions.append(fieldPos)
                }
                // apply conditional logic here
                remapConditionalLogic(fields: &alternateNewFields, fieldMapping: alternateFieldMapping, origPageID: originalAltPageID, newPageID: newPageID)
                fieldMapping = alternateFieldMapping
                // Duplicate formulas for the alternate view fields
                let _ = duplicateFormulasForPage(&alternateNewFields, fieldMapping: alternateFieldMapping)
                
                originalAltPage.fieldPositions = alternateNewFieldPositions
                newFields.append(contentsOf: alternateNewFields)
                if altView.pages == nil {
                    altView.pages = [originalAltPage]
                } else {
                    altView.pages!.append(originalAltPage)
                }
                
                if var altPageOrder = altView.pageOrder {
                    if let idx = altPageOrder.firstIndex(of: pageID) {
                        altPageOrder.insert(newPageID, at: idx + 1)
                    } else {
                        altPageOrder.append(newPageID)
                    }
                    altView.pageOrder = altPageOrder
                } else {
                    altView.pageOrder = [newPageID]
                }
                // Save the updated alternate view back into the file.
                firstFile.views![0] = altView
            }
        }
        
        addFieldAndFieldPositionForWeb(originalPage, &fieldMapping, &newFields, &newFieldPositions, newPageID)
        
        let _ = duplicateFormulasForPage(&newFields, fieldMapping: fieldMapping)

        if !copyWithValues {
            for i in newFields.indices {
                // Copying "without values" keeps values for read-only fields and block fields.
                let isReadonly = newFields[i].disabled == true
                let isDisplayText = newFields[i].fieldType == .block
                if isReadonly || isDisplayText { continue }
                // Table and collection fields mark `value` as required in the schema, so clearing
                // them to nil (which drops the key) would fail validation. Empty them instead.
                switch newFields[i].fieldType {
                case .table:
                    newFields[i].value = .valueElementArray([])
                    newFields[i].rowOrder = []
                case .collection:
                    newFields[i].value = .valueElementArray([])
                default:
                    newFields[i].value = nil
                }
            }
        }

        document.fields.append(contentsOf: newFields)
        duplicatedPage.fieldPositions = newFieldPositions
        
        if firstFile.pages == nil {
            firstFile.pages = []
        }
        firstFile.pages!.append(duplicatedPage)
        
        if var pageOrder = firstFile.pageOrder {
            if let index = pageOrder.firstIndex(of: pageID) {
                pageOrder.insert(newPageID, at: index + 1)
            } else {
                pageOrder.append(newPageID)
            }
            firstFile.pageOrder = pageOrder
            self.currentPageOrder = pageOrder
        }

        var files = document.files
        if let fileIndex = files.firstIndex(where: { $0.id == firstFile.id }) {
            files[fileIndex] = firstFile
        }
        document.files = files
        updateFieldMap()
        updateFieldPositionMap()
        self.conditionalLogicHandler = ConditionalLogicHandler(documentEditor: self)
        if !isMobileViewActive {
            updatePageFieldModels(duplicatedPage, newPageID, firstFile.id ?? "")
        }
        if let views = document.files.first?.views, !views.isEmpty {
            if let page = views.first?.pages?.first(where: { $0.id == newPageID }) {
                updatePageFieldModels(page, newPageID, firstFile.id ?? "")
            }
        }
        
        self.joyDocContext = Joyfill.JoyfillDocContext(docProvider: self)
        
        if let views = document.files.first?.views, !views.isEmpty {
            guard let targetIndex = document.files.first?.pageOrder?.firstIndex(of: newPageID) else {
                Log("Could not find index for duplicated page", type: .error)
                return
            }
            guard let viewPage = views.first?.pages?.first(where: { $0.id == newPageID }) else {
                Log("Could not find view page for duplicated page", type: .error)
                return
            }
            onChangeDuplicatePage(view: views.first, viewId: views.first?.id ?? "", page: duplicatedPage,fields: document.fields, fileId: document.files.first?.id ?? "", targetIndex: targetIndex, newFields: newFields, viewPage: viewPage)
        } else {
            guard let targetIdnex = document.files.first?.pageOrder?.firstIndex(of: newPageID) else {
                Log("Could not find index for duplicated page", type: .error)
                return
            }
            onChangeDuplicatePage(viewId: "", page: duplicatedPage, fields: document.fields, fileId: document.files[0].id ?? "", targetIndex: targetIdnex, newFields: newFields)
        }
    }
    
    // MARK: - Page Rename

    /// Renames the primary + mobile view page and emits a `page.update` for each; trims and ignores empty.
    public func renamePage(pageID: String, name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        guard var firstFile = document.files.first else {
            Log("No file found in document.", type: .error)
            return
        }

        var renamedPrimary = false
        var renamedMobile = false

        if let pageIndex = firstFile.pages?.firstIndex(where: { $0.id == pageID }) {
            firstFile.pages?[pageIndex].name = trimmed
            renamedPrimary = true
        }

        if let views = firstFile.views, !views.isEmpty {
            for viewIndex in views.indices {
                if let altPageIndex = firstFile.views?[viewIndex].pages?.firstIndex(where: { $0.id == pageID }) {
                    firstFile.views?[viewIndex].pages?[altPageIndex].name = trimmed
                    renamedMobile = true
                }
            }
        }

        guard renamedPrimary || renamedMobile else {
            Log("Page with id \(pageID) not found for rename.", type: .error)
            return
        }

        if let fileIndex = document.files.firstIndex(where: { $0.id == firstFile.id }) {
            document.files[fileIndex] = firstFile
        }

        // `document` isn't @Published; reassign the published page models to refresh the list.
        let models = pageFieldModels
        pageFieldModels = models

        onChangeRenamePage(pageID: pageID,
                           name: trimmed,
                           fileId: firstFile.id ?? "",
                           hasPrimary: renamedPrimary,
                           hasMobileView: renamedMobile)
    }

    // MARK: - Page Deletion
    
    /// Validates if a page can be deleted and returns warnings about dependencies
    /// - Parameter pageID: The ID of the page to validate
    /// - Returns: Tuple with canDelete flag and array of warning messages
    public func canDeletePage(pageID: String) -> (canDelete: Bool, warnings: [String]) {
        let warnings: [String] = []
        
        guard let firstFile = document.files.first else {
            return (false, ["No file found in document"])
        }
        
        // Check 1: Must have at least 2 pages (cannot delete the last page)
        let totalPages = firstFile.pages?.count ?? 0
        guard totalPages > 1 else {
            return (false, ["Cannot delete the last page. A document must have at least one page."])
        }
        
        // Check 2: Page must exist
        guard let page = firstFile.pages?.first(where: { $0.id == pageID }) else {
            return (false, ["Page with ID \(pageID) not found"])
        }

        // Check 3: Page-level deletable property
        if !page.deletable {
            return (false, [])
        }

        return (true, warnings)
    }
    /// Determines the next page to navigate to after deleting a page
    private func determineNextPage(after deletedPageID: String) -> String {
        guard let firstFile = document.files.first,
              let pageOrder = firstFile.pageOrder,
              let deletedIndex = pageOrder.firstIndex(of: deletedPageID) else {
            return ""
        }
        
        // Try next page first
        if deletedIndex < pageOrder.count - 1 {
            return pageOrder[deletedIndex + 1]
        }
        
        // Otherwise, go to previous page
        if deletedIndex > 0 {
            return pageOrder[deletedIndex - 1]
        }
        
        // Fallback: return first valid page
        return document.firstValidPageID(for: nil, conditionalLogicHandler: conditionalLogicHandler)
    }
    
    /// Deletes a page from the document
    /// - Parameters:
    ///   - pageID: The ID of the page to delete
    ///   - force: If true, bypasses warnings and deletes anyway
    /// - Returns: Tuple with success flag and message
    public func deletePage(pageID: String) -> Bool {
        // 1. Validate
        let (canDelete, warnings) = canDeletePage(pageID: pageID)
        
        guard canDelete else {
            let message = warnings.first ?? "Cannot delete page"
            Log(message, type: .error)
            return false
        }
        
        guard var firstFile = document.files.first else {
            Log("No file found in document", type: .error)
            return false
        }
        
        // 2. Find page in either views or main pages (check both locations)
        var fieldsToDelete = Set<String>()
        var viewId: String? = nil
        var mobileViewFieldPositions: [FieldPosition] = []
        // 1) Collect from view page (if exists)
        if let view = firstFile.views?.first,
           let viewPage = view.pages?.first(where: { $0.id == pageID }) {
            viewId = view.id
            mobileViewFieldPositions = viewPage.fieldPositions ?? []
            for fPosition in mobileViewFieldPositions {
                guard let fieldID = fPosition.field else { continue }
                fieldsToDelete.insert(fieldID)
            }
        }
        var webFieldPositions: [FieldPosition] = []
        // 2) Collect from main page (if exists)
        if let mainPage = firstFile.pages?.first(where: { $0.id == pageID }) {
            webFieldPositions = mainPage.fieldPositions ?? []
            for fPosition in webFieldPositions {
                guard let fieldID = fPosition.field else { continue }
                fieldsToDelete.insert(fieldID)
            }
        }
        
        // Fire blur event for page to delete only if current page == pageID
        if currentPageID == pageID {
            if let previousPage = firstPageFor(currentPageID: pageID) {
                onPageBlur(page: previousPage)
            }
        }
                
        // 3. Handle navigation before deletion
        let shouldNavigate = currentPageID == pageID
        let nextPageID = shouldNavigate ? determineNextPage(after: pageID) : currentPageID
        
        // 4. Remove from pageOrder
        firstFile.pageOrder?.removeAll(where: { $0 == pageID })
        self.currentPageOrder.removeAll(where: { $0 == pageID })
        
        // 5. Remove page from pages array
        if let pageIndex = firstFile.pages?.firstIndex(where: { $0.id == pageID }) {
            firstFile.pages?.remove(at: pageIndex)
        }
        
        // 6. Handle views
        if var views = firstFile.views, !views.isEmpty {
            for i in views.indices {
                views[i].pageOrder?.removeAll(where: { $0 == pageID })
                if let viewPageIndex = views[i].pages?.firstIndex(where: { $0.id == pageID }) {
                    views[i].pages?.remove(at: viewPageIndex)
                }
            }
            firstFile.views = views
        }
                
        // 7. Update document state
        var files = document.files
        if let fileIndex = files.firstIndex(where: { $0.id == firstFile.id }) {
            files[fileIndex] = firstFile
        }
        document.files = files
                
        // 9. Filter out orphaned fields (fields that are still referenced by other fieldPositions)
        let remainingFieldIDs: Set<String> = {
            var ids = Set<String>()
            // Remaining pages
            for page in firstFile.pages ?? [] {
                for fp in page.fieldPositions ?? [] {
                    if let fid = fp.field {
                        ids.insert(fid)
                    }
                }
            }
            // Remaining view pages
            for view in firstFile.views ?? [] {
                for page in view.pages ?? [] {
                    for fp in page.fieldPositions ?? [] {
                        if let fid = fp.field {
                            ids.insert(fid)
                        }
                    }
                }
            }
            return ids
        }()

        let fieldsToRemove = fieldsToDelete.filter { id in
            !remainingFieldIDs.contains(id)
        }

        // Collect field data BEFORE deletion (while fields still exist)
        let fieldsData = fieldsToRemove.compactMap { fieldID -> (id: String, identifier: String?, positionId: String?)? in
            guard let field = field(fieldID: fieldID) else { return nil }
            let fieldPositionID =
                    webFieldPositions.first { $0.field == fieldID }?.id ??
                    mobileViewFieldPositions.first { $0.field == fieldID }?.id
            
            return (fieldID, field.identifier, fieldPositionID)
        }
        
        // 8. Update internal state
        updateFieldPositionMap()
        pageFieldModels.removeValue(forKey: pageID)
        
        // 10. Remove fields from fieldMap in one assignment so the didSet rebuilds document.fields once, not per field.
        var updatedFieldMap = fieldMap
        for fieldID in fieldsToRemove {
            updatedFieldMap.removeValue(forKey: fieldID)
        }
        fieldMap = updatedFieldMap
        
        // 11. Reinitialize conditional logic handler
        self.conditionalLogicHandler = ConditionalLogicHandler(documentEditor: self)
        
        // 12. Handle navigation
        if shouldNavigate && !nextPageID.isEmpty {
            self.currentPageID = nextPageID
        }
        
        // 13. Fire change events with pre-collected field data
        onChangeDeletePage(pageID: pageID, fieldsData: fieldsData, fileId: firstFile.id ?? "", viewId: viewId ?? "")

        return true
    }
}

// MARK: - Required logic
extension DocumentEditor {

    /// Effective required-ness of a field, honouring `requiredLogic` (falls back to the static `required` flag).
    public func isFieldRequired(fieldID: String) -> Bool {
        return conditionalLogicHandler.isFieldRequired(fieldID: fieldID)
    }

    /// Effective column-wide required-ness, honouring the column's `requiredLogic`.
    public func isColumnRequired(columnID: String, fieldID: String, schemaKey: String? = nil) -> Bool {
        return conditionalLogicHandler.isColumnRequired(columnID: columnID, fieldID: fieldID, schemaKey: schemaKey)
    }

    /// Effective required-ness of a single cell, honouring `cellRequiredLogic` (per-row) then `requiredLogic`.
    public func isCellRequired(columnID: String, fieldID: String, rowID: String) -> Bool {
        return conditionalLogicHandler.isCellRequired(columnID: columnID, fieldID: fieldID, rowID: rowID)
    }

    // MARK: - Table cell formulas

    /// The evaluated result for one table cell, or `nil` when it holds no formula.
    ///
    /// `joyDocContext` is never built for a document that failed schema validation, so
    /// every one of these reaches it optionally.
    func cellFormulaValue(columnID: String, fieldID: String, rowID: String) -> CellFormulaValue? {
        joyDocContext?.cellFormulaValue(columnID: columnID, fieldID: fieldID, rowID: rowID)
    }
    /// Recomputes the formula cells of a row after one of its cells changed.
    func refreshDependentCellFormulas(fieldID: String, schemaID: String? = nil, editedColumnID: String, row: ValueElement) {
        joyDocContext?.refreshDependentCellFormulas(fieldID: fieldID, schemaID: schemaID, editedColumnID: editedColumnID, row: row)
    }

    /// Evaluates the formula cells of a row that was just added.
    func addFormulaValuesForNewRow(fieldID: String, schemaID: String? = nil, row: ValueElement) {
        joyDocContext?.storeFormulaValues(fieldID: fieldID, schemaID: schemaID, row: row)
    }

    /// Rebuilds a field's results after its whole value was replaced.
    func rebuildFormulaValues(fieldID: String) {
        joyDocContext?.rebuildFormulaValues(fieldID: fieldID)
    }

    /// Drops the results of rows that no longer exist.
    func removeFormulaValues(fieldID: String, rowIDs: [String]) {
        joyDocContext?.removeFormulaValues(fieldID: fieldID, rowIDs: rowIDs)
    }

    func hasCellLogicDependents(fieldID: String, editedColumnID: String) -> Bool {
        return conditionalLogicHandler.hasCellDependents(fieldID: fieldID, editedColumnID: editedColumnID)
    }
}
