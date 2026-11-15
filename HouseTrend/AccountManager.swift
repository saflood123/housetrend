import AuthenticationServices
import Foundation
import Observation

// CloudKit's private database already scopes each user's data to their signed-in
// iCloud account, so this doesn't gate access to anything — it just lets the
// Profile tab show who's using the app, since CloudKit itself has no display name API.
@Observable
final class AccountManager {
    private(set) var isSignedIn = false
    private(set) var displayName: String?

    private var userIdentifier: String? {
        get { UserDefaults.standard.string(forKey: "appleUserIdentifier") }
        set { UserDefaults.standard.set(newValue, forKey: "appleUserIdentifier") }
    }

    init() {
        restoreSignInState()
    }

    private func restoreSignInState() {
        guard let userIdentifier else { return }

        displayName = UserDefaults.standard.string(forKey: "appleDisplayName")

        ASAuthorizationAppleIDProvider().getCredentialState(forUserID: userIdentifier) { [weak self] state, _ in
            DispatchQueue.main.async {
                self?.isSignedIn = (state == .authorized)
            }
        }
    }

    func handle(result: Result<ASAuthorization, Error>) {
        guard
            case .success(let authorization) = result,
            let credential = authorization.credential as? ASAuthorizationAppleIDCredential
        else { return }

        userIdentifier = credential.user

        // Apple only includes the full name on the very first sign-in for a given app,
        // so later sign-ins fall back to whatever name was captured previously.
        if let fullName = credential.fullName {
            let name = PersonNameComponentsFormatter().string(from: fullName)
            if !name.isEmpty {
                displayName = name
                UserDefaults.standard.set(name, forKey: "appleDisplayName")
            }
        }

        isSignedIn = true
    }

    func signOut() {
        userIdentifier = nil
        UserDefaults.standard.removeObject(forKey: "appleDisplayName")
        isSignedIn = false
        displayName = nil
    }
}
