import SwiftUI
import SwiftData

struct ShoppingListView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \FoodShoppingItem.sortIndex) private var items: [FoodShoppingItem]
    @Query private var planEntries: [MealPlanEntry]

    @State private var newItemName = ""

    private let generator = ShoppingListGenerator()

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        TextField("Add item", text: $newItemName)
                            .onSubmit(addManualItem)
                        Button("Add", action: addManualItem)
                            .disabled(newItemName.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }

                Section {
                    if items.isEmpty {
                        Text("Your list is empty. Generate it from your meal plan.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(items) { item in
                        Button {
                            item.isChecked.toggle()
                        } label: {
                            HStack {
                                Image(systemName: item.isChecked ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(item.isChecked ? .green : .secondary)
                                Text(displayText(for: item))
                                    .strikethrough(item.isChecked)
                                    .foregroundStyle(item.isChecked ? .secondary : .primary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    .onDelete(perform: delete)
                }
            }
            .navigationTitle("Shopping")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Clear checked", action: clearChecked)
                        .disabled(!items.contains { $0.isChecked })
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("From plan", action: regenerateFromPlan)
                }
            }
        }
    }

    private func displayText(for item: FoodShoppingItem) -> String {
        var parts: [String] = []
        if let quantity = item.quantity {
            parts.append(RecipeIngredient.formatQuantity(quantity))
        }
        let short = item.unit.shortLabel
        if !short.isEmpty { parts.append(short) }
        parts.append(item.name)
        return parts.joined(separator: " ")
    }

    private func addManualItem() {
        let trimmed = newItemName.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        let nextIndex = (items.map(\.sortIndex).max() ?? 0) + 1
        context.insert(FoodShoppingItem(name: trimmed, isManual: true, sortIndex: nextIndex))
        newItemName = ""
    }

    /// Rebuilds the generated items from the current meal plan while preserving
    /// any manually-added items.
    private func regenerateFromPlan() {
        for item in items where !item.isManual {
            context.delete(item)
        }
        for (index, line) in generator.lines(for: planEntries).enumerated() {
            context.insert(FoodShoppingItem(name: line.name, quantity: line.quantity, unit: line.unit, sortIndex: index))
        }
    }

    private func clearChecked() {
        for item in items where item.isChecked {
            context.delete(item)
        }
    }

    private func delete(at offsets: IndexSet) {
        for index in offsets { context.delete(items[index]) }
    }
}
