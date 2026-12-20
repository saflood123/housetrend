import Foundation

/// A recipe origin cycled through by the corner flag. `name == nil` means all.
/// Shared by the Recipes list and the Cook suggestions so they stay in sync.
struct RecipeOrigin {
    let name: String?
    let flag: String

    static let all: [RecipeOrigin] = [
        RecipeOrigin(name: nil, flag: "🌍"),
        RecipeOrigin(name: "British", flag: "🇬🇧"),
        RecipeOrigin(name: "Italian", flag: "🇮🇹"),
        RecipeOrigin(name: "Greek", flag: "🇬🇷"),
        RecipeOrigin(name: "Turkish", flag: "🇹🇷"),
        RecipeOrigin(name: "Indian", flag: "🇮🇳"),
        RecipeOrigin(name: "Thai", flag: "🇹🇭")
    ]

    /// Cuisine tags owned by the flag, so they're excluded from tag chip rows.
    static let cuisineTags: Set<String> = ["British", "Italian", "Greek", "Turkish", "Indian", "Thai"]
}
