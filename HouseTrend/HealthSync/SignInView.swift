import SwiftUI
import AuthenticationServices

// MARK: - Apple Sign In Button (wraps ASAuthorizationAppleIDButton for official styling)

private struct AppleSignInButton: UIViewRepresentable {
    var onTap: () -> Void

    func makeUIView(context: Context) -> ASAuthorizationAppleIDButton {
        let button = ASAuthorizationAppleIDButton(type: .signIn, style: .black)
        button.cornerRadius = 12
        button.addTarget(context.coordinator, action: #selector(Coordinator.tapped), for: .touchUpInside)
        return button
    }

    func updateUIView(_ uiView: ASAuthorizationAppleIDButton, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onTap: onTap) }

    class Coordinator: NSObject {
        let onTap: () -> Void
        init(onTap: @escaping () -> Void) { self.onTap = onTap }
        @objc func tapped() { onTap() }
    }
}

// MARK: - Welcome Setup View

struct WelcomeSetupView: View {
    let onComplete: () -> Void
    @EnvironmentObject var authManager: AuthManager
    @AppStorage("shareActivities") private var shareActivities = true

    var body: some View {
        VStack(spacing: 0) {
            Spacer()

            VStack(spacing: 16) {
                Image(systemName: "hand.wave.fill")
                    .font(.system(size: 56))
                    .foregroundStyle(.blue)

                Text("Welcome to HealthSync")
                    .font(.title2.weight(.bold))

                if let name = authManager.currentUser?.fullName, !name.isEmpty {
                    Text("Hi, \(name)!")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            VStack(spacing: 24) {
                VStack(spacing: 12) {
                    Text("Activity Sharing")
                        .font(.headline)

                    Text("Choose whether your logged activities are visible to friends in the activity feed.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                }

                VStack(spacing: 0) {
                    Button {
                        shareActivities = true
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "eye")
                                .font(.title3)
                                .frame(width: 32)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Public").font(.body.weight(.semibold))
                                Text("Friends can see your activities").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if shareActivities {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(.blue)
                            }
                        }
                        .padding()
                        .background(shareActivities ? Color.blue.opacity(0.08) : Color(.secondarySystemBackground),
                                    in: RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)

                    Button {
                        shareActivities = false
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "eye.slash")
                                .font(.title3)
                                .frame(width: 32)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Private").font(.body.weight(.semibold))
                                Text("Only you can see your activities").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if !shareActivities {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(.blue)
                            }
                        }
                        .padding()
                        .background(!shareActivities ? Color.blue.opacity(0.08) : Color(.secondarySystemBackground),
                                    in: RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 24)

                Text("You can change this later in Profile → Privacy.")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }

            Spacer()

            Button {
                onComplete()
            } label: {
                Text("Continue")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(.blue, in: RoundedRectangle(cornerRadius: 12))
                    .foregroundStyle(.white)
            }
            .padding(.horizontal, 40)

            Spacer().frame(height: 56)
        }
        .background(Color(.systemBackground))
    }
}

// MARK: - Sign In View

struct SignInView: View {
    @EnvironmentObject var authManager: AuthManager
    @State private var showDifferentAccountTip = false

    var body: some View {
        VStack(spacing: 0) {
            Spacer()

            VStack(spacing: 16) {
                Image(systemName: "heart.text.square.fill")
                    .font(.system(size: 72))
                    .foregroundStyle(.red)
                    .symbolEffect(.pulse)

                Text("HealthSync")
                    .font(.system(size: 38, weight: .bold, design: .rounded))

                Text("Your health. Your data.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(.bottom, 16)

            Spacer()

            VStack(spacing: 16) {
                if let error = authManager.errorMessage {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                        Text(error)
                            .font(.subheadline)
                            .foregroundStyle(.red)
                    }
                    .padding()
                    .background(Color.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                    .padding(.horizontal, 40)
                }

                AppleSignInButton { authManager.signIn() }
                    .frame(height: 50)
                    .padding(.horizontal, 40)

                Button {
                    showDifferentAccountTip = true
                } label: {
                    Text("Use a different Apple ID")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.blue)
                }

                Text("Your health data is stored privately\non your own Postgres database.\nWe never see it.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            Spacer().frame(height: 56)
        }
        .background(Color(.systemBackground))
        // The Health add-on has its own Apple sign-in; this keeps a way back to the rest of
        // HouseTrend for anyone who doesn't want to sign in.
        .overlay(alignment: .topTrailing) {
            AppModeMenu()
                .padding()
        }
        .alert("Use a Different Apple ID", isPresented: $showDifferentAccountTip) {
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            Button("OK", role: .cancel) {}
        } message: {
            Text("To sign in with a different Apple ID:\n\n1. Go to Settings → your name → Sign Out\n2. Sign in with the other Apple ID\n3. Come back to HealthSync and tap Sign in with Apple")
        }
    }
}
