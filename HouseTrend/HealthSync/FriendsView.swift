import SwiftUI

// MARK: - Activity Feed View

struct ActivityFeedView: View {
    @EnvironmentObject private var social: SocialManager

    /// Falls back to sample activity once loading has settled and the real feed is
    /// still empty (new accounts with no friends yet), so the tab is never blank.
    private var displayFeed: [FeedItem] {
        guard !social.isFeedLoading else { return social.feed }
        return social.feed.isEmpty ? FeedItem.sampleFeed : social.feed
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach(displayFeed) { item in
                        FeedItemCard(item: item)
                    }
                }
                .padding()
            }
            .navigationTitle("Feed")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink {
                        FriendsView().environmentObject(social)
                    } label: {
                        Image(systemName: "person.2.fill")
                    }
                }
            }
            .overlay {
                if social.isFeedLoading && social.feed.isEmpty {
                    ProgressView()
                }
            }
            .refreshable { await social.fetchFeed() }
            .task { await social.fetchFeed() }
        }
    }
}

// MARK: - Feed Item Card

private struct FeedItemCard: View {
    let item: FeedItem

    private var isRunning: Bool { item.activityType == "running" }
    private var color: Color { isRunning ? .green : .orange }
    private var icon: String { isRunning ? "figure.run" : "bicycle" }
    private var activityLabel: String { isRunning ? "ran" : "cycled" }

    private var durationText: String {
        let h = Int(item.durationMin) / 60
        let m = Int(item.durationMin) % 60
        return h > 0 ? "\(h)h \(m)min" : "\(m)min"
    }

    private var timeAgo: String {
        let interval = Date().timeIntervalSince(item.sharedAt)
        let minutes = Int(interval / 60)
        if minutes < 1 { return "just now" }
        if minutes < 60 { return "\(minutes)m ago" }
        let hours = minutes / 60
        if hours < 24 { return "\(hours)h ago" }
        let days = hours / 24
        return "\(days)d ago"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "person.circle.fill")
                    .font(.title2)
                    .foregroundStyle(color)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.displayName)
                        .font(.subheadline.weight(.semibold))
                    Text("\(activityLabel) \(String(format: "%.1f km", item.distanceKm))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(timeAgo)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }

            HStack(spacing: 16) {
                Label(String(format: "%.1f km", item.distanceKm), systemImage: "arrow.right")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(color)
                Label(durationText, systemImage: "clock")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(color)
                if item.avgWatts > 0 {
                    Label("\(item.avgWatts)W", systemImage: "bolt.fill")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(color)
                }
            }
        }
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
    }
}

// MARK: - Friends View

struct FriendsView: View {
    @EnvironmentObject private var social: SocialManager
    @State private var searchText = ""
    @State private var searchResults: [UserProfile] = []
    @State private var isSearching = false
    @State private var searchTask: Task<Void, Never>?

    var body: some View {
        List {
            searchSection
            if !social.pendingReceived.isEmpty { pendingSection }
            if !social.friends.isEmpty { friendsSection }
        }
        .navigationTitle("Friends")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $searchText, prompt: "Search by name")
        .onChange(of: searchText) { _, query in
            searchTask?.cancel()
            if query.isEmpty {
                searchResults = []
                return
            }
            searchTask = Task {
                try? await Task.sleep(for: .milliseconds(350))
                guard !Task.isCancelled else { return }
                isSearching = true
                searchResults = await social.searchUsers(query: query)
                isSearching = false
            }
        }
        .task { await social.loadFriends() }
        .overlay {
            if social.isLoading && social.friends.isEmpty {
                ProgressView()
            }
        }
    }

    // MARK: - Sections

    @ViewBuilder
    private var searchSection: some View {
        if !searchText.isEmpty {
            Section("People") {
                if isSearching {
                    HStack { Spacer(); ProgressView(); Spacer() }
                } else if searchResults.isEmpty {
                    Text("No users found").foregroundStyle(.secondary)
                } else {
                    ForEach(searchResults) { profile in
                        SearchResultRow(profile: profile)
                            .environmentObject(social)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var pendingSection: some View {
        Section("Pending requests") {
            ForEach(social.pendingReceived) { friend in
                PendingRequestRow(friend: friend)
                    .environmentObject(social)
            }
        }
    }

    @ViewBuilder
    private var friendsSection: some View {
        Section("Friends (\(social.friends.count))") {
            ForEach(social.friends) { friend in
                Label(friend.displayName, systemImage: "person.fill")
            }
            .onDelete { indexSet in
                Task {
                    for i in indexSet {
                        await social.removeFriend(userId: social.friends[i].userId)
                    }
                }
            }
        }
    }
}

// MARK: - Search Result Row

private struct SearchResultRow: View {
    let profile: UserProfile
    @EnvironmentObject private var social: SocialManager
    @State private var sent = false

    private var alreadyFriend: Bool {
        social.friends.contains { $0.userId == profile.userId } ||
        social.pendingSent.contains { $0.userId == profile.userId } ||
        social.pendingReceived.contains { $0.userId == profile.userId }
    }

    var body: some View {
        HStack {
            Label(profile.displayName, systemImage: "person")
            Spacer()
            if sent || alreadyFriend {
                Text(alreadyFriend ? "Added" : "Sent")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Button("Add") {
                    sent = true
                    Task { await social.sendRequest(toUserId: profile.userId) }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
        }
    }
}

// MARK: - Pending Request Row

private struct PendingRequestRow: View {
    let friend: Friend
    @EnvironmentObject private var social: SocialManager

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(friend.displayName).font(.body)
                Text("Wants to connect").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Accept") {
                Task { await social.acceptRequest(fromUserId: friend.userId) }
            }
            .buttonStyle(.borderedProminent).controlSize(.small)

            Button("Decline") {
                Task { await social.removeFriend(userId: friend.userId) }
            }
            .buttonStyle(.bordered).controlSize(.small)
            .tint(.red)
        }
    }
}

// MARK: - Share Ride Sheet

struct ShareRideSheet: View {
    let activity: ZwiftActivity
    let onShare: ([String]) -> Void
    @EnvironmentObject private var social: SocialManager
    @Environment(\.dismiss) private var dismiss

    @State private var selected: Set<String> = []
    @State private var isSharing = false
    @State private var sharedSuccessfully = false

    var body: some View {
        NavigationStack {
            Group {
                if social.friends.isEmpty {
                    ContentUnavailableView(
                        "No friends yet",
                        systemImage: "person.2",
                        description: Text("Add friends in the Friends tab to share your rides.")
                    )
                } else {
                    List(social.friends) { friend in
                        HStack {
                            Label(friend.displayName, systemImage: "person.fill")
                            Spacer()
                            if selected.contains(friend.userId) {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(.blue)
                            } else {
                                Image(systemName: "circle")
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            if selected.contains(friend.userId) {
                                selected.remove(friend.userId)
                            } else {
                                selected.insert(friend.userId)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Share Ride")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if isSharing {
                        ProgressView()
                    } else {
                        Button("Share") {
                            guard !selected.isEmpty else { return }
                            isSharing = true
                            Task {
                                _ = await social.shareRide(activity, toFriendIds: Array(selected))
                                isSharing = false
                                onShare(Array(selected))
                                dismiss()
                            }
                        }
                        .disabled(selected.isEmpty)
                        .fontWeight(.semibold)
                    }
                }
            }
            .safeAreaInset(edge: .top) {
                // Ride summary header
                VStack(spacing: 4) {
                    let hours = Int(activity.durationMin) / 60
                    let mins  = Int(activity.durationMin) % 60
                    let dur   = hours > 0 ? "\(hours)h \(mins)min" : "\(mins)min"
                    Text(String(format: "%.1f km  ·  %@  ·  %dW avg",
                                activity.distanceKm, dur, activity.avgWatts))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.orange)
                }
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity)
                .background(.regularMaterial)
            }
        }
        .task { await social.loadFriends() }
        .presentationDetents([.medium, .large])
    }
}
