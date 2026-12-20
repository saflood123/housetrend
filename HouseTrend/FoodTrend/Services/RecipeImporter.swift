import Foundation
import UIKit

/// A parsed recipe ready to seed the editor. Everything here is best-effort —
/// the user reviews and fixes it before saving.
struct RecipeDraft {
    var name: String = ""
    var summary: String = ""
    var servings: Int = 2
    var prepMinutes: Int = 0
    var cookMinutes: Int = 0
    var tags: [String] = []
    var ingredients: [String] = []
    var steps: [String] = []
    /// Downscaled JPEG of the recipe's photo, if the page published one.
    var imageData: Data?
}

/// Imports a recipe from a web page by reading the schema.org `Recipe` metadata
/// most cooking sites embed as JSON-LD. No scraping of visual layout — if a site
/// doesn't publish structured data, import simply fails cleanly.
struct RecipeImporter {
    enum ImportError: LocalizedError {
        case fetchFailed
        case noRecipeFound

        var errorDescription: String? {
            switch self {
            case .fetchFailed: return "Couldn't load that page."
            case .noRecipeFound: return "No recipe data found on that page."
            }
        }
    }

    var session: URLSession = .shared

    func importRecipe(from url: URL) async throws -> RecipeDraft {
        var request = URLRequest(url: url)
        request.setValue("Mozilla/5.0 (compatible; FoodTrend/1.0)", forHTTPHeaderField: "User-Agent")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw ImportError.fetchFailed
        }

        guard let http = response as? HTTPURLResponse, 200..<300 ~= http.statusCode else {
            throw ImportError.fetchFailed
        }
        guard let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
            throw ImportError.fetchFailed
        }
        guard let recipeObject = Self.findRecipeObject(in: html) else {
            throw ImportError.noRecipeFound
        }
        var draft = Self.makeDraft(from: recipeObject)
        if let imageURL = Self.imageURL(from: recipeObject["image"], base: url) {
            draft.imageData = await fetchImageData(imageURL)
        }
        return draft
    }

    /// Fetches and downscales a recipe image. Failures are non-fatal — the
    /// recipe still imports without a photo.
    private func fetchImageData(_ url: URL) async -> Data? {
        var request = URLRequest(url: url)
        request.setValue("Mozilla/5.0 (compatible; FoodTrend/1.0)", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse, 200..<300 ~= http.statusCode else {
            return nil
        }
        return Self.downscale(data)
    }

    /// Pulls the first usable image URL from a JSON-LD `image` value, which may
    /// be a string, an array, or an `ImageObject` with a `url`.
    private static func imageURL(from value: Any?, base: URL) -> URL? {
        func firstString(_ v: Any?) -> String? {
            if let s = v as? String { return s }
            if let array = v as? [Any] { return array.lazy.compactMap { firstString($0) }.first }
            if let dict = v as? [String: Any] { return firstString(dict["url"]) }
            return nil
        }
        guard let string = firstString(value) else { return nil }
        return URL(string: string, relativeTo: base)?.absoluteURL
    }

    /// Resizes an image to at most `maxDimension` on its longest side and
    /// re-encodes it as JPEG, to keep the stored data small.
    private static func downscale(_ data: Data, maxDimension: CGFloat = 1200) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        let longest = max(image.size.width, image.size.height)
        guard longest > maxDimension else {
            return image.jpegData(compressionQuality: 0.8) ?? data
        }
        let scale = maxDimension / longest
        let newSize = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let renderer = UIGraphicsImageRenderer(size: newSize)
        let resized = renderer.image { _ in image.draw(in: CGRect(origin: .zero, size: newSize)) }
        return resized.jpegData(compressionQuality: 0.8)
    }

    // MARK: - JSON-LD extraction

    /// Finds the first schema.org Recipe object among the page's JSON-LD blocks.
    private static func findRecipeObject(in html: String) -> [String: Any]? {
        for json in jsonLDBlocks(in: html) {
            if let recipe = recipe(in: json) { return recipe }
        }
        return nil
    }

    /// Parses each `<script type="application/ld+json">` block into JSON.
    private static func jsonLDBlocks(in html: String) -> [Any] {
        let pattern = "<script[^>]*type=[\"']application/ld\\+json[\"'][^>]*>(.*?)</script>"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]) else {
            return []
        }
        var results: [Any] = []
        let range = NSRange(html.startIndex..., in: html)
        for match in regex.matches(in: html, range: range) {
            guard match.numberOfRanges > 1, let r = Range(match.range(at: 1), in: html) else { continue }
            let jsonText = String(html[r]).trimmingCharacters(in: .whitespacesAndNewlines)
            if let data = jsonText.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: data) {
                results.append(obj)
            }
        }
        return results
    }

    /// Recursively searches a JSON-LD value for an object whose @type is Recipe.
    private static func recipe(in json: Any) -> [String: Any]? {
        if let array = json as? [Any] {
            for item in array {
                if let found = recipe(in: item) { return found }
            }
        } else if let dict = json as? [String: Any] {
            if typeContains(dict["@type"], "Recipe") { return dict }
            if let graph = dict["@graph"] { return recipe(in: graph) }
        }
        return nil
    }

    private static func typeContains(_ type: Any?, _ wanted: String) -> Bool {
        if let s = type as? String { return s.caseInsensitiveCompare(wanted) == .orderedSame }
        if let arr = type as? [Any] {
            return arr.contains { ($0 as? String)?.caseInsensitiveCompare(wanted) == .orderedSame }
        }
        return false
    }

    // MARK: - Mapping

    private static func makeDraft(from recipe: [String: Any]) -> RecipeDraft {
        var draft = RecipeDraft()
        draft.name = string(recipe["name"]) ?? "Imported recipe"
        draft.summary = string(recipe["description"]) ?? ""
        if let servings = servings(recipe["recipeYield"]) { draft.servings = servings }
        draft.prepMinutes = minutes(recipe["prepTime"]) ?? 0
        draft.cookMinutes = minutes(recipe["cookTime"]) ?? 0
        draft.tags = tags(recipe["keywords"]) + tags(recipe["recipeCategory"])
        draft.ingredients = strings(recipe["recipeIngredient"])
        draft.steps = instructions(recipe["recipeInstructions"])
        return draft
    }

    private static func string(_ value: Any?) -> String? {
        guard let s = value as? String else { return nil }
        return decodeEntities(stripTags(s)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func strings(_ value: Any?) -> [String] {
        if let arr = value as? [Any] {
            return arr.compactMap { string($0) }.filter { !$0.isEmpty }
        }
        if let one = string(value) { return [one] }
        return []
    }

    private static func tags(_ value: Any?) -> [String] {
        if let s = value as? String {
            return s.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        }
        if let arr = value as? [Any] {
            return arr.compactMap { $0 as? String }.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        }
        return []
    }

    private static func servings(_ value: Any?) -> Int? {
        if let n = value as? Int { return n }
        if let d = value as? Double { return Int(d) }
        if let s = value as? String {
            let digits = s.prefix { $0.isNumber }
            return Int(digits)
        }
        if let arr = value as? [Any] { return arr.lazy.compactMap { servings($0) }.first }
        return nil
    }

    private static func instructions(_ value: Any?) -> [String] {
        var steps: [String] = []
        func handle(_ v: Any) {
            if let s = v as? String {
                let text = decodeEntities(stripTags(s)).trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty { steps.append(text) }
            } else if let dict = v as? [String: Any] {
                if typeContains(dict["@type"], "HowToSection"), let list = dict["itemListElement"] {
                    handle(list)
                } else if let text = dict["text"] as? String {
                    let t = decodeEntities(stripTags(text)).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !t.isEmpty { steps.append(t) }
                }
            } else if let arr = v as? [Any] {
                for item in arr { handle(item) }
            }
        }
        if let value { handle(value) }
        return steps
    }

    private static func minutes(_ value: Any?) -> Int? {
        if let s = value as? String { return parseDuration(s) }
        if let arr = value as? [Any] { return arr.lazy.compactMap { minutes($0) }.first }
        return nil
    }

    /// Parses an ISO 8601 duration like "PT1H30M" into total minutes.
    private static func parseDuration(_ s: String) -> Int? {
        let pattern = "^P(?:([0-9]+)D)?(?:T(?:([0-9]+)H)?(?:([0-9]+)M)?(?:([0-9]+)S)?)?$"
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else {
            return nil
        }
        func group(_ i: Int) -> Int {
            guard let r = Range(match.range(at: i), in: s) else { return 0 }
            return Int(s[r]) ?? 0
        }
        let total = group(1) * 24 * 60 + group(2) * 60 + group(3)
        return total > 0 ? total : nil
    }

    // MARK: - HTML helpers

    private static func stripTags(_ s: String) -> String {
        s.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
    }

    private static func decodeEntities(_ s: String) -> String {
        var result = s
        let named = [
            "&amp;": "&", "&quot;": "\"", "&#39;": "'", "&apos;": "'",
            "&lt;": "<", "&gt;": ">", "&nbsp;": " ",
            "&rsquo;": "’", "&lsquo;": "‘", "&ldquo;": "“", "&rdquo;": "”",
            "&frac12;": "½", "&frac14;": "¼", "&frac34;": "¾", "&deg;": "°"
        ]
        for (entity, replacement) in named {
            result = result.replacingOccurrences(of: entity, with: replacement)
        }
        return decodeNumericEntities(result)
    }

    private static func decodeNumericEntities(_ s: String) -> String {
        guard s.contains("&#"), let regex = try? NSRegularExpression(pattern: "&#(x?[0-9A-Fa-f]+);") else {
            return s
        }
        var result = s
        let matches = regex.matches(in: result, range: NSRange(result.startIndex..., in: result))
        for match in matches.reversed() {
            guard let whole = Range(match.range, in: result),
                  let tokenRange = Range(match.range(at: 1), in: result) else { continue }
            let token = result[tokenRange]
            let value: UInt32?
            if token.first == "x" || token.first == "X" {
                value = UInt32(token.dropFirst(), radix: 16)
            } else {
                value = UInt32(token)
            }
            if let value, let scalar = Unicode.Scalar(value) {
                result.replaceSubrange(whole, with: String(scalar))
            }
        }
        return result
    }
}
