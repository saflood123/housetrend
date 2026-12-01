import SwiftUI

// MARK: - Sync Status Card
//
// Carried over from HealthSync's original ContentView.swift. The rest of that file (its
// root `ContentView`) was dropped, since HouseTrend already has a `ContentView` of its own
// and HealthSync's version was only an early placeholder for MainTabView.

struct SyncStatusCard: View {
    let title: String; let systemImage: String; let color: Color
    let isSyncing: Bool; let lastSyncDate: Date?; let lastSyncCount: Int
    let countLabel: String; let errorMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: systemImage).font(.headline).foregroundStyle(color)

            if isSyncing {
                HStack(spacing: 8) {
                    ProgressView().scaleEffect(0.8)
                    Text("Syncing…").font(.subheadline).foregroundStyle(.secondary)
                }
            } else if let date = lastSyncDate {
                HStack {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Last synced \(date.formatted(date: .abbreviated, time: .shortened))").font(.subheadline.weight(.medium))
                        Text("\(lastSyncCount) \(countLabel)").font(.caption).foregroundStyle(.secondary)
                    }
                }
            } else {
                HStack(spacing: 8) {
                    Image(systemName: "clock.fill").foregroundStyle(.secondary)
                    Text("Never synced").font(.subheadline).foregroundStyle(.secondary)
                }
            }

            if let error = errorMessage {
                Text(error).font(.caption).foregroundStyle(.red).padding(8)
                    .background(Color.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }
}
