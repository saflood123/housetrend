import Foundation

/// Best-effort parser that splits a free-text ingredient line such as
/// "200 g plain flour", "1½ cups sugar", or "2 large eggs" into a quantity,
/// unit, and name. Used when importing recipes; the user can still correct it.
enum IngredientParser {
    struct Parsed: Equatable {
        var quantity: Double?
        var unit: IngredientUnit
        var name: String
    }

    static func parse(_ raw: String) -> Parsed {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return Parsed(quantity: nil, unit: .piece, name: raw) }

        // "to taste" is a unit of its own, with no number.
        if trimmed.range(of: "to taste", options: .caseInsensitive) != nil {
            let name = trimmed.replacingOccurrences(of: "to taste", with: "", options: .caseInsensitive)
                .trimmingCharacters(in: CharacterSet(charactersIn: " ,"))
            return Parsed(quantity: nil, unit: .toTaste, name: name.isEmpty ? trimmed : name)
        }

        var tokens = trimmed.split(separator: " ").map(String.init)

        // Leading quantity: sum consecutive numeric tokens so "1 1/2" reads as 1.5.
        var quantity: Double?
        while let first = tokens.first, let value = numericValue(first) {
            quantity = (quantity ?? 0) + value
            tokens.removeFirst()
        }

        // Optional unit word right after the quantity.
        var unit: IngredientUnit = .piece
        if quantity != nil, let first = tokens.first {
            let key = first.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".,"))
            if let mapped = unitMap[key] {
                unit = mapped
                tokens.removeFirst()
            }
        }

        // A dangling "of" ("2 cups of sugar") reads better dropped.
        if tokens.first?.lowercased() == "of" {
            tokens.removeFirst()
        }

        let name = tokens.joined(separator: " ").trimmingCharacters(in: .whitespaces)
        return Parsed(quantity: quantity, unit: unit, name: name.isEmpty ? trimmed : name)
    }

    /// Numeric value of a single token: integers, decimals, "1/2", unicode
    /// fractions like "½" or "1½", and the start of ranges like "2-3".
    private static func numericValue(_ token: String) -> Double? {
        // For a range, use the lower bound.
        let base = token.split(whereSeparator: { $0 == "-" || $0 == "–" }).first.map(String.init) ?? token

        if let last = base.last, let fraction = unicodeFractions[last] {
            let prefix = String(base.dropLast())
            if prefix.isEmpty { return fraction }
            if let whole = Double(prefix) { return whole + fraction }
            return nil
        }
        if base.contains("/") {
            let parts = base.split(separator: "/")
            if parts.count == 2, let n = Double(parts[0]), let d = Double(parts[1]), d != 0 {
                return n / d
            }
            return nil
        }
        return Double(base)
    }

    private static let unicodeFractions: [Character: Double] = [
        "½": 0.5, "⅓": 1.0 / 3, "⅔": 2.0 / 3, "¼": 0.25, "¾": 0.75,
        "⅕": 0.2, "⅖": 0.4, "⅗": 0.6, "⅘": 0.8,
        "⅛": 0.125, "⅜": 0.375, "⅝": 0.625, "⅞": 0.875
    ]

    private static let unitMap: [String: IngredientUnit] = [
        "g": .gram, "gram": .gram, "grams": .gram, "gm": .gram, "gms": .gram,
        "kg": .kilogram, "kilo": .kilogram, "kilos": .kilogram, "kilogram": .kilogram, "kilograms": .kilogram,
        "ml": .milliliter, "milliliter": .milliliter, "millilitre": .milliliter, "milliliters": .milliliter, "millilitres": .milliliter,
        "l": .liter, "liter": .liter, "litre": .liter, "liters": .liter, "litres": .liter,
        "tsp": .teaspoon, "teaspoon": .teaspoon, "teaspoons": .teaspoon,
        "tbsp": .tablespoon, "tbs": .tablespoon, "tablespoon": .tablespoon, "tablespoons": .tablespoon,
        "cup": .cup, "cups": .cup,
        "pinch": .pinch, "pinches": .pinch
    ]
}
