import Foundation
import Vision

/// Detects likely food items in a photo using on-device Vision: image
/// classification for whole foods plus OCR of packaging text, filtered to a
/// known food vocabulary so the results stay relevant. Entirely on-device.
struct FridgeVision {
    /// Returns a de-duplicated list of food names detected in the image.
    func detectFoods(in imageData: Data) async -> [String] {
        async let classified = classify(imageData)
        async let fromText = readText(imageData)
        return dedupe(await classified + fromText)
    }

    private func classify(_ data: Data) async -> [String] {
        let request = ClassifyImageRequest()
        guard let results = try? await request.perform(on: data) else { return [] }
        return results
            // High-recall filter — we tolerate false positives because the user
            // confirms, and the vocabulary match throws out non-food labels.
            .filter { $0.hasMinimumPrecision(0.1, forRecall: 0.6) }
            .compactMap { Vocabulary.match($0.identifier) }
    }

    private func readText(_ data: Data) async -> [String] {
        var request = RecognizeTextRequest()
        request.usesLanguageCorrection = true
        guard let results = try? await request.perform(on: data) else { return [] }
        return results.compactMap { observation in
            observation.topCandidates(1).first.flatMap { Vocabulary.matchInText($0.string) }
        }
    }

    private func dedupe(_ names: [String]) -> [String] {
        var seen = Set<String>()
        return names.filter { seen.insert($0.lowercased()).inserted }
    }
}

/// A curated list of common foods we can recognise, used to turn noisy Vision
/// labels and OCR text into clean pantry items.
private enum Vocabulary {
    static let foods: [String] = [
        "Apples", "Bananas", "Oranges", "Lemons", "Limes", "Strawberries", "Blueberries",
        "Grapes", "Pears", "Peaches", "Avocado", "Tomatoes", "Potatoes", "Onions", "Garlic",
        "Carrots", "Peppers", "Broccoli", "Cauliflower", "Spinach", "Lettuce", "Cucumber",
        "Courgette", "Mushrooms", "Corn", "Peas", "Green beans", "Eggs", "Butter", "Milk",
        "Cheese", "Yoghurt", "Cream", "Chicken", "Beef", "Pork", "Bacon", "Sausages",
        "Salmon", "Tuna", "Prawns", "Tofu", "Rice", "Pasta", "Bread", "Flour", "Oats",
        "Noodles", "Cereal", "Beans", "Chickpeas", "Lentils", "Olive oil", "Soy sauce",
        "Ketchup", "Mustard", "Mayonnaise", "Honey", "Jam", "Orange juice", "Apple juice",
        "Chocolate"
    ]

    private static let index: [String: String] = {
        var map: [String: String] = [:]
        for food in foods {
            map[SuggestionEngine.normalize(food)] = food
        }
        return map
    }()

    /// Matches a classification identifier (e.g. "banana") to a food name.
    static func match(_ identifier: String) -> String? {
        index[SuggestionEngine.normalize(identifier)]
    }

    /// Scans a line of OCR text for any known food word.
    static func matchInText(_ line: String) -> String? {
        for word in line.lowercased().split(whereSeparator: { !$0.isLetter }) {
            if let hit = index[SuggestionEngine.normalize(String(word))] { return hit }
        }
        return nil
    }
}
