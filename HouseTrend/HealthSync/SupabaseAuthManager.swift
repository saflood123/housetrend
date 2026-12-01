import Combine
import Foundation

// MARK: - Supabase Auth Manager
//
// Exchanges the Apple identity token for a Supabase-verified session, so the
// Postgres RLS policies in supabase_schema.sql can check the real auth.uid()
// claim instead of trusting whatever `user_id` the client happens to send.
// Mirrors SocialManager's shape (own Keychain-backed token storage, exchanged
// once per real Apple sign-in) rather than sharing code with it, consistent
// with how this codebase already keeps one manager per backend.
//
// IMPORTANT: sign-in must be driven from AuthManager.onSignIn, not from
// AuthManager.checkCredentialState()'s silent revalidation path — the Apple
// identity token is only fresh (valid ~10 minutes) at the moment of an actual
// new Sign-in-with-Apple flow. SocialManager.exchangeAppleJWT follows the same
// rule for the same reason.
//
// Known limitation: if the Supabase refresh token is ever revoked or expires
// (long inactivity) while the Apple-side credential stays silently valid,
// onSignIn won't refire on its own to repair it — recovering needs a manual
// sign-out/sign-in. Low probability (Supabase refresh tokens don't expire from
// mere time, only long inactivity or explicit revocation), but a real gap.

@MainActor
class SupabaseAuthManager: ObservableObject {

    /// Supabase auth user UUID (auth.uid() on the Postgres side). Empty until signed in.
    @Published var userId: String = ""
    /// Current session access token, sent as the PostgREST Authorization bearer.
    @Published var accessToken: String = ""
    @Published var errorMessage: String?

    private var expiresAt: Date = .distantPast

    private let keychainService = "com.sflood.myDay.HealthSync"
    private let refreshTokenKey = "supabaseRefreshToken"

    private var refreshToken: String? {
        get { keychainRead(key: refreshTokenKey) }
        set {
            if let v = newValue { keychainWrite(key: refreshTokenKey, value: v) }
            else { keychainDelete(key: refreshTokenKey) }
        }
    }

    // MARK: - Sign In

    /// Call once, right after a fresh Sign in with Apple completes (AuthManager.onSignIn).
    func signIn(appleIdentityToken: String) async {
        print("[SupabaseAuth] Exchanging Apple identity token for a Supabase session…")
        guard let url = URL(string: "\(Config.supabaseURL)/auth/v1/token?grant_type=id_token") else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue(Config.supabaseAnonKey, forHTTPHeaderField: "apikey")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: [
            "provider": "apple",
            "id_token": appleIdentityToken,
        ])

        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            let status = (response as? HTTPURLResponse)?.statusCode ?? -1
            guard status == 200 else {
                let body = String(data: data, encoding: .utf8) ?? ""
                print("[SupabaseAuth] Sign-in failed (\(status)): \(body)")
                errorMessage = "Supabase sign-in failed: \(body)"
                return
            }
            applySession(from: data)
            print("[SupabaseAuth] Signed in — userId: \(userId)")
        } catch {
            print("[SupabaseAuth] Sign-in request error: \(error)")
            errorMessage = "Supabase sign-in failed: \(error.localizedDescription)"
        }
    }

    // MARK: - Restore / Refresh

    /// Call on launch. Uses a cached refresh token (if any) to get a fresh access
    /// token without requiring a new Apple sign-in.
    func restoreSession() async {
        guard refreshToken != nil else { return }
        await refresh()
    }

    /// Call on foreground. Refreshes only if the cached access token is near/past expiry.
    func refreshSessionIfNeeded() async {
        guard !accessToken.isEmpty, refreshToken != nil else { return }
        guard Date() > expiresAt.addingTimeInterval(-60) else { return }
        await refresh()
    }

    private func refresh() async {
        guard let token = refreshToken,
              let url = URL(string: "\(Config.supabaseURL)/auth/v1/token?grant_type=refresh_token")
        else { return }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue(Config.supabaseAnonKey, forHTTPHeaderField: "apikey")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["refresh_token": token])

        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                // Refresh token revoked/expired — clear state; next real Apple
                // sign-in will repair this via signIn(appleIdentityToken:).
                print("[SupabaseAuth] Session refresh failed, signing out of Supabase (Apple sign-in unaffected).")
                signOut()
                return
            }
            applySession(from: data)
            print("[SupabaseAuth] Session refreshed — userId: \(userId)")
        } catch {
            print("[SupabaseAuth] Refresh request error: \(error)")
            errorMessage = "Supabase session refresh failed: \(error.localizedDescription)"
        }
    }

    // MARK: - Sign Out

    func signOut() {
        userId = ""
        accessToken = ""
        expiresAt = .distantPast
        refreshToken = nil
    }

    // MARK: - Response parsing

    private func applySession(from data: Data) {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let newAccessToken = json["access_token"] as? String,
              let newRefreshToken = json["refresh_token"] as? String,
              let user = json["user"] as? [String: Any],
              let uid = user["id"] as? String
        else {
            let body = String(data: data, encoding: .utf8) ?? ""
            print("[SupabaseAuth] Unexpected auth response shape: \(body)")
            errorMessage = "Unexpected Supabase auth response shape"
            return
        }
        let expiresIn = json["expires_in"] as? Double ?? 3600

        accessToken = newAccessToken
        refreshToken = newRefreshToken
        userId = uid
        expiresAt = Date().addingTimeInterval(expiresIn)
        errorMessage = nil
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
