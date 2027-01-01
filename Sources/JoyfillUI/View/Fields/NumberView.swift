import SwiftUI
import JoyfillModel
import Combine

struct NumberView: View {
    // Use a binding that we control rather than a State variable
    private let numberDataModel: NumberDataModel
    @FocusState private var isFocused: Bool
    @Environment(\.navigationFocusFieldId) private var navigationFocusFieldId
    let eventHandler: FieldChangeEvents
    // Use local state for value tracking instead of frequent model updates
    @State private var displayText: String = ""
    @State private var lastModelValue: Double?
    @State private var debounceTask: Task<Void, Never>?
    // Set on a real edit; keeps an untouched value from being rounded or committed.
    @State private var hasEdited: Bool = false

    public init(numberDataModel: NumberDataModel, eventHandler: FieldChangeEvents) {
        self.numberDataModel = numberDataModel
        self.eventHandler = eventHandler
        // Don't initialize state variables here - moved to onAppear
    }
    
    private func formatNumber(_ number: Double?) -> String {
        guard let number = number else { return "" }
        
        let formatter = NumberFormatter()
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = 10
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = false
        
        return formatter.string(from: NSNumber(value: number)) ?? ""
    }

    var body: some View {
        // Create a custom binding that gives us more control
        let textBinding = Binding<String>(
            get: { displayText },
            set: { newValue in
                displayText = newValue
                hasEdited = true
            }
        )

        return VStack(alignment: .leading) {
            FieldHeaderView(numberDataModel.fieldHeaderModel, isFilled: !(displayText.isEmpty)) { decorator in
                eventHandler.onDecoratorAction(event: numberDataModel.fieldIdentifier, action: decorator.action ?? "")
            }
            // Use the custom binding for more controlled updates
            DecimalLimitedTextField(text: textBinding, decimalPlaces: numberDataModel.decimalPlaces)
                .accessibilityIdentifier("Number")
                .disabled(numberDataModel.mode == .readonly)
                .padding(.horizontal, 10)
                .frame(minHeight: 40)
                .cornerRadius(10)
                .fieldBorder(isFocused: navigationFocusFieldId == numberDataModel.fieldIdentifier.fieldID)
                .focused($isFocused)
                .onChange(of: isFocused) { focused in
                    if focused {
                        eventHandler.onFocus(event: numberDataModel.fieldIdentifier)
                    } else {
                        // Limited field: commit only a real edit so an untouched value isn't rewritten; no-limit field commits on blur as before.
                        if numberDataModel.decimalPlaces == nil || hasEdited {
                            updateFieldValue()
                        }
                        hasEdited = false
                    }
                }
                .onChange(of: displayText) { newValue in
                    if isFocused {
                        debounceTextChange(newValue: newValue)
                    }
                }
        }
        .onAppear {
            // Initialize on first appear
            if displayText.isEmpty {
                displayText = formatNumber(numberDataModel.number)
            }
            lastModelValue = numberDataModel.number
            hasEdited = false
        }
        .onChange(of: navigationFocusFieldId) { newValue in
            if newValue == numberDataModel.fieldIdentifier.fieldID {
                isFocused = true
            }
        }
        .onChange(of: numberDataModel.number) { newValue in
            // Only update if not focused and value has actually changed
            if !isFocused && lastModelValue != newValue {
                // Avoid the flicker by comparing actual numeric values, not string representation
                let newFormatted = formatNumber(newValue)
                if displayText != newFormatted {
                    displayText = newFormatted
                }
                lastModelValue = newValue
                hasEdited = false
            }
        }
    }

    private func updateFieldValue() {
        let newValue: ValueUnion
        if displayText.isEmpty {
            newValue = ValueUnion.null
        } else if let places = numberDataModel.decimalPlaces {
            // Parse + round to the limit; a whole result encodes as an integer, so `0` places yields integer JSON.
            if let parsed = Utility.parseNumber(displayText, decimalPlaces: places) {
                newValue = ValueUnion.double(parsed)
            } else {
                newValue = ValueUnion.null
            }
        } else if let doubleValue = Double(displayText) {
            newValue = ValueUnion.double(doubleValue)
        } else {
            newValue = ValueUnion.null
        }
        let event = FieldChangeData(fieldIdentifier: numberDataModel.fieldIdentifier, updateValue: newValue)
        eventHandler.onChange(event: event)
    }

    private func debounceTextChange(newValue: String) {
        debounceTask?.cancel()
        debounceTask = Task {
            try? await Task.sleep(nanoseconds: Utility.DEBOUNCE_TIME_IN_NANOSECONDS)
            if !Task.isCancelled {
                await MainActor.run {
                    updateFieldValue()
                }
            }
        }
    }
}

/// Number text field shared by the number field and table cell; applies the `decimalPlaces` limit as the user types or pastes.
struct DecimalLimitedTextField: View {
    @Binding var text: String
    let decimalPlaces: Int?
    // Typed text that was rejected or rewritten; set briefly so the field redraws with the accepted text.
    @State private var uncorrectedText: String?

    var body: some View {
        TextField("", text: Binding(get: { uncorrectedText ?? text }, set: accept))
            .keyboardType(decimalPlaces == 0 ? .numberPad : .decimalPad)
            .onChange(of: uncorrectedText) { _ in uncorrectedText = nil }
    }

    private func accept(_ newValue: String) {
        // Ignore SwiftUI's echo of the current or just-corrected text; only filter a real edit.
        guard newValue != text, newValue != uncorrectedText else { return }
        let accepted = Utility.acceptNumberEdit(newValue, previous: text, decimalPlaces: decimalPlaces)
        if accepted != text { text = accepted }
        if accepted != newValue { uncorrectedText = newValue }
    }
}
