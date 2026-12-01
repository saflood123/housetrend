import AuthenticationServices
import Combine
import SwiftUI

// MARK: - User Model

struct AuthUser {
    let id: String          // Apple's stable user identifier
    let email: String?      // Only provided on first sign-in
    let fullName: String?   // Only provided on first sign-in
    let jwt: String         // Apple identity token (ready for Lambda integration)
}

// MARK: - Auth Manager

@MainActor
class AuthManager: NSObject, ObservableObject {

    @Published var isAuthenticated = false
    @Published var currentUser: AuthUser?
    @Published var errorMessage: String?

    /// Set by HealthKitSyncApp so AuthManager can notify SocialManager after sign-in.
    var onSignIn: ((AuthUser) -> Void)?

    private let keychainService = "com.sflood.myDay.HealthSync"
    private let userIdKey = "appleUserId"
    private let jwtKey    = "appleJWT"
    private let emailKey  = "appleEmail"
    private let nameKey   = "appleFullName"

    override init() {
        super.init()
        checkCredentialState()
    }

    // MARK: - Credential State

    /// Verifies the stored Apple credential is still valid. Call on launch and foreground.
    func checkCredentialState() {
        guard let userId = keychainRead(key: userIdKey) else { return }

        let provider = ASAuthorizationAppleIDProvider()
        provider.getCredentialState(forUserID: userId) { [weak self] state, _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                switch state {
                case .authorized:
                    let jwt      = self.keychainRead(key: self.jwtKey) ?? ""
                    let email    = self.keychainRead(key: self.emailKey)
                    let fullName = self.keychainRead(key: self.nameKey)
                    self.currentUser = AuthUser(id: userId, email: email, fullName: fullName, jwt: jwt)
                    self.isAuthenticated = true
                case .revoked, .notFound, .transferred:
                    self.clearKeychain()
                    self.currentUser     = nil
                    self.isAuthenticated = false
                @unknown default:
                    self.isAuthenticated = false
                }
            }
        }
    }

    // MARK: - Sign In

    /// Presents the Sign in with Apple sheet programmatically.
    func signIn() {
        errorMessage = nil
        let provider = ASAuthorizationAppleIDProvider()
        let request  = provider.createRequest()
        request.requestedScopes = [.fullName, .email]

        let controller = ASAuthorizationController(authorizationRequests: [request])
        controller.delegate                = self
        controller.presentationContextProvider = self
        controller.performRequests()
    }

    // MARK: - Sign Out

    func signOut() {
        clearKeychain()
        currentUser     = nil
        isAuthenticated = false
    }

    // MARK: - Handle Authorization Result

    func handleAuthorization(_ authorization: ASAuthorization) {
        guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
              let tokenData  = credential.identityToken,
              let jwt        = String(data: tokenData, encoding: .utf8)
        else { return }

        let userId = credential.user
        let email  = credential.email
        let fullName: String? = {
            let parts = [credential.fullName?.givenName, credential.fullName?.familyName]
                .compactMap { $0 }
            return parts.isEmpty ? nil : parts.joined(separator: " ")
        }()

        keychainWrite(key: userIdKey, value: userId)
        keychainWrite(key: jwtKey,    value: jwt)
        if let email    { keychainWrite(key: emailKey, value: email) }
        if let fullName { keychainWrite(key: nameKey,  value: fullName) }

        let user = AuthUser(
            id:       userId,
            email:    email    ?? keychainRead(key: emailKey),
            fullName: fullName ?? keychainRead(key: nameKey),
            jwt:      jwt
        )
        currentUser     = user
        isAuthenticated = true
        errorMessage    = nil
        onSignIn?(user)
    }

    // MARK: - Keychain

    private func keychainWrite(key: String, value: String) {
        let data = Data(value.utf8)
        let deleteQuery: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: keychainService,
            kSecAttrAccount: key
        ]
        SecItemDelete(deleteQuery as CFDictionary)
        let addQuery: [CFString: Any] = [
            kSecClass:          kSecClassGenericPassword,
            kSecAttrService:    keychainService,
            kSecAttrAccount:    key,
            kSecValueData:      data,
            kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlock
        ]
        SecItemAdd(addQuery as CFDictionary, nil)
    }

    private func keychainRead(key: String) -> String? {
        let query: [CFString: Any] = [
            kSecClass:       kSecClassGenericPassword,
            kSecAttrService: keychainService,
            kSecAttrAccount: key,
            kSecReturnData:  true,
            kSecMatchLimit:  kSecMatchLimitOne
        ]
        var ref: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &ref) == errSecSuccess,
              let data = ref as? Data
        else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private func clearKeychain() {
        [userIdKey, jwtKey, emailKey, nameKey].forEach { key in
            let query: [CFString: Any] = [
                kSecClass:       kSecClassGenericPassword,
                kSecAttrService: keychainService,
                kSecAttrAccount: key
            ]
            SecItemDelete(query as CFDictionary)
        }
    }
}

// MARK: - ASAuthorizationControllerDelegate

extension AuthManager: ASAuthorizationControllerDelegate {

    nonisolated func authorizationController(
        controller: ASAuthorizationController,
        didCompleteWithAuthorization authorization: ASAuthorization
    ) {
        Task { @MainActor [weak self] in
            self?.handleAuthorization(authorization)
        }
    }

    nonisolated func authorizationController(
        controller: ASAuthorizationController,
        didCompleteWithError error: Error
    ) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            // Don't surface cancellation as an error
            if (error as? ASAuthorizationError)?.code != .canceled {
                self.errorMessage = error.localizedDescription
            }
        }
    }
}

// MARK: - ASAuthorizationControllerPresentationContextProviding

extension AuthManager: ASAuthorizationControllerPresentationContextProviding {

    nonisolated func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        // presentationAnchor is always called on the main thread by the framework.
        MainActor.assumeIsolated {
            UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .flatMap { $0.windows }
                .first { $0.isKeyWindow } ?? UIWindow()
        }
    }
}
