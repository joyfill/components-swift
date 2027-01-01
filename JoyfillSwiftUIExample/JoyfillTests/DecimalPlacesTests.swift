import XCTest
import SwiftUI
import Foundation
import JoyfillModel
@testable import Joyfill

/// Unit tests for the NO-1646 `decimalPlaces` number-enforcement feature:
/// the pure helpers in `Utility` (entry filtering, locale-aware parsing, rounding)
/// and the dict-backed model properties on `JoyDocField` / `FieldTableColumn`.
///
/// Behavioral contract:
/// - `decimalPlaces == 0` forces integer entry; `n > 0` caps the fraction at `n`.
/// - Rounding is half away from zero (Excel `ROUND`), decimal-safe (no binary-float drift).
/// - Both `.` and `,` are accepted as the decimal separator; a comma is never stripped.
/// - Exponents are rejected.
/// - When unset (`nil`), callers keep the previous behavior (not exercised here).
final class DecimalPlacesTests: XCTestCase {

    private let epsilon = 1e-9

    // MARK: - roundToDecimalPlaces

    func testRoundToZeroPlaces_halfRoundsAwayFromZero() {
        XCTAssertEqual(Utility.roundToDecimalPlaces(6.5, 0), 7, accuracy: epsilon)
        XCTAssertEqual(Utility.roundToDecimalPlaces(6.4, 0), 6, accuracy: epsilon)
        XCTAssertEqual(Utility.roundToDecimalPlaces(6.6, 0), 7, accuracy: epsilon)
        XCTAssertEqual(Utility.roundToDecimalPlaces(7.0, 0), 7, accuracy: epsilon)
    }

    func testRoundToZeroPlaces_negativeHalfRoundsAwayFromZero() {
        XCTAssertEqual(Utility.roundToDecimalPlaces(-6.5, 0), -7, accuracy: epsilon)
        XCTAssertEqual(Utility.roundToDecimalPlaces(-6.4, 0), -6, accuracy: epsilon)
        XCTAssertEqual(Utility.roundToDecimalPlaces(-0.5, 0), -1, accuracy: epsilon)
    }

    func testRoundToOnePlace() {
        XCTAssertEqual(Utility.roundToDecimalPlaces(6.55, 1), 6.6, accuracy: epsilon)
        XCTAssertEqual(Utility.roundToDecimalPlaces(6.54, 1), 6.5, accuracy: epsilon)
        XCTAssertEqual(Utility.roundToDecimalPlaces(6.549, 1), 6.5, accuracy: epsilon)
        XCTAssertEqual(Utility.roundToDecimalPlaces(6.0, 1), 6.0, accuracy: epsilon)
    }

    func testRoundToTwoPlaces_classicFloatTraps() {
        // 1.005 and 2.675 are the canonical binary-float rounding traps; Decimal avoids them.
        XCTAssertEqual(Utility.roundToDecimalPlaces(1.005, 2), 1.01, accuracy: epsilon)
        XCTAssertEqual(Utility.roundToDecimalPlaces(2.675, 2), 2.68, accuracy: epsilon)
    }

    func testRoundLeavesInRangeValueUnchangedWhenAlreadyShorter() {
        XCTAssertEqual(Utility.roundToDecimalPlaces(3.1, 3), 3.1, accuracy: epsilon)
        XCTAssertEqual(Utility.roundToDecimalPlaces(0, 0), 0, accuracy: epsilon)
    }

    // MARK: - parseNumber (no limit)

    func testParseNoLimit_acceptsDotAndComma() {
        XCTAssertEqual(Utility.parseNumber("6.5", decimalPlaces: nil), 6.5)
        XCTAssertEqual(Utility.parseNumber("6,5", decimalPlaces: nil), 6.5)
        XCTAssertEqual(Utility.parseNumber("-6.5", decimalPlaces: nil), -6.5)
        XCTAssertEqual(Utility.parseNumber("1234", decimalPlaces: nil), 1234)
    }

    func testParseNoLimit_trimsWhitespace() {
        XCTAssertEqual(Utility.parseNumber("  7  ", decimalPlaces: nil), 7)
    }

    func testParseNoLimit_rejectsExponentAndJunk() {
        XCTAssertNil(Utility.parseNumber("1e3", decimalPlaces: nil))
        XCTAssertNil(Utility.parseNumber("1E3", decimalPlaces: nil))
        XCTAssertNil(Utility.parseNumber("abc", decimalPlaces: nil))
        XCTAssertNil(Utility.parseNumber("", decimalPlaces: nil))
        XCTAssertNil(Utility.parseNumber("   ", decimalPlaces: nil))
        XCTAssertNil(Utility.parseNumber(".", decimalPlaces: nil))
        XCTAssertNil(Utility.parseNumber("-", decimalPlaces: nil))
    }

    // MARK: - parseNumber (integer: decimalPlaces == 0)

    func testParseZeroPlaces_roundsToInteger() {
        XCTAssertEqual(Utility.parseNumber("6.5", decimalPlaces: 0), 7)
        XCTAssertEqual(Utility.parseNumber("6,6", decimalPlaces: 0), 7)
        XCTAssertEqual(Utility.parseNumber("6.4", decimalPlaces: 0), 6)
        XCTAssertEqual(Utility.parseNumber("6", decimalPlaces: 0), 6)
        XCTAssertEqual(Utility.parseNumber("-6.5", decimalPlaces: 0), -7)
    }

    func testParseZeroPlaces_wholeResultIsIntegerValued() {
        // The parsed Double is whole, so ValueUnion encodes it as integer JSON downstream.
        let parsed = Utility.parseNumber("6.5", decimalPlaces: 0)
        XCTAssertNotNil(parsed)
        XCTAssertEqual(parsed!.truncatingRemainder(dividingBy: 1), 0, accuracy: epsilon)
    }

    // MARK: - parseNumber (decimalPlaces > 0)

    func testParseOnePlace_roundsAndAcceptsComma() {
        XCTAssertEqual(Utility.parseNumber("6.55", decimalPlaces: 1), 6.6)
        XCTAssertEqual(Utility.parseNumber("6.54", decimalPlaces: 1), 6.5)
        XCTAssertEqual(Utility.parseNumber("6,55", decimalPlaces: 1), 6.6)
        XCTAssertEqual(Utility.parseNumber("6", decimalPlaces: 1), 6)
    }

    func testParseTwoPlaces() {
        XCTAssertEqual(Utility.parseNumber("1.005", decimalPlaces: 2), 1.01)
        XCTAssertEqual(Utility.parseNumber("3.14159", decimalPlaces: 2), 3.14)
    }

    func testParseWithLimit_rejectsExponentAndEmpty() {
        XCTAssertNil(Utility.parseNumber("1e3", decimalPlaces: 2))
        XCTAssertNil(Utility.parseNumber("", decimalPlaces: 0))
        XCTAssertNil(Utility.parseNumber("abc", decimalPlaces: 1))
    }

    func testParseTrailingSeparatorIsAccepted() {
        // "6." is a partial-but-valid entry; Decimal parses it as 6.
        XCTAssertEqual(Utility.parseNumber("6.", decimalPlaces: 1), 6)
        XCTAssertEqual(Utility.parseNumber("6.", decimalPlaces: 0), 6)
    }

    // MARK: - enforceDecimalPlaces (integer: decimalPlaces == 0)

    func testEnforceZeroPlaces_blocksSeparatorAndFraction() {
        XCTAssertEqual(Utility.enforceDecimalPlaces("6", decimalPlaces: 0), "6")
        XCTAssertEqual(Utility.enforceDecimalPlaces("123", decimalPlaces: 0), "123")
        // The separator terminates input; trailing digits are not folded into the integer.
        XCTAssertEqual(Utility.enforceDecimalPlaces("6.5", decimalPlaces: 0), "6")
        XCTAssertEqual(Utility.enforceDecimalPlaces("6,5", decimalPlaces: 0), "6")
        XCTAssertEqual(Utility.enforceDecimalPlaces("6.5.5", decimalPlaces: 0), "6")
    }

    func testEnforceZeroPlaces_keepsLeadingMinus() {
        XCTAssertEqual(Utility.enforceDecimalPlaces("-6", decimalPlaces: 0), "-6")
        XCTAssertEqual(Utility.enforceDecimalPlaces("-", decimalPlaces: 0), "-")
    }

    // MARK: - enforceDecimalPlaces (decimalPlaces > 0)

    func testEnforceOnePlace_capsFraction() {
        XCTAssertEqual(Utility.enforceDecimalPlaces("6.5", decimalPlaces: 1), "6.5")
        XCTAssertEqual(Utility.enforceDecimalPlaces("6.55", decimalPlaces: 1), "6.5")
        XCTAssertEqual(Utility.enforceDecimalPlaces("66.59", decimalPlaces: 1), "66.5")
        XCTAssertEqual(Utility.enforceDecimalPlaces("6,55", decimalPlaces: 1), "6,5")
    }

    func testEnforceOnePlace_allowsPartialEntry() {
        XCTAssertEqual(Utility.enforceDecimalPlaces("6.", decimalPlaces: 1), "6.")
        XCTAssertEqual(Utility.enforceDecimalPlaces(".5", decimalPlaces: 1), ".5")
    }

    func testEnforceTwoPlaces() {
        XCTAssertEqual(Utility.enforceDecimalPlaces("6.555", decimalPlaces: 2), "6.55")
        XCTAssertEqual(Utility.enforceDecimalPlaces("6.5", decimalPlaces: 2), "6.5")
        XCTAssertEqual(Utility.enforceDecimalPlaces("6", decimalPlaces: 2), "6")
    }

    func testEnforce_dropsOnlyOneSeparator() {
        XCTAssertEqual(Utility.enforceDecimalPlaces("6.5.5", decimalPlaces: 2), "6.55")
    }

    func testEnforce_dropsLettersAndExponent() {
        // Live keystroke filter drops letters as typed; a pasted "1e3" is rejected instead (see acceptNumberEdit tests).
        XCTAssertEqual(Utility.enforceDecimalPlaces("1e3", decimalPlaces: 2), "13")
        XCTAssertEqual(Utility.enforceDecimalPlaces("1a2", decimalPlaces: 2), "12")
    }

    // MARK: - Whole-string insertions (paste): acceptNumberEdit

    func testAcceptNumberEdit_keystrokeFiltersLive() {
        // A single-character edit keeps the live filter (third decimal blocked as typed).
        XCTAssertEqual(Utility.acceptNumberEdit("1.235", previous: "1.23", decimalPlaces: 2), "1.23")
    }

    func testAcceptNumberEdit_pasteRoundsOnce() {
        // Pasting the whole string parses and rounds once instead of truncating.
        XCTAssertEqual(Utility.acceptNumberEdit("1.235", previous: "", decimalPlaces: 2), "1.24")
    }

    func testAcceptNumberEdit_pasteZeroPlacesRoundsToInteger() {
        XCTAssertEqual(Utility.acceptNumberEdit("6.5", previous: "", decimalPlaces: 0), "7")
    }

    func testAcceptNumberEdit_pasteRejectsExponent() {
        // "1e3" is rejected (previous kept), not salvaged to "13".
        XCTAssertEqual(Utility.acceptNumberEdit("1e3", previous: "", decimalPlaces: 2), "")
    }

    func testAcceptNumberEdit_pasteGroupedStripsThousandsCommas() {
        // A properly grouped paste treats commas as thousands separators (cross-SDK rule).
        XCTAssertEqual(Utility.acceptNumberEdit("1,234.56", previous: "", decimalPlaces: 2), "1234.56")
        XCTAssertEqual(Utility.acceptNumberEdit("1,234", previous: "", decimalPlaces: 0), "1234")
    }

    func testAcceptNumberEdit_pasteLoneCommaIsDecimal() {
        // A comma that isn't valid grouping is a decimal point.
        XCTAssertEqual(Utility.acceptNumberEdit("6,5", previous: "", decimalPlaces: 1), "6.5")
        XCTAssertEqual(Utility.acceptNumberEdit("0,125", previous: "", decimalPlaces: 3), "0.125")
    }

    func testAcceptNumberEdit_pasteRejectsTwoDecimalPoints() {
        // Not grouping and has two decimal points -> rejected, not prefix-parsed.
        XCTAssertEqual(Utility.acceptNumberEdit("1.234.56", previous: "", decimalPlaces: 2), "")
    }

    func testAcceptNumberEdit_noLimitPassesThrough() {
        XCTAssertEqual(Utility.acceptNumberEdit("1.239", previous: "", decimalPlaces: nil), "1.239")
    }

    func testAcceptNumberEdit_pastePlainNumbers() {
        XCTAssertEqual(Utility.acceptNumberEdit("1234", previous: "", decimalPlaces: 0), "1234")
        XCTAssertEqual(Utility.acceptNumberEdit("3.14", previous: "", decimalPlaces: 2), "3.14")
        XCTAssertEqual(Utility.acceptNumberEdit("-3.14", previous: "", decimalPlaces: 2), "-3.14")
        XCTAssertEqual(Utility.acceptNumberEdit("12.5", previous: "", decimalPlaces: 0), "13")
    }

    func testAcceptNumberEdit_pasteGroupedMultipleGroups() {
        XCTAssertEqual(Utility.acceptNumberEdit("1,234,567", previous: "", decimalPlaces: 0), "1234567")
        XCTAssertEqual(Utility.acceptNumberEdit("1,234,567.89", previous: "", decimalPlaces: 2), "1234567.89")
        XCTAssertEqual(Utility.acceptNumberEdit("12,345", previous: "", decimalPlaces: 0), "12345")
        XCTAssertEqual(Utility.acceptNumberEdit("123,456", previous: "", decimalPlaces: 0), "123456")
    }

    func testAcceptNumberEdit_pasteGroupedNegative() {
        XCTAssertEqual(Utility.acceptNumberEdit("-1,234", previous: "", decimalPlaces: 0), "-1234")
        XCTAssertEqual(Utility.acceptNumberEdit("-1,234.56", previous: "", decimalPlaces: 2), "-1234.56")
    }

    func testAcceptNumberEdit_pasteGroupedRoundsFraction() {
        XCTAssertEqual(Utility.acceptNumberEdit("1,234.567", previous: "", decimalPlaces: 2), "1234.57")
        XCTAssertEqual(Utility.acceptNumberEdit("1,234.56", previous: "", decimalPlaces: 0), "1235")
    }

    func testAcceptNumberEdit_pasteLoneCommaNegativeAndLeading() {
        XCTAssertEqual(Utility.acceptNumberEdit("-6,5", previous: "", decimalPlaces: 1), "-6.5")
        XCTAssertEqual(Utility.acceptNumberEdit(",5", previous: "", decimalPlaces: 1), "0.5")
    }

    func testAcceptNumberEdit_pasteNotGroupedIsDecimal() {
        // First group over three digits, or a short group, isn't valid grouping -> single comma is a decimal point.
        XCTAssertEqual(Utility.acceptNumberEdit("1234,567", previous: "", decimalPlaces: 3), "1234.567")
        XCTAssertEqual(Utility.acceptNumberEdit("1,23", previous: "", decimalPlaces: 2), "1.23")
    }

    func testAcceptNumberEdit_pasteRejectsInvalid() {
        XCTAssertEqual(Utility.acceptNumberEdit("1,23,456", previous: "", decimalPlaces: 2), "")  // not valid grouping, two commas
        XCTAssertEqual(Utility.acceptNumberEdit("12a3", previous: "", decimalPlaces: 2), "")       // letters
        XCTAssertEqual(Utility.acceptNumberEdit("1E3", previous: "", decimalPlaces: 2), "")        // uppercase exponent
        XCTAssertEqual(Utility.acceptNumberEdit("1.2.3", previous: "", decimalPlaces: 2), "")      // two decimal points
    }

    func testAcceptNumberEdit_pasteRejectKeepsPreviousValue() {
        // A rejected paste leaves the prior text in place.
        XCTAssertEqual(Utility.acceptNumberEdit("1e3", previous: "4.2", decimalPlaces: 2), "4.2")
    }

    func testAcceptNumberEdit_keystrokeCommaIsDecimal() {
        // A typed comma stays a decimal separator (not grouping).
        XCTAssertEqual(Utility.acceptNumberEdit("6,", previous: "6", decimalPlaces: 1), "6,")
    }

    func testAcceptNumberEdit_keystrokeDeletionAndOverflowFilter() {
        XCTAssertEqual(Utility.acceptNumberEdit("6.5", previous: "6.55", decimalPlaces: 2), "6.5")
        XCTAssertEqual(Utility.acceptNumberEdit("6.555", previous: "6.55", decimalPlaces: 2), "6.55")
    }

    func testAcceptNumberEdit_overLimitKeystrokeKeepsPreviousValue() {
        XCTAssertEqual(Utility.acceptNumberEdit("1.234", previous: "1234", decimalPlaces: 0), "1234")
        XCTAssertEqual(Utility.acceptNumberEdit("12.734", previous: "12.34", decimalPlaces: 2), "12.34")
        XCTAssertEqual(Utility.acceptNumberEdit("1.2.34", previous: "12.34", decimalPlaces: 2), "12.34")
        XCTAssertEqual(Utility.acceptNumberEdit("1.234", previous: "1234", decimalPlaces: 2), "1234")
    }

    func testAcceptNumberEdit_emptyTextClears() {
        XCTAssertEqual(Utility.acceptNumberEdit("", previous: "123", decimalPlaces: 2), "")
        XCTAssertEqual(Utility.acceptNumberEdit("", previous: "123", decimalPlaces: 0), "")
    }

    func testAcceptNumberEdit_deletionOfOverLimitValueIsAllowed() {
        // A stored value already past the limit must stay deletable.
        XCTAssertEqual(Utility.acceptNumberEdit("1.239", previous: "1.2399", decimalPlaces: 2), "1.23")
    }

    func testAcceptNumberEdit_noLimitGroupingNotApplied() {
        // A limitless field passes input through unchanged; grouping only applies when a limit is set.
        XCTAssertEqual(Utility.acceptNumberEdit("1,234.56", previous: "", decimalPlaces: nil), "1,234.56")
    }

    func testEnforce_minusOnlyLeading() {
        XCTAssertEqual(Utility.enforceDecimalPlaces("--6", decimalPlaces: 2), "-6")
        XCTAssertEqual(Utility.enforceDecimalPlaces("6-", decimalPlaces: 2), "6")
    }

    // MARK: - Model round-trip: JoyDocField.decimalPlaces

    func testFieldDecimalPlaces_readsFromDictionary() {
        XCTAssertEqual(JoyDocField(field: ["decimalPlaces": 0]).decimalPlaces, 0)
        XCTAssertEqual(JoyDocField(field: ["decimalPlaces": 2]).decimalPlaces, 2)
    }

    func testFieldDecimalPlaces_absentIsNil() {
        XCTAssertNil(JoyDocField(field: [:]).decimalPlaces)
    }

    func testFieldDecimalPlaces_setterWritesDictionary() {
        var field = JoyDocField(field: [:])
        field.decimalPlaces = 3
        XCTAssertEqual(field.decimalPlaces, 3)
        XCTAssertEqual(field.dictionary["decimalPlaces"] as? Int, 3)
    }

    // MARK: - Model round-trip: FieldTableColumn.decimalPlaces

    func testColumnDecimalPlaces_readsFromDictionary() {
        XCTAssertEqual(FieldTableColumn(dictionary: ["decimalPlaces": 0]).decimalPlaces, 0)
        XCTAssertEqual(FieldTableColumn(dictionary: ["decimalPlaces": 4]).decimalPlaces, 4)
    }

    func testColumnDecimalPlaces_absentIsNil() {
        XCTAssertNil(FieldTableColumn(dictionary: [:]).decimalPlaces)
    }

    func testColumnDecimalPlaces_setterWritesDictionary() {
        var column = FieldTableColumn(dictionary: [:])
        column.decimalPlaces = 1
        XCTAssertEqual(column.decimalPlaces, 1)
        XCTAssertEqual(column.dictionary["decimalPlaces"] as? Int, 1)
    }

    // MARK: - Model: out-of-range decimalPlaces reads as absent (untrusted JSON)

    func testFieldDecimalPlaces_outOfRangeReadsAsNil() {
        // A negative value would make NSDecimalRound round to tens and silently rewrite data, so it is treated as absent.
        XCTAssertNil(JoyDocField(field: ["decimalPlaces": -1]).decimalPlaces)
        XCTAssertNil(JoyDocField(field: ["decimalPlaces": 11]).decimalPlaces)
    }

    func testFieldDecimalPlaces_rangeBoundsAreKept() {
        XCTAssertEqual(JoyDocField(field: ["decimalPlaces": 0]).decimalPlaces, 0)
        XCTAssertEqual(JoyDocField(field: ["decimalPlaces": 10]).decimalPlaces, 10)
    }

    func testColumnDecimalPlaces_outOfRangeReadsAsNil() {
        XCTAssertNil(FieldTableColumn(dictionary: ["decimalPlaces": -1]).decimalPlaces)
        XCTAssertNil(FieldTableColumn(dictionary: ["decimalPlaces": 11]).decimalPlaces)
    }

    func testColumnDecimalPlaces_rangeBoundsAreKept() {
        XCTAssertEqual(FieldTableColumn(dictionary: ["decimalPlaces": 0]).decimalPlaces, 0)
        XCTAssertEqual(FieldTableColumn(dictionary: ["decimalPlaces": 10]).decimalPlaces, 10)
    }

    // MARK: - Model: JSONSerialization round-trip

    func testDecimalPlaces_decodedFromJSONData() throws {
        let json = """
        {
          "_id": "doc-dp-json",
          "files": [{
            "_id": "dp_file",
            "pageOrder": ["dp_page"],
            "pages": [{
              "_id": "dp_page",
              "name": "Page",
              "fieldPositions": [
                { "_id": "fp-num", "field": "f-int", "type": "number", "displayType": "original", "x": 0, "y": 0, "width": 4, "height": 8 },
                { "_id": "fp-table", "field": "f-table", "type": "table", "displayType": "original", "x": 0, "y": 8, "width": 4, "height": 8 }
              ],
              "width": 816, "height": 1056, "cols": 8, "rowHeight": 8,
              "layout": "grid", "presentation": "normal"
            }]
          }],
          "fields": [
            { "_id": "f-int", "file": "dp_file", "type": "number", "decimalPlaces": 2 },
            { "_id": "f-whole-double", "file": "dp_file", "type": "number", "decimalPlaces": 2.0 },
            { "_id": "f-fractional", "file": "dp_file", "type": "number", "decimalPlaces": 2.5 },
            {
              "_id": "f-table",
              "file": "dp_file",
              "type": "table",
              "tableColumns": [
                { "_id": "c-int", "type": "number", "title": "Int", "decimalPlaces": 2 },
                { "_id": "c-whole-double", "type": "number", "title": "WholeDouble", "decimalPlaces": 2.0 },
                { "_id": "c-fractional", "type": "number", "title": "Fractional", "decimalPlaces": 2.5 }
              ],
              "tableColumnOrder": ["c-int", "c-whole-double", "c-fractional"],
              "rowOrder": [],
              "value": []
            }
          ]
        }
        """

        let data = try XCTUnwrap(json.data(using: .utf8))
        let dict = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let doc = JoyDoc(dictionary: dict)

        XCTAssertEqual(doc.fields.first(where: { $0.id == "f-int" })?.decimalPlaces, 2)
        // JSONSerialization bridges whole-number NSNumber values (2.0) to Int on Apple platforms.
        XCTAssertEqual(doc.fields.first(where: { $0.id == "f-whole-double" })?.decimalPlaces, 2)
        XCTAssertNil(doc.fields.first(where: { $0.id == "f-fractional" })?.decimalPlaces)

        let columns = doc.fields.first(where: { $0.id == "f-table" })?.tableColumns
        XCTAssertEqual(columns?.first(where: { $0.id == "c-int" })?.decimalPlaces, 2)
        XCTAssertEqual(columns?.first(where: { $0.id == "c-whole-double" })?.decimalPlaces, 2)
        XCTAssertNil(columns?.first(where: { $0.id == "c-fractional" })?.decimalPlaces)
    }

    // MARK: - exceedsDecimalPlaces (stored-value detection, used by validate())

    func testExceeds_integerLimit() {
        XCTAssertTrue(Utility.exceedsDecimalPlaces(6.5, decimalPlaces: 0))
        XCTAssertTrue(Utility.exceedsDecimalPlaces(-6.5, decimalPlaces: 0))
        XCTAssertFalse(Utility.exceedsDecimalPlaces(6.0, decimalPlaces: 0))
        XCTAssertFalse(Utility.exceedsDecimalPlaces(100, decimalPlaces: 0))
    }

    func testExceeds_positiveLimit() {
        XCTAssertFalse(Utility.exceedsDecimalPlaces(6.5, decimalPlaces: 1))
        XCTAssertTrue(Utility.exceedsDecimalPlaces(6.55, decimalPlaces: 1))
        XCTAssertFalse(Utility.exceedsDecimalPlaces(6.55, decimalPlaces: 2))
        XCTAssertFalse(Utility.exceedsDecimalPlaces(6.50, decimalPlaces: 2))
        XCTAssertTrue(Utility.exceedsDecimalPlaces(1.005, decimalPlaces: 2))
    }

    func testExceeds_noFalsePositiveOnCleanValues() {
        // Values exactly representable within the limit are never flagged.
        XCTAssertFalse(Utility.exceedsDecimalPlaces(0.3, decimalPlaces: 1))
        XCTAssertFalse(Utility.exceedsDecimalPlaces(1234.5, decimalPlaces: 1))
        XCTAssertFalse(Utility.exceedsDecimalPlaces(0, decimalPlaces: 3))
    }

    func testExceeds_floatDriftValueIsFlagged() {
        // 0.1 + 0.2 = 0.30000000000000004 cannot sit in 2 places, so it is correctly flagged.
        XCTAssertTrue(Utility.exceedsDecimalPlaces(0.1 + 0.2, decimalPlaces: 2))
    }

    // MARK: - validate() integration: flagging pre-existing stored values

    private let fileID = "dp_file"
    private let pageID = "dp_page"
    private let numberFieldID = "dp_number_field"
    private let tableFieldID = "dp_table_field"
    private let numberColumnID = "dp_number_column"
    private let rowID = "dp_row"
    private let collectionFieldID = "dp_collection_field"
    private let collectionColumnID = "dp_collection_column"
    private let collectionRowID = "dp_collection_row"
    private let collectionSchemaID = "dp_collection_schema"

    private func documentEditor(_ document: JoyDoc) -> DocumentEditor {
        DocumentEditor(
            document: document,
            config: DocumentEditorConfig(
                license: ProcessInfo.processInfo.environment["JOYFILL_TEST_LICENSE"] ?? licenseKey,
                validateSchema: false
            )
        )
    }

    private func page(fieldPositions: [[String: Any]]) -> [String: Any] {
        ["_id": pageID, "name": "Page", "fieldPositions": fieldPositions,
         "width": 816, "height": 1056, "cols": 8, "rowHeight": 8,
         "layout": "grid", "presentation": "normal"]
    }

    private func fieldPosition(_ id: String, field: String, type: String) -> [String: Any] {
        ["_id": id, "field": field, "type": type, "displayType": "original",
         "x": 0, "y": 0, "width": 4, "height": 8]
    }

    private func wrap(fields: [[String: Any]], fieldPositions: [[String: Any]]) -> JoyDoc {
        JoyDoc(dictionary: [
            "_id": "doc-dp",
            "files": [["_id": fileID, "pageOrder": [pageID],
                       "pages": [page(fieldPositions: fieldPositions)]]],
            "fields": fields,
        ])
    }

    private func fieldStatus(_ editor: DocumentEditor, _ fieldID: String) -> ValidationStatus? {
        editor.validate().fieldValidities.first(where: { $0.fieldId == fieldID })?.status
    }

    private func firstCellStatus(_ editor: DocumentEditor, field: String, column: String) -> ValidationStatus? {
        editor.validate().fieldValidities.first(where: { $0.fieldId == field })?
            .rowValidities?.first?.cellValidities.first(where: { $0.columnId == column })?.status
    }

    // --- Number field ---

    private func numberFieldDoc(value: Any?, decimalPlaces: Int?) -> JoyDoc {
        var field: [String: Any] = ["_id": numberFieldID, "file": fileID, "type": "number"]
        if let value = value { field["value"] = value }
        if let decimalPlaces = decimalPlaces { field["decimalPlaces"] = decimalPlaces }
        return wrap(fields: [field],
                    fieldPositions: [fieldPosition("fp-num", field: numberFieldID, type: "number")])
    }

    func testField_integerLimit_decimalStored_isInvalid() {
        let editor = documentEditor(numberFieldDoc(value: 6.5, decimalPlaces: 0))
        XCTAssertEqual(fieldStatus(editor, numberFieldID), .invalid)
    }

    func testField_integerLimit_wholeStored_isValid() {
        let editor = documentEditor(numberFieldDoc(value: 6.0, decimalPlaces: 0))
        XCTAssertEqual(fieldStatus(editor, numberFieldID), .valid)
    }

    func testField_noLimit_decimalStored_isValid() {
        // Unset decimalPlaces: unchanged behavior, never flagged.
        let editor = documentEditor(numberFieldDoc(value: 6.5, decimalPlaces: nil))
        XCTAssertEqual(fieldStatus(editor, numberFieldID), .valid)
    }

    func testField_twoPlaces_tooManyDecimals_isInvalid() {
        let editor = documentEditor(numberFieldDoc(value: 6.555, decimalPlaces: 2))
        XCTAssertEqual(fieldStatus(editor, numberFieldID), .invalid)
    }

    func testField_onePlace_withinLimit_isValid() {
        let editor = documentEditor(numberFieldDoc(value: 6.5, decimalPlaces: 1))
        XCTAssertEqual(fieldStatus(editor, numberFieldID), .valid)
    }

    func testField_emptyValue_withLimit_isValid() {
        // Empty (not typed, not present) is not a decimalPlaces violation.
        let editor = documentEditor(numberFieldDoc(value: nil, decimalPlaces: 0))
        XCTAssertEqual(fieldStatus(editor, numberFieldID), .valid)
    }

    // --- Table number column ---

    private func tableDoc(columnDecimalPlaces: Int?, cellValue: Any?) -> JoyDoc {
        var column: [String: Any] = ["_id": numberColumnID, "type": "number", "title": "Number Column"]
        if let dp = columnDecimalPlaces { column["decimalPlaces"] = dp }
        var cells: [String: Any] = [:]
        if let cellValue = cellValue { cells[numberColumnID] = cellValue }
        let tableField: [String: Any] = [
            "_id": tableFieldID, "file": fileID, "type": "table",
            "tableColumns": [column],
            "tableColumnOrder": [numberColumnID],
            "rowOrder": [rowID],
            "value": [["_id": rowID, "cells": cells]],
        ]
        return wrap(fields: [tableField],
                    fieldPositions: [fieldPosition("fp-table", field: tableFieldID, type: "table")])
    }

    func testTableCell_integerLimit_decimalStored_isInvalid() {
        let editor = documentEditor(tableDoc(columnDecimalPlaces: 0, cellValue: 6.5))
        XCTAssertEqual(firstCellStatus(editor, field: tableFieldID, column: numberColumnID), .invalid)
        XCTAssertEqual(fieldStatus(editor, tableFieldID), .invalid)
    }

    func testTableCell_integerLimit_wholeStored_isValid() {
        let editor = documentEditor(tableDoc(columnDecimalPlaces: 0, cellValue: 6.0))
        XCTAssertEqual(firstCellStatus(editor, field: tableFieldID, column: numberColumnID), .valid)
    }

    func testTableCell_noLimit_decimalStored_isValid() {
        let editor = documentEditor(tableDoc(columnDecimalPlaces: nil, cellValue: 6.5))
        XCTAssertEqual(firstCellStatus(editor, field: tableFieldID, column: numberColumnID), .valid)
    }

    func testTableCell_twoPlaces_tooManyDecimals_isInvalid() {
        let editor = documentEditor(tableDoc(columnDecimalPlaces: 2, cellValue: 6.555))
        XCTAssertEqual(firstCellStatus(editor, field: tableFieldID, column: numberColumnID), .invalid)
    }

    // --- Collection number column ---

    private func collectionDoc(columnDecimalPlaces: Int?, cellValue: Any?) -> JoyDoc {
        var column: [String: Any] = ["_id": collectionColumnID, "type": "number", "title": "Number Column"]
        if let dp = columnDecimalPlaces { column["decimalPlaces"] = dp }
        var cells: [String: Any] = [:]
        if let cellValue = cellValue { cells[collectionColumnID] = cellValue }
        let collectionField: [String: Any] = [
            "_id": collectionFieldID, "file": fileID, "type": "collection",
            "value": [["_id": collectionRowID, "cells": cells]],
            "schema": [
                collectionSchemaID: [
                    "title": "Main Collection", "root": true, "children": [],
                    "tableColumns": [column],
                ],
            ],
        ]
        return wrap(fields: [collectionField],
                    fieldPositions: [fieldPosition("fp-col", field: collectionFieldID, type: "collection")])
    }

    func testCollectionCell_integerLimit_decimalStored_isInvalid() {
        let editor = documentEditor(collectionDoc(columnDecimalPlaces: 0, cellValue: 6.5))
        XCTAssertEqual(firstCellStatus(editor, field: collectionFieldID, column: collectionColumnID), .invalid)
        XCTAssertEqual(fieldStatus(editor, collectionFieldID), .invalid)
    }

    func testCollectionCell_integerLimit_wholeStored_isValid() {
        let editor = documentEditor(collectionDoc(columnDecimalPlaces: 0, cellValue: 6.0))
        XCTAssertEqual(firstCellStatus(editor, field: collectionFieldID, column: collectionColumnID), .valid)
    }

    func testCollectionCell_noLimit_decimalStored_isValid() {
        let editor = documentEditor(collectionDoc(columnDecimalPlaces: nil, cellValue: 6.5))
        XCTAssertEqual(firstCellStatus(editor, field: collectionFieldID, column: collectionColumnID), .valid)
    }

    // MARK: - Formula result rounding (end-to-end through updateFieldWithFormulaResult)

    private func numberFieldFormulaDoc(expression: String, decimalPlaces: Int?) -> JoyDoc {
        var field: [String: Any] = [
            "_id": numberFieldID, "file": fileID, "type": "number",
            "formulas": [["_id": "dp_applied", "formula": "dp_formula", "key": "value"]],
        ]
        if let decimalPlaces = decimalPlaces { field["decimalPlaces"] = decimalPlaces }
        return JoyDoc(dictionary: [
            "_id": "doc-dp",
            "files": [["_id": fileID, "pageOrder": [pageID],
                       "pages": [page(fieldPositions: [fieldPosition("fp-num", field: numberFieldID, type: "number")])]]],
            "fields": [field],
            "formulas": [["_id": "dp_formula", "desc": "constant", "type": "calc",
                          "scope": "private", "expression": expression]],
        ])
    }

    func testFieldFormula_resultRoundedToLimit() {
        // 6.28318 / 2 = 3.14159; decimalPlaces 2 must store 3.14, not the raw result.
        let editor = documentEditor(numberFieldFormulaDoc(expression: "6.28318 / 2", decimalPlaces: 2))
        XCTAssertEqual(editor.field(fieldID: numberFieldID)?.value?.number ?? .nan, 3.14, accuracy: 1e-9)
    }

    func testFieldFormula_noLimitKeepsFullPrecision() {
        let editor = documentEditor(numberFieldFormulaDoc(expression: "6.28318 / 2", decimalPlaces: nil))
        XCTAssertEqual(editor.field(fieldID: numberFieldID)?.value?.number ?? .nan, 3.14159, accuracy: 1e-9)
    }

    func testFieldFormula_outOfRangeLimitDoesNotRewrite() {
        // decimalPlaces -1 reads as absent, so 13 / 2 stays 6.5 instead of rounding to 10.
        let editor = documentEditor(numberFieldFormulaDoc(expression: "13 / 2", decimalPlaces: -1))
        XCTAssertEqual(editor.field(fieldID: numberFieldID)?.value?.number ?? .nan, 6.5, accuracy: 1e-9)
    }

    // MARK: - roundedCellValue (new-row default rounding helper)

    private func numberColumn(decimalPlaces: Int?) -> FieldTableColumn {
        var dict: [String: Any] = ["_id": numberColumnID, "type": "number"]
        if let decimalPlaces = decimalPlaces { dict["decimalPlaces"] = decimalPlaces }
        return FieldTableColumn(dictionary: dict)
    }

    func testRoundedCellValue_roundsNumberToColumnLimit() {
        XCTAssertEqual(Utility.roundedCellValue(.double(1.239), for: numberColumn(decimalPlaces: 2)).number ?? .nan, 1.24, accuracy: 1e-9)
        XCTAssertEqual(Utility.roundedCellValue(.double(6.5), for: numberColumn(decimalPlaces: 0)).number ?? .nan, 7, accuracy: 1e-9)
    }

    func testRoundedCellValue_noLimitPassesThrough() {
        XCTAssertEqual(Utility.roundedCellValue(.double(1.239), for: numberColumn(decimalPlaces: nil)).number ?? .nan, 1.239, accuracy: 1e-9)
    }

    func testRoundedCellValue_nonNumberColumnPassesThrough() {
        let textColumn = FieldTableColumn(dictionary: ["_id": "c", "type": "text", "decimalPlaces": 2])
        XCTAssertEqual(Utility.roundedCellValue(.string("1.239"), for: textColumn).text, "1.239")
    }

    // MARK: - addRow default rounding (end-to-end: stored cell + emitted event + validation)

    /// A table with one number column carrying a column-level default `value` and no existing rows,
    /// so `addRow()` must materialize the default through `getCellValues()`.
    private func tableDefaultDoc(columnDecimalPlaces: Int?, columnDefault: Any) -> JoyDoc {
        var column: [String: Any] = ["_id": numberColumnID, "type": "number", "title": "Number Column", "value": columnDefault]
        if let dp = columnDecimalPlaces { column["decimalPlaces"] = dp }
        let tableField: [String: Any] = [
            "_id": tableFieldID, "file": fileID, "type": "table",
            "tableColumns": [column],
            "tableColumnOrder": [numberColumnID],
            "rowOrder": [],
            "value": [],
        ]
        return wrap(fields: [tableField],
                    fieldPositions: [fieldPosition("fp-table", field: tableFieldID, type: "table")])
    }

    private func tableViewModel(_ editor: DocumentEditor) -> TableViewModel {
        let field = editor.field(fieldID: tableFieldID)
        let header = FieldHeaderModel(title: field?.title, required: field?.required,
                                      tipDescription: field?.tipDescription, tipTitle: field?.tipTitle,
                                      tipVisible: field?.tipVisible,
                                      visibleLimitInFields: editor.decoratorConfig.visibleLimitInFields)
        guard let model = TableDataModel(fieldHeaderModel: header, mode: .fill, documentEditor: editor,
                                         fieldIdentifier: FieldIdentifier(fieldID: tableFieldID, pageID: pageID, fileID: fileID)) else {
            fatalError("TableDataModel not built")
        }
        return TableViewModel(tableDataModel: model)
    }

    private func newRowNumber(_ editor: DocumentEditor) -> Double? {
        editor.field(fieldID: tableFieldID)?.value?.valueElements?.last?.cells?[numberColumnID]?.number
    }

    func testAddRow_roundsNumberDefault_cellEmittedAndValidationAgree() {
        var captured: [Change] = []
        let events = DPChangeCapture { captured.append(contentsOf: $0) }
        let editor = DocumentEditor(
            document: tableDefaultDoc(columnDecimalPlaces: 2, columnDefault: 1.239),
            config: DocumentEditorConfig(events: events,
                                         license: ProcessInfo.processInfo.environment["JOYFILL_TEST_LICENSE"] ?? licenseKey,
                                         validateSchema: false))
        tableViewModel(editor).addRow()

        // 1. Stored cell is rounded to the column limit (1.239 -> 1.24), not flagged as-is.
        XCTAssertEqual(newRowNumber(editor) ?? .nan, 1.24, accuracy: 1e-9)

        // 2. The emitted rowCreate event carries the same rounded value.
        let rowCreate = captured.first(where: { $0.target == "field.value.rowCreate" })
        let emittedCells = (rowCreate?.change?["row"] as? [String: Any])?["cells"] as? [String: Any]
        XCTAssertEqual((emittedCells?[numberColumnID] as? NSNumber)?.doubleValue ?? .nan, 1.24, accuracy: 1e-9)

        // 3. The new row validates clean because the default was rounded on create.
        XCTAssertEqual(firstCellStatus(editor, field: tableFieldID, column: numberColumnID), .valid)
        XCTAssertEqual(fieldStatus(editor, tableFieldID), .valid)
    }

    func testAddRow_zeroPlacesDefault_roundsToInteger() {
        let editor = documentEditor(tableDefaultDoc(columnDecimalPlaces: 0, columnDefault: 6.5))
        tableViewModel(editor).addRow()
        XCTAssertEqual(newRowNumber(editor) ?? .nan, 7, accuracy: 1e-9)
        XCTAssertEqual(firstCellStatus(editor, field: tableFieldID, column: numberColumnID), .valid)
    }

    func testAddRow_noLimitDefault_isUnchanged() {
        // No limit: the default is copied as-is, exactly as before this change.
        let editor = documentEditor(tableDefaultDoc(columnDecimalPlaces: nil, columnDefault: 1.239))
        tableViewModel(editor).addRow()
        XCTAssertEqual(newRowNumber(editor) ?? .nan, 1.239, accuracy: 1e-9)
    }

    // MARK: - Dependent formula rounding (a formula reading another formula's result)

    /// amount = 6.28318 / 2 (= 3.14159) with an optional limit; total = amount * 100 reads amount.
    private func dependentFormulaDoc(amountDecimalPlaces: Int?) -> JoyDoc {
        var amount: [String: Any] = [
            "_id": "amount", "identifier": "amount", "file": fileID, "type": "number",
            "formulas": [["_id": "amount_applied", "formula": "amount_formula", "key": "value"]],
        ]
        if let dp = amountDecimalPlaces { amount["decimalPlaces"] = dp }
        let total: [String: Any] = [
            "_id": "total", "identifier": "total", "file": fileID, "type": "number",
            "formulas": [["_id": "total_applied", "formula": "total_formula", "key": "value"]],
        ]
        return JoyDoc(dictionary: [
            "_id": "doc-dp",
            "files": [["_id": fileID, "pageOrder": [pageID],
                       "pages": [page(fieldPositions: [
                           fieldPosition("fp-amount", field: "amount", type: "number"),
                           fieldPosition("fp-total", field: "total", type: "number"),
                       ])]]],
            "fields": [amount, total],
            "formulas": [
                ["_id": "amount_formula", "type": "calc", "scope": "private", "expression": "6.28318 / 2"],
                ["_id": "total_formula", "type": "calc", "scope": "private", "expression": "amount * 100"],
            ],
        ])
    }

    func testDependentFormula_onLoad_usesRoundedResult() {
        // amount rounds to 3.14, so total must be 3.14 * 100 = 314, not the raw 3.14159 * 100 = 314.159.
        let editor = documentEditor(dependentFormulaDoc(amountDecimalPlaces: 2))
        XCTAssertEqual(editor.value(ofFieldWithIdentifier: "amount")?.number ?? .nan, 3.14, accuracy: 1e-9)
        XCTAssertEqual(editor.value(ofFieldWithIdentifier: "total")?.number ?? .nan, 314, accuracy: 1e-9)
    }

    func testDependentFormula_onLoad_noLimitKeepsFullPrecision() {
        let editor = documentEditor(dependentFormulaDoc(amountDecimalPlaces: nil))
        XCTAssertEqual(editor.value(ofFieldWithIdentifier: "amount")?.number ?? .nan, 3.14159, accuracy: 1e-9)
        XCTAssertEqual(editor.value(ofFieldWithIdentifier: "total")?.number ?? .nan, 314.159, accuracy: 1e-9)
    }

    /// source is a plain number the user edits; amount = source / 2 with a 2-place limit.
    private func sourceDependentDoc() -> JoyDoc {
        let source: [String: Any] = ["_id": "source", "identifier": "source", "file": fileID, "type": "number", "value": 6.28318]
        let amount: [String: Any] = [
            "_id": "amount", "identifier": "amount", "file": fileID, "type": "number", "decimalPlaces": 2,
            "formulas": [["_id": "amount_applied", "formula": "amount_formula", "key": "value"]],
        ]
        return JoyDoc(dictionary: [
            "_id": "doc-dp",
            "files": [["_id": fileID, "pageOrder": [pageID],
                       "pages": [page(fieldPositions: [
                           fieldPosition("fp-source", field: "source", type: "number"),
                           fieldPosition("fp-amount", field: "amount", type: "number"),
                       ])]]],
            "fields": [source, amount],
            "formulas": [
                ["_id": "amount_formula", "type": "calc", "scope": "private", "expression": "source / 2"],
            ],
        ])
    }

    func testDependentFormula_afterSourceEdit_resultIsRounded() {
        let editor = documentEditor(sourceDependentDoc())
        XCTAssertEqual(editor.value(ofFieldWithIdentifier: "amount")?.number ?? .nan, 3.14, accuracy: 1e-9)

        // Edit source: 12.56636 / 2 = 6.28318 -> amount must recompute to the rounded 6.28.
        editor.onChange(event: FieldChangeData(
            fieldIdentifier: FieldIdentifier(fieldID: "source", pageID: pageID, fileID: fileID),
            updateValue: .double(12.56636)))

        XCTAssertEqual(editor.value(ofFieldWithIdentifier: "amount")?.number ?? .nan, 6.28, accuracy: 1e-9)
    }

    // MARK: - Hosted editors: edits through the real text field

    /// Text shown by the hosted field after the last edit, before leaving it.
    private var hostedText: String?

    /// Hosts `view`, types `text` one character at a time from cursor `offset` (or pastes it over the whole text when nil; empty deletes it), then leaves the field.
    @MainActor
    private func insertAndBlur<Content: View>(in view: Content, _ text: String, at offset: Int?) async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: view)
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        try await settle()

        let textField = try XCTUnwrap(firstTextField(in: window))
        XCTAssertTrue(textField.becomeFirstResponder())
        try await settle()
        if let offset = offset {
            let cursor = try XCTUnwrap(textField.position(from: textField.beginningOfDocument, offset: offset))
            textField.selectedTextRange = textField.textRange(from: cursor, to: cursor)
            for character in text {
                textField.insertText(String(character))
                try await settle()
            }
        } else {
            textField.selectAll(nil)
            if text.isEmpty { textField.deleteBackward() } else { textField.insertText(text) }
            try await settle()
        }
        hostedText = textField.text
        XCTAssertTrue(textField.resignFirstResponder())
        try await settle()
    }

    /// Edits a hosted NumberView and returns the changes it emitted.
    @MainActor
    private func editHostedField(_ editor: DocumentEditor, with text: String, at offset: Int? = nil, decimalPlaces: Int?) async throws -> [FieldChangeData] {
        let events = DPFieldEvents(editor)
        let model = NumberDataModel(fieldIdentifier: FieldIdentifier(fieldID: numberFieldID, pageID: pageID, fileID: fileID),
                                    number: editor.field(fieldID: numberFieldID)?.value?.number,
                                    decimalPlaces: decimalPlaces,
                                    mode: .fill)
        try await insertAndBlur(in: NumberView(numberDataModel: model, eventHandler: events), text, at: offset)
        XCTAssertEqual(events.focusCount, 1)
        return events.changes
    }

    /// Edits the first cell of a hosted TableNumberView, built by the real view model, and returns the editor and emitted changes.
    @MainActor
    private func editHostedCell(value: Double?, with text: String, at offset: Int? = nil, decimalPlaces: Int?) async throws -> (DocumentEditor, [Change]) {
        var captured: [Change] = []
        let events = DPChangeCapture { captured.append(contentsOf: $0) }
        let editor = DocumentEditor(
            document: tableDoc(columnDecimalPlaces: decimalPlaces, cellValue: value),
            config: DocumentEditorConfig(events: events,
                                         license: ProcessInfo.processInfo.environment["JOYFILL_TEST_LICENSE"] ?? licenseKey,
                                         validateSchema: false))
        let viewModel = tableViewModel(editor)
        var cell = try XCTUnwrap(viewModel.tableDataModel.cellModels.first?.cells.first)
        try await insertAndBlur(in: TableNumberView(cellModel: Binding(get: { cell }, set: { cell = $0 })), text, at: offset)
        return (editor, captured)
    }

    private func settle() async throws {
        try await Task.sleep(nanoseconds: 300_000_000)
    }

    @MainActor
    private func firstTextField(in view: UIView) -> UITextField? {
        if let textField = view as? UITextField { return textField }
        return view.subviews.lazy.compactMap { self.firstTextField(in: $0) }.first
    }

    @MainActor
    func testHostedNumberView_rejectedPasteThenBlur_leavesValueUntouched() async throws {
        let editor = documentEditor(numberFieldDoc(value: 1.239, decimalPlaces: 2))
        let changes = try await editHostedField(editor, with: "1e3", decimalPlaces: 2)

        XCTAssertTrue(changes.isEmpty, "a rejected edit must not emit a change")
        XCTAssertEqual(editor.field(fieldID: numberFieldID)?.value?.number, 1.239)
        XCTAssertEqual(fieldStatus(editor, numberFieldID), .invalid)
    }

    @MainActor
    func testHostedNumberView_acceptedPasteThenBlur_savesNewValue() async throws {
        let editor = documentEditor(numberFieldDoc(value: 1.239, decimalPlaces: 2))
        let changes = try await editHostedField(editor, with: "4.5", decimalPlaces: 2)

        XCTAssertEqual(changes.last?.updateValue?.number, 4.5)
        XCTAssertEqual(editor.field(fieldID: numberFieldID)?.value?.number, 4.5)
        XCTAssertEqual(fieldStatus(editor, numberFieldID), .valid)
    }

    @MainActor
    func testHostedTableNumberView_rejectedPasteThenBlur_leavesValueUntouched() async throws {
        let (editor, changes) = try await editHostedCell(value: 1.239, with: "1e3", decimalPlaces: 2)

        XCTAssertTrue(changes.isEmpty, "a rejected edit must not emit a change")
        XCTAssertEqual(newRowNumber(editor), 1.239)
        XCTAssertEqual(firstCellStatus(editor, field: tableFieldID, column: numberColumnID), .invalid)
    }

    @MainActor
    func testHostedTableNumberView_acceptedPasteThenBlur_savesNewValue() async throws {
        let (editor, changes) = try await editHostedCell(value: 1.239, with: "4.5", decimalPlaces: 2)

        let emittedCells = (changes.last?.change?["row"] as? [String: Any])?["cells"] as? [String: Any]
        XCTAssertEqual((emittedCells?[numberColumnID] as? NSNumber)?.doubleValue, 4.5)
        XCTAssertEqual(newRowNumber(editor), 4.5)
        XCTAssertEqual(firstCellStatus(editor, field: tableFieldID, column: numberColumnID), .valid)
    }

    // Whole numbers pasted into an empty editor: SwiftUI can send the original text again after it is normalized.
    private let wholeNumberPastes: [(pasted: String, places: Int, text: String, saved: Double)] = [
        ("1,234.56", 2, "1234.56", 1234.56),
        ("9,876.54", 2, "9876.54", 9876.54),
        ("1,234", 3, "1234", 1234),    // read again, this would be a valid 1.234
        ("4.567", 2, "4.57", 4.57),    // rounded once
    ]

    @MainActor
    func testHostedNumberView_wholeNumberPaste_savesFullValue() async throws {
        for paste in wholeNumberPastes {
            let editor = documentEditor(numberFieldDoc(value: nil, decimalPlaces: paste.places))
            let changes = try await editHostedField(editor, with: paste.pasted, decimalPlaces: paste.places)

            XCTAssertEqual(hostedText, paste.text, "\(paste)")
            XCTAssertFalse(changes.isEmpty, "\(paste)")
            XCTAssertTrue(changes.allSatisfy { $0.updateValue?.number == paste.saved }, "\(paste)")
            XCTAssertEqual(editor.field(fieldID: numberFieldID)?.value?.number, paste.saved, "\(paste)")
        }
    }

    @MainActor
    func testHostedTableNumberView_wholeNumberPaste_savesFullValue() async throws {
        for paste in wholeNumberPastes {
            let (editor, changes) = try await editHostedCell(value: nil, with: paste.pasted, decimalPlaces: paste.places)

            let emitted = changes.map { (($0.change?["row"] as? [String: Any])?["cells"] as? [String: Any])?[numberColumnID] as? NSNumber }
            XCTAssertEqual(hostedText, paste.text, "\(paste)")
            XCTAssertFalse(emitted.isEmpty, "\(paste)")
            XCTAssertTrue(emitted.allSatisfy { $0?.doubleValue == paste.saved }, "\(paste)")
            XCTAssertEqual(newRowNumber(editor), paste.saved, "\(paste)")
        }
    }

    @MainActor
    func testHostedNumberView_selectAllDelete_clearsValue() async throws {
        let editor = documentEditor(numberFieldDoc(value: 123, decimalPlaces: 2))
        let changes = try await editHostedField(editor, with: "", decimalPlaces: 2)

        XCTAssertEqual(hostedText, "")
        XCTAssertFalse(changes.isEmpty)
        XCTAssertTrue(changes.allSatisfy { $0.updateValue == .null })
        XCTAssertNil(editor.field(fieldID: numberFieldID)?.value?.number)
    }

    @MainActor
    func testHostedTableNumberView_selectAllDelete_clearsValue() async throws {
        let (editor, changes) = try await editHostedCell(value: 123, with: "", decimalPlaces: 2)

        XCTAssertEqual(hostedText, "")
        XCTAssertFalse(changes.isEmpty)
        XCTAssertNil(newRowNumber(editor))
    }

    // Two over-limit keystrokes in a row: a rejected one left on screen would make the next look like a paste.
    private let overLimitKeystrokes: [(value: Double, text: String, typed: String, offset: Int, places: Int)] = [
        (1234, "1234", "..", 1, 0),    // separator in the middle of an integer
        (12.34, "12.34", "78", 3, 2),  // digit at the start of a full fraction
        (12.34, "12.34", "78", 5, 2),  // digit at the end of a full fraction
    ]

    @MainActor
    func testHostedNumberView_overLimitKeystroke_keepsExistingDigits() async throws {
        for edit in overLimitKeystrokes {
            let editor = documentEditor(numberFieldDoc(value: edit.value, decimalPlaces: edit.places))
            let changes = try await editHostedField(editor, with: edit.typed, at: edit.offset, decimalPlaces: edit.places)

            XCTAssertEqual(hostedText, edit.text, "\(edit)")
            XCTAssertTrue(changes.isEmpty, "\(edit)")
            XCTAssertEqual(editor.field(fieldID: numberFieldID)?.value?.number, edit.value, "\(edit)")
        }
    }

    @MainActor
    func testHostedTableNumberView_overLimitKeystroke_keepsExistingDigits() async throws {
        for edit in overLimitKeystrokes {
            let (editor, changes) = try await editHostedCell(value: edit.value, with: edit.typed, at: edit.offset, decimalPlaces: edit.places)

            XCTAssertEqual(hostedText, edit.text, "\(edit)")
            XCTAssertTrue(changes.isEmpty, "\(edit)")
            XCTAssertEqual(newRowNumber(editor), edit.value, "\(edit)")
        }
    }

    @MainActor
    func testHostedEditors_middleKeystrokeWithinLimit_isSaved() async throws {
        let fieldEditor = documentEditor(numberFieldDoc(value: 12.3, decimalPlaces: 2))
        let fieldChanges = try await editHostedField(fieldEditor, with: "7", at: 3, decimalPlaces: 2)
        XCTAssertEqual(fieldChanges.last?.updateValue?.number, 12.73)
        XCTAssertEqual(fieldEditor.field(fieldID: numberFieldID)?.value?.number, 12.73)

        let (cellEditor, cellChanges) = try await editHostedCell(value: 12.3, with: "7", at: 3, decimalPlaces: 2)
        XCTAssertFalse(cellChanges.isEmpty)
        XCTAssertEqual(newRowNumber(cellEditor), 12.73)
    }
}

/// Records a hosted field's events and forwards its changes to the editor, as `FormView` does.
private final class DPFieldEvents: FieldChangeEvents {
    private let editor: DocumentEditor
    private(set) var changes: [FieldChangeData] = []
    private(set) var focusCount = 0
    init(_ editor: DocumentEditor) { self.editor = editor }
    func onChange(event: FieldChangeData) { changes.append(event); editor.onChange(event: event) }
    func onFocus(event: FieldIdentifier) { focusCount += 1 }
    func onDecoratorAction(event: FieldIdentifier, action: String) {}
    func onUpload(event: UploadEvent) {}
}

/// Captures emitted `Change`s so a test can assert the value the SDK persisted and emitted.
private final class DPChangeCapture: FormChangeEvent {
    private let onChanges: ([Change]) -> Void
    init(_ onChanges: @escaping ([Change]) -> Void) { self.onChanges = onChanges }
    func onChange(changes: [Change], document: JoyDoc) { onChanges(changes) }
    func onFocus(event: Joyfill.Event) {}
    func onBlur(event: Joyfill.Event) {}
    func onUpload(event: UploadEvent) {}
    func onCapture(event: CaptureEvent) {}
    func onError(error: JoyfillError) {}
}
