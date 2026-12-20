import Foundation
import SwiftData

// MARK: - Shared enums

/// A coarse unit for an ingredient quantity. Kept deliberately small so the
/// shopping-list aggregator can reason about which quantities are addable.
enum IngredientUnit: String, Codable, CaseIterable, Identifiable {
    case piece
    case gram
    case kilogram
    case milliliter
    case liter
    case teaspoon
    case tablespoon
    case cup
    case pinch
    case toTaste

    var id: String { rawValue }

    var shortLabel: String {
        switch self {
        case .piece: return ""
        case .gram: return "g"
        case .kilogram: return "kg"
        case .milliliter: return "ml"
        case .liter: return "L"
        case .teaspoon: return "tsp"
        case .tablespoon: return "tbsp"
        case .cup: return "cup"
        case .pinch: return "pinch"
        case .toTaste: return "to taste"
        }
    }
}

/// Which meal a planned recipe is assigned to on a given day.
enum MealType: String, Codable, CaseIterable, Identifiable {
    case breakfast
    case lunch
    case dinner
    case snack

    var id: String { rawValue }

    var title: String { rawValue.capitalized }
}

// MARK: - Recipe

@Model
final class Recipe {
    var id: UUID = UUID()
    var name: String = ""
    var summary: String = ""
    var imageData: Data?
    /// Remote image (e.g. Wikimedia Commons / TheMealDB) loaded on demand when
    /// there's no local `imageData`.
    var imageURL: String?
    var servings: Int = 2
    var prepMinutes: Int = 0
    var cookMinutes: Int = 0
    var tags: [String] = []
    var steps: [String] = []
    var isFavorite: Bool = false
    /// `true` when the user authored the recipe themselves.
    var isUserCreated: Bool = false
    /// `true` when the recipe came from on-device AI generation.
    var isGenerated: Bool = false
    var createdAt: Date = Date.now

    // CloudKit-synced SwiftData requires to-many relationships to be optional —
    // callers read via `recipe.ingredients ?? []` rather than a non-optional array.
    @Relationship(deleteRule: .cascade, inverse: \RecipeIngredient.recipe)
    var ingredients: [RecipeIngredient]? = []

    /// Inverse side of `MealPlanEntry.recipe` — CloudKit requires every
    /// relationship to declare its inverse explicitly.
    @Relationship(deleteRule: .nullify, inverse: \MealPlanEntry.recipe)
    var mealPlanEntries: [MealPlanEntry]? = []

    init(
        id: UUID = UUID(),
        name: String,
        summary: String = "",
        imageData: Data? = nil,
        imageURL: String? = nil,
        servings: Int = 2,
        prepMinutes: Int = 0,
        cookMinutes: Int = 0,
        tags: [String] = [],
        steps: [String] = [],
        isFavorite: Bool = false,
        isUserCreated: Bool = false,
        isGenerated: Bool = false,
        createdAt: Date = .now,
        ingredients: [RecipeIngredient] = []
    ) {
        self.id = id
        self.name = name
        self.summary = summary
        self.imageData = imageData
        self.imageURL = imageURL
        self.servings = servings
        self.prepMinutes = prepMinutes
        self.cookMinutes = cookMinutes
        self.tags = tags
        self.steps = steps
        self.isFavorite = isFavorite
        self.isUserCreated = isUserCreated
        self.isGenerated = isGenerated
        self.createdAt = createdAt
        self.ingredients = ingredients
    }

    var totalMinutes: Int { prepMinutes + cookMinutes }
}

@Model
final class RecipeIngredient {
    var name: String = ""
    var quantity: Double?
    var unit: IngredientUnit = IngredientUnit.piece
    var recipe: Recipe?

    init(name: String, quantity: Double? = nil, unit: IngredientUnit = .piece) {
        self.name = name
        self.quantity = quantity
        self.unit = unit
    }

    /// A human-readable "2 cup flour" style label.
    var displayText: String {
        var parts: [String] = []
        if let quantity {
            parts.append(Self.formatQuantity(quantity))
        }
        let short = unit.shortLabel
        if !short.isEmpty {
            parts.append(short)
        }
        parts.append(name)
        return parts.joined(separator: " ")
    }

    static func formatQuantity(_ value: Double) -> String {
        if value == value.rounded() {
            return String(Int(value))
        }
        return String(format: "%.2g", value)
    }
}

// MARK: - Pantry

@Model
final class PantryItem {
    var id: UUID = UUID()
    var name: String = ""
    var quantity: Double?
    var unit: IngredientUnit = IngredientUnit.piece
    var addedAt: Date = Date.now

    init(id: UUID = UUID(), name: String, quantity: Double? = nil, unit: IngredientUnit = .piece, addedAt: Date = .now) {
        self.id = id
        self.name = name
        self.quantity = quantity
        self.unit = unit
        self.addedAt = addedAt
    }
}

// MARK: - Custom quick-add foods

/// A user-defined food added to the quick-add checklist, remembered per category.
@Model
final class CustomFood {
    var id: UUID = UUID()
    var name: String = ""
    var category: String = ""
    var createdAt: Date = Date.now

    init(id: UUID = UUID(), name: String, category: String, createdAt: Date = .now) {
        self.id = id
        self.name = name
        self.category = category
        self.createdAt = createdAt
    }
}

// MARK: - Meal plan

@Model
final class MealPlanEntry {
    var id: UUID = UUID()
    /// Normalized to the start of the day.
    var date: Date = Date.now
    var mealType: MealType = MealType.breakfast
    var recipe: Recipe?
    var servingsOverride: Int?

    init(id: UUID = UUID(), date: Date, mealType: MealType, recipe: Recipe?, servingsOverride: Int? = nil) {
        self.id = id
        self.date = Calendar.current.startOfDay(for: date)
        self.mealType = mealType
        self.recipe = recipe
        self.servingsOverride = servingsOverride
    }
}

// MARK: - Shopping list
//
// Named `FoodShoppingItem` (not `ShoppingItem`) because HouseTrend's own Tasks
// module already defines an unrelated `ShoppingItem` struct for its manual
// checklist feature.

@Model
final class FoodShoppingItem {
    var id: UUID = UUID()
    var name: String = ""
    var quantity: Double?
    var unit: IngredientUnit = IngredientUnit.piece
    var isChecked: Bool = false
    /// `true` when the user added this by hand rather than it being generated
    /// from the meal plan.
    var isManual: Bool = false
    var sortIndex: Int = 0

    init(id: UUID = UUID(), name: String, quantity: Double? = nil, unit: IngredientUnit = .piece, isChecked: Bool = false, isManual: Bool = false, sortIndex: Int = 0) {
        self.id = id
        self.name = name
        self.quantity = quantity
        self.unit = unit
        self.isChecked = isChecked
        self.isManual = isManual
        self.sortIndex = sortIndex
    }
}
