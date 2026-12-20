import SwiftUI
import SwiftData
import UIKit

struct PantryView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \PantryItem.name) private var items: [PantryItem]
    @Query private var customFoods: [CustomFood]
    @State private var newName = ""
    @State private var isScanning = false
    @State private var scanStatus: String?
    @State private var isQuickAdding = false
    @State private var pickerSource: PickerSource?

    /// Identifiable wrapper so the fridge-photo source can drive a `sheet(item:)`.
    private struct PickerSource: Identifiable {
        let id = UUID()
        let type: UIImagePickerController.SourceType
    }

    var body: some View {
        List {
            Section {
                HStack {
                    TextField("Add an ingredient", text: $newName)
                        .onSubmit(add)
                    Button("Add", action: add)
                        .buttonStyle(.borderless)
                        .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                if let scanStatus {
                    Label(scanStatus, systemImage: "barcode.viewfinder")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                Button {
                    isQuickAdding = true
                } label: {
                    Label("Quick add from categories", systemImage: "checklist")
                }
            }

            Section("In your pantry") {
                if items.isEmpty {
                    Text("Nothing yet — add what you have to get suggestions.")
                        .foregroundStyle(.secondary)
                }
                ForEach(items) { item in
                    Text(item.name)
                }
                .onDelete(perform: delete)
            }
        }
        .navigationTitle("Pantry")
        .toolbar {
            if BarcodeScannerView.isAvailable {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        scanStatus = nil
                        isScanning = true
                    } label: {
                        Image(systemName: "barcode.viewfinder")
                    }
                    .accessibilityLabel("Scan barcode")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    if UIImagePickerController.isSourceTypeAvailable(.camera) {
                        Button { pickerSource = PickerSource(type: .camera) } label: {
                            Label("Take a photo", systemImage: "camera")
                        }
                    }
                    Button { pickerSource = PickerSource(type: .photoLibrary) } label: {
                        Label("Choose a photo", systemImage: "photo")
                    }
                } label: {
                    Image(systemName: "camera.viewfinder")
                }
                .accessibilityLabel("Add from a fridge photo")
            }
        }
        .sheet(isPresented: $isQuickAdding) {
            QuickAddView()
        }
        .sheet(item: $pickerSource) { source in
            FridgeScanView(sourceType: source.type) { foods in
                addDetected(foods)
            }
        }
        .sheet(isPresented: $isScanning) {
            NavigationStack {
                BarcodeScannerView { code in
                    isScanning = false
                    Task { await lookup(code) }
                }
                .ignoresSafeArea()
                .navigationTitle("Scan a barcode")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { isScanning = false }
                    }
                }
            }
        }
    }

    /// Resolves a scanned barcode to a product name via Open Food Facts and adds
    /// it to the pantry, surfacing progress and errors in `scanStatus`.
    private func lookup(_ code: String) async {
        scanStatus = "Looking up…"
        do {
            let name = try await OpenFoodFacts().productName(for: code)
            add(name: name)
            remember(name)
            scanStatus = "Added \(name)."
        } catch {
            scanStatus = error.localizedDescription
        }
    }

    /// Saves a scanned product into the quick-add "Scanned" category so it can be
    /// re-added later without rescanning. Ignores duplicates.
    private func remember(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        guard !customFoods.contains(where: { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }) else { return }
        context.insert(CustomFood(name: trimmed, category: QuickAddView.scannedCategory))
    }

    /// Adds the foods detected in a fridge photo that aren't already present,
    /// and reports how many were added.
    private func addDetected(_ foods: [String]) {
        let existing = Set(items.map { $0.name.lowercased() })
        var added = 0
        for food in foods where !existing.contains(food.lowercased()) {
            add(name: food)
            added += 1
        }
        scanStatus = "Added \(added) item\(added == 1 ? "" : "s") from photo."
    }

    private func add() {
        add(name: newName)
        newName = ""
    }

    private func add(name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        guard !items.contains(where: { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }) else { return }
        context.insert(PantryItem(name: trimmed))
    }

    private func delete(at offsets: IndexSet) {
        for index in offsets { context.delete(items[index]) }
    }
}
