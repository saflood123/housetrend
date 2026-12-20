import Foundation

/// One ranked recipe suggestion against the current pantry.
struct RecipeSuggestion: Identifiable {
    let recipe: Recipe
    let haveCount: Int
    let totalCount: Int
    /// Ingredient names the recipe needs that aren't in the pantry.
    let missing: [String]

    var id: UUID { recipe.id }
    var canMakeNow: Bool { missing.isEmpty }
}

/// Pure, deterministic local ranking: score each recipe by how many of its
/// ingredients the user already has. No network, no model — this is the
/// always-works baseline behind the "cook from your pantry" feature.
struct SuggestionEngine {
    func suggestions(for recipes: [Recipe], pantry: [PantryItem]) -> [RecipeSuggestion] {
        let have = Set(pantry.map { Self.normalize($0.name) })

        return recipes
            .map { recipe -> RecipeSuggestion in
                let missing = (recipe.ingredients ?? [])
                    .filter { !have.contains(Self.normalize($0.name)) && !Self.isStaple($0.name) }
                    .map(\.name)
                let total = (recipe.ingredients ?? []).count
                return RecipeSuggestion(
                    recipe: recipe,
                    haveCount: total - missing.count,
                    totalCount: total,
                    missing: missing
                )
            }
            .sorted { lhs, rhs in
                if lhs.missing.count != rhs.missing.count {
                    return lhs.missing.count < rhs.missing.count
                }
                return lhs.haveCount > rhs.haveCount
            }
    }

    /// Common staples assumed to always be on hand, so a recipe that lists them
    /// still counts as makeable from the pantry. Mirrors the assumption the AI
    /// generator makes in ``RecipeAI``.
    private static let staples: Set<String> = [
        "salt", "pepper", "black pepper", "oil", "olive oil",
        "vegetable oil", "cooking oil", "water"
    ]

    /// Whether an ingredient name is a pantry staple we treat as always present.
    static func isStaple(_ raw: String) -> Bool {
        staples.contains(normalize(raw))
    }

    /// Loose name matching so "Eggs" in the pantry satisfies "egg" in a recipe.
    static func normalize(_ raw: String) -> String {
        var s = raw.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasSuffix("es") { s = String(s.dropLast(2)) }
        else if s.hasSuffix("s") { s = String(s.dropLast()) }
        return s
    }
}
