import Foundation
import FoundationModels

/// Wraps the on-device foundation model for the optional "generate a recipe
/// from my pantry" feature. The UI should gate on ``isAvailable`` and fall back
/// to local suggestions when the model isn't present.
@MainActor
@Observable
final class RecipeAI {
    enum Availability: Equatable {
        case available
        case unavailable(reason: String)
    }

    /// The last-read availability. Stored (rather than computed) so SwiftUI
    /// re-renders when ``refresh()`` picks up a change — the on-device model can
    /// finish downloading in the background after the app has launched.
    private(set) var availability: Availability

    init() {
        availability = Self.describe(SystemLanguageModel.default.availability)
    }

    /// Re-reads the system model's availability. Call on view appearance or when
    /// the user asks to check again, so a stale "not ready" reading can recover.
    func refresh() {
        availability = Self.describe(SystemLanguageModel.default.availability)
    }

    var isAvailable: Bool { availability == .available }

    private static func describe(_ raw: SystemLanguageModel.Availability) -> Availability {
        switch raw {
        case .available:
            return .available
        case .unavailable(.deviceNotEligible):
            return .unavailable(reason: "This device doesn't support Apple Intelligence.")
        case .unavailable(.appleIntelligenceNotEnabled):
            return .unavailable(reason: "Turn on Apple Intelligence in Settings to generate recipes.")
        case .unavailable(.modelNotReady):
            return .unavailable(reason: "The on-device model is still getting ready. Try again shortly.")
        case .unavailable:
            return .unavailable(reason: "On-device recipe generation isn't available right now.")
        }
    }

    /// Ask the on-device model for a single recipe built around the given
    /// ingredients. The prompt is kept short and specific per Apple's guidance
    /// for the smaller on-device model.
    func generateRecipe(fromPantry ingredients: [String]) async throws -> GeneratedRecipe {
        let session = LanguageModelSession(
            instructions: """
            You are a practical home cook. Create one simple recipe that mostly \
            uses the ingredients the person already has. Keep it quick and realistic. \
            Assume common staples (salt, pepper, oil, water) are always available.
            """
        )

        let list = ingredients.joined(separator: ", ")
        let response = try await session.respond(
            to: "Create one recipe using these ingredients: \(list).",
            generating: GeneratedRecipe.self
        )
        return response.content
    }
}
