import Foundation
import Testing
@testable import Less

@Suite struct LineItemFieldValidatorTests {

    private typealias V = LineItemFieldValidator

    private static let us = Locale(identifier: "en_US")
    private static let germany = Locale(identifier: "de_DE")
    private static let france = Locale(identifier: "fr_FR")
    private static let saudiArabia = Locale(identifier: "ar_SA")

    // MARK: - Amount: accepted input

    @Test(arguments: [
        ("12.50", 12.5),
        ("12.5", 12.5),
        ("12", 12),
        ("  12.50  ", 12.5),
        ("$12.50", 12.5),
        ("12.50$", 12.5),
        ("$ 12.50", 12.5),
        ("-12.50", -12.5),
        ("-$12.50", -12.5),
        ("$-12.50", -12.5),
        ("\u{2212}12.50", -12.5),
        ("+12.50", 12.5),
        ("1,234.56", 1234.56),
        ("1,234,567.89", 1_234_567.89),
        (".5", 0.5),
        ("12.", 12),
        ("0", 0),
        ("1000000000", 1_000_000_000),
        ("\u{0661}\u{0662}.\u{0665}\u{0660}", 12.5),   // Arabic-Indic digits
        ("\u{FF11}\u{FF12}.\u{FF15}\u{FF10}", 12.5),   // full-width digits
    ])
    func acceptsUSInput(text: String, expected: Double) {
        #expect(V.amount(from: text, locale: Self.us) == .success(expected))
    }

    @Test func negativeZeroIsPlainZero() throws {
        let value = try V.amount(from: "-0.00", locale: Self.us).get()
        #expect(value == 0)
        #expect(value.sign == .plus)
    }

    // MARK: - Amount: rejected input

    @Test(arguments: [
        "12,50",            // a German-style decimal must not become 1250
        "1,23,456",
        "12 50",
        "abc",
        "1e5",
        "nan",
        "inf",
        "Infinity",
        "0x1A",
        "12.50.1",
        "--12",
        "12-",
        "$",
        ",",
        ".",
    ])
    func rejectsNonNumbersInUS(text: String) {
        #expect(V.amount(from: text, locale: Self.us) == .failure(.notANumber(example: "12.50")))
    }

    @Test(arguments: ["", "   ", "\n\t"])
    func rejectsEmpty(text: String) {
        #expect(V.amount(from: text, locale: Self.us) == .failure(.emptyAmount))
    }

    @Test(arguments: ["12.345", "0.001", "1,234.567"])
    func rejectsMoreThanTwoDecimals(text: String) {
        #expect(V.amount(from: text, locale: Self.us) == .failure(.tooManyDecimals))
    }

    @Test(arguments: ["1000000000.01", "-2000000000", String(repeating: "9", count: 400)])
    func rejectsHugeAmounts(text: String) {
        #expect(V.amount(from: text, locale: Self.us) == .failure(.amountTooLarge))
    }

    // MARK: - Amount: other locales

    @Test func germanUsesCommaDecimalAndDotGrouping() {
        #expect(V.amount(from: "12,50", locale: Self.germany) == .success(12.5))
        #expect(V.amount(from: "1.234,56", locale: Self.germany) == .success(1234.56))
        #expect(V.amount(from: "-12,50 €", locale: Self.germany) == .success(-12.5))
        // "." is the German grouping separator, so "12.50" is not twelve and a half.
        #expect(V.amount(from: "12.50", locale: Self.germany) == .failure(.notANumber(example: "12,50")))
    }

    @Test func frenchAcceptsSpaceGroupingAndDotDecimal() {
        #expect(V.amount(from: "1 234,56", locale: Self.france) == .success(1234.56))
        #expect(V.amount(from: "12,50", locale: Self.france) == .success(12.5))
        #expect(V.amount(from: "12.50", locale: Self.france) == .success(12.5))
    }

    @Test func arabicAcceptsLocaleSeparatorAndDigits() {
        let decimal = Self.saudiArabia.decimalSeparator ?? "."
        #expect(V.amount(from: "\u{0661}\u{0662}\(decimal)\u{0665}", locale: Self.saudiArabia) == .success(12.5))
        #expect(V.amount(from: "12.5", locale: Self.saudiArabia) == .success(12.5))
    }

    @Test(arguments: ["en_US", "de_DE", "fr_FR", "de_CH", "hi_IN", "ja_JP", "ar_SA"])
    func prefillReadsBackToTheSameValue(localeID: String) throws {
        let locale = Locale(identifier: localeID)
        for amount in [0, 12.5, -12.5, 0.01, 1_234_567.89, -999_999_999.99] {
            let text = V.amountText(amount, locale: locale)
            #expect(try V.amount(from: text, locale: locale).get() == amount, "\(localeID): \(text)")
        }
    }

    @Test func prefillRoundsToCentsAndNeverShowsNegativeZero() {
        #expect(V.amountText(12.346, locale: Self.us) == "12.35")
        #expect(V.amountText(12.344, locale: Self.us) == "12.34")
        #expect(V.amountText(-0.004, locale: Self.us) == "0.00")
        #expect(V.amountText(-12.5, locale: Self.germany) == "-12,50")
        #expect(V.amountText(.nan, locale: Self.us) == "")
    }

    // MARK: - Vendor

    @Test(arguments: [
        ("Corner Market", "Corner Market"),
        ("  Corner   Market  ", "Corner Market"),
        ("Acme\nCorp\tInc", "Acme Corp Inc"),
        ("Acme\r\nCorp", "Acme Corp"),
        ("Bad\u{0}Name\u{7}", "BadName"),
        ("Family \u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467} Store", "Family \u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467} Store"),
        ("Caf\u{E9}", "Caf\u{E9}"),
        // Not this validator's job: the CSV export neutralises formulas.
        ("=HYPERLINK(\"x\")", "=HYPERLINK(\"x\")"),
    ])
    func cleansVendorNames(text: String, expected: String) {
        #expect(V.vendorName(from: text) == .success(expected))
    }

    @Test(arguments: ["", "   ", "\n\t", "\u{0}"])
    func emptyVendorClearsIt(text: String) {
        #expect(V.vendorName(from: text) == .success(nil))
    }

    @Test func vendorLengthCountsCharacters() {
        #expect(V.vendorName(from: String(repeating: "a", count: 200)) == .success(String(repeating: "a", count: 200)))
        #expect(V.vendorName(from: String(repeating: "a", count: 201)) == .failure(.vendorTooLong))
        // 200 emoji are 200 Characters even though they are many more bytes.
        let emoji = String(repeating: "\u{1F9FE}", count: 200)
        #expect(V.vendorName(from: emoji) == .success(emoji))
    }

    // MARK: - Date

    private static let losAngeles: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return calendar
    }()

    private static let now = losAngeles.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 12))!

    @Test func dateRangeRunsFrom1970ToOneYearAhead() {
        let range = V.dateRange(now: Self.now, calendar: Self.losAngeles)
        #expect(range.lowerBound == Self.losAngeles.date(from: DateComponents(year: 1970, month: 1, day: 1)))
        #expect(range.upperBound == Self.losAngeles.date(from: DateComponents(year: 2027, month: 12, day: 23, hour: 12)))
    }

    @Test func acceptsDatesInRangeOnly() {
        let range = V.dateRange(now: Self.now, calendar: Self.losAngeles)
        for date in [range.lowerBound, Self.now, range.upperBound] {
            #expect(V.date(date, now: Self.now, calendar: Self.losAngeles) == .success(date))
        }
        for date in [range.lowerBound.addingTimeInterval(-1), range.upperBound.addingTimeInterval(1)] {
            #expect(V.date(date, now: Self.now, calendar: Self.losAngeles) == .failure(.dateOutOfRange))
        }
    }

    // MARK: - Category

    @Test func categoryMustExistOrBeNil() {
        let categories = [
            SpendingCategory(id: 3, name: "Groceries", colorHex: "#10B981", icon: "cart", isSystem: true, sortOrder: 2),
            SpendingCategory(id: 7, name: "Subscriptions", colorHex: "#6366F1", icon: "repeat", isSystem: true, sortOrder: 6),
        ]
        #expect(V.categoryId(nil, among: categories) == .success(nil))
        #expect(V.categoryId(7, among: categories) == .success(7))
        #expect(V.categoryId(99, among: categories) == .failure(.unknownCategory))
        #expect(V.categoryId(3, among: []) == .failure(.unknownCategory))
    }

    // MARK: - Messages

    @Test func messagesUseTheLocaleExample() {
        let us = V.amount(from: "abc", locale: Self.us)
        let de = V.amount(from: "abc", locale: Self.germany)
        #expect((try? us.get()) == nil)
        if case .failure(let error) = us { #expect(error.localizedDescription == "Enter a number, such as 12.50.") }
        if case .failure(let error) = de { #expect(error.localizedDescription == "Enter a number, such as 12,50.") }
    }
}
