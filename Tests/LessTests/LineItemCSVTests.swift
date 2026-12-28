import Foundation
import Testing
@testable import Less

@Suite struct LineItemCSVTests {

    // MARK: - Fixtures

    private static let losAngeles = TimeZone(identifier: "America/Los_Angeles")!
    private static let berlin = TimeZone(identifier: "Europe/Berlin")!
    private static let utc = TimeZone(identifier: "UTC")!

    /// Midnight on the given calendar day in the given zone, the way the
    /// import parser stores line item dates.
    private static func midnight(_ year: Int, _ month: Int, _ day: Int, in zone: TimeZone) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }

    private static func row(
        vendor: String = "Corner Market",
        amount: Double = 12.5,
        category: String = "Groceries",
        description: String = "Weekly shop"
    ) -> LineItemCSV.Row {
        LineItemCSV.Row(
            date: midnight(2026, 3, 5, in: losAngeles),
            vendor: vendor,
            amount: amount,
            category: category,
            description: description
        )
    }

    // MARK: - Whole file

    @Test func emptyExportIsHeaderOnly() {
        let text = LineItemCSV.text(for: [], timeZone: Self.losAngeles)
        #expect(text == "date,vendor,amount,category,description\r\n")
    }

    @Test func recordsUseCRLFAndFixedColumnOrder() {
        let rows = [
            Self.row(),
            Self.row(vendor: "Acme Power, Inc.", amount: -20, category: "Utilities", description: "Refund"),
        ]
        let text = LineItemCSV.text(for: rows, timeZone: Self.losAngeles)
        #expect(text == """
            date,vendor,amount,category,description\r
            2026-03-05,Corner Market,12.50,Groceries,Weekly shop\r
            2026-03-05,"Acme Power, Inc.",-20.00,Utilities,Refund\r

            """)
    }

    @Test func dataStartsWithByteOrderMarkThenUTF8() {
        let rows = [Self.row(vendor: "Café Zürich 東京")]
        let data = LineItemCSV.data(for: rows, timeZone: Self.losAngeles)

        #expect(Array(data.prefix(3)) == [0xEF, 0xBB, 0xBF])
        let body = String(decoding: data.dropFirst(3), as: UTF8.self)
        #expect(body == LineItemCSV.text(for: rows, timeZone: Self.losAngeles))
        #expect(Array(data.dropFirst(3)) == Array(body.utf8))
        #expect(body.contains("Café Zürich 東京"))
    }

    // MARK: - RFC 4180 quoting

    @Test(arguments: [
        ("Corner Market", "Corner Market"),
        ("", ""),
        ("Acme, Inc.", "\"Acme, Inc.\""),
        ("The \"Best\" Deli", "\"The \"\"Best\"\" Deli\""),
        ("Line one\nLine two", "\"Line one\nLine two\""),
        ("Line one\r\nLine two", "\"Line one\r\nLine two\""),
        ("Ends with CR\r", "\"Ends with CR\r\""),
        ("\"", "\"\"\"\""),
    ])
    func quotesOnlyWhenNeeded(input: String, expected: String) {
        #expect(LineItemCSV.quotedIfNeeded(input) == expected)
    }

    @Test func quoteFollowedByCombiningMarkIsStillEscaped() {
        // U+0022 followed by U+0301 is a single Character in Swift.
        let input = "A\"\u{301}B"
        #expect(input.count == 3)
        #expect(LineItemCSV.quotedIfNeeded(input) == "\"A\"\"\u{301}B\"")
    }

    // MARK: - Formula injection

    @Test(arguments: [
        "=SUM(A1:A9)",
        "+1-555-0100",
        "-2+3",
        "@HYPERLINK(\"http://example.invalid\")",
        "\tTabbed",
        "\rCarriage return",
        "\r\nCRLF first",
    ])
    func neutralisesFormulaTriggers(input: String) {
        let output = LineItemCSV.neutralizingFormula(input)
        #expect(output == "'" + input)
    }

    @Test(arguments: [
        "Corner Market",
        "",
        "A=B",
        "Net-Flix",
        "'Already quoted",
        " =leading space is not a trigger",
        "\nLeading line feed",
    ])
    func leavesOtherTextAlone(input: String) {
        #expect(LineItemCSV.neutralizingFormula(input) == input)
    }

    @Test func neutralisesBeforeQuoting() {
        let field = LineItemCSV.textField("=HYPERLINK(\"http://example.invalid\",\"Click\")")
        #expect(field == "\"'=HYPERLINK(\"\"http://example.invalid\"\",\"\"Click\"\")\"")
    }

    @Test func appliesToVendorCategoryAndDescriptionButNotAmount() {
        let row = Self.row(vendor: "=cmd", amount: -5, category: "+cat", description: "@desc")
        let record = LineItemCSV.record(for: row, timeZone: Self.losAngeles)
        #expect(record == "2026-03-05,'=cmd,-5.00,'+cat,'@desc")
    }

    // MARK: - Amounts

    @Test(arguments: [
        (12.5, "12.50"),
        (0, "0.00"),
        (-12.5, "-12.50"),
        (1_234_567.891, "1234567.89"),
        (0.1 + 0.2, "0.30"),
        (-0.001, "0.00"),
        (-0.0, "0.00"),
        (99.999, "100.00"),
    ])
    func formatsAmountsWithoutLocale(amount: Double, expected: String) {
        #expect(LineItemCSV.amountString(amount) == expected)
    }

    @Test(arguments: [Double.nan, .infinity, -.infinity])
    func nonFiniteAmountsExportEmpty(amount: Double) {
        #expect(LineItemCSV.amountString(amount) == "")
    }

    // MARK: - Dates

    @Test func formatsLocalMidnightAsThatCalendarDay() {
        let date = Self.midnight(2026, 3, 5, in: Self.berlin)
        #expect(LineItemCSV.dateString(date, timeZone: Self.berlin) == "2026-03-05")
        // The reason the caller must pass the local zone: in UTC the same
        // instant is still the evening of the 4th.
        #expect(LineItemCSV.dateString(date, timeZone: Self.utc) == "2026-03-04")
    }

    @Test func padsMonthAndDay() {
        let date = Self.midnight(2026, 1, 2, in: Self.losAngeles)
        #expect(LineItemCSV.dateString(date, timeZone: Self.losAngeles) == "2026-01-02")
    }

    @Test func handlesDaylightSavingChangeDay() {
        // US clocks spring forward on 2026-03-08.
        let date = Self.midnight(2026, 3, 8, in: Self.losAngeles)
        #expect(LineItemCSV.dateString(date, timeZone: Self.losAngeles) == "2026-03-08")
    }

    // MARK: - Resolving names

    @Test func resolvesVendorAndCategoryNames() {
        let date = Self.midnight(2026, 2, 1, in: Self.losAngeles)
        let items = [
            LineItem(id: 1, vendorId: 10, categoryId: 20, description: "Known", amount: 1, date: date, rawText: ""),
            LineItem(id: 2, vendorId: nil, categoryId: nil, description: "Manual", amount: 2, date: date, rawText: ""),
            LineItem(id: 3, vendorId: 99, categoryId: 98, description: "Dangling", amount: 3, date: date, rawText: ""),
        ]
        let rows = LineItemCSV.rows(
            for: items,
            vendorNames: [10: "Corner Market"],
            categoryNames: [20: "Groceries"]
        )
        #expect(rows.map(\.vendor) == ["Corner Market", "", ""])
        #expect(rows.map(\.category) == ["Groceries", "", ""])
        #expect(rows.map(\.description) == ["Known", "Manual", "Dangling"])
        #expect(rows.map(\.amount) == [1, 2, 3])
    }

    // MARK: - Round trip through an independent parser

    @Test func hostileStringsRoundTripAsSingleCells() throws {
        let hostile = [
            "Plain",
            "Comma, Inc.",
            "Quote \" in middle",
            "\"Starts and ends with quotes\"",
            "Multi\nline\r\nvendor\rname",
            "=1+2",
            "-negative-looking",
            "\t@both",
            ",,,",
            "\"\"\"",
            "Emoji 🧾 and accents é",
        ]
        let rows = hostile.map { Self.row(vendor: $0, description: $0) }
        let text = LineItemCSV.text(for: rows, timeZone: Self.losAngeles)
        let records = try parseRFC4180(text)

        #expect(records.count == hostile.count + 1)
        #expect(records[0] == LineItemCSV.header)
        for (index, original) in hostile.enumerated() {
            let record = records[index + 1]
            #expect(record.count == 5)
            let expected = LineItemCSV.neutralizingFormula(original)
            #expect(record[1] == expected)
            #expect(record[4] == expected)
            #expect(record[2] == "12.50")
        }
    }

    // MARK: - Test helper

    private struct ParseError: Error {}

    /// Minimal RFC 4180 reader used only to check the writer. Works on Unicode
    /// scalars and requires every record to end with CRLF.
    private func parseRFC4180(_ text: String) throws -> [[String]] {
        var records: [[String]] = []
        var record: [String] = []
        var field = String.UnicodeScalarView()
        var inQuotes = false
        var scalars = Array(text.unicodeScalars)[...]

        while let scalar = scalars.popFirst() {
            if inQuotes {
                if scalar == "\"" {
                    if scalars.first == "\"" {
                        scalars.removeFirst()
                        field.append("\"")
                    } else {
                        inQuotes = false
                    }
                } else {
                    field.append(scalar)
                }
                continue
            }
            switch scalar {
            case "\"" where field.isEmpty:
                inQuotes = true
            case ",":
                record.append(String(field))
                field = String.UnicodeScalarView()
            case "\r":
                guard scalars.popFirst() == "\n" else { throw ParseError() }
                record.append(String(field))
                records.append(record)
                record = []
                field = String.UnicodeScalarView()
            case "\"", "\n":
                throw ParseError()
            default:
                field.append(scalar)
            }
        }
        guard !inQuotes, field.isEmpty, record.isEmpty else { throw ParseError() }
        return records
    }
}
