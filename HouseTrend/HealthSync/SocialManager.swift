import Combine
import Foundation
import SwiftUI

// MARK: - Models

struct FeedItem: Identifiable, Decodable {
    var id: String { feedId }
    let feedId: String
    let userId: String
    let displayName: String
    let activityType: String
    let distanceKm: Double
    let durationMin: Double
    let avgWatts: Int
    let sharedAt: Date

    enum CodingKeys: String, CodingKey {
        case feedId       = "feed_id"
        case userId       = "user_id"
        case displayName  = "display_name"
        case activityType = "activity_type"
        case distanceKm   = "distance_km"
        case durationMin  = "duration_min"
        case avgWatts     = "avg_watts"
        case sharedAt     = "shared_at"
    }

    /// Shown in place of a genuinely empty feed (new accounts with no friends/activity
    /// yet), so the Feed tab is never blank — including for App Review, since a reviewer
    /// account has no friends to generate real content.
    static let sampleFeed: [FeedItem] = [
        FeedItem(feedId: "sample-1", userId: "sample-user-1", displayName: "Jamie",
                 activityType: "running", distanceKm: 5.2, durationMin: 28, avgWatts: 0,
                 sharedAt: Date().addingTimeInterval(-3600 * 5)),
        FeedItem(feedId: "sample-2", userId: "sample-user-2", displayName: "Priya",
                 activityType: "cycling", distanceKm: 32.4, durationMin: 68, avgWatts: 185,
                 sharedAt: Date().addingTimeInterval(-3600 * 26)),
        FeedItem(feedId: "sample-3", userId: "sample-user-3", displayName: "Sam",
                 activityType: "swimming", distanceKm: 1.5, durationMin: 35, avgWatts: 0,
                 sharedAt: Date().addingTimeInterval(-3600 * 50)),
        FeedItem(feedId: "sample-4", userId: "sample-user-1", displayName: "Jamie",
                 activityType: "gym", distanceKm: 0, durationMin: 52, avgWatts: 0,
                 sharedAt: Date().addingTimeInterval(-3600 * 74)),
    ]
}

struct Friend: Identifiable, Decodable {
    var id: String { userId }
    let userId: String
    let displayName: String
    let status: String       // "accepted" | "pending"
    let initiatedBy: String

    enum CodingKeys: String, CodingKey {
        case userId      = "user_id"
        case displayName = "display_name"
        case status
        case initiatedBy = "initiated_by"
    }
}

struct UserProfile: Identifiable, Decodable {
    var id: String { userId }
    let userId: String
    let displayName: String

    enum CodingKeys: String, CodingKey {
        case userId      = "user_id"
        case displayName = "display_name"
    }
}

// MARK: - SocialManager

@MainActor
final class SocialManager: ObservableObject {

    @Published var friends:         [Friend] = []
    @Published var pendingReceived: [Friend] = []   // requests I need to act on
    @Published var pendingSent:     [Friend] = []   // requests I've sent
    @Published var feed:            [FeedItem] = []
    @Published var isLoading = false
    @Published var isFeedLoading = false
    @Published var errorMessage: String?

    @AppStorage("socialAPIURL") var apiURL: String = Config.socialAPI

    private let keychainService = "com.sflood.myDay.HealthSync"
    private let sessionKey      = "socialSessionToken"

    // MARK: - Session token (keychain)

    var sessionToken: String? {
        get { keychainRead(key: sessionKey) }
        set {
            if let v = newValue { keychainWrite(key: sessionKey, value: v) }
            else { keychainDelete(key: sessionKey) }
        }
    }

    /// Call once after Sign in with Apple with the fresh identity token.
    func exchangeAppleJWT(_ jwt: String) async {
        guard !apiURL.isEmpty else { return }
        guard let url = URL(string: "\(apiURL)/auth/session") else { return }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["apple_jwt": jwt])
        req.timeoutInterval = 15

        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            guard (response as? HTTPURLResponse)?.statusCode == 200,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let token = json["session_token"] as? String
            else { return }
            sessionToken = token
        } catch {
            // Silently fail — social features will be unavailable until next sign-in.
        }
    }

    // MARK: - Registration

    func register(displayName: String, email: String?, deviceToken: String?) async {
        guard !apiURL.isEmpty, let token = sessionToken else { return }
        guard let url = URL(string: "\(apiURL)/users/register") else { return }

        var body: [String: Any] = ["display_name": displayName]
        if let dt = deviceToken { body["device_token"] = dt }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        req.timeoutInterval = 15

        _ = try? await URLSession.shared.data(for: req)
    }

    // MARK: - Friend list

    func loadFriends() async {
        guard !apiURL.isEmpty, let token = sessionToken else { return }
        guard let url = URL(string: "\(apiURL)/friends") else { return }

        isLoading = true
        defer { isLoading = false }

        var req = URLRequest(url: url)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.timeoutInterval = 15

        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { return }
            let all = try JSONDecoder().decode([Friend].self, from: data)
            friends         = all.filter { $0.status == "accepted" }
            pendingReceived = all.filter { $0.status == "pending" && $0.initiatedBy != currentUserId() }
            pendingSent     = all.filter { $0.status == "pending" && $0.initiatedBy == currentUserId() }
        } catch {
            errorMessage = "Could not load friends"
        }
    }

    // MARK: - User search

    func searchUsers(query: String) async -> [UserProfile] {
        guard !apiURL.isEmpty, let token = sessionToken, !query.isEmpty else { return [] }
        let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? query
        guard let url = URL(string: "\(apiURL)/users/search?query=\(encoded)") else { return [] }

        var req = URLRequest(url: url)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.timeoutInterval = 15

        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { return [] }
            return try JSONDecoder().decode([UserProfile].self, from: data)
        } catch {
            return []
        }
    }

    // MARK: - Friend actions

    func sendRequest(toUserId: String) async {
        guard let token = sessionToken,
              let url = URL(string: "\(apiURL)/friends") else { return }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["friend_id": toUserId])
        req.timeoutInterval = 15

        _ = try? await URLSession.shared.data(for: req)
        await loadFriends()
    }

    func acceptRequest(fromUserId: String) async {
        guard let token = sessionToken,
              let url = URL(string: "\(apiURL)/friends/\(fromUserId)/accept") else { return }

        var req = URLRequest(url: url)
        req.httpMethod = "PUT"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.timeoutInterval = 15

        _ = try? await URLSession.shared.data(for: req)
        await loadFriends()
    }

    func removeFriend(userId: String) async {
        guard let token = sessionToken,
              let url = URL(string: "\(apiURL)/friends/\(userId)") else { return }

        var req = URLRequest(url: url)
        req.httpMethod = "DELETE"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.timeoutInterval = 15

        _ = try? await URLSession.shared.data(for: req)
        await loadFriends()
    }

    // MARK: - Share Zwift ride

    func shareRide(_ activity: ZwiftActivity, toFriendIds: [String]) async -> Bool {
        guard let token = sessionToken,
              let url = URL(string: "\(apiURL)/zwift/share") else { return false }

        let body: [String: Any] = [
            "friend_ids":   toFriendIds,
            "activity_id":  activity.activityId,
            "distance_km":  activity.distanceKm,
            "duration_min": activity.durationMin,
            "avg_watts":    activity.avgWatts,
        ]

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        req.timeoutInterval = 15

        do {
            let (_, response) = try await URLSession.shared.data(for: req)
            return (response as? HTTPURLResponse)?.statusCode == 200
        } catch {
            return false
        }
    }

    // MARK: - Post Activity to Feed

    func postActivity(activityType: String, distanceKm: Double, durationMin: Double, avgWatts: Int = 0) async {
        guard !apiURL.isEmpty, let token = sessionToken,
              let url = URL(string: "\(apiURL)/feed") else { return }

        let body: [String: Any] = [
            "activity_type": activityType,
            "distance_km": distanceKm,
            "duration_min": durationMin,
            "avg_watts": avgWatts,
        ]

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        req.timeoutInterval = 15

        _ = try? await URLSession.shared.data(for: req)
        await fetchFeed()
    }

    // MARK: - Activity Feed

    func fetchFeed() async {
        guard !apiURL.isEmpty, let token = sessionToken else { return }
        guard let url = URL(string: "\(apiURL)/feed") else { return }

        isFeedLoading = true
        defer { isFeedLoading = false }

        var req = URLRequest(url: url)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.timeoutInterval = 15

        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { return }
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            feed = try decoder.decode([FeedItem].self, from: data)
        } catch {
            print("[Feed] Error: \(error)")
        }
    }

    // MARK: - Account Deletion

    /// Permanently deletes the caller's account and all associated data (friends,
    /// feed posts, weight history, app-data backups) from the backend. Idempotent —
    /// matches the already-deployed `DELETE /account` Lambda route.
    func deleteAccount() async -> Bool {
        guard let token = sessionToken,
              let url = URL(string: "\(apiURL)/account") else { return false }

        var req = URLRequest(url: url)
        req.httpMethod = "DELETE"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.timeoutInterval = 15

        do {
            let (_, response) = try await URLSession.shared.data(for: req)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { return false }
            sessionToken    = nil
            friends         = []
            pendingReceived = []
            pendingSent     = []
            feed            = []
            return true
        } catch {
            return false
        }
    }

    // MARK: - Feature Requests

    func submitFeatureRequest(title: String, description: String, category: String) async -> Bool {
        guard !apiURL.isEmpty else {
            print("[Features] apiURL is empty")
            return false
        }
        guard let token = sessionToken else {
            print("[Features] No session token")
            return false
        }
        guard let url = URL(string: "\(apiURL)/features") else {
            print("[Features] Invalid URL: \(apiURL)/features")
            return false
        }

        print("[Features] POST \(url)")

        let body: [String: Any] = [
            "title": title,
            "description": description,
            "category": category,
        ]

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        req.timeoutInterval = 15

        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let responseBody = String(data: data, encoding: .utf8) ?? ""
            print("[Features] Response \(status): \(responseBody)")
            return status == 200
        } catch {
            print("[Features] Error: \(error)")
            return false
        }
    }

    // MARK: - Helpers

    private func currentUserId() -> String {
        // Derive from the stored session token's sub claim (no network needed).
        guard let token = sessionToken,
              let payload = decodeJWTPayload(token),
              let sub = payload["sub"] as? String
        else { return "" }
        return sub
    }

    private func decodeJWTPayload(_ token: String) -> [String: Any]? {
        let parts = token.split(separator: ".")
        guard parts.count == 3 else { return nil }
        var base64 = String(parts[1])
        let remainder = base64.count % 4
        if remainder > 0 { base64 += String(repeating: "=", count: 4 - remainder) }
        guard let data = Data(base64Encoded: base64) else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    // MARK: - Keychain

    private func keychainWrite(key: String, value: String) {
        let data = Data(value.utf8)
        let del: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: keychainService, kSecAttrAccount: key]
        SecItemDelete(del as CFDictionary)
        let add: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: keychainService, kSecAttrAccount: key, kSecValueData: data, kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlock]
        SecItemAdd(add as CFDictionary, nil)
    }

    private func keychainRead(key: String) -> String? {
        let q: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: keychainService, kSecAttrAccount: key, kSecReturnData: true, kSecMatchLimit: kSecMatchLimitOne]
        var ref: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &ref) == errSecSuccess, let data = ref as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private func keychainDelete(key: String) {
        let q: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: keychainService, kSecAttrAccount: key]
        SecItemDelete(q as CFDictionary)
    }
}
