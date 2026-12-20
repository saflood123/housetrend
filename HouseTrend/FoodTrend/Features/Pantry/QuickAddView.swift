import SwiftUI
import SwiftData

/// A categorized checklist for quickly toggling common foods in and out of the
/// pantry without typing. A tick means the item is currently in the pantry.
/// Users can add their own foods and their own categories; both persist, and
/// user-added foods can be swiped away.
struct QuickAddView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \PantryItem.name) private var items: [PantryItem]
    @Query private var customFoods: [CustomFood]

    /// Per-category text being typed in the "add your own" field.
    @State private var drafts: [String: String] = [:]
    /// Transient categories the user just created that have no foods yet.
    @State private var extraCategories: [String] = []
    /// Text for the "new category" field.
    @State private var newCategory = ""

    /// Category that scanned products are remembered under.
    static let scannedCategory = "Scanned"

    /// Built-in foods grouped by category.
    private static let catalog: [(category: String, foods: [String])] = [
        ("Fruit", ["Apples", "Bananas", "Lemons", "Oranges", "Berries"]),
        ("Vegetables", ["Onion", "Garlic", "Tomatoes", "Potatoes", "Carrots", "Peppers", "Spinach", "Mushrooms", "Peas", "Sweetcorn", "Cauliflower", "Cabbage", "Leek", "Aubergine", "Cucumber"]),
        ("Dairy & Eggs", ["Eggs", "Butter", "Milk", "Cheese", "Yoghurt", "Cream"]),
        ("Proteins", ["Chicken", "Beef Mince", "Lamb Mince", "Sausages", "Bacon", "Ham", "Salmon", "Tuna", "Fish", "Prawns", "Tofu"]),
        ("Grains & Pasta", ["Rice", "Pasta", "Bread", "Flour", "Oats", "Noodles", "Bulgur"]),
        ("Store cupboard", ["Olive Oil", "Stock", "Chopped Tomatoes", "Beans", "Chickpeas", "Red Lentils", "Soy Sauce", "Mayonnaise", "Curry Powder", "Sugar", "Honey"])
    ]

    /// One row in a category: a built-in food (`custom == nil`) or a user-added one.
    private struct FoodEntry: Identifiable {
        let name: String
        let custom: CustomFood?
        var id: String { name.lowercased() }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(displayedCategories, id: \.self) { category in
                    Section(category) {
                        ForEach(entries(category: category)) { entry in
                            foodRow(entry)
                        }
                        addRow(for: category)
                    }
                }

                Section("New category") {
                    HStack {
                        TextField("Add a category…", text: $newCategory)
                            .onSubmit(addCategory)
                        Button(action: addCategory) {
                            Image(systemName: "plus.circle.fill")
                        }
                        .buttonStyle(.borderless)
                        .disabled(newCategory.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            }
            .navigationTitle("Quick add")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func foodRow(_ entry: FoodEntry) -> some View {
        Button {
            toggle(entry.name)
        } label: {
            HStack {
                Text(entry.name)
                    .foregroundStyle(.primary)
                Spacer()
                if isInPantry(entry.name) {
                    Image(systemName: "checkmark")
                        .foregroundStyle(.tint)
                        .fontWeight(.semibold)
                }
            }
        }
        .swipeActions(edge: .trailing) {
            if let custom = entry.custom {
                Button(role: .destructive) {
                    context.delete(custom)
                } label: {
                    Label("Delete", systemImage: "trash")
                }
            }
        }
    }

    /// The inline "add your own" field shown at the end of each category.
    @ViewBuilder
    private func addRow(for category: String) -> some View {
        let text = Binding(
            get: { drafts[category] ?? "" },
            set: { drafts[category] = $0 }
        )
        HStack {
            TextField("Add your own…", text: text)
                .onSubmit { addCustom(text.wrappedValue, category: category) }
            Button {
                addCustom(text.wrappedValue, category: category)
            } label: {
                Image(systemName: "plus.circle.fill")
            }
            .buttonStyle(.borderless)
            .disabled(text.wrappedValue.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }

    // MARK: - Data

    /// Built-in categories first, then any custom categories (persisted or just
    /// created), deduplicated case-insensitively.
    private var displayedCategories: [String] {
        let builtin = Self.catalog.map(\.category)
        var seen = Set(builtin.map { $0.lowercased() })
        var extras: [String] = []
        for category in customFoods.map(\.category) + extraCategories {
            let key = category.lowercased()
            if !seen.contains(key) {
                seen.insert(key)
                extras.append(category)
            }
        }
        return builtin + extras
    }

    private func builtinFoods(_ category: String) -> [String] {
        Self.catalog.first { $0.category == category }?.foods ?? []
    }

    /// Built-in foods for the category followed by any user-added ones, skipping
    /// customs that duplicate a built-in name.
    private func entries(category: String) -> [FoodEntry] {
        let builtins = builtinFoods(category)
        var result = builtins.map { FoodEntry(name: $0, custom: nil) }
        let customForCategory = customFoods
            .filter { $0.category == category }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        for custom in customForCategory
        where !builtins.contains(where: { $0.caseInsensitiveCompare(custom.name) == .orderedSame }) {
            result.append(FoodEntry(name: custom.name, custom: custom))
        }
        return result
    }

    private func isInPantry(_ name: String) -> Bool {
        items.contains { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    /// Adds the food if it's not already present, or removes it if it is.
    private func toggle(_ name: String) {
        if let existing = items.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
            context.delete(existing)
        } else {
            context.insert(PantryItem(name: name))
        }
    }

    /// Remembers a user-typed food under the given category, ignoring duplicates.
    private func addCustom(_ rawName: String, category: String) {
        let name = rawName.trimmingCharacters(in: .whitespaces)
        defer { drafts[category] = "" }
        guard !name.isEmpty else { return }
        let isBuiltin = builtinFoods(category).contains { $0.caseInsensitiveCompare(name) == .orderedSame }
        let isCustom = customFoods.contains { $0.category == category && $0.name.caseInsensitiveCompare(name) == .orderedSame }
        guard !isBuiltin, !isCustom else { return }
        context.insert(CustomFood(name: name, category: category))
    }

    /// Creates a new, empty category the user can then add foods to.
    private func addCategory() {
        let name = newCategory.trimmingCharacters(in: .whitespaces)
        defer { newCategory = "" }
        guard !name.isEmpty else { return }
        guard !displayedCategories.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) else { return }
        extraCategories.append(name)
    }
}
