import Foundation
import SwiftData

/// Codable shape of the bundled `starter-recipes.json` file.
private struct StarterRecipe: Decodable {
    struct Ingredient: Decodable {
        let name: String
        let quantity: Double?
        let unit: String?
    }

    let name: String
    let summary: String
    let servings: Int
    let prepMinutes: Int
    let cookMinutes: Int
    let tags: [String]
    let steps: [String]
    let ingredients: [Ingredient]
    let imageURL: String?
}

enum SampleData {
    /// Bump when the starter set changes to top existing installs back up.
    private static let seedVersion = 11
    private static let seedVersionKey = "ft_starter_seed_version"

    /// Reconciles the store with the bundled starters: removes stale auto-seeded
    /// recipes (e.g. renamed ones) and inserts any that are missing. Runs once
    /// per ``seedVersion``. The user's own recipes, AI-generated ones, and
    /// anything favourited are always preserved.
    @MainActor
    static func seedIfNeeded(_ context: ModelContext) {
        guard UserDefaults.standard.integer(forKey: seedVersionKey) < seedVersion else { return }

        let starters = loadStarters()
        // If the bundle couldn't be read, don't mark as seeded — try again later.
        guard !starters.isEmpty else { return }

        let starterNames = Set(starters.map { $0.name.lowercased() })
        let all = (try? context.fetch(FetchDescriptor<Recipe>())) ?? []

        // Drop auto-seeded starters that are no longer in the set (e.g. renamed),
        // but keep the user's own, generated, and favourited recipes.
        for recipe in all where !recipe.isUserCreated && !recipe.isGenerated && !recipe.isFavorite
            && !starterNames.contains(recipe.name.lowercased()) {
            context.delete(recipe)
        }

        let existingByName = Dictionary(
            all.map { ($0.name.lowercased(), $0) }, uniquingKeysWith: { first, _ in first }
        )

        for starter in starters {
            if let existing = existingByName[starter.name.lowercased()] {
                // Refresh the photo on already-seeded recipes (so corrected URLs
                // propagate), unless the user added their own local photo.
                if existing.imageData == nil && !existing.isUserCreated {
                    existing.imageURL = starter.imageURL
                }
                continue
            }
            let recipe = Recipe(
                name: starter.name,
                summary: starter.summary,
                imageURL: starter.imageURL,
                servings: starter.servings,
                prepMinutes: starter.prepMinutes,
                cookMinutes: starter.cookMinutes,
                tags: starter.tags,
                steps: starter.steps,
                ingredients: starter.ingredients.map {
                    RecipeIngredient(
                        name: $0.name,
                        quantity: $0.quantity,
                        unit: $0.unit.flatMap(IngredientUnit.init(rawValue:)) ?? .piece
                    )
                }
            )
            context.insert(recipe)
        }
        try? context.save()
        UserDefaults.standard.set(seedVersion, forKey: seedVersionKey)
    }

    private static func loadStarters() -> [StarterRecipe] {
        guard let url = Bundle.main.url(forResource: "starter-recipes", withExtension: "json"),
              let data = try? Data(contentsOf: url) else {
            return []
        }
        return (try? JSONDecoder().decode([StarterRecipe].self, from: data)) ?? []
    }
}
