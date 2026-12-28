import SwiftUI

struct DocumentDetailView: View {
    @Environment(\.appDatabase) private var database
    let document: Document
    @State private var lineItems: [LineItem] = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // Header
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(document.filename)
                            .font(.title2)
                            .fontWeight(.semibold)

                        HStack(spacing: 12) {
                            if let type = document.documentType {
                                Label(type.displayName, systemImage: "doc.text")
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                            }

                            HStack(spacing: 4) {
                                Image(systemName: "clock")
                                Text(document.importedAt, format: .dateTime.month().day().year())
                            }
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        }

                        if let start = document.periodStart, let end = document.periodEnd {
                            HStack(spacing: 4) {
                                Image(systemName: "calendar")
                                Text("Period: ") +
                                Text(start, format: .dateTime.month().day()) +
                                Text(" – ") +
                                Text(end, format: .dateTime.month().day().year())
                            }
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        }
                    }

                    Spacer()

                    StatusBadge(status: document.processingStatus)
                }

                if let error = document.errorMessage {
                    HStack {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                        Text(error)
                            .foregroundStyle(.red)
                    }
                    .padding()
                    .background(Color.red.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
                }

                Divider()

                // Line Items
                if !lineItems.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Extracted Items")
                                .font(.headline)
                            Spacer()
                            Text("\(lineItems.count) items")
                                .foregroundStyle(.secondary)
                            Text("Total: \(totalAmount, format: .currency(code: "USD"))")
                                .fontWeight(.medium)
                        }

                        ForEach(lineItems) { item in
                            LineItemRow(
                                item: item,
                                onFlipSign: {
                                    guard let id = item.id else { return }
                                    try? database.flipLineItemSign(id)
                                    loadLineItems()
                                },
                                onChanged: {
                                    loadLineItems()
                                }
                            )
                        }
                    }
                } else if document.processingStatus == .completed {
                    Text("No line items extracted from this document.")
                        .foregroundStyle(.secondary)
                } else if document.processingStatus == .failed {
                    Text("Processing failed. Try re-importing this document.")
                        .foregroundStyle(.secondary)
                } else {
                    HStack {
                        ProgressView()
                            .controlSize(.small)
                        Text("Processing...")
                            .foregroundStyle(.secondary)
                    }
                }

                // Raw text preview
                if !document.rawText.isEmpty {
                    DisclosureGroup("Extracted Text") {
                        ScrollView {
                            Text(document.rawText)
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(maxHeight: 200)
                    }
                }
            }
            .padding()
        }
        .task {
            loadLineItems()
        }
        .onChange(of: document.id) {
            loadLineItems()
        }
    }

    private var totalAmount: Double {
        lineItems.reduce(0) { $0 + $1.amount }
    }

    private func loadLineItems() {
        guard let docId = document.id else { return }
        lineItems = (try? database.lineItems(forDocument: docId)) ?? []
    }
}

struct LineItemRow: View {
    @Environment(\.appDatabase) private var database
    let item: LineItem
    var onFlipSign: (() -> Void)?
    var onChanged: (() -> Void)?

    @State private var isEditingDate = false
    @State private var isEditingAmount = false
    @State private var isEditingVendor = false
    @State private var editDate: Date = .now
    @State private var editAmount: String = ""
    @State private var editVendor: String = ""
    @State private var errorMessage: String?
    @State private var vendorName: String?
    @State private var categories: [SpendingCategory] = []

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.description)
                    .fontWeight(.medium)

                HStack(spacing: 8) {
                    // Editable vendor
                    if isEditingVendor {
                        TextField("Vendor", text: $editVendor)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 160)
                            .onSubmit { saveVendor() }
                            .onExitCommand { cancelEditing() }

                        Button("Done") { saveVendor() }
                            .font(.caption)
                            .buttonStyle(.borderless)
                    } else {
                        Text(vendorName ?? "No vendor")
                            .font(.caption)
                            .foregroundStyle(vendorName == nil ? .tertiary : .secondary)
                            .onTapGesture { beginEditingVendor() }
                            .help("Click to edit vendor")
                    }

                    // Editable date
                    if isEditingDate {
                        DatePicker(
                            "",
                            selection: $editDate,
                            in: LineItemFieldValidator.dateRange(now: .now, calendar: .current),
                            displayedComponents: .date
                        )
                            .labelsHidden()
                            .datePickerStyle(.field)
                            .frame(width: 110)
                            .onSubmit { saveDate() }
                            .onExitCommand { cancelEditing() }

                        Button("Done") { saveDate() }
                            .font(.caption)
                            .buttonStyle(.borderless)
                    } else {
                        Text(item.date, format: .dateTime.month().day().year())
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                            .onTapGesture { beginEditingDate() }
                            .help("Click to edit date")
                    }

                    // Category, chosen from a menu
                    if !categories.isEmpty {
                        Picker("Category", selection: categorySelection) {
                            Text("Uncategorized").tag(Int64?.none)
                            Divider()
                            ForEach(categories) { category in
                                Text(category.name).tag(category.id)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .controlSize(.small)
                        .fixedSize()
                        .help("Change category")
                    }

                    if let qty = item.quantity, let unit = item.unit {
                        Text("\(ConsumptionType.from(unit: unit).formatWithUnit(qty, unit: unit))")
                            .font(.caption)
                            .foregroundStyle(ConsumptionType.from(unit: unit).color)
                    }
                }

                if let errorMessage {
                    Label(errorMessage, systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }

            Spacer()

            // Editable amount
            VStack(alignment: .trailing, spacing: 2) {
                if isEditingAmount {
                    HStack(spacing: 4) {
                        Text("$")
                            .foregroundStyle(.secondary)
                        TextField("Amount", text: $editAmount)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 80)
                            .onSubmit { saveAmount() }
                            .onExitCommand { cancelEditing() }

                        Button("Done") { saveAmount() }
                            .font(.caption)
                            .buttonStyle(.borderless)
                    }
                } else {
                    Text(item.amount, format: .currency(code: "USD"))
                        .fontWeight(.medium)
                        .foregroundStyle(item.amount < 0 ? .green : .primary)
                        .onTapGesture { beginEditingAmount() }
                        .help("Click to edit amount")

                    Text(item.amount >= 0 ? "cost" : "credit")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 8)
        .background(Color.primary.opacity(0.02), in: RoundedRectangle(cornerRadius: 6))
        .task {
            categories = (try? database.allCategories()) ?? []
        }
        .task(id: item.vendorId) {
            vendorName = item.vendorId.flatMap { try? database.vendor(id: $0) }?.name
        }
        .contextMenu {
            Button {
                beginEditingVendor()
            } label: {
                Label("Edit Vendor", systemImage: "storefront")
            }

            Button {
                beginEditingDate()
            } label: {
                Label("Edit Date", systemImage: "calendar")
            }

            Button {
                beginEditingAmount()
            } label: {
                Label("Edit Amount", systemImage: "dollarsign.circle")
            }

            Divider()

            if item.documentId != nil {
                Button {
                    openSourceDocument()
                } label: {
                    Label("Open Source Document", systemImage: "doc.text")
                }
            }

            if let onFlipSign {
                Button {
                    onFlipSign()
                } label: {
                    if item.amount >= 0 {
                        Label("Mark as Credit", systemImage: "arrow.uturn.down")
                    } else {
                        Label("Mark as Cost", systemImage: "arrow.uturn.up")
                    }
                }
            }
        }
    }

    // MARK: - Editing

    private func beginEditingVendor() {
        cancelEditing()
        editVendor = vendorName ?? ""
        isEditingVendor = true
    }

    private func beginEditingDate() {
        cancelEditing()
        editDate = item.date
        isEditingDate = true
    }

    private func beginEditingAmount() {
        cancelEditing()
        editAmount = LineItemFieldValidator.amountText(item.amount, locale: .current)
        isEditingAmount = true
    }

    private func cancelEditing() {
        isEditingVendor = false
        isEditingDate = false
        isEditingAmount = false
        errorMessage = nil
    }

    /// Saves the category as soon as one is picked from the menu.
    private var categorySelection: Binding<Int64?> {
        Binding(
            get: { item.categoryId },
            set: { newValue in
                guard newValue != item.categoryId else { return }
                save(LineItemFieldValidator.categoryId(newValue, among: categories)) { id, categoryId in
                    try database.updateLineItemCategory(id, categoryId: categoryId)
                }
            }
        )
    }

    private func saveVendor() {
        save(LineItemFieldValidator.vendorName(from: editVendor)) { id, name in
            try database.updateLineItemVendor(id, vendorName: name)
        }
    }

    private func saveDate() {
        save(LineItemFieldValidator.date(editDate, now: .now, calendar: .current)) { id, date in
            try database.updateLineItem(id, date: date)
        }
    }

    private func saveAmount() {
        save(LineItemFieldValidator.amount(from: editAmount, locale: .current)) { id, amount in
            try database.updateLineItem(id, amount: amount)
        }
    }

    /// Persist a validated value. Invalid input keeps the editor open with
    /// the reason shown; a database error is shown too rather than dropped.
    private func save<Value>(
        _ validated: Result<Value, LineItemFieldValidator.ValidationError>,
        _ write: (Int64, Value) throws -> Void
    ) {
        guard let id = item.id else { return }
        switch validated {
        case .failure(let error):
            errorMessage = error.localizedDescription
        case .success(let value):
            do {
                try write(id, value)
                cancelEditing()
                onChanged?()
            } catch {
                errorMessage = "Couldn't save: \(error.localizedDescription)"
            }
        }
    }

    private func openSourceDocument() {
        guard let docId = item.documentId,
              let doc = try? database.document(id: docId),
              let fileData = doc.fileData else { return }

        let tempDir = FileManager.default.temporaryDirectory
        let tempURL = tempDir.appendingPathComponent(doc.filename)
        do {
            try fileData.write(to: tempURL)
            NSWorkspace.shared.open(tempURL)
        } catch {
            dlog("Failed to open document: \(error)", category: "LineItemRow")
        }
    }
}
