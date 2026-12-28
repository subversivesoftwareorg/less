import SwiftUI
import UniformTypeIdentifiers

struct LineItemsView: View {
    @Environment(\.appDatabase) private var database
    @State private var viewModel: LineItemsViewModel?
    @State private var searchText = ""
    @State private var exportDocument: CSVExportDocument?
    @State private var showingExporter = false
    @State private var exportError: String?

    let categoryId: Int64?

    init(categoryId: Int64? = nil) {
        self.categoryId = categoryId
    }

    var body: some View {
        VStack(spacing: 0) {
            if let vm = viewModel {
                // Header
                HStack {
                    Text("\(vm.filteredItems.count) items")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("Total: \(vm.totalAmount, format: .currency(code: "USD"))")
                        .fontWeight(.medium)
                }
                .padding(.horizontal)
                .padding(.vertical, 8)

                Divider()

                if vm.filteredItems.isEmpty {
                    ContentUnavailableView {
                        Label("No Line Items", systemImage: "list.bullet.rectangle")
                    } description: {
                        Text("Import documents to see spending data here")
                    }
                    .frame(maxHeight: .infinity)
                } else {
                    List(vm.filteredItems) { item in
                        LineItemRow(item: item)
                    }
                }
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .searchable(text: $searchText, prompt: "Filter items...")
        .onChange(of: searchText) { _, newValue in
            viewModel?.searchText = newValue
        }
        .toolbar {
            ToolbarItem {
                Button {
                    startExport()
                } label: {
                    Label("Export CSV", systemImage: "square.and.arrow.up")
                }
                .help("Export the items shown as a CSV file")
                .disabled(viewModel?.filteredItems.isEmpty ?? true)
            }
        }
        .fileExporter(
            isPresented: $showingExporter,
            document: exportDocument,
            contentType: .commaSeparatedText,
            defaultFilename: "Less Line Items \(LineItemCSV.dateString(.now, timeZone: .current))"
        ) { result in
            if case .failure(let error) = result {
                exportError = error.localizedDescription
            }
            exportDocument = nil
        }
        .alert(
            "Export Failed",
            isPresented: Binding(
                get: { exportError != nil },
                set: { if !$0 { exportError = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(exportError ?? "")
        }
        .task {
            let vm = LineItemsViewModel(database: database, categoryId: categoryId)
            vm.startObservation()
            viewModel = vm
        }
        .onDisappear {
            viewModel?.stopObservation()
        }
    }

    private func startExport() {
        guard let vm = viewModel else { return }
        do {
            exportDocument = CSVExportDocument(data: try vm.csvExportData())
            showingExporter = true
        } catch {
            exportError = error.localizedDescription
        }
    }
}

/// Wraps already-formatted CSV bytes so `fileExporter` can write them.
private struct CSVExportDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.commaSeparatedText] }

    let data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
