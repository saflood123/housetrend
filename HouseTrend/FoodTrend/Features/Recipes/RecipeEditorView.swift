import SwiftUI
import SwiftData

/// A single editable ingredient row backing the recipe editor form.
private struct EditableIngredient: Identifiable {
    let id = UUID()
    var name: String = ""
    var quantity: String = ""
    var unit: IngredientUnit = .piece

    /// Builds a persistable ingredient, or `nil` when the row has no name.
    func make() -> RecipeIngredient? {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        let value = Double(quantity.trimmingCharacters(in: .whitespaces))
        return RecipeIngredient(name: trimmed, quantity: value, unit: unit)
    }
}

/// Create or edit a recipe. Pass `existing` to edit in place, or leave it `nil`
/// to author a brand-new user recipe.
struct RecipeEditorView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    private let existing: Recipe?

    @State private var name: String
    @State private var summary: String
    @State private var servings: Int
    @State private var prepMinutes: Int
    @State private var cookMinutes: Int
    @State private var tagsText: String
    @State private var ingredients: [EditableIngredient]
    @State private var steps: [String]
    @State private var imageData: Data?

    init(existing: Recipe? = nil) {
        self.existing = existing
        _name = State(initialValue: existing?.name ?? "")
        _summary = State(initialValue: existing?.summary ?? "")
        _servings = State(initialValue: existing?.servings ?? 2)
        _prepMinutes = State(initialValue: existing?.prepMinutes ?? 0)
        _cookMinutes = State(initialValue: existing?.cookMinutes ?? 0)
        _tagsText = State(initialValue: existing?.tags.joined(separator: ", ") ?? "")
        let rows = existing?.ingredients?.map {
            EditableIngredient(
                name: $0.name,
                quantity: $0.quantity.map(RecipeIngredient.formatQuantity) ?? "",
                unit: $0.unit
            )
        }
        _ingredients = State(initialValue: (rows?.isEmpty == false ? rows! : [EditableIngredient()]))
        _steps = State(initialValue: existing?.steps.isEmpty == false ? existing!.steps : [""])
        _imageData = State(initialValue: existing?.imageData)
    }

    /// Seeds a brand-new recipe from imported web data for the user to review.
    init(draft: RecipeDraft) {
        self.existing = nil
        _name = State(initialValue: draft.name)
        _summary = State(initialValue: draft.summary)
        _servings = State(initialValue: draft.servings)
        _prepMinutes = State(initialValue: draft.prepMinutes)
        _cookMinutes = State(initialValue: draft.cookMinutes)
        _tagsText = State(initialValue: draft.tags.joined(separator: ", "))
        let rows = draft.ingredients.map { line -> EditableIngredient in
            let parsed = IngredientParser.parse(line)
            return EditableIngredient(
                name: parsed.name,
                quantity: parsed.quantity.map(RecipeIngredient.formatQuantity) ?? "",
                unit: parsed.unit
            )
        }
        _ingredients = State(initialValue: rows.isEmpty ? [EditableIngredient()] : rows)
        _steps = State(initialValue: draft.steps.isEmpty ? [""] : draft.steps)
        _imageData = State(initialValue: draft.imageData)
    }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Recipe") {
                    TextField("Name", text: $name)
                    TextField("Short description", text: $summary, axis: .vertical)
                    Stepper("Serves \(servings)", value: $servings, in: 1...20)
                    Stepper("Prep \(prepMinutes) min", value: $prepMinutes, in: 0...240, step: 5)
                    Stepper("Cook \(cookMinutes) min", value: $cookMinutes, in: 0...480, step: 5)
                    TextField("Tags (comma separated)", text: $tagsText)
                }

                Section("Ingredients") {
                    ForEach($ingredients) { $ingredient in
                        VStack {
                            TextField("Ingredient", text: $ingredient.name)
                            HStack {
                                TextField("Qty", text: $ingredient.quantity)
                                    .keyboardType(.decimalPad)
                                    .frame(width: 70)
                                Picker("Unit", selection: $ingredient.unit) {
                                    ForEach(IngredientUnit.allCases) { unit in
                                        Text(unit == .piece ? "each" : unit.shortLabel).tag(unit)
                                    }
                                }
                                .labelsHidden()
                            }
                        }
                    }
                    .onDelete { ingredients.remove(atOffsets: $0) }
                    Button {
                        ingredients.append(EditableIngredient())
                    } label: {
                        Label("Add ingredient", systemImage: "plus")
                    }
                }

                Section("Method") {
                    ForEach($steps.indices, id: \.self) { index in
                        TextField("Step \(index + 1)", text: $steps[index], axis: .vertical)
                    }
                    .onDelete { steps.remove(atOffsets: $0) }
                    Button {
                        steps.append("")
                    } label: {
                        Label("Add step", systemImage: "plus")
                    }
                }
            }
            .navigationTitle(existing == nil ? "New Recipe" : "Edit Recipe")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }.disabled(!canSave)
                }
            }
        }
    }

    private func save() {
        let tags = tagsText
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        let cleanedSteps = steps
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        let newIngredients = ingredients.compactMap { $0.make() }

        if let recipe = existing {
            recipe.name = name.trimmingCharacters(in: .whitespaces)
            recipe.summary = summary
            recipe.servings = servings
            recipe.prepMinutes = prepMinutes
            recipe.cookMinutes = cookMinutes
            recipe.tags = tags
            recipe.steps = cleanedSteps
            recipe.imageData = imageData
            for old in recipe.ingredients ?? [] { context.delete(old) }
            recipe.ingredients = newIngredients
        } else {
            let recipe = Recipe(
                name: name.trimmingCharacters(in: .whitespaces),
                summary: summary,
                imageData: imageData,
                servings: servings,
                prepMinutes: prepMinutes,
                cookMinutes: cookMinutes,
                tags: tags,
                steps: cleanedSteps,
                isUserCreated: true,
                ingredients: newIngredients
            )
            context.insert(recipe)
        }
        dismiss()
    }
}
