import Foundation

/// Carries a recipe URL from a deep link (e.g. the Share extension opening
/// `foodtrend://import?url=…`) into the UI, so the Recipes tab can open the
/// importer pre-filled.
@MainActor
@Observable
final class ImportRouter {
    /// A recipe URL waiting to be imported, or `nil` when there's nothing pending.
    var pendingImportURL: String?

    /// Handles an incoming deep link, extracting the recipe URL if it's ours.
    func handle(_ url: URL) {
        guard url.scheme?.caseInsensitiveCompare("foodtrend") == .orderedSame,
              url.host?.caseInsensitiveCompare("import") == .orderedSame,
              let value = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "url" })?.value,
              !value.isEmpty
        else { return }
        pendingImportURL = value
    }
}
