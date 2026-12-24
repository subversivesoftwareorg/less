import Foundation

/// Checks and cleans what the user types when editing a line item inline.
///
/// Pure: each function takes the raw input (plus the locale, "now" or the
/// category list where it matters) and returns either a cleaned value or an
/// error with a message to show beside the field.
enum LineItemFieldValidator {

    enum ValidationError: Error, Equatable, LocalizedError {
        case emptyAmount
        case notANumber(example: String)
        case tooManyDecimals
        case amountTooLarge
        case vendorTooLong
        case dateOutOfRange
        case unknownCategory

        var errorDescription: String? {
            switch self {
            case .emptyAmount: "Enter an amount."
            case .notANumber(let example): "Enter a number, such as \(example)."
            case .tooManyDecimals: "Use at most two decimal places."
            case .amountTooLarge: "That amount is too large."
            case .vendorTooLong: "Vendor names can be at most \(maximumVendorLength) characters."
            case .dateOutOfRange: "Choose a date between 1970 and one year from today."
            case .unknownCategory: "That category no longer exists."
            }
        }
    }

    /// Larger amounts are almost certainly typos (an extra few zeros).
    static let maximumAmount: Double = 1_000_000_000

    static let maximumVendorLength = 200

    // MARK: - Amount

    /// Text to pre-fill the amount editor with: two decimals, the locale's
    /// decimal separator, no grouping. `amount(from:locale:)` reads it back
    /// to the same value.
    static func amountText(_ amount: Double, locale: Locale) -> String {
        guard amount.isFinite else { return "" }
        let digits = String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), abs(amount))
        let sign = amount < 0 && digits != "0.00" ? "-" : ""
        return sign + digits.replacingOccurrences(of: ".", with: decimalSeparator(for: locale))
    }

    /// Parse an amount typed in the user's locale.
    ///
    /// Accepts an optional sign and currency symbol, the locale's decimal
    /// separator (and "." too when the locale does not use it for grouping),
    /// and grouping separators only in groups of three digits. That last rule
    /// matters: "12,50" typed into a US-English field is rejected rather than
    /// read as 1250.
    static func amount(from text: String, locale: Locale) -> Result<Double, ValidationError> {
        let decimal = decimalSeparator(for: locale)
        let grouping = locale.groupingSeparator ?? ","
        let notANumber = ValidationError.notANumber(example: "12\(decimal)50")

        var body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return .failure(.emptyAmount) }

        // Sign and currency symbol, in either order, before the number; a
        // currency symbol may also follow it.
        let symbols = ["$", locale.currencySymbol ?? ""]
            .filter { !$0.isEmpty && $0 != decimal && $0 != grouping }
        var isNegative = false
        var sawSign = false
        var sawSymbol = false
        while let first = body.first {
            if "-−+".contains(first), !sawSign {
                sawSign = true
                isNegative = first != "+"
                body.removeFirst()
            } else if !sawSymbol, let symbol = symbols.first(where: { body.hasPrefix($0) }) {
                sawSymbol = true
                body.removeFirst(symbol.count)
            } else {
                break
            }
            body = body.trimmingCharacters(in: .whitespaces)
        }
        if !sawSymbol, let symbol = symbols.first(where: { body.hasSuffix($0) }) {
            body.removeLast(symbol.count)
            body = body.trimmingCharacters(in: .whitespaces)
        }

        // Split into integer and fraction at the one decimal separator.
        var decimalSeparators: Set<Character> = [singleCharacter(decimal) ?? "."]
        if decimal != ".", grouping != "." { decimalSeparators.insert(".") }
        let separatorIndices = body.indices.filter { decimalSeparators.contains(body[$0]) }
        guard separatorIndices.count <= 1 else { return .failure(notANumber) }
        let integerText = separatorIndices.first.map { String(body[..<$0]) } ?? body
        let fractionText = separatorIndices.first.map { String(body[body.index(after: $0)...]) } ?? ""

        // Integer part, with optional grouping in threes.
        var groupingCharacters: Set<Character> = [singleCharacter(grouping) ?? ","]
        if grouping.unicodeScalars.allSatisfy(\.properties.isWhitespace) { groupingCharacters.insert(" ") }
        let groups = integerText.split(omittingEmptySubsequences: false, whereSeparator: { groupingCharacters.contains($0) })
        if groups.count > 1 {
            guard (1...3).contains(groups[0].count), groups.dropFirst().allSatisfy({ $0.count == 3 }) else {
                return .failure(notANumber)
            }
        }
        guard let integerDigits = asciiDigits(groups.joined()),
              let fractionDigits = asciiDigits(fractionText),
              !(integerDigits.isEmpty && fractionDigits.isEmpty)
        else { return .failure(notANumber) }
        guard fractionDigits.count <= 2 else { return .failure(.tooManyDecimals) }

        // Double(String) rounds correctly, so "1234.56" becomes the closest
        // Double to 1234.56; very long inputs come back as infinity.
        let normalized = (integerDigits.isEmpty ? "0" : integerDigits) + "." + (fractionDigits.isEmpty ? "0" : fractionDigits)
        guard let magnitude = Double(normalized) else { return .failure(notANumber) }
        guard magnitude <= maximumAmount else { return .failure(.amountTooLarge) }

        return .success(isNegative && magnitude != 0 ? -magnitude : magnitude)
    }

    // MARK: - Vendor

    /// Collapse runs of whitespace (including tabs and line breaks) to single
    /// spaces, drop other control characters, and trim. Empty means "no
    /// vendor" and returns nil.
    static func vendorName(from text: String) -> Result<String?, ValidationError> {
        let collapsed = text
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        let cleaned = String(String.UnicodeScalarView(
            collapsed.unicodeScalars.filter { $0.properties.generalCategory != .control }
        ))
        guard !cleaned.isEmpty else { return .success(nil) }
        guard cleaned.count <= maximumVendorLength else { return .failure(.vendorTooLong) }
        return .success(cleaned)
    }

    // MARK: - Date

    /// Dates the editor allows: from 1 January 1970 to one year after `now`.
    static func dateRange(now: Date, calendar: Calendar) -> ClosedRange<Date> {
        let lower = calendar.date(from: DateComponents(year: 1970, month: 1, day: 1)) ?? .distantPast
        let upper = calendar.date(byAdding: .year, value: 1, to: now) ?? .distantFuture
        return lower...max(lower, upper)
    }

    static func date(_ date: Date, now: Date, calendar: Calendar) -> Result<Date, ValidationError> {
        dateRange(now: now, calendar: calendar).contains(date) ? .success(date) : .failure(.dateOutOfRange)
    }

    // MARK: - Category

    /// Nil means uncategorized; otherwise the ID must be one of `categories`.
    static func categoryId(_ id: Int64?, among categories: [SpendingCategory]) -> Result<Int64?, ValidationError> {
        guard let id else { return .success(nil) }
        return categories.contains(where: { $0.id == id }) ? .success(id) : .failure(.unknownCategory)
    }

    // MARK: - Helpers

    private static func decimalSeparator(for locale: Locale) -> String {
        locale.decimalSeparator ?? "."
    }

    /// The separator as a Character, or nil if it is not exactly one
    /// (`Character.init` would trap on a longer string).
    private static func singleCharacter(_ text: String) -> Character? {
        text.count == 1 ? text.first : nil
    }

    /// Map any Unicode decimal digits (Arabic-Indic, full-width and so on) to
    /// ASCII. Returns nil if anything else is present.
    private static func asciiDigits(_ text: String) -> String? {
        var result = ""
        for scalar in text.unicodeScalars {
            guard scalar.properties.numericType == .decimal,
                  let value = scalar.properties.numericValue,
                  let digit = Int(exactly: value), (0...9).contains(digit)
            else { return nil }
            result.append(String(digit))
        }
        return result
    }
}
