import SwiftUI
import JoyfillModel
import JoyfillFormulas
import Combine

public struct Form: View {
    let documentEditor: DocumentEditor
    @Environment(\.footerContainer) private var footerContainer

    @available(*, deprecated, message: "Use init(documentEditor:) instead")
    public init(document: Binding<JoyDoc>, mode: Mode = .fill, events: FormChangeEvent? = nil, pageID: String?, navigation: Bool = true) {
        let documentEditor = DocumentEditor(document: document.wrappedValue, mode: mode, events: events, pageID: pageID, navigation: navigation)
        self.documentEditor = documentEditor
    }

    public init(documentEditor: DocumentEditor) {
        self.documentEditor = documentEditor
    }

    public var body: some View {
        Group {
            if let error = documentEditor.schemaError {
                SchemaErrorView(error: error)
            } else {
                FilesView(documentEditor: documentEditor, files: documentEditor.files)
                    .safeAreaInset(edge: .bottom) {
                        FormFooterView()
                    }
            }
        }
        .environment(\.footerContainer, footerContainer)
    }
}

struct SchemaErrorView: View {
    let error: SchemaValidationError
    
    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            
            // Warning Icon
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 60))
                .foregroundColor(.black)
            
            // Main Error Message
            Text(getDisplayMessage())
                .font(.title2)
                .fontWeight(.semibold)
                .multilineTextAlignment(.center)
                .foregroundColor(.black)
            
            VStack(spacing: 8) {
                // Error Code
                Text(error.code)
                    .font(.body)
                    .foregroundColor(.gray)
                
                // SDK Version
                Text("SDK Version: \(error.details.sdkVersion)")
                    .font(.body)
                    .foregroundColor(.gray)
                
                // Schema Version
                Text("Schema Version: \(error.details.schemaVersion)")
                    .font(.body)
                    .foregroundColor(.gray)
            }
            
            Spacer()
        }
        .padding()
        .background(Color.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    
    private func getDisplayMessage() -> String {
        switch error.code {
        case "ERROR_SCHEMA_VERSION":
            return "Unsupported document version.\nThis SDK version does not support\nthe document's schema version."
        case "ERROR_SCHEMA_VALIDATION":
            return "Error detected during\nschema validation."
        default:
            return "An error occurred while\nprocessing the document."
        }
    }
}

struct FilesView: View {
    let documentEditor: DocumentEditor
    let files: [File]

    var body: some View {
        FileView(file: files.first, documentEditor: documentEditor)
    }
}

struct FileView: View {
    let file: File?
    @ObservedObject var documentEditor: DocumentEditor

    var body: some View {
        if let file = file {
            PagesView(pageFieldModels: $documentEditor.pageFieldModels, documentEditor: documentEditor)
        }
    }
}

struct PagesView: View {
    @Binding var pageFieldModels: [String: PageModel]
    @ObservedObject var documentEditor: DocumentEditor

    init(pageFieldModels: Binding<[String : PageModel]>,
         documentEditor: DocumentEditor) {
        _pageFieldModels = pageFieldModels
        self.documentEditor = documentEditor
    }

    var body: some View {
        VStack(alignment: .leading) {
            if documentEditor.showPageNavigationView {
                Button(action: {
                    documentEditor.presentPageSelectionSheet(true)
                }, label: {
                    HStack {
                        Image(systemName: "chevron.down")
                        Text(documentEditor.firstValidPageFor(currentPageID: documentEditor.currentPageID)?.name ?? "")
                    }
                })
                .accessibilityIdentifier("PageNavigationIdentifier")
                .buttonStyle(.bordered)
                .padding(.leading, 16)
            }

            if let firstPage = pageFieldModels.first?.value ?? pageFieldModels[documentEditor.currentPageID] {
                let pageBinding = Binding(
                    get: { pageFieldModels[documentEditor.currentPageID] ?? firstPage },
                    set: { pageFieldModels[documentEditor.currentPageID] = $0 }
                )
                if documentEditor.shouldShow(pageID: pageBinding.wrappedValue.id) {
                    PageView(page: pageBinding, documentEditor: documentEditor)
                } else {
                    Text("No pages available")
                }
            } else {
                Text("No pages available")
            }
        }
        // Here rather than at the button, so a host opening the picker also dismisses the keyboard.
        .onChange(of: documentEditor.showPageSelectionSheet) { isPresented in
            if isPresented { dismissKeyboard() }
        }
        // On the container, not the button, so hosts can present it while the button is hidden.
        .presentsPageSelectionSheet(documentEditor: documentEditor)
    }
}

struct PageView: View {
    @Binding var page: PageModel
    var documentEditor: DocumentEditor

    var body: some View {
        FormView(listModels: $page.fields, documentEditor: documentEditor)
    }
}

enum FieldListModelType: Equatable {
    static func == (lhs: Self, rhs: Self) -> Bool {
        switch (lhs, rhs) {
        case (.text(let lhs), .text(let rhs)):
            return lhs.text == rhs.text
        case (.table(let lhs), .table(let rhs)):
            return lhs.cellModels == rhs.cellModels
        case (.chart(let lhs), .chart(let rhs)):
            return lhs.valueElements == rhs.valueElements
        case (.date(let lhs), .date(let rhs)):
            return lhs.value == rhs.value
        case (.block(let lhs), .block(let rhs)):
            return lhs.displayText == rhs.displayText
        case (.dropdown(let lhs), .dropdown(let rhs)):
            return lhs.dropdownValue == rhs.dropdownValue
        case (.image(let lhs), .image(let rhs)):
            return lhs.valueElements == rhs.valueElements
        case (.textarea(let lhs), .textarea(let rhs)):
            return lhs.multilineText == rhs.multilineText
        case (.multiSelect(let lhs), .multiSelect(let rhs)):
            return lhs.multiSelector == rhs.multiSelector
        case (.number(let lhs), .number(let rhs)):
            return lhs.number == rhs.number
        case (.richText(let lhs), .richText(let rhs)):
            return lhs.text == rhs.text
        case (.signature(let lhs), .signature(let rhs)):
            return lhs.signatureURL == rhs.signatureURL
        case (.none, .none):
            return true
        default:
            return false
        }
    }
    case text(TextDataModel)
    case table(TableDataModel)
    case collection(TableDataModel)
    case chart(ChartDataModel)
    case date(DateTimeDataModel)
    case block(DisplayTextDataModel)
    case dropdown(DropdownDataModel)
    case image(ImageDataModel)
    case textarea(MultiLineDataModel)
    case multiSelect(MultiSelectionDataModel)
    case number(NumberDataModel)
    case richText(RichTextDataModel)
    case signature(SignatureDataModel)
    case none
}

extension FieldListModelType {
    var tableDataModel: TableDataModel? {
        if case .table(let model) = self {
            return model
        }
        if case .collection(let model) = self {
            return model
        }
        return nil
    }
}

/// Which field's sheet is open. Must live on FormView's List, never on a row —
/// UITableView recycling orphans row-owned sheets and kills them (NO-1508).
struct FieldSheetPresentation: Identifiable {
    let model: DropdownDataModel
    var id: String { model.fieldIdentifier.fieldID }
}

struct FormView: View {
    @Binding var listModels: [FieldListModel]
    @State var currentFocusedFieldsID: String = ""
    @State var lastFocusedFieldsID: String? = nil
    @State private var activeFieldSheet: FieldSheetPresentation?
    let documentEditor: DocumentEditor

    @ViewBuilder
    fileprivate func fieldView(listModelBinding: Binding<FieldListModel>) -> some View {
        let listModel = listModelBinding.wrappedValue
        switch listModel.model {
        case .text(let model):
            TextView(textDataModel: model, eventHandler: self)
                .disabled(listModel.fieldEditMode == .readonly)
        case .block(let model):

            DisplayTextView(displayTextDataModel: model)
                .disabled(listModel.fieldEditMode == .readonly)
        case .multiSelect(let model):
            MultiSelectionView(multiSelectionDataModel: model, eventHandler: self, currentFocusedFieldsDataId: currentFocusedFieldsID)
                .disabled(listModel.fieldEditMode == .readonly)
        case .dropdown(let model):
            DropdownView(dropdownDataModel: model, eventHandler: self, activeFieldSheet: $activeFieldSheet)
                .disabled(listModel.fieldEditMode == .readonly)
        case .textarea(let model):
            MultiLineTextView(multiLineDataModel: model, eventHandler: self)
        case .date(let model):
            DateTimeView(dateTimeDataModel: model, eventHandler: self)
                .disabled(listModel.fieldEditMode == .readonly)
        case .signature(let model):
            SignatureView(signatureDataModel: model, eventHandler: self)
                .disabled(listModel.fieldEditMode == .readonly)
        case .number(let model):
            NumberView(numberDataModel: model, eventHandler: self)
                .disabled(listModel.fieldEditMode == .readonly)
        case .chart(let model):
            ChartView(chartDataModel: model, eventHandler: self)
        case .richText(let model):
            RichTextView(richTextDataModel: model, eventHandler: self)
                .disabled(listModel.fieldEditMode == .readonly)
        case .table(let model):
            TableQuickView(tableDataModel: model, eventHandler: self)
                .id(model.id)
        case .collection(let model):
            CollectionQuickView(tableDataModel: model, eventHandler: self)
                .id(model.id)
        case .image(_):
            ImageView(listModel: listModelBinding, eventHandler: self)
        case .none:
            EmptyView()
        }
    }

    /// Sheet content for the presenting field. ImageView can add a branch here.
    @ViewBuilder
    private func fieldSheet(for presentation: FieldSheetPresentation) -> some View {
        dropdownOptionsSheet(for: presentation.model)
    }

    private func dropdownOptionsSheet(for model: DropdownDataModel) -> some View {
        let selection = Binding<String?>(
            get: { model.dropdownValue },
            set: { newID in
                onChange(event: FieldChangeData(fieldIdentifier: model.fieldIdentifier,
                                                updateValue: .string(newID ?? "")))
            }
        )
        return Group {
            if #available(iOS 16, *) {
                DropDownOptionList(dropdownDataModel: model, selectedDropdownValueID: selection)
                    .presentationDetents([.medium])
            } else {
                DropDownOptionList(dropdownDataModel: model, selectedDropdownValueID: selection)
            }
        }
    }

    var body: some View {
        ScrollViewReader { proxy in
            List($listModels, id: \.wrappedValue.fieldIdentifier.fieldID) { $listModel in
                if documentEditor.shouldShow(fieldID: listModel.fieldIdentifier.fieldID) {
                    fieldView(listModelBinding: $listModel)
                        .listRowSeparator(.hidden)
                        .buttonStyle(.borderless)
                }
            }
            .environment(\.navigationFocusFieldId, documentEditor.navigationFocusFieldId)
            .listStyle(PlainListStyle())
            .sheet(item: $activeFieldSheet) { presentation in
                fieldSheet(for: presentation)
            }
            .modifier(KeyboardDismissModifier())
            .onChange(of: $currentFocusedFieldsID.wrappedValue) { newValue in
                guard newValue != nil else { return }
                guard lastFocusedFieldsID != newValue else { return }
                if let lastFocusedFieldsID = lastFocusedFieldsID {
                    let fieldEvent = documentEditor.getFieldIdentifier(for: lastFocusedFieldsID)
                    documentEditor.onBlur(event: fieldEvent)
                }
                self.lastFocusedFieldsID = currentFocusedFieldsID
                if !(currentFocusedFieldsID == documentEditor.navigationFocusFieldId) {
                    documentEditor.navigationFocusFieldId = nil
                }
            }
            .onChange(of: documentEditor.currentPageID) { _ in
                // Scroll to top when page changes
                documentEditor.navigationFocusFieldId = nil
                if let firstFieldID = listModels.first?.fieldIdentifier.fieldID {
                    proxy.scrollTo(firstFieldID, anchor: .top)
                }
            }
            .onReceive(documentEditor.navigationPublisher) { event in
                // Only handle navigation for the current page
                guard event.pageId == documentEditor.currentPageID else { return }
                
                if let fieldID = event.fieldID {
                    proxy.scrollTo(fieldID, anchor: .top)
                }
                
                if event.focus, let fieldID = event.fieldID {
                    documentEditor.navigationFocusFieldId = fieldID
                    let fieldEvent = documentEditor.getFieldIdentifier(for: fieldID)
                    onFocus(event: fieldEvent)
                } else {
                    documentEditor.navigationFocusFieldId = nil
                }
            }
        }
    }
}

// Dismiss Keyboard on Scroll
struct KeyboardDismissModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 16.0, *) {
            content.scrollDismissesKeyboard(.immediately)
        } else {
            content.gesture(DragGesture().onChanged({ _ in
                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            }))
        }
    }
}

extension FormView: FieldChangeEvents {

    func onChange(event: FieldChangeData) {
        documentEditor.onChange(event: event)
    }

    func onFocus(event: FieldIdentifier) {
        currentFocusedFieldsID = event.fieldID
        if lastFocusedFieldsID == currentFocusedFieldsID {
            return
        } else {
            documentEditor.onFocus(event: event)
        }
    }

    func onDecoratorAction(event: FieldIdentifier, action: String) {
        documentEditor.reportDecoratorAction(fieldIdentifier: event, action: action)
    }

    func onUpload(event: UploadEvent) {
        documentEditor.onUpload(event: event)
    }

    private func updateFocusedField(event: FieldChangeData) {
        currentFocusedFieldsID = event.fieldIdentifier.fieldID
    }
}

/// Whether the shared name popup is capturing a name for a rename or a copy (copy carries the duplicate offer).
enum PageNamePopupMode: Equatable {
    case rename
    case copy(PageDuplicateOffer)
}

struct PageDuplicateListView: View {
    @Binding var currentPageID: String
    @Environment(\.presentationMode) var presentationMode
    @State var documentEditor: DocumentEditor
    @Binding var pageFieldModels: [String: PageModel]
    
    @State private var showDeleteConfirmation = false
    @State private var pageToDelete: String?
    @State private var deleteWarningMessage: String = ""

    @State private var showNamePopup = false
    @State private var nameInput: String = ""
    @State private var popupMode: PageNamePopupMode = .rename
    @State private var popupPageID: String?

    private var pageIDs: [String] {
        if !documentEditor.currentPageOrder.isEmpty {
            return documentEditor.currentPageOrder
        }
        return Array(pageFieldModels.keys)
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Pages")
                        .font(.title2)
                        .fontWeight(.bold)
                        .darkLightThemeColor()
                    Text("\(pageIDs.count) page\(pageIDs.count == 1 ? "" : "s")")
                        .font(.caption)
                        .foregroundStyle(.gray)
                        .accessibilityIdentifier("PageCountIdentifier")
                }
                
                Spacer()

                Button(action: {
                    presentationMode.wrappedValue.dismiss()
                }, label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title2)
                        .foregroundStyle(.gray)
                        .symbolRenderingMode(.hierarchical)
                })
                .accessibilityIdentifier("ClosePageSelectionSheetIdentifier")
            }
            .padding(.horizontal, 20)
            .padding(.top, 20)
            .padding(.bottom, 16)
            
            Divider()
            
            // Pages List
            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach(Array(pageIDs.enumerated()), id: \.element) { index, pageID in
                        if documentEditor.shouldShow(pageID: pageID) {
                            if let page = documentEditor.firstPageFor(currentPageID: pageID) {
                                PageRowView(
                                    page: page,
                                    pageID: pageID,
                                    isSelected: currentPageID == pageID,
                                    documentEditor: documentEditor,
                                    onSelect: {
                                        documentEditor.showPageSelectionSheet = false
                                        _ = documentEditor.goto(pageID)
                                    },
                                    onDuplicate: {
                                        handleDuplicatePage(pageID: pageID)
                                    },
                                    onRename: {
                                        handleRenamePage(pageID: pageID)
                                    },
                                    onDelete: {
                                        let (canDelete, warnings) = documentEditor.canDeletePage(pageID: pageID)
                                        handleDeletePage(pageID: pageID, canDelete: canDelete, warnings: warnings)
                                    }
                                )
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 16)
            }
            .accessibilityIdentifier("PageSelectionScrollViewIdentifier")
        }
        .background(Color(UIColor.systemGroupedBackground))
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .overlay {
            if showNamePopup {
                PageNamePopupView(
                    mode: popupMode,
                    name: $nameInput,
                    onCancel: { dismissNamePopup() },
                    onSave: { copyWithValues in handleNamePopupSave(copyWithValues: copyWithValues) }
                )
            }
        }
        .alert(isPresented: $showDeleteConfirmation) {
            Alert(
                title: Text("Delete Page?"),
                message: Text(deleteWarningMessage.isEmpty ? 
                    "Are you sure you want to delete this page? This action cannot be undone." : 
                    "⚠️ Warning\n\n\(deleteWarningMessage)\n\nThis action cannot be undone."),
                primaryButton: .destructive(Text("Delete")) {
                    if let pageID = pageToDelete {
                        let result = documentEditor.deletePage(pageID: pageID)
                        if result {
                            // Close the sheet if we deleted the current page
                            if currentPageID == pageID {
                                presentationMode.wrappedValue.dismiss()
                            }
                        }
                    }
                },
                secondaryButton: .cancel()
            )
        }
    }

    /// Opens the name popup for a copy, prefilled with the source page's name.
    private func handleDuplicatePage(pageID: String) {
        guard let page = documentEditor.firstPageFor(currentPageID: pageID),
              page.duplicateOffer != .hidden else { return }
        popupPageID = pageID
        nameInput = page.name ?? ""
        popupMode = .copy(page.duplicateOffer)
        showNamePopup = true
    }

    /// Opens the name popup for a rename, prefilled with the current page name.
    private func handleRenamePage(pageID: String) {
        guard let page = documentEditor.firstPageFor(currentPageID: pageID) else { return }
        popupPageID = pageID
        nameInput = page.name ?? ""
        popupMode = .rename
        showNamePopup = true
    }

    /// Commits the name popup. `copyWithValues` is ignored for a rename.
    private func handleNamePopupSave(copyWithValues: Bool) {
        let trimmed = nameInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let id = popupPageID else { return }
        switch popupMode {
        case .rename:
            documentEditor.renamePage(pageID: id, name: trimmed)
        case .copy:
            documentEditor.duplicatePage(pageID: id, copyWithValues: copyWithValues, name: trimmed)
        }
        dismissNamePopup()
    }

    private func dismissNamePopup() {
        showNamePopup = false
        popupPageID = nil
        nameInput = ""
    }

    private func handleDeletePage(pageID: String, canDelete: Bool, warnings: [String]) {
        guard canDelete else {
            return
        }
        
        pageToDelete = pageID
        deleteWarningMessage = warnings.joined(separator: "\n• ")
        showDeleteConfirmation = true
    }
}

extension View {
    @ViewBuilder
    func presentsPageSelectionSheet(documentEditor: DocumentEditor?) -> some View {
        if let documentEditor {
            modifier(PageSelectionSheetPresenter(documentEditor: documentEditor))
        } else {
            self
        }
    }
}


private struct PageSelectionSheetPresenter: ViewModifier {
    @ObservedObject var documentEditor: DocumentEditor
    @State private var hostID = UUID()

    private var isPresented: Binding<Bool> {
        guard documentEditor.pageSheetHostStack.last == hostID else {
            return .constant(false)
        }
        return $documentEditor.showPageSelectionSheet
    }

    func body(content: Content) -> some View {
        content
            .onAppear { documentEditor.activatePageSheetHost(hostID) }
            .onDisappear { documentEditor.deactivatePageSheetHost(hostID) }
            .sheet(isPresented: isPresented) {
            let pickerView = PageDuplicateListView(currentPageID: $documentEditor.currentPageID, documentEditor: documentEditor, pageFieldModels: $documentEditor.pageFieldModels)
            if #available(iOS 16, *) {
                pickerView.presentationDetents([.medium])
            } else {
                pickerView
            }
        }
            .id(ObjectIdentifier(documentEditor))
    }
}

/// Duplicate actions offered for a page.
/// Missing or invalid `copyable` resolves to with-values only. `none` offers nothing.
enum PageDuplicateOffer: Equatable {
    case hidden
    case withValues
    case withoutValues
    case both
}

extension Page {
    var duplicateOffer: PageDuplicateOffer {
        let hasWithValues = copyable.contains(.withValues)
        let hasWithoutValues = copyable.contains(.withoutValues)
        switch (hasWithValues, hasWithoutValues) {
        case (true, true):
            return .both
        case (false, true):
            return .withoutValues
        case (true, false):
            return .withValues
        case (false, false):
            return .hidden
        }
    }
}

// MARK: - Page Row View
struct PageRowView: View {
    let page: Page
    let pageID: String
    let isSelected: Bool
    let documentEditor: DocumentEditor
    let onSelect: () -> Void
    let onDuplicate: () -> Void
    let onRename: () -> Void
    let onDelete: () -> Void
    
    @State private var isPressed = false

    /// Whether this page can be duplicated based on its copyable property.
    /// Hidden when copyable is `none` or has no valid copy mode.
    private var canDuplicate: Bool {
        page.duplicateOffer != .hidden
    }

    /// Rule 1 : the ellipsis menu (Rename/Duplicate/Delete) shows wherever the copy option is
    /// shown — i.e. a copyable page. Rename follows the copy option and is not gated on `deletable`.
    private var showsActionsMenu: Bool {
        documentEditor.isPageDuplicateEnabled && canDuplicate
    }

    /// Whether this page is allowed to be deleted per its deletable property.
    /// Note: the page may still be disabled if it is the last remaining page.
    private var isDeletable: Bool {
        page.deletable
    }

    /// Whether the delete action can actually proceed (also checks last-page constraint).
    private var canDelete: Bool {
        documentEditor.canDeletePage(pageID: pageID).canDelete
    }
    
    var body: some View {
        Button(action: {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                onSelect()
            }
        }) {
            HStack(spacing: 16) {
                // Page Info
                VStack(alignment: .leading, spacing: 4) {
                    Text(page.name ?? "Untitled Page")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(isSelected ? .blue : .primary)
                        .lineLimit(1)
                }
                
                Spacer(minLength: 8)
                
                // Action controls (see rules 1–3 on `showsActionsMenu`)
                HStack(spacing: 8) {
                    if showsActionsMenu {
                        // Rule 1: copyable page → Rename, Duplicate and Delete in an ellipsis menu.
                        Menu {
                            Button(action: { onRename() }) {
                                Label("Rename", systemImage: "pencil")
                            }
                            .accessibilityIdentifier("PageRenameIdentifier")

                            Button(action: { onDuplicate() }) {
                                Label("Duplicate", systemImage: "doc.on.doc")
                            }
                            .accessibilityIdentifier("PageDuplicateIdentifier")

                            if documentEditor.isPageDeleteEnabled && isDeletable {
                                Button(role: .destructive, action: { onDelete() }) {
                                    Label("Delete", systemImage: "trash")
                                }
                                .disabled(!canDelete)
                                .accessibilityIdentifier("PageDeleteIdentifier")
                            }
                        } label: {
                            ZStack {
                                Circle()
                                    .fill(Color.blue.opacity(0.1))
                                    .frame(width: 40, height: 40)
                                
                                Image(systemName: "ellipsis")
                                    .font(.system(size: 16, weight: .medium))
                                    .foregroundStyle(.blue)
                            }
                        }
                        .accessibilityIdentifier("PageActionsMenuIdentifier")
                    } else if documentEditor.isPageDeleteEnabled && isDeletable {
                        // Rule 2: not copyable but deletable → single delete icon (unchanged).
                        Button(action: {
                            onDelete()
                        }) {
                            ZStack {
                                Circle()
                                    .fill(canDelete ? Color.red.opacity(0.1) : Color.gray.opacity(0.1))
                                    .frame(width: 40, height: 40)
                                
                                Image(systemName: "trash.fill")
                                    .font(.system(size: 16, weight: .medium))
                                    .foregroundStyle(canDelete ? .red : .gray)
                            }
                        }
                        .buttonStyle(ScaleButtonStyle())
                        .disabled(!canDelete)
                        .accessibilityIdentifier("PageDeleteIdentifier")
                    }
                    // Rule 3: neither copyable nor deletable → no controls.
                }
            }
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color(UIColor.secondarySystemGroupedBackground))
                    .shadow(color: isSelected ? Color.blue.opacity(0.2) : Color.black.opacity(0.05), 
                           radius: isSelected ? 8 : 4, x: 0, y: 2)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(isSelected ? Color.blue : Color.clear, lineWidth: 2)
            )
        }
        .buttonStyle(PlainButtonStyle())
        .accessibilityIdentifier("PageSelectionIdentifier")
    }
}

// MARK: - Page Name Popup

/// Reusable in-sheet name popup for copy/rename, rendered as an overlay (not a nested sheet) for iOS 15+ safety.
struct PageNamePopupView: View {
    let mode: PageNamePopupMode
    @Binding var name: String
    let onCancel: () -> Void
    /// `copyWithValues` is meaningful only for a copy; a rename ignores it.
    let onSave: (_ copyWithValues: Bool) -> Void

    @FocusState private var nameFocused: Bool

    private var isNameValid: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var title: String {
        switch mode {
        case .rename: return "Rename Page"
        case .copy:   return "Duplicate Page"
        }
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.4)
                .ignoresSafeArea()

            VStack(spacing: 16) {
                Text(title)
                    .font(.headline)
                    .darkLightThemeColor()

                TextField("Page name", text: $name)
                    .textFieldStyle(.roundedBorder)
                    .focused($nameFocused)
                    .submitLabel(.done)
                    .accessibilityIdentifier("PageNameTextFieldIdentifier")

                buttonsRow
            }
            .padding(20)
            .background(
                RoundedRectangle(cornerRadius: 16)
                    .fill(Color(UIColor.secondarySystemGroupedBackground))
                    .shadow(color: Color.black.opacity(0.15), radius: 12, x: 0, y: 4)
            )
            .padding(.horizontal, 40)
        }
        .onAppear { nameFocused = true }
    }

    @ViewBuilder
    private var buttonsRow: some View {
        switch mode {
        case .copy(.both):
            // Both copy modes offered → name field + with/without choice in one popup.
            VStack(spacing: 12) {
                HStack(spacing: 12) {
                    Button("With Values") { onSave(true) }
                        .frame(maxWidth: .infinity)
                        .disabled(!isNameValid)
                        .accessibilityIdentifier("PageNameSaveWithValuesIdentifier")
                    Button("Without Values") { onSave(false) }
                        .frame(maxWidth: .infinity)
                        .disabled(!isNameValid)
                        .accessibilityIdentifier("PageNameSaveWithoutValuesIdentifier")
                }
                Button("Cancel", role: .cancel) { onCancel() }
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier("PageNameCancelIdentifier")
            }
        default:
            // Rename, or a single copy mode → one Save button.
            HStack(spacing: 12) {
                Button("Cancel", role: .cancel) { onCancel() }
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier("PageNameCancelIdentifier")
                Button("Save") { onSave(saveCopyWithValues) }
                    .frame(maxWidth: .infinity)
                    .disabled(!isNameValid)
                    .accessibilityIdentifier("PageNameSaveIdentifier")
            }
        }
    }

    /// For a single-mode copy, honor that mode; rename ignores the flag.
    private var saveCopyWithValues: Bool {
        if case .copy(.withoutValues) = mode { return false }
        return true
    }
}

// MARK: - Scale Button Style
struct ScaleButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1.0)
            .animation(.spring(response: 0.3, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

