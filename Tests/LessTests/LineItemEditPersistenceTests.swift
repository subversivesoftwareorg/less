import Foundation
import Testing
@testable import Less

/// Inline edits written through AppDatabase, against a temporary unencrypted
/// database with made-up data.
@Suite struct LineItemEditPersistenceTests {

    private struct Fixture {
        let directory: URL
        let database: AppDatabase
        let itemId: Int64
        let netflixId: Int64
        let subscriptionsId: Int64
        let groceriesId: Int64
        let original: LineItem
    }

    private func makeFixture() throws -> Fixture {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("LessTests-\(UUID().uuidString)", isDirectory: true)
        let database = try AppDatabase(url: directory.appendingPathComponent("test.sqlite"))

        var vendor = Vendor(name: "Netflix", normalizedName: "netflix", isSubscription: true, notes: "")
        try database.saveVendor(&vendor)
        let subscriptions = try #require(try database.category(named: "Subscriptions")?.id)
        let groceries = try #require(try database.category(named: "Groceries")?.id)

        var item = LineItem(
            vendorId: vendor.id,
            categoryId: subscriptions,
            description: "Monthly plan",
            amount: 15.49,
            date: Date(timeIntervalSince1970: 1_780_000_000),
            rawText: "Netflix: Monthly plan"
        )
        try database.saveLineItem(&item)

        return Fixture(
            directory: directory,
            database: database,
            itemId: try #require(item.id),
            netflixId: try #require(vendor.id),
            subscriptionsId: subscriptions,
            groceriesId: groceries,
            original: item
        )
    }

    private func reload(_ fixture: Fixture) throws -> LineItem {
        try #require(try fixture.database.allLineItems().first { $0.id == fixture.itemId })
    }

    // MARK: - Vendor

    @Test func vendorMatchesExistingCaseInsensitively() throws {
        let f = try makeFixture()
        defer { try? FileManager.default.removeItem(at: f.directory) }

        try f.database.updateLineItemVendor(f.itemId, vendorName: "NETFLIX ")

        #expect(try reload(f).vendorId == f.netflixId)
        #expect(try f.database.allVendors().count == 1)
    }

    @Test func newVendorIsCreatedWithDisplayName() throws {
        let f = try makeFixture()
        defer { try? FileManager.default.removeItem(at: f.directory) }

        try f.database.updateLineItemVendor(f.itemId, vendorName: "Corner Market")

        let vendors = try f.database.allVendors()
        #expect(vendors.count == 2)
        let created = try #require(vendors.first { $0.name == "Corner Market" })
        #expect(created.normalizedName == "corner market")
        #expect(created.isSubscription == false)
        #expect(try reload(f).vendorId == created.id)
    }

    @Test func nilVendorClearsIt() throws {
        let f = try makeFixture()
        defer { try? FileManager.default.removeItem(at: f.directory) }

        try f.database.updateLineItemVendor(f.itemId, vendorName: nil)

        #expect(try reload(f).vendorId == nil)
        #expect(try f.database.allVendors().count == 1)
    }

    // MARK: - Category

    @Test func categoryCanBeChangedAndCleared() throws {
        let f = try makeFixture()
        defer { try? FileManager.default.removeItem(at: f.directory) }

        try f.database.updateLineItemCategory(f.itemId, categoryId: f.groceriesId)
        #expect(try reload(f).categoryId == f.groceriesId)

        try f.database.updateLineItemCategory(f.itemId, categoryId: nil)
        #expect(try reload(f).categoryId == nil)
    }

    @Test func unknownCategoryIsRejectedByTheDatabase() throws {
        let f = try makeFixture()
        defer { try? FileManager.default.removeItem(at: f.directory) }

        #expect(throws: (any Error).self) {
            try f.database.updateLineItemCategory(f.itemId, categoryId: 9_999)
        }
        #expect(try reload(f).categoryId == f.subscriptionsId)
    }

    // MARK: - Amount and date

    @Test func amountAndDateUseTheExistingUpdate() throws {
        let f = try makeFixture()
        defer { try? FileManager.default.removeItem(at: f.directory) }

        let amount = try LineItemFieldValidator.amount(from: "1,234.56", locale: Locale(identifier: "en_US")).get()
        try f.database.updateLineItem(f.itemId, amount: amount)
        let newDate = Date(timeIntervalSince1970: 1_790_000_000)
        try f.database.updateLineItem(f.itemId, date: newDate)

        let item = try reload(f)
        #expect(item.amount == 1234.56)
        #expect(item.date == newDate)
    }

    // MARK: - Nothing else changes

    @Test func editsLeaveOtherFieldsAlone() throws {
        let f = try makeFixture()
        defer { try? FileManager.default.removeItem(at: f.directory) }

        try f.database.updateLineItemVendor(f.itemId, vendorName: "Corner Market")
        try f.database.updateLineItemCategory(f.itemId, categoryId: f.groceriesId)
        try f.database.updateLineItem(f.itemId, amount: 20)

        let item = try reload(f)
        #expect(item.description == f.original.description)
        #expect(item.rawText == f.original.rawText)
        #expect(item.date == f.original.date)
        #expect(item.documentId == nil)
        #expect(item.quantity == nil)
        #expect(item.unit == nil)
        #expect(try f.database.lineItemCount() == 1)
    }
}
