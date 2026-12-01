import SwiftUI

// MARK: - Leg Curl Icon
//
// SF Symbols has no icon for a leg-curl/leg-extension machine, so this draws one:
// a bench (pedestal + seat + angled double-bar backrest) with a three-joint
// pivoting lever arm (hip/knee/ankle rings) in front, matching the standard
// gym-equipment pictogram style. Inherits the ambient foregroundStyle like
// Image(systemName:) does, so callers style it the same way.

struct LegCurlIcon: View {
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height

            // Pedestal foot
            RoundedRectangle(cornerRadius: w * 0.02)
                .frame(width: w * 0.34, height: h * 0.09)
                .position(x: w * 0.62, y: h * 0.94)

            // Pedestal post
            RoundedRectangle(cornerRadius: w * 0.02)
                .frame(width: w * 0.10, height: h * 0.37)
                .position(x: w * 0.62, y: h * 0.71)

            // Seat
            Capsule()
                .frame(width: w * 0.46, height: h * 0.13)
                .position(x: w * 0.62, y: h * 0.46)

            // Backrest — two parallel angled bars
            Capsule()
                .frame(width: w * 0.11, height: h * 0.418)
                .rotationEffect(.degrees(17))
                .position(x: w * 0.91, y: h * 0.26)
            Capsule()
                .frame(width: w * 0.11, height: h * 0.418)
                .rotationEffect(.degrees(17))
                .position(x: w * 1.00, y: h * 0.286)

            // Lever arm: hip -> knee -> ankle
            Path { path in
                path.move(to: CGPoint(x: w * 0.40, y: h * 0.50))
                path.addLine(to: CGPoint(x: w * 0.22, y: h * 0.64))
                path.addLine(to: CGPoint(x: w * 0.13, y: h * 0.80))
            }
            .stroke(style: StrokeStyle(lineWidth: w * 0.07, lineCap: .round, lineJoin: .round))

            // Hip pivot
            Circle()
                .stroke(style: StrokeStyle(lineWidth: w * 0.045))
                .frame(width: w * 0.20, height: w * 0.20)
                .position(x: w * 0.40, y: h * 0.50)

            // Knee pivot
            Circle()
                .stroke(style: StrokeStyle(lineWidth: w * 0.035))
                .frame(width: w * 0.15, height: w * 0.15)
                .position(x: w * 0.22, y: h * 0.64)

            // Ankle / pad pivot
            Circle()
                .stroke(style: StrokeStyle(lineWidth: w * 0.03))
                .frame(width: w * 0.11, height: w * 0.11)
                .position(x: w * 0.13, y: h * 0.80)
        }
    }
}

// MARK: - Weekly Activity Circles

struct WeeklyActivityCircles: View {
    let cyclingActivities: [ZwiftActivity]
    let runningActivities: [ZwiftActivity]
    let swimmingActivities: [ZwiftActivity]
    let manualExerciseLogs: [ZwiftActivity]
    var gymSessions: [GymSession] = []
    var onDeleteActivity: ((String) -> Void)? = nil
    var onDeleteGymSession: ((UUID) -> Void)? = nil
    var onAddActivity: (() -> Void)? = nil
    var onEditActivity: ((ZwiftActivity) -> Void)? = nil
    var onEditGymSession: ((GymSession) -> Void)? = nil
    @AppStorage("streakType") private var streakType: String = StreakType.anyActivity.rawValue

    @State private var selectedDate: Date? = nil
    @State private var weekOffset: Int = 0
    @State private var showActivityDetails: Bool = true

    private static let dayLetterFormatter: DateFormatter = {
        let fmt = DateFormatter()
        fmt.dateFormat = "EEEEE" // single-letter day name
        return fmt
    }()

    private static let detailDateFormatter: DateFormatter = {
        let fmt = DateFormatter()
        fmt.dateFormat = "EEEE d MMM"
        return fmt
    }()

    // Get 7 days for the current week offset
    private var last7Days: [Date] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let endDay = calendar.date(byAdding: .day, value: weekOffset * 7, to: today)!
        return (0..<7).reversed().map { offset in
            calendar.date(byAdding: .day, value: -offset, to: endDay)!
        }
    }
    
    // Get the primary activity for a specific date
    private func primaryActivity(for date: Date) -> (type: ActivityType, icon: String)? {
        let calendar = Calendar.current
        
        // Check for gym sessions
        let hasGym = gymSessions.contains { calendar.isDate($0.date, inSameDayAs: date) }
        
        // Combine all activities
        let allActivities = cyclingActivities + runningActivities + swimmingActivities + manualExerciseLogs
        
        // Filter activities for this date
        let dayActivities = allActivities.filter { activity in
            calendar.isDate(activity.activityTs, inSameDayAs: date)
        }
        
        guard !dayActivities.isEmpty || hasGym else { return nil }
        
        // Priority order: running, cycling, swimming, gym (take first one found)
        if dayActivities.contains(where: { $0.activityType == .running }) {
            return (.running, "shoe.fill")
        } else if dayActivities.contains(where: { $0.activityType == .cycling }) {
            return (.cycling, "bicycle")
        } else if dayActivities.contains(where: { $0.activityType == .swimming }) {
            return (.swimming, "figure.water.fitness")
        } else if hasGym {
            let sessionName = gymSessions.first { calendar.isDate($0.date, inSameDayAs: date) }?.name ?? ""
            let icon = sessionName.localizedCaseInsensitiveContains("legs") ? "🦵" : "dumbbell.fill"
            return (.cycling, icon) // gym icon
        }
        
        return nil
    }

    /// Short text naming the same activity primaryActivity(for:) already picked
    /// an icon for — e.g. "Run", "Ride", or a gym session's own name ("Legs",
    /// "Arms") — shown above the icon so the day's activity is readable at a
    /// glance, not just inferable from the glyph.
    private func primaryActivityLabel(for date: Date) -> String? {
        let calendar = Calendar.current
        let hasGym = gymSessions.contains { calendar.isDate($0.date, inSameDayAs: date) }
        let allActivities = cyclingActivities + runningActivities + swimmingActivities + manualExerciseLogs
        let dayActivities = allActivities.filter { calendar.isDate($0.activityTs, inSameDayAs: date) }

        guard !dayActivities.isEmpty || hasGym else { return nil }

        if dayActivities.contains(where: { $0.activityType == .running }) {
            return "Run"
        } else if dayActivities.contains(where: { $0.activityType == .cycling }) {
            return "Ride"
        } else if dayActivities.contains(where: { $0.activityType == .swimming }) {
            return "Swim"
        } else if hasGym {
            let sessionName = gymSessions.first { calendar.isDate($0.date, inSameDayAs: date) }?.name ?? ""
            let trimmed = sessionName.trimmingCharacters(in: .whitespaces)
            // Drop a "(Light)"/"(Heavy)" qualifier so it fits a tiny label.
            let short = trimmed.components(separatedBy: " (").first ?? trimmed
            return short.isEmpty ? "Gym" : short
        }
        return nil
    }

    // All activities for a given date. Excludes the "Gym — ..." ZwiftActivity that
    // saveGymSession() also creates alongside each GymSession (so the activity
    // tracking ring picks it up) — that entry just mirrors a GymSession already
    // counted via gymSessionsForDate, and would otherwise double-count/double-show
    // a single gym session as two activities.
    private func activitiesForDate(_ date: Date) -> [ZwiftActivity] {
        let calendar = Calendar.current
        let all = cyclingActivities + runningActivities + swimmingActivities + manualExerciseLogs
        return all.filter {
            calendar.isDate($0.activityTs, inSameDayAs: date) && $0.workoutName?.hasPrefix("Gym") != true
        }
    }

    private func gymSessionsForDate(_ date: Date) -> [GymSession] {
        let calendar = Calendar.current
        return gymSessions.filter { calendar.isDate($0.date, inSameDayAs: date) }
    }

    private func activityCount(for date: Date) -> Int {
        return activitiesForDate(date).count + gymSessionsForDate(date).count
    }

    /// One icon per activity logged that day (matches activityCount's tally),
    /// for the collapsible "which activities" strip under a busy day.
    private func allActivityIcons(for date: Date) -> [String] {
        var icons: [String] = activitiesForDate(date).map { activity in
            switch activity.activityType {
            case .cycling:  return "bicycle"
            case .running:  return "shoe.fill"
            case .swimming: return "figure.water.fitness"
            case .other:    return "figure.mixed.cardio"
            }
        }
        icons += gymSessionsForDate(date).map { session in
            session.name.localizedCaseInsensitiveContains("legs") ? "🦵" : "dumbbell.fill"
        }
        return icons
    }

    private func formatDuration(_ minutes: Double) -> String {
        let h = Int(minutes) / 60, m = Int(minutes) % 60
        if h == 0 { return "\(m)m" }
        return m == 0 ? "\(h)h" : "\(h)h \(m)m"
    }
    
    /// Counts consecutive days (going backwards from today, or from yesterday if
    /// today has no activity logged yet) where the user exercised at least once
    /// for the selected streak type.
    private var dailyStreak: Int {
        let calendar = Calendar.current
        let type = StreakType(rawValue: streakType) ?? .anyActivity

        var activityDates: Set<Date>
        switch type {
        case .anyActivity:
            let all = cyclingActivities + runningActivities + swimmingActivities + manualExerciseLogs
            let gymDates = gymSessions.map { calendar.startOfDay(for: $0.date) }
            activityDates = Set(all.map { calendar.startOfDay(for: $0.activityTs) }).union(gymDates)
        case .cycling:
            activityDates = Set(cyclingActivities.map { calendar.startOfDay(for: $0.activityTs) })
        case .running:
            activityDates = Set(runningActivities.map { calendar.startOfDay(for: $0.activityTs) })
        case .swimming:
            activityDates = Set(swimmingActivities.map { calendar.startOfDay(for: $0.activityTs) })
        case .gym:
            activityDates = Set(gymSessions.map { calendar.startOfDay(for: $0.date) })
        }

        guard !activityDates.isEmpty else { return 0 }

        let today = calendar.startOfDay(for: Date())
        var day = activityDates.contains(today)
            ? today
            : calendar.date(byAdding: .day, value: -1, to: today)!

        var streak = 0
        while activityDates.contains(day) {
            streak += 1
            day = calendar.date(byAdding: .day, value: -1, to: day)!
        }
        return streak
    }

    /// Renders an SF Symbol name, or — for icons with no good SF Symbol equivalent
    /// (e.g. legs day) — the custom LegCurlIcon.
    @ViewBuilder
    private func activityIcon(_ icon: String, size: CGFloat) -> some View {
        if icon == "🦵" {
            LegCurlIcon().frame(width: size, height: size)
        } else {
            Image(systemName: icon)
                .font(.system(size: size))
                .fontWeight(.semibold)
        }
    }

    @ViewBuilder
    private func dayCircle(for date: Date) -> some View {
        let isToday = Calendar.current.isDateInToday(date)
        VStack(spacing: 2) {
            Text(Self.dayLetterFormatter.string(from: date))
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)

            if let label = primaryActivityLabel(for: date) {
                Text(label)
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }

            ZStack {
                if isToday {
                    Circle()
                        .strokeBorder(Color.orange, lineWidth: 2)
                        .frame(width: 34, height: 34)
                } else {
                    Circle()
                        .strokeBorder(Color.secondary.opacity(0.3), lineWidth: 1.5)
                        .frame(width: 34, height: 34)
                }

                if let activity = primaryActivity(for: date) {
                    Circle()
                        .fill(Color.primary)
                        .frame(width: 34, height: 34)

                    if isToday {
                        Circle()
                            .strokeBorder(Color.orange, lineWidth: 2)
                            .frame(width: 34, height: 34)
                    }

                    activityIcon(activity.icon, size: 17)
                        .foregroundStyle(.white)
                } else {
                    Text("\(Calendar.current.component(.day, from: date))")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func countBadge(for date: Date) -> some View {
        let count = activityCount(for: date)
        return Group {
            if count > 1 {
                Text("x\(count)")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.orange)
            } else {
                Text(" ")
                    .font(.system(size: 9))
            }
        }
    }

    /// Small line of icons — one per activity — repeated directly under a busy
    /// day's circle (in that same column), shown for every qualifying day at once
    /// and controlled by a single expand/collapse toggle (see `detailsToggle`).
    @ViewBuilder
    private func activityIconLine(for date: Date) -> some View {
        HStack(spacing: 2) {
            ForEach(Array(allActivityIcons(for: date).enumerated()), id: \.offset) { _, icon in
                activityIcon(icon, size: 9)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var daysWithMultipleActivities: [Date] {
        last7Days.filter { activityCount(for: $0) > 1 }
    }

    /// Single shared control for every busy day's icon row at once.
    @ViewBuilder
    private var detailsToggle: some View {
        if !daysWithMultipleActivities.isEmpty {
            Button {
                withAnimation { showActivityDetails.toggle() }
            } label: {
                HStack(spacing: 4) {
                    Text(showActivityDetails ? "Hide details" : "Show details")
                    Image(systemName: "chevron.down")
                        .rotationEffect(.degrees(showActivityDetails ? 180 : 0))
                }
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
    }

    /// Compact, header-friendly streak indicator. Public so it can be placed on the
    /// same line as the "Activity" section header, above this card, instead of inside it.
    @ViewBuilder
    var streakBadge: some View {
        if dailyStreak > 0 {
            HStack(spacing: 3) {
                Image(systemName: "flame.fill")
                    .foregroundStyle(.red)
                    .font(.system(size: 14))
                Text("\(dailyStreak) \(dailyStreak == 1 ? "day" : "days")")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)
            }
        }
    }

    @ViewBuilder
    private var circlesRow: some View {
        HStack(spacing: 0) {
            ForEach(Array(last7Days.enumerated()), id: \.offset) { _, date in
                VStack(spacing: 2) {
                    dayCircle(for: date)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            if !activitiesForDate(date).isEmpty || !gymSessionsForDate(date).isEmpty {
                                selectedDate = date
                            } else if Calendar.current.isDateInToday(date) {
                                onAddActivity?()
                            }
                        }
                    countBadge(for: date)
                    if showActivityDetails && activityCount(for: date) > 1 {
                        activityIconLine(for: date)
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                Button {
                    withAnimation { weekOffset -= 1 }
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                }

                circlesRow

                Button {
                    withAnimation { weekOffset = min(0, weekOffset + 1) }
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(weekOffset < 0 ? Color.secondary : Color.clear)
                }
                .disabled(weekOffset >= 0)
            }

            detailsToggle
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .padding(.horizontal, 6)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        .sheet(item: Binding(
            get: { selectedDate.map { IdentifiableDate(date: $0) } },
            set: { selectedDate = $0?.date }
        )) { item in
            ActivityDetailSheet(
                date: item.date,
                activities: activitiesForDate(item.date),
                gymSessions: gymSessionsForDate(item.date),
                onDeleteActivity: onDeleteActivity,
                onDeleteGymSession: onDeleteGymSession,
                onAddActivity: onAddActivity,
                onEditActivity: onEditActivity,
                onEditGymSession: onEditGymSession
            )
            .presentationDetents([.medium, .large])
        }
    }
}

// MARK: - Identifiable wrapper for Date

private struct IdentifiableDate: Identifiable {
    let date: Date
    var id: TimeInterval { date.timeIntervalSince1970 }
}

// MARK: - Activity Detail Sheet

private struct ActivityDetailSheet: View {
    let date: Date
    let activities: [ZwiftActivity]
    let gymSessions: [GymSession]
    var onDeleteActivity: ((String) -> Void)? = nil
    var onDeleteGymSession: ((UUID) -> Void)? = nil
    var onAddActivity: (() -> Void)? = nil
    var onEditActivity: ((ZwiftActivity) -> Void)? = nil
    var onEditGymSession: ((GymSession) -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @State private var editingActivity: ZwiftActivity? = nil
    @State private var editingGymSession: GymSession? = nil

    private static let dateFormatter: DateFormatter = {
        let fmt = DateFormatter()
        fmt.dateFormat = "EEEE d MMM"
        return fmt
    }()

    private func formatDuration(_ minutes: Double) -> String {
        let h = Int(minutes) / 60, m = Int(minutes) % 60
        if h == 0 { return "\(m)m" }
        return m == 0 ? "\(h)h" : "\(h)h \(m)m"
    }

    private func icon(for type: ActivityType) -> String {
        switch type {
        case .cycling:  return "bicycle"
        case .running:  return "shoe.fill"
        case .swimming: return "figure.water.fitness"
        case .other:    return "figure.mixed.cardio"
        }
    }

    private func color(for type: ActivityType) -> Color {
        switch type {
        case .cycling:  return .orange
        case .running:  return .green
        case .swimming: return .cyan
        case .other:    return .gray
        }
    }

    var body: some View {
        NavigationStack {
            List {
                // Cardio / regular activities
                let grouped = Dictionary(grouping: activities) { $0.activityType }
                ForEach(Array(grouped.keys).sorted(by: { $0.rawValue < $1.rawValue }), id: \.self) { type in
                    let items = grouped[type]!
                    Section {
                        ForEach(items) { activity in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Image(systemName: icon(for: type))
                                        .foregroundStyle(color(for: type))
                                    Text(activity.workoutName ?? type.rawValue.capitalized)
                                        .font(.subheadline.weight(.semibold))
                                    Spacer()
                                    Text(formatDuration(activity.durationMin))
                                        .font(.subheadline.weight(.medium))
                                }
                                HStack(spacing: 16) {
                                    if activity.distanceKm > 0 {
                                        Label(String(format: "%.1f km", activity.distanceKm), systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    if activity.avgWatts > 0 {
                                        Label("\(activity.avgWatts) W", systemImage: "bolt.fill")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    if let hr = activity.averageHeartRate, hr > 0 {
                                        Label("\(hr) bpm", systemImage: "heart.fill")
                                            .font(.caption)
                                            .foregroundStyle(.red)
                                    }
                                    if activity.distanceKm > 0 && activity.durationMin > 0 {
                                        let pace = activity.durationMin / activity.distanceKm
                                        Label(String(format: "%.1f min/km", pace), systemImage: "speedometer")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if activity.source == .manual {
                                        Button {
                                            editingActivity = activity
                                        } label: {
                                            Label("Edit", systemImage: "pencil")
                                                .font(.caption.weight(.medium))
                                                .foregroundStyle(.orange)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                            .padding(.vertical, 2)
                            .swipeActions(edge: .trailing) {
                                if activity.source == .manual {
                                    Button(role: .destructive) {
                                        onDeleteActivity?(activity.activityId)
                                        dismiss()
                                    } label: {
                                        Label("Delete", systemImage: "trash")
                                    }
                                }
                            }
                        }
                    } header: {
                        Text(type.rawValue.capitalized)
                    }
                }

                // Gym sessions
                ForEach(gymSessions) { session in
                    Section {
                        if session.durationMin > 0 {
                            HStack {
                                Image(systemName: "clock")
                                    .foregroundStyle(.secondary)
                                Text("Duration")
                                Spacer()
                                Text(formatDuration(session.durationMin))
                                    .fontWeight(.medium)
                            }
                            .font(.subheadline)
                        }
                        ForEach(session.exercises) { exercise in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(exercise.name)
                                    .font(.subheadline.weight(.medium))
                                ForEach(Array(exercise.sets.enumerated()), id: \.offset) { idx, set in
                                    HStack {
                                        Text("Set \(idx + 1)")
                                            .font(.caption)
                                            .foregroundStyle(.tertiary)
                                            .frame(width: 40, alignment: .leading)
                                        Text("\(set.reps) reps")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                        Spacer()
                                        Text(set.weightKg > 0 ? String(format: "%.1f kg", set.weightKg) : "BW")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    } header: {
                        HStack {
                            if session.name.localizedCaseInsensitiveContains("legs") {
                                LegCurlIcon()
                                    .frame(width: 16, height: 16)
                                    .foregroundStyle(.purple)
                            } else {
                                Image(systemName: "dumbbell.fill")
                                    .foregroundStyle(.purple)
                            }
                            Text(session.name.isEmpty ? "Gym" : session.name)
                            Spacer()
                            Button {
                                editingGymSession = session
                            } label: {
                                Label("Edit", systemImage: "pencil")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.orange)
                            }
                            .buttonStyle(.plain)
                            Button {
                                onDeleteGymSession?(session.id)
                                dismiss()
                            } label: {
                                Image(systemName: "trash")
                                    .font(.caption)
                                    .foregroundStyle(.red)
                            }
                        }
                    }
                }
            }
            .navigationTitle(Self.dateFormatter.string(from: date))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        dismiss()
                        onAddActivity?()
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .foregroundStyle(.orange)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(item: $editingActivity) { activity in
                EditActivitySheet(activity: activity) { updated in
                    onEditActivity?(updated)
                    dismiss()
                } onDelete: {
                    onDeleteActivity?(activity.activityId)
                    dismiss()
                }
            }
            .sheet(item: $editingGymSession) { session in
                EditGymSessionSheet(session: session) { updated in
                    onEditGymSession?(updated)
                    dismiss()
                } onDelete: {
                    onDeleteGymSession?(session.id)
                    dismiss()
                }
            }
        }
    }
}

// MARK: - Preview

#Preview {
    let calendar = Calendar.current
    let today = Date()
    
    let sampleCycling = [
        ZwiftActivity(
            activityId: "1",
            activityTs: calendar.date(byAdding: .day, value: -1, to: today)!,
            distanceKm: 25.0,
            durationMin: 60.0,
            avgWatts: 200,
            activityType: .cycling
        ),
        ZwiftActivity(
            activityId: "2",
            activityTs: calendar.date(byAdding: .day, value: -3, to: today)!,
            distanceKm: 30.0,
            durationMin: 75.0,
            avgWatts: 210,
            activityType: .cycling
        )
    ]
    
    let sampleRunning = [
        ZwiftActivity(
            activityId: "3",
            activityTs: today,
            distanceKm: 10.0,
            durationMin: 50.0,
            avgWatts: 0,
            activityType: .running
        ),
        ZwiftActivity(
            activityId: "4",
            activityTs: calendar.date(byAdding: .day, value: -2, to: today)!,
            distanceKm: 8.0,
            durationMin: 40.0,
            avgWatts: 0,
            activityType: .running
        )
    ]
    
    let sampleSwimming = [
        ZwiftActivity(
            activityId: "5",
            activityTs: calendar.date(byAdding: .day, value: -5, to: today)!,
            distanceKm: 2.0,
            durationMin: 45.0,
            avgWatts: 0,
            activityType: .swimming
        )
    ]
    
    return VStack(spacing: 20) {
        WeeklyActivityCircles(
            cyclingActivities: sampleCycling,
            runningActivities: sampleRunning,
            swimmingActivities: sampleSwimming,
            manualExerciseLogs: []
        )
        .padding()
    }
}
