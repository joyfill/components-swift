//
//  Utility.swift
//  Joyfill
//
//  Created by Vivek on 24/12/24.
//

import JoyfillModel
import SwiftUI

class Utility {

    static let DEBOUNCE_TIME_IN_NANOSECONDS: UInt64 = 00
    static let singleColumnWidth: CGFloat = 200

    // MARK: - Number decimal-places enforcement

    /// Filters a number string as the user types: keeps a leading minus, digits and one separator ("." or ","); `0` rejects the separator, `n > 0` caps the fraction at `n`.
    static func enforceDecimalPlaces(_ proposed: String, decimalPlaces: Int) -> String {
        var result = ""
        var sawSeparator = false
        var fractionCount = 0
        for character in proposed {
            if character == "-" {
                if result.isEmpty && !sawSeparator { result.append(character) } // only a leading minus
                continue
            }
            if character == "." || character == "," {
                if decimalPlaces == 0 { break }   // integer: the separator ends valid input
                if sawSeparator { continue }      // at most one separator
                sawSeparator = true
                result.append(character)
                continue
            }
            if character.isASCII, character.isNumber {
                if sawSeparator {
                    if fractionCount >= decimalPlaces { break } // fraction is full
                    fractionCount += 1
                }
                result.append(character)
                continue
            }
            // Letters, "e"/"E", symbols and whitespace are dropped.
        }
        return result
    }

    /// Accepts a number edit: a single-character keystroke is filtered live, or rejected when it would exceed the limit (a typed comma is a decimal point); a whole-string insertion (paste) strips thousands commas from a properly grouped number, else treats a lone comma as a decimal point, then rounds once, or rejects (returns `previous`). A limitless field passes through.
    static func acceptNumberEdit(_ proposed: String, previous: String, decimalPlaces: Int?) -> String {
        // No limit, or the text was cleared: nothing to enforce.
        guard let places = decimalPlaces, !proposed.isEmpty else { return proposed }
        if isSingleCharacterEdit(from: previous, to: proposed) {
            let filtered = enforceDecimalPlaces(proposed, decimalPlaces: places)
            // Reject an insertion the filter would trim, so existing digits are never dropped; deletions always apply.
            return filtered != proposed && proposed.count >= previous.count ? previous : filtered
        }
        // Paste: a grouped number's commas are thousands separators and drop out; otherwise a lone comma is a decimal point.
        let candidate = isProperlyGroupedNumber(proposed) ? proposed.replacingOccurrences(of: ",", with: "") : proposed
        guard isStrictNumberString(candidate), let parsed = parseNumber(candidate, decimalPlaces: places) else { return previous }
        return formatNumberForDisplay(parsed)
    }

    /// True when `text` is a US-style grouped number: 1–3 leading digits (no leading zero) then one or more comma groups of exactly three digits, and an optional dotted fraction; its commas are thousands separators.
    private static func isProperlyGroupedNumber(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        return trimmed.range(of: "^-?[1-9]\\d{0,2}(,\\d{3})+(\\.\\d+)?$", options: .regularExpression) != nil
    }

    /// True when `text` is a single number: optional leading minus, digits and at most one separator ("." or ","); rejects exponents, extra separators and other characters.
    private static func isStrictNumberString(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        var sawSeparator = false
        var sawDigit = false
        for (index, character) in trimmed.enumerated() {
            if character == "-" { if index != 0 { return false }; continue }
            if character == "." || character == "," { if sawSeparator { return false }; sawSeparator = true; continue }
            if character.isASCII, character.isNumber { sawDigit = true; continue }
            return false
        }
        return sawDigit
    }

    /// True when `new` differs from `old` by a single inserted, deleted or replaced character (a keystroke, not a paste).
    private static func isSingleCharacterEdit(from old: String, to new: String) -> Bool {
        let o = Array(old), n = Array(new)
        var prefix = 0
        while prefix < o.count, prefix < n.count, o[prefix] == n[prefix] { prefix += 1 }
        var suffix = 0
        while suffix < o.count - prefix, suffix < n.count - prefix, o[o.count - 1 - suffix] == n[n.count - 1 - suffix] { suffix += 1 }
        return (o.count - prefix - suffix) <= 1 && (n.count - prefix - suffix) <= 1
    }

    /// Rounds `value` half away from zero to `places` decimals via `Decimal` (Excel `ROUND`, no binary-float drift).
    static func roundToDecimalPlaces(_ value: Double, _ places: Int) -> Double {
        var input = Decimal(string: String(value)) ?? Decimal(value)
        var rounded = Decimal()
        NSDecimalRound(&rounded, &input, places, .plain)
        return doubleFromDecimal(rounded)
    }

    /// Converts a `Decimal` to the nearest `Double` via its string form, so a rounded value serializes cleanly (3.14, not 3.1399999999999997).
    private static func doubleFromDecimal(_ decimal: Decimal) -> Double {
        Double(decimal.description) ?? (decimal as NSDecimalNumber).doubleValue
    }

    /// True when `value` has more decimals than `decimalPlaces` allows (rounding to the limit would change it); used by `validate()` to flag stored values that skipped the entry filter (legacy, API, import).
    static func exceedsDecimalPlaces(_ value: Double, decimalPlaces: Int) -> Bool {
        guard var original = Decimal(string: String(value)) else { return false }
        var rounded = Decimal()
        NSDecimalRound(&rounded, &original, decimalPlaces, .plain)
        return rounded != original
    }

    /// Parses a committed number, accepting "." or "," and rejecting exponents; rounds half away from zero to `decimalPlaces` when set. `nil` for empty or invalid input.
    static func parseNumber(_ text: String, decimalPlaces: Int?) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        guard !trimmed.lowercased().contains("e") else { return nil } // reject exponents
        let normalized = trimmed.replacingOccurrences(of: ",", with: ".")
        // Require a digit so "", ".", "-" parse to nil (not 0), matching prior behavior.
        guard normalized.contains(where: { $0.isASCII && $0.isNumber }) else { return nil }
        guard let decimal = Decimal(string: normalized) else { return nil }
        if let places = decimalPlaces {
            var input = decimal
            var rounded = Decimal()
            NSDecimalRound(&rounded, &input, places, .plain)
            return doubleFromDecimal(rounded)
        }
        return doubleFromDecimal(decimal)
    }
    
    private static let numberDisplayFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = 10
        formatter.usesGroupingSeparator = false
        return formatter
    }()

    /// Formats a committed number for the text field (no grouping, up to 10 fraction digits), matching the field and cell formatters.
    static func formatNumberForDisplay(_ number: Double) -> String {
        numberDisplayFormatter.string(from: NSNumber(value: number)) ?? ""
    }

    /// Rounds a number column's default value to its `decimalPlaces` limit when one is set, so a new row matches entry rules; other values and limitless columns pass through.
    static func roundedCellValue(_ value: ValueUnion, for column: FieldTableColumn) -> ValueUnion {
        guard column.type == .number, let places = column.decimalPlaces, let number = value.number else { return value }
        return .double(roundToDecimalPlaces(number, places))
    }

    static func getCellWidth(type: ColumnTypes, format: DateFormatType) -> CGFloat {
        switch type {
//        case .block:
//            let measuredWidth = measureTextWidth(text: text, font: UIFont.systemFont(ofSize: 15)) + 20
//            
//            return max(singleColumnWidth, min(measuredWidth, 2 * singleColumnWidth))
//        case .date:
//            return (type == .date) && (format == .dateTime || format == .empty) ? 270 : singleColumnWidth
        default:
            return singleColumnWidth
        }
    }
    
    static func getWidthForExpanderRow(columns: [FieldTableColumn], showSelector: Bool, showSingleClickEdit: Bool = false, showRowDecorators: Bool = false, rowDecoratorsCellWidth: CGFloat = 40) -> CGFloat {
        let totalWidth = columns.reduce(0) { accumulator, column in
            // Get width based on column type and format
            let columnWidth = Utility.getCellWidth(
                type: column.type ?? .unknown,
                format: DateFormatType(rawValue: column.format ?? "") ?? .empty
            )
            return accumulator + columnWidth
        }
        let widthForTwoEmptyBox: CGFloat = 80
        let widthForThirdEmptyBox: CGFloat = showSelector ? 40 : 0
        let widthForEditButton: CGFloat = showSingleClickEdit ? 40 : 0
        let widthForRowDecorators: CGFloat = showRowDecorators ? rowDecoratorsCellWidth : 0
        return max(totalWidth, singleColumnWidth) + widthForTwoEmptyBox + widthForThirdEmptyBox + widthForEditButton + widthForRowDecorators
    }
    
    static func getTotalTableScrollWidth(level: Int) -> CGFloat {
        var width: CGFloat = 0
        if level != 0 {
            for _ in 0..<(2 * level - level) {
                width += 40
            }
        }
        return width
    }
        
    private static func measureTextWidth(text: String, font: UIFont) -> CGFloat {
        let constraintSize = CGSize(width: CGFloat.greatestFiniteMagnitude, height: font.lineHeight)
        let boundingBox = text.boundingRect(
            with: constraintSize,
            options: .usesLineFragmentOrigin,
            attributes: [.font: font],
            context: nil
        )
        return ceil(boundingBox.width)
    }
    
    static func getDateType(format: DateFormatType) -> DatePickerComponents {
        switch format {
        // Date Only (all date-only formats)
        case .dateOnly, .dateOnlyDDMMYYYY, .dateOnlyISO, .dateOnlyYYYYMMDD,
             .dateOnlyDashUS, .dateOnlyDashEU, .dateOnlyShortYear, .dateOnlyShortYearEU:
            return [.date]
            
        // Time Only (all time-only formats)
        case .timeOnly, .timeOnly24Hour, .timeOnlyWithSeconds, .timeOnly24HourWithSeconds:
            return [.hourAndMinute]
            
        // Date + Time (all combined formats)
        case .dateTime, .dateTime24, .dateTimeWithSeconds, .dateTime24WithSeconds,
             .dateTimeDDMMYYYY, .dateTimeDDMMYYYY12Hour, .dateTimeDDMMYYYYWithSeconds, .dateTimeDDMMYYYY12HourWithSeconds,
             .dateTimeISO, .dateTimeISOWithSeconds, .dateTimeYYYYMMDD,
             .dateTimeDashUS, .dateTimeDashEU,
             .empty:
            return [.date, .hourAndMinute]
        }
    }

    static func stringToDate(_ dateString: String, format: DateFormatType, tzId: String? = nil) -> Date? {
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = format.dateFormat
        dateFormatter.timeZone = TimeZone(identifier: tzId ?? TimeZone.current.identifier)
        
        // Set locale based on format type to match timestampMillisecondsToDate
        if format.rawValue.contains("HH") {
            // Force 24-hour format
            dateFormatter.locale = Locale(identifier: "en_GB")
        } else if format == .empty || format.rawValue.contains("hh") {
            // For 12-hour format, use en_US_POSIX to ensure consistent 12-hour display
            dateFormatter.locale = Locale(identifier: "en_US_POSIX")
        }
        
        return dateFormatter.date(from: dateString)
    }
    
    static func debounceTextChange(
        debounceTask: inout Task<Void, Never>?,
        updateFieldValue: @escaping () -> Void
    ) {
        debounceTask?.cancel() // Cancel any ongoing debounce task
        debounceTask = Task {
            try? await Task.sleep(nanoseconds: DEBOUNCE_TIME_IN_NANOSECONDS)
            if !Task.isCancelled {
                await MainActor.run {
                    updateFieldValue()
                }
            }
        }
    }
    
    static func convertEpochBetweenTimezones(epochMillis: Double,
                                      from: TimeZone,
                                      to: TimeZone,
                                      format: DateFormatType?) -> Double {
        let sourceDate = Date(timeIntervalSince1970: epochMillis / 1000.0)

        var fromCalendar = Calendar(identifier: .gregorian)
        fromCalendar.timeZone = from

        var toCalendar = Calendar(identifier: .gregorian)
        toCalendar.timeZone = to

        if format == .dateOnly {
            let ymd = fromCalendar.dateComponents([.year, .month, .day], from: sourceDate)
            var atNoon = DateComponents()
            atNoon.year = ymd.year
            atNoon.month = ymd.month
            atNoon.day = ymd.day
            atNoon.hour = 12
            let targetLocalDate = toCalendar.date(from: atNoon) ?? sourceDate
            return dateToTimestampMilliseconds(date: targetLocalDate)
        }

        let comps = fromCalendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: sourceDate)
        let targetDate = toCalendar.date(from: comps) ?? sourceDate
        return dateToTimestampMilliseconds(date: targetDate)
    }
}

