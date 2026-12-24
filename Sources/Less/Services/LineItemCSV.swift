import Foundation

/// Formats line items as an RFC 4180 CSV file.
///
/// Everything here is pure (no database or file access) so the formatting
/// rules can be tested directly. The output is meant to read the same on any
/// machine: UTF-8, ISO 8601 dates, and amounts with a "." decimal separator
/// and no grouping, whatever the user's locale.
enum LineItemCSV {

    /// One exported line item, with vendor and category already resolved to names.
    struct Row: Equatable {
        var date: Date
        var vendor: String
        var amount: Double
        var category: String
        var description: String
    }

    static let header = ["date", "vendor", "amount", "category", "description"]

    /// UTF-8 byte order mark. Excel needs it to read a CSV file as UTF-8
    /// rather than a legacy code page; Numbers, LibreOffice and Google Sheets
    /// accept it too. It is the same marker Excel writes for "CSV UTF-8".
    static let byteOrderMark = Data([0xEF, 0xBB, 0xBF])

    // MARK: - Building rows

    /// Resolve vendor and category names for each item. Missing or unknown
    /// IDs export as an empty cell.
    static func rows(
        for items: [LineItem],
        vendorNames: [Int64: String],
        categoryNames: [Int64: String]
    ) -> [Row] {
        items.map { item in
            Row(
                date: item.date,
                vendor: item.vendorId.flatMap { vendorNames[$0] } ?? "",
                amount: item.amount,
                category: item.categoryId.flatMap { categoryNames[$0] } ?? "",
                description: item.description
            )
        }
    }

    // MARK: - Output

    /// The file contents as bytes: byte order mark followed by UTF-8 text.
    static func data(for rows: [Row], timeZone: TimeZone) -> Data {
        byteOrderMark + Data(text(for: rows, timeZone: timeZone).utf8)
    }

    /// The CSV text: a header record, then one record per row. Records end
    /// with CRLF as RFC 4180 specifies.
    static func text(for rows: [Row], timeZone: TimeZone) -> String {
        var records = [header.joined(separator: ",")]
        for row in rows {
            records.append(record(for: row, timeZone: timeZone))
        }
        return records.map { $0 + "\r\n" }.joined()
    }

    static func record(for row: Row, timeZone: TimeZone) -> String {
        [
            dateString(row.date, timeZone: timeZone),
            textField(row.vendor),
            amountString(row.amount),
            textField(row.category),
            textField(row.description),
        ].joined(separator: ",")
    }

    // MARK: - Field formatting

    /// A text cell: neutralised against formula injection, then quoted if needed.
    ///
    /// Vendor names and descriptions come from parsed documents, so they are
    /// untrusted. Dates and amounts are produced by this file and never need
    /// either step.
    static func textField(_ value: String) -> String {
        quotedIfNeeded(neutralizingFormula(value))
    }

    /// Prefix a single quote when a cell starts with a character that makes
    /// spreadsheet apps treat it as a formula (= + - @, tab, carriage return).
    ///
    /// The check looks at the first Unicode scalar rather than the first
    /// Character, because "\r\n" is a single Character in Swift.
    static func neutralizingFormula(_ value: String) -> String {
        guard let first = value.unicodeScalars.first else { return value }
        switch first {
        case "=", "+", "-", "@", "\t", "\r":
            return "'" + value
        default:
            return value
        }
    }

    /// RFC 4180 quoting: wrap the field in double quotes if it contains a
    /// comma, double quote, CR or LF, and double every embedded quote.
    ///
    /// Works on Unicode scalars so that a quote followed by a combining mark
    /// (one Character in Swift) is still escaped.
    static func quotedIfNeeded(_ value: String) -> String {
        let needsQuotes = value.unicodeScalars.contains {
            $0 == "," || $0 == "\"" || $0 == "\r" || $0 == "\n"
        }
        guard needsQuotes else { return value }

        var escaped = String.UnicodeScalarView()
        escaped.append("\"")
        for scalar in value.unicodeScalars {
            if scalar == "\"" { escaped.append("\"") }
            escaped.append(scalar)
        }
        escaped.append("\"")
        return String(escaped)
    }

    /// ISO 8601 calendar date (YYYY-MM-DD) in the given time zone, always in
    /// the Gregorian calendar.
    ///
    /// Line item dates are stored as local midnight (the import parser and the
    /// date picker both work in the local time zone), so the caller should
    /// pass the user's current time zone. Formatting in UTC would move every
    /// date back a day for users east of Greenwich.
    static func dateString(_ date: Date, timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(
            format: "%04d-%02d-%02d",
            parts.year ?? 0, parts.month ?? 0, parts.day ?? 0
        )
    }

    /// Fixed two decimal places, "." separator, no grouping, minus sign for
    /// credits. Non-finite values export as an empty cell.
    static func amountString(_ amount: Double) -> String {
        guard amount.isFinite else { return "" }
        let formatted = String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), amount)
        // Tiny negative values round to "-0.00"; a spreadsheet reads that as a
        // negative zero, so write plain zero instead.
        return formatted == "-0.00" ? "0.00" : formatted
    }
}
