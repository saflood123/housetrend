import SwiftUI
import UIKit

// MARK: - Health add-on root
//
// This replaces HealthSync's original `@main` App struct. It owns the add-on's long-lived
// managers and reproduces the sign-in → welcome → main-tabs flow, so the Health add-on
// behaves the same as the standalone app did, just hosted inside HouseTrend.

struct HealthSyncRootView: View {
    @StateObject private var authManager  = AuthManager()
    @StateObject private var healthStore  = HealthKitManager()
    @StateObject private var socialManager = SocialManager()
    @StateObject private var supabaseAuth  = SupabaseAuthManager()

    @AppStorage("onboardingComplete") private var onboardingComplete = false

    var body: some View {
        rootView
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
                authManager.checkCredentialState()
            }
            .onReceive(NotificationCenter.default.publisher(for: .deviceTokenRegistered)) { note in
                guard let token = note.object as? String else { return }
                Task {
                    let user = authManager.currentUser
                    await socialManager.register(
                        displayName: user?.fullName ?? user?.email ?? "HealthSync User",
                        email: user?.email,
                        deviceToken: token
                    )
                }
            }
    }

    @ViewBuilder
    private var rootView: some View {
        if authManager.isAuthenticated && !onboardingComplete {
            WelcomeSetupView(onComplete: { onboardingComplete = true })
                .environmentObject(authManager)
        } else if authManager.isAuthenticated {
            MainTabView()
                .environmentObject(healthStore)
                .environmentObject(authManager)
                .environmentObject(socialManager)
                .environmentObject(supabaseAuth)
                .onAppear {
                    healthStore.userId = authManager.currentUser?.id ?? ""
                    BackgroundSyncManager.registerBackgroundTask()
                    UIApplication.shared.registerForRemoteNotifications()
                    authManager.onSignIn = { user in
                        Task {
                            await socialManager.exchangeAppleJWT(user.jwt)
                            await socialManager.register(
                                displayName: user.fullName ?? user.email ?? "HealthSync User",
                                email: user.email,
                                deviceToken: HealthSyncAppDelegate.lastDeviceToken
                            )
                            await supabaseAuth.signIn(appleIdentityToken: user.jwt)
                        }
                    }
                    Task {
                        NotificationManager.shared.requestPermission()
                        await healthStore.requestAuthorization()
                        await supabaseAuth.restoreSession()
                    }
                }
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
                    healthStore.userId = authManager.currentUser?.id ?? ""
                    Task {
                        await supabaseAuth.refreshSessionIfNeeded()
                    }
                }
        } else {
            SignInView()
                .environmentObject(authManager)
        }
    }
}

// MARK: - App Delegate (device token + push handling)

extension Notification.Name {
    static let deviceTokenRegistered = Notification.Name("deviceTokenRegistered")
}

final class HealthSyncAppDelegate: NSObject, UIApplicationDelegate {

    // Static so the root view can read it without a reference to the delegate instance,
    // which only the App struct's adaptor holds.
    static var lastDeviceToken: String?

    func application(_ application: UIApplication,
                     didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        let token = deviceToken.map { String(format: "%02x", $0) }.joined()
        Self.lastDeviceToken = token
        NotificationCenter.default.post(name: .deviceTokenRegistered, object: token)
    }

    func application(_ application: UIApplication,
                     didFailToRegisterForRemoteNotificationsWithError error: Error) {
        print("[Push] Registration failed: \(error.localizedDescription)")
    }

    func application(_ application: UIApplication,
                     didReceiveRemoteNotification userInfo: [AnyHashable: Any],
                     fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void) {
        completionHandler(.newData)
    }
}
