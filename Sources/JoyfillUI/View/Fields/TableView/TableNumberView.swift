import SwiftUI

struct TableNumberView: View {
    @State private var number: String = ""
    @FocusState private var isTextFieldFocused: Bool
    @Environment(\.navigationFocusColumnId) private var navigationFocusColumnId
    @Binding var cellModel: TableCellModel
    
    private let numberFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = 10
        formatter.usesGroupingSeparator = false
        return formatter
    }()
    
    public init(cellModel: Binding<TableCellModel>, isUsedForBulkEdit: Bool = false, number: String? = nil) {
        _cellModel = cellModel
        
        if let cellNumber = cellModel.wrappedValue.data.number {
            let formattedCellNumber = numberFormatter.string(from: NSNumber(value: cellNumber)) ?? ""
            if let providedNumber = number {
                _number = State(initialValue: providedNumber)
            } else if !isUsedForBulkEdit {
                _number = State(initialValue: formattedCellNumber)
            }
        }
    }
    
    var body: some View {
        if cellModel.viewMode == .quickView {
            if let numberValue = cellModel.data.number {
                Text(numberFormatter.string(from: NSNumber(value: numberValue)) ?? "")
                    .font(.system(size: 15))
                    .lineLimit(1)
            }
        } else {
            TextField("", text: numberBinding)
                .accessibilityIdentifier("TabelNumberFieldIdentifier")
                .padding(.leading, 8)
                .keyboardType(cellModel.data.decimalPlaces == 0 ? .numberPad : .decimalPad)
                .font(.system(size: 15))
                .onChange(of: number) { _ in
                    updateFieldValue()
                }
                .focused($isTextFieldFocused)
                .onChange(of: isTextFieldFocused) { focused in
                    if focused {
                        cellModel.didFocusBlur?(.focus, cellModel.data)
                    } else {
                        cellModel.didFocusBlur?(.blur, cellModel.data)
                    }
                }
                .onAppear {
                    if navigationFocusColumnId == cellModel.data.id {
                        isTextFieldFocused = true
                    }
                }
        }
    }
    
    /// Binding that enforces the column's decimal-places limit at entry when one is set.
    private var numberBinding: Binding<String> {
        Binding<String>(
            get: { number },
            set: { newValue in
                // Ignore SwiftUI's echo of the current text on focus; only filter a real edit.
                guard newValue != number else { return }
                let accepted: String
                if let places = cellModel.data.decimalPlaces {
                    accepted = Utility.enforceDecimalPlaces(newValue, decimalPlaces: places)
                } else {
                    accepted = newValue
                }
                if number != accepted { number = accepted }
            }
        )
    }

    func updateFieldValue() {
        var cellModelData = cellModel.data
        if number.isEmpty {
            cellModelData.number = nil
        } else if let places = cellModel.data.decimalPlaces {
            // Parse + round to the limit; a whole result encodes as an integer, so `0` places yields integer JSON.
            cellModelData.number = Utility.parseNumber(number, decimalPlaces: places)
        } else if let doubleValue = Double(number) {
            cellModelData.number = doubleValue
        } else {
            cellModelData.number = nil
        }
        cellModel.data = cellModelData
        cellModel.didChange?(cellModelData)
    }
}

