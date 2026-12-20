import Foundation
import FoundationModels

/// The structured shape the on-device model fills in when generating a recipe
/// from the user's pantry. This is only the AI's output format — when the user
/// chooses to keep a generated recipe it is converted into a real ``Recipe``.
@Generable
struct GeneratedRecipe: Equatable {
    @Guide(description: "A short, appetizing name for the dish")
    var name: String

    @Guide(description: "A single sentence describing the dish")
    var summary: String

    @Guide(description: "How many people this serves")
    var servings: Int

    @Guide(description: "Each ingredient as a short line, including a quantity, for example '2 eggs' or '100 g flour'")
    var ingredients: [String]

    @Guide(description: "Clear, ordered preparation steps")
    var steps: [String]
}

extension GeneratedRecipe {
    /// Converts the AI output into a persistable ``Recipe``. Ingredient lines are
    /// kept as free text (unit `.piece`) because the model returns prose rather
    /// than structured quantities.
    func makeRecipe() -> Recipe {
        Recipe(
            name: name,
            summary: summary,
            servings: max(1, servings),
            tags: ["AI"],
            steps: steps,
            isGenerated: true,
            ingredients: ingredients.map { RecipeIngredient(name: $0) }
        )
    }
}
