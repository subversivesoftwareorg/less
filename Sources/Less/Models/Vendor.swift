import Foundation
import GRDB

struct Vendor: Identifiable, Codable, Sendable {
    var id: Int64?
    var name: String
    var normalizedName: String
    var defaultCategoryId: Int64?
    var isSubscription: Bool
    var notes: String

    /// The key vendors are matched on: lowercased and trimmed, the same rule
    /// DocumentProcessor uses when it resolves vendors during import.
    static func normalizedName(for name: String) -> String {
        name.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

extension Vendor: FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "vendor"

    static let defaultCategoryForeignKey = ForeignKey(["defaultCategoryId"])
    static let defaultCategory = belongsTo(SpendingCategory.self, using: defaultCategoryForeignKey)

    static let lineItems = hasMany(LineItem.self)

    mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }
}
