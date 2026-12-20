import Foundation

/// Rolls a set of planned meals up into a de-duplicated shopping list.
///
/// Ingredients are merged by `(normalized name, unit)`. Quantities are only
/// summed when the unit matches — mismatched units (e.g. "2 cup flour" and
/// "100 g flour") are intentionally kept as separate line items rather than
/// guessing conversions.
struct ShoppingListGenerator {
    struct Line {
        var name: String
        var quantity: Double?
        var unit: IngredientUnit
    }

    func lines(for entries: [MealPlanEntry]) -> [Line] {
        var merged: [String: Line] = [:]

        for entry in entries {
            guard let recipe = entry.recipe else { continue }
            let scale = servingScale(for: entry, recipe: recipe)

            for ingredient in recipe.ingredients ?? [] {
                let key = SuggestionEngine.normalize(ingredient.name) + "|" + ingredient.unit.rawValue
                let scaledQuantity = ingredient.quantity.map { $0 * scale }

                if var existing = merged[key] {
                    existing.quantity = add(existing.quantity, scaledQuantity)
                    merged[key] = existing
                } else {
                    merged[key] = Line(name: ingredient.name, quantity: scaledQuantity, unit: ingredient.unit)
                }
            }
        }

        return merged.values.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private func servingScale(for entry: MealPlanEntry, recipe: Recipe) -> Double {
        guard let override = entry.servingsOverride, recipe.servings > 0 else { return 1 }
        return Double(override) / Double(recipe.servings)
    }

    /// Adds two optional quantities. If either is absent the result is absent
    /// (we can't meaningfully total "to taste" + "2").
    private func add(_ lhs: Double?, _ rhs: Double?) -> Double? {
        guard let lhs, let rhs else { return nil }
        return lhs + rhs
    }
}
