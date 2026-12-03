//
//  HeavyFormsListView.swift
//  JoyfillExample
//
//  A simple gallery of heavy sample JoyDoc JSONs. Each row opens the
//  corresponding form. Tap a row -> the JSON is loaded and rendered with
//  `Form(documentEditor:)`, exactly like the other example screens.
//

import SwiftUI
import Joyfill
import JoyfillModel

/// Describes one heavy JoyDoc JSON that ships inside the example app bundle.
struct HeavyFormSample: Identifiable {
    let id = UUID()
    /// Bundle resource name (without the `.json` extension).
    let fileName: String
    let title: String
    let subtitle: String
    let icon: String
    let color: Color
}

struct HeavyFormsListView: View {
    // All of these files are already bundled in the JoyfillExample app target.
    private let samples: [HeavyFormSample] = [
        .init(fileName: "10kRowsCollection",
              title: "10k Rows Collection",
              subtitle: "~10 MB · collection stress test",
              icon: "square.grid.3x3.fill", color: .green),
        .init(fileName: "3000-fields",
              title: "3000 Fields",
              subtitle: "~4 MB · very large field set",
              icon: "square.stack.3d.up.fill", color: .purple),
        .init(fileName: "testrow",
              title: "Test Rows",
              subtitle: "~700 KB · large table rows",
              icon: "tablecells.fill", color: .orange),
        .init(fileName: "Navigation",
              title: "Navigation",
              subtitle: "~130 KB · multi-page navigation",
              icon: "location.circle.fill", color: .indigo),
        .init(fileName: "OnChangeHandler",
              title: "On Change Handler",
              subtitle: "~130 KB · change-event heavy form",
              icon: "arrow.triangle.2.circlepath", color: .teal),
        .init(fileName: "Joydocjson",
              title: "Joy Doc",
              subtitle: "~110 KB · mixed field document",
              icon: "doc.text.fill", color: .blue),
        .init(fileName: "CollectionFilter",
              title: "Collection Filter",
              subtitle: "~60 KB · collection with filters",
              icon: "line.3.horizontal.decrease.circle.fill", color: .pink),
        .init(fileName: "ErrorHandling",
              title: "Error Handling",
              subtitle: "~55 KB · validation / error states",
              icon: "exclamationmark.triangle.fill", color: .red),
        .init(fileName: "ChangerHandlerUnit",
              title: "Change Handler Unit",
              subtitle: "~40 KB · change handler sample",
              icon: "slider.horizontal.3", color: .cyan),
        .init(fileName: "FieldTemplate_TableCollection_Poplated",
              title: "Table & Collection Populated",
              subtitle: "~30 KB · populated table + collection",
              icon: "tablecells.badge.ellipsis", color: .mint)
    ]

    var body: some View {
        List(samples) { sample in
            NavigationLink(destination: HeavyFormDetailView(sample: sample)) {
                HStack(spacing: 14) {
                    ZStack {
                        Circle()
                            .fill(sample.color.opacity(0.12))
                            .frame(width: 44, height: 44)
                        Image(systemName: sample.icon)
                            .font(.system(size: 20))
                            .foregroundColor(sample.color)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(sample.title)
                            .font(.headline)
                            .foregroundColor(.primary)
                        Text(sample.subtitle)
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                }
                .padding(.vertical, 6)
            }
        }
        .navigationTitle("Heavy Forms")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Loads the selected JSON into a `DocumentEditor` and renders the form.
///
/// The editor and its change-event handler live in `HeavyFormBox`, not in this
/// view. If the view were the `FormChangeEvent` (`events: self`), the editor —
/// which stores `events` strongly — would retain the view's `@State`, which in
/// turn holds the editor: a cycle that keeps the heavy document alive after the
/// screen is dismissed. The box owns the editor strongly and uses a separate,
/// stateless handler, so dismissal releases everything.
struct HeavyFormDetailView: View {
    let sample: HeavyFormSample
    @StateObject private var box = HeavyFormBox()

    var body: some View {
        Group {
            if let editor = box.editor, !box.isLoading {
                Form(documentEditor: editor)
            } else {
                ProgressView("Loading \(sample.title)…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .navigationTitle(sample.title)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { box.load(sample) }
    }
}

/// Owns the editor and a standalone event handler for one heavy-form screen.
private final class HeavyFormBox: ObservableObject {
    @Published var editor: DocumentEditor?
    @Published var isLoading: Bool = true

    // Standalone handler — holds no reference back to the editor or the view.
    private let handler = HeavyFormEventHandler()

    func load(_ sample: HeavyFormSample) {
        guard editor == nil else { return }
        isLoading = true
        let handler = self.handler
        // Build the document and editor off the main thread so the heavy JSON
        // parse doesn't hitch the UI during the push animation.
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let document = sampleJSONDocument(fileName: sample.fileName)
            let editor = DocumentEditor(
                document: document,
                config: DocumentEditorConfig(
                    events: handler,
                    license: licenseKey,
                    validateSchema: false,
                    page: PageConfig(enableDuplicates: true, enableDeletes: true),
                    display: DisplayConfig(singleClickRowEdit: true)
                )
            )
            DispatchQueue.main.async {
                self?.editor = editor
                self?.isLoading = false
            }
        }
    }
}

/// Stateless `FormChangeEvent` sink; keeps no reference to the editor or view.
private final class HeavyFormEventHandler: FormChangeEvent {
    private let imagePicker = ImagePicker()

    func onChange(changes: [Change], document: JoyDoc) { }
    func onFocus(event: Event) { }
    func onBlur(event: Event) { }
    func onCapture(event: CaptureEvent) { }

    func onUpload(event: UploadEvent) {
        imagePicker.showPickerOptions { urls in
            guard let imageURL = urls.first else { return }
            event.uploadHandler([imageURL])
        }
    }

    func onError(error: JoyfillError) { }
}
