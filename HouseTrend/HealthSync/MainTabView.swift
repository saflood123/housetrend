import SwiftUI
import UIKit

// MARK: - Main Tab View

struct MainTabView: View {
    @StateObject private var viewModel = DashboardViewModel()
    @EnvironmentObject var healthManager: HealthKitManager
    @EnvironmentObject var authManager: AuthManager
    @EnvironmentObject var socialManager: SocialManager
    @EnvironmentObject var supabaseAuth: SupabaseAuthManager
    @State private var selectedTab = 0

    var body: some View {
        TabView(selection: $selectedTab) {
            TodayView(selectedTab: $selectedTab)
                .tabItem { Label("Highlights", systemImage: "house.fill") }
                .tag(0)

            TodayVsAverageSheet()
                .tabItem { Label("Progress", systemImage: "chart.line.uptrend.xyaxis") }
                .tag(1)

            ChartsView()
                .tabItem { Label("Charts", systemImage: "chart.bar.fill") }
                .tag(2)

            ActivityFeedView()
                .tabItem { Label("Feed", systemImage: "person.2") }
                .tag(3)

            ProfileTabView()
                .tabItem { Label("Profile", systemImage: "person.fill") }
                .tag(4)
        }
        .environmentObject(viewModel)
        .task {
            let userId = authManager.currentUser?.id ?? ""
            viewModel.userId = userId
            healthManager.userId = userId
            viewModel.supabaseAuth = supabaseAuth

            viewModel.loadFromCache()

            async let healthLoad: Void  = viewModel.loadHealthKit(using: healthManager)
            async let feedLoad: Void    = socialManager.fetchFeed()
            async let stockLoad: Void  = viewModel.loadStockQuotes()
            _ = await (healthLoad, feedLoad, stockLoad)
            healthManager.startObservingWeight()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
            Task { await viewModel.loadHealthKit(using: healthManager) }
            Task { await viewModel.loadStockQuotes() }
        }
        .onChange(of: healthManager.weightChangeToken) { _, _ in
            Task { await viewModel.loadWeight(using: healthManager) }
        }
    }
}

// MARK: - Dashboard / Today Tab

struct TodayView: View {
    @Binding var selectedTab: Int
    @EnvironmentObject private var viewModel: DashboardViewModel
    @EnvironmentObject private var healthManager: HealthKitManager
    @EnvironmentObject private var social: SocialManager
    @AppStorage("weightUnit") private var weightUnitRaw: String = WeightUnit.kg.rawValue
    @AppStorage("showSteps") private var showSteps = true
    @AppStorage("showHeartRate") private var showHeartRate = true
    @AppStorage("showHeartRateRange") private var showHeartRateRange = true
    @AppStorage("showHRV") private var showHRV = true
    @AppStorage("showVO2Max") private var showVO2Max = true
    @AppStorage("showWeight") private var showWeight = true
    @AppStorage("showBloodPressure") private var showBloodPressure = true
    @AppStorage("showKetoDays") private var showKetoDays = true
    @AppStorage("showStockPrices") private var showStockPrices = true
    @State private var showStepsChart = false
    @State private var showHeartRateChart = false
    @State private var showWeightChart = false
    @State private var showWeightPermissionInfo = false
    @State private var showExerciseLog = false
    @State private var showEditDashboard = false
    @State private var showWeightEntry = false
    @State private var showBloodPressureEntry = false
    @State private var showBloodPressureChart = false
    @State private var showKetoPPMEntry = false

    @State private var daysBack: Int = 0
    @AppStorage("userDOB") private var userDOBInterval: Double = Date(timeIntervalSince1970: 0).timeIntervalSince1970
    @AppStorage("userSex") private var userSexRaw: String = BiologicalSex.male.rawValue

    private var userSex: BiologicalSex { BiologicalSex(rawValue: userSexRaw) ?? .male }
    private var userAge: Int {
        let dob = Date(timeIntervalSince1970: userDOBInterval)
        return Calendar.current.dateComponents([.year], from: dob, to: Date()).year ?? 40
    }
    private var weightUnit: WeightUnit { WeightUnit(rawValue: weightUnitRaw) ?? .kg }
    private var healthBenchmarks: HealthBenchmarks { HealthBenchmarks(age: userAge, sex: userSex) }

    /// Classifies a value against the same age/sex benchmark bands used elsewhere
    /// in the app (HealthBenchmarks), so cards like Steps/Heart Rate/HRV/VO2 Max
    /// get the same "how good is this" label Blood Pressure already has.
    private func benchmarkCategory(
        _ value: Double,
        benchmark: (excellent: Double, good: Double, average: Double),
        higherIsBetter: Bool
    ) -> (label: String, color: Color) {
        let hitsExcellent = higherIsBetter ? value >= benchmark.excellent : value <= benchmark.excellent
        let hitsGood       = higherIsBetter ? value >= benchmark.good      : value <= benchmark.good
        let hitsAverage    = higherIsBetter ? value >= benchmark.average   : value <= benchmark.average
        if hitsExcellent { return ("Excellent", .green) }
        if hitsGood       { return ("Good", .mint) }
        if hitsAverage    { return ("Average", .yellow) }
        return ("Below Average", .orange)
    }

    /// Standard WHO BMI bands. Needs height — pulled automatically from Apple
    /// Health (fetchLatestHeight) rather than asking the user to enter it here.
    private func bmiCategory(weightKg: Double, heightMeters: Double) -> (label: String, color: Color) {
        let bmi = weightKg / (heightMeters * heightMeters)
        if bmi < 18.5 { return ("Underweight", .blue) }
        if bmi < 25   { return ("Normal", .green) }
        if bmi < 30   { return ("Overweight", .orange) }
        return ("Obese", .red)
    }

    private var selectedDay: Date {
        Calendar.current.date(byAdding: .day, value: -daysBack, to: Calendar.current.startOfDay(for: Date()))!
    }

    private var dayTitle: String {
        if daysBack == 0 { return "Today" }
        if daysBack == 1 { return "Yesterday" }
        let fmt = DateFormatter()
        fmt.dateFormat = "EEEE d MMM"
        return fmt.string(from: selectedDay)
    }

    private func valueForDay(_ metrics: [DailyMetric]) -> Double? {
        metrics.first { Calendar.current.isDate($0.date, inSameDayAs: selectedDay) }?.value
    }

    /// Like valueForDay, but falls back to the most recent reading when the
    /// selected day has none — for metrics that aren't recorded every single
    /// day (HRV, VO2 Max), unlike steps/heart rate which accumulate
    /// continuously and so should only ever show the exact day's value.
    private func valueForDayWithFallback(_ metrics: [DailyMetric]) -> Double? {
        let sorted = metrics.sorted(by: { $0.date > $1.date })
        if let match = sorted.first(where: { Calendar.current.isDate($0.date, inSameDayAs: selectedDay) }) {
            return match.value
        }
        return sorted.first?.value
    }

    /// Lowest/highest heart rate reading for the selected day (exact day only —
    /// like steps/heart rate, showing a different day's range would be misleading).
    private var heartRateRangeForSelectedDay: (min: Int, max: Int)? {
        guard let minV = valueForDay(viewModel.heartRateMin),
              let maxV = valueForDay(viewModel.heartRateMax)
        else { return nil }
        return (Int(minV.rounded()), Int(maxV.rounded()))
    }

    /// Weight for the selected day, falling back to the most recent reading.
    private var weightForSelectedDay: (value: Double, isExact: Bool)? {
        let sorted = viewModel.weightLog.sorted(by: { $0.date > $1.date })
        // Try the selected day first
        if let match = sorted.first(where: { Calendar.current.isDate($0.date, inSameDayAs: selectedDay) }) {
            return (match.value, true)
        }
        // Fall back to the most recent reading
        if let latest = sorted.first {
            return (latest.value, false)
        }
        return nil
    }

    /// All of the selected day's readings, newest first — a day can have more
    /// than one (morning/evening, before/after medication, etc.).
    private var bloodPressureReadingsForSelectedDay: [BloodPressureReading] {
        viewModel.bloodPressureReadings
            .filter { Calendar.current.isDate($0.date, inSameDayAs: selectedDay) }
            .sorted { $0.date > $1.date }
    }

    /// Blood pressure for the selected day, falling back to the most recent reading.
    private var bloodPressureForSelectedDay: (systolic: Double, diastolic: Double, isExact: Bool)? {
        if let match = bloodPressureReadingsForSelectedDay.first {
            return (match.systolic, match.diastolic, true)
        }
        if let latest = viewModel.bloodPressureReadings.sorted(by: { $0.date > $1.date }).first {
            return (latest.systolic, latest.diastolic, false)
        }
        return nil
    }

    /// Standard AHA-style blood pressure categories, color-coded from good (green)
    /// to concerning (red), so a reading's meaning is obvious at a glance rather
    /// than just showing raw numbers.
    /// Per-number AHA categories (each column of the standard chart classified
    /// independently), so systolic and diastolic can each be labeled clearly on
    /// their own line instead of one combined, sometimes-ambiguous label.
    private func systolicCategory(_ value: Double) -> (label: String, color: Color) {
        if value > 180 { return ("Crisis", .red) }
        if value >= 140 { return ("High (Stage 2)", .red) }
        if value >= 130 { return ("High (Stage 1)", .orange) }
        if value >= 120 { return ("Elevated", .yellow) }
        if value < 90 { return ("Low", .blue) }
        return ("Normal", .green)
    }

    private func diastolicCategory(_ value: Double) -> (label: String, color: Color) {
        if value > 120 { return ("Crisis", .red) }
        if value >= 90 { return ("High (Stage 2)", .red) }
        if value >= 80 { return ("High (Stage 1)", .orange) }
        if value < 60 { return ("Low", .blue) }
        return ("Normal", .green)
    }

    /// Latest PPM reading (any day, most recent)
    private var latestKetoPPM: Double? {
        viewModel.ketoPPMLog.sorted(by: { $0.date > $1.date }).first?.value
    }

    /// Converts the latest breath acetone PPM reading to a 0–6 ketosis level.
    /// 0 = none, 1 = minimal, 2 = light, 3 = moderate, 4 = optimal, 5 = high, 6 = dangerous
    private var ketoLevel: Int? {
        let cal = Calendar.current
        guard let latest = viewModel.ketoPPMLog
            .sorted(by: { $0.date > $1.date })
            .first(where: { cal.isDate($0.date, inSameDayAs: Date()) })
        else { return nil }
        let ppm = latest.value
        switch ppm {
        case ..<1:    return 0  // No ketosis
        case 1..<2:   return 1  // Minimal
        case 2..<5:   return 2  // Light
        case 5..<10:  return 3  // Moderate
        case 10..<20: return 4  // Optimal
        case 20..<40: return 5  // High
        default:      return 6  // Dangerous
        }
    }

    private func ketoLevelLabel(_ level: Int) -> String {
        switch level {
        case 0: return "None"
        case 1: return "Minimal"
        case 2: return "Light"
        case 3: return "Moderate"
        case 4: return "Optimal"
        case 5: return "High"
        case 6: return "Dangerous"
        default: return "—"
        }
    }

    private func ketoLevelColor(_ level: Int) -> Color {
        switch level {
        case 0: return .gray
        case 1: return .yellow
        case 2: return .green
        case 3: return .mint
        case 4: return .orange
        case 5: return .red
        case 6: return .purple
        default: return .gray
        }
    }

    private var ketoStreak: Int {
        let cal = Calendar.current
        let sorted = viewModel.ketoLog
            .filter { $0.wasKeto }
            .map { cal.startOfDay(for: $0.date) }
            .sorted(by: >)
        guard let first = sorted.first,
              cal.isDate(first, inSameDayAs: cal.startOfDay(for: Date())) else { return 0 }
        var streak = 1
        for i in 1..<sorted.count {
            let expected = cal.date(byAdding: .day, value: -i, to: cal.startOfDay(for: Date()))!
            if cal.isDate(sorted[i], inSameDayAs: expected) {
                streak += 1
            } else {
                break
            }
        }
        return streak
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    HStack(alignment: .center) {
                        Text("Health")
                            .font(.headline)
                            .foregroundStyle(.orange)
                        Button { showEditDashboard = true } label: {
                            Image(systemName: "slider.horizontal.3")
                                .font(.headline)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        AppModeMenu()
                            .font(.title2)
                            .labelStyle(.iconOnly)
                    }

                    HStack(spacing: 12) {
                        Button {
                            withAnimation { daysBack = min(29, daysBack + 1) }
                        } label: {
                            Image(systemName: "chevron.left")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }

                        Text(dayTitle)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)

                        Button {
                            withAnimation { daysBack = max(0, daysBack - 1) }
                        } label: {
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(daysBack > 0 ? Color.secondary : Color.clear)
                        }
                        .disabled(daysBack == 0)

                        Spacer()

                        if daysBack > 0 {
                            Button {
                                withAnimation { daysBack = 0 }
                            } label: {
                                Text("Today")
                                    .font(.caption.weight(.medium))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(.blue.opacity(0.12), in: Capsule())
                                    .foregroundStyle(.blue)
                            }
                        }
                    }

                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                        if showSteps {
                            let steps = valueForDay(viewModel.steps)
                            Button { showStepsChart = true } label: {
                                TodayStatCard(
                                    label: "Steps",
                                    value: steps.map { v in
                                        v >= 1000 ? String(format: "%.1fk", v / 1000) : "\(Int(v))"
                                    } ?? "—",
                                    icon: "figure.walk", color: .blue,
                                    subtitle: steps.map {
                                        benchmarkCategory($0, benchmark: healthBenchmarks.steps, higherIsBetter: true).label
                                    },
                                    subtitleColor: steps.map {
                                        benchmarkCategory($0, benchmark: healthBenchmarks.steps, higherIsBetter: true).color
                                    }
                                )
                            }
                            .buttonStyle(.plain)
                        }
                        if showHeartRate {
                            let rhr = valueForDay(viewModel.heartRate)
                            Button { showHeartRateChart = true } label: {
                                TodayStatCard(
                                    label: "Heart Rate",
                                    value: rhr.map { "\(Int($0)) bpm" } ?? "—",
                                    icon: "heart.fill", color: .red,
                                    subtitle: rhr.map {
                                        benchmarkCategory($0, benchmark: healthBenchmarks.rhr, higherIsBetter: false).label
                                    },
                                    subtitleColor: rhr.map {
                                        benchmarkCategory($0, benchmark: healthBenchmarks.rhr, higherIsBetter: false).color
                                    }
                                )
                            }
                            .buttonStyle(.plain)
                        }
                        if showHeartRateRange {
                            TodayStatCard(
                                label: "Heart Rate Range",
                                value: heartRateRangeForSelectedDay.map { "\($0.min)-\($0.max)" } ?? "—",
                                icon: "heart.text.square", color: .pink
                            )
                        }
                        if showHRV {
                            let hrv = valueForDayWithFallback(viewModel.hrv)
                            TodayStatCard(
                                label: "HRV",
                                value: hrv.map { String(format: "%.0f ms", $0) } ?? "—",
                                icon: "waveform.path.ecg", color: .teal,
                                subtitle: hrv.map {
                                    benchmarkCategory($0, benchmark: healthBenchmarks.hrv, higherIsBetter: true).label
                                },
                                subtitleColor: hrv.map {
                                    benchmarkCategory($0, benchmark: healthBenchmarks.hrv, higherIsBetter: true).color
                                }
                            )
                        }
                        if showVO2Max {
                            let vo2 = valueForDayWithFallback(viewModel.vo2Max)
                            TodayStatCard(
                                label: "VO₂ Max",
                                value: vo2.map { String(format: "%.1f", $0) } ?? "—",
                                icon: "lungs.fill", color: .purple,
                                subtitle: vo2.map {
                                    benchmarkCategory($0, benchmark: healthBenchmarks.vo2Max, higherIsBetter: true).label
                                },
                                subtitleColor: vo2.map {
                                    benchmarkCategory($0, benchmark: healthBenchmarks.vo2Max, higherIsBetter: true).color
                                }
                            )
                        }
                        if showWeight {
                            let bmi = weightForSelectedDay.flatMap { reading in
                                viewModel.heightMeters.map { bmiCategory(weightKg: reading.value, heightMeters: $0) }
                            }
                            Button { showWeightChart = true } label: {
                                TodayStatCard(
                                    label: "Weight",
                                    value: weightForSelectedDay.map {
                                        weightUnit.formatDisplay(weightUnit.fromKg($0.value))
                                    } ?? "—",
                                    icon: "scalemass.fill", color: .brown,
                                    subtitle: bmi?.label,
                                    subtitleColor: bmi?.color
                                )
                            }
                            .buttonStyle(.plain)
                            .overlay(alignment: .topTrailing) {
                                Button { showWeightPermissionInfo = true } label: {
                                    Image(systemName: "info.circle")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                .padding(8)
                            }
                        }
                        if showBloodPressure {
                            Button {
                                if bloodPressureReadingsForSelectedDay.isEmpty {
                                    showBloodPressureEntry = true
                                } else {
                                    showBloodPressureChart = true
                                }
                            } label: {
                                BloodPressureStatCard(
                                    systolic: bloodPressureForSelectedDay?.systolic,
                                    diastolic: bloodPressureForSelectedDay?.diastolic,
                                    systolicCategory: bloodPressureForSelectedDay.map { systolicCategory($0.systolic) },
                                    diastolicCategory: bloodPressureForSelectedDay.map { diastolicCategory($0.diastolic) }
                                )
                            }
                            .buttonStyle(.plain)
                            .overlay(alignment: .topTrailing) {
                                if bloodPressureReadingsForSelectedDay.count > 1 {
                                    Text("x\(bloodPressureReadingsForSelectedDay.count)")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(.orange)
                                        .padding(8)
                                }
                            }
                        }
                        if showKetoDays {
                            VStack(spacing: 0) {
                                TodayStatCard(
                                    label: "Ketosis",
                                    value: ketoLevel.map { "Level \($0)" } ?? "—",
                                    icon: "leaf.fill",
                                    color: ketoLevel.map { ketoLevelColor($0) } ?? .green
                                )
                                if let level = ketoLevel {
                                    HStack(spacing: 6) {
                                        Circle()
                                            .fill(ketoLevelColor(level))
                                            .frame(width: 6, height: 6)
                                        Text(ketoLevelLabel(level))
                                            .font(.caption2.weight(.medium))
                                            .foregroundStyle(.secondary)
                                        if let ppm = latestKetoPPM {
                                            Text("·")
                                                .foregroundStyle(.secondary)
                                            Text(String(format: "%.1f PPM", ppm))
                                                .font(.caption2.weight(.semibold))
                                                .foregroundStyle(.orange)
                                        }
                                        if ketoStreak > 0 {
                                            Text("·")
                                                .foregroundStyle(.secondary)
                                            Text("\(ketoStreak) day streak")
                                                .font(.caption2.weight(.semibold))
                                                .foregroundStyle(.green)
                                        }
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
                                    .offset(y: -4)
                                }
                            }
                            .onTapGesture { showKetoPPMEntry = true }
                        }
                        if showStockPrices {
                            ForEach(viewModel.stockQuotes) { quote in
                                TodayStatCard(
                                    label: quote.symbol,
                                    value: String(format: "$%.2f", quote.price),
                                    icon: quote.changePercent >= 0 ? "chart.line.uptrend.xyaxis" : "chart.line.downtrend.xyaxis",
                                    color: quote.changePercent >= 0 ? .green : .red
                                )
                            }
                        }
                    }

                    let weeklyCircles = WeeklyActivityCircles(
                        cyclingActivities: viewModel.cyclingActivities,
                        runningActivities: viewModel.runningActivities,
                        swimmingActivities: viewModel.swimmingActivities,
                        manualExerciseLogs: viewModel.manualExerciseLogs,
                        gymSessions: viewModel.gymSessions,
                        onDeleteActivity: { viewModel.deleteManualExercise(activityId: $0) },
                        onDeleteGymSession: { viewModel.deleteGymSession(id: $0) },
                        onAddActivity: { showExerciseLog = true },
                        onEditActivity: { viewModel.updateManualExercise($0) },
                        onEditGymSession: { viewModel.updateGymSession($0) }
                    )

                    HStack {
                        Label("Activity", systemImage: "figure.run")
                            .font(.headline)
                            .foregroundStyle(.orange)
                            .contentShape(Rectangle())
                            .onTapGesture { showExerciseLog = true }
                        Button { showExerciseLog = true } label: {
                            Image(systemName: "plus.circle.fill")
                                .foregroundStyle(.orange)
                                .font(.title3)
                        }
                        Spacer()
                        weeklyCircles.streakBadge
                    }

                    weeklyCircles

                    ExerciseTodayWeekCard(
                            cyclingActivities: viewModel.cyclingActivities,
                            runningActivities: viewModel.runningActivities,
                            swimmingActivities: viewModel.swimmingActivities,
                            manualExerciseLogs: viewModel.manualExerciseLogs,
                            exerciseMinutes: viewModel.exerciseMinutes,
                            healthKitWorkouts: viewModel.healthKitWorkouts,
                            steps: viewModel.steps,
                            gymSessions: viewModel.gymSessions,
                            daysBack: $daysBack,
                            onEditActivity: { viewModel.updateManualExercise($0) },
                            onDeleteActivity: { viewModel.deleteManualExercise(activityId: $0) },
                            onEditGymSession: { viewModel.updateGymSession($0) },
                            onDeleteGymSession: { viewModel.deleteGymSession(id: $0) },
                            benchmarks: HealthBenchmarks(age: userAge, sex: userSex)
                    )

                    HStack {
                        Label("Personal Bests", systemImage: "trophy.fill")
                            .font(.headline)
                            .foregroundStyle(.orange)
                        Spacer()
                    }

                    PRCard(
                        runningPRs: viewModel.runningPRs,
                        cyclingPRs: viewModel.cyclingPRs,
                        steps: viewModel.steps,
                        walkingSpeed: viewModel.walkingSpeed,
                        ketoPPMLog: viewModel.ketoPPMLog,
                        showKetoDays: showKetoDays
                    )

                    if viewModel.isRefreshing {
                        HStack(spacing: 8) {
                            ProgressView().scaleEffect(0.8)
                            Text("Refreshing…").font(.caption).foregroundStyle(.secondary)
                        }
                    } else if let date = viewModel.lastRefreshed {
                        Text("Updated \(date.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption).foregroundStyle(.secondary)
                    }

                    DashboardFeedSection(feed: social.feed, isLoading: social.isFeedLoading)
                }
                .padding(.horizontal)
                .padding(.bottom)
            }
            .toolbar(.hidden, for: .navigationBar)
            .simultaneousGesture(
                DragGesture(minimumDistance: 50, coordinateSpace: .local)
                    .onEnded { value in
                        guard abs(value.translation.width) > abs(value.translation.height) * 1.5 else { return }
                        if value.translation.width < -50 {
                            withAnimation { daysBack = min(29, daysBack + 1) }
                        } else if value.translation.width > 50 {
                            withAnimation { daysBack = max(0, daysBack - 1) }
                        }
                    }
            )

            .sheet(isPresented: $showEditDashboard) {
                EditDashboardSheet(
                    showSteps: $showSteps,
                    showHeartRate: $showHeartRate,
                    showHeartRateRange: $showHeartRateRange,
                    showHRV: $showHRV,
                    showVO2Max: $showVO2Max,
                    showWeight: $showWeight,
                    showBloodPressure: $showBloodPressure,
                    showKetoDays: $showKetoDays,
                    showStockPrices: $showStockPrices
                )
            }
            .sheet(isPresented: $showExerciseLog) {
                ExerciseLogSheet(onSave: { entry, isPublic in
                    viewModel.addManualExercise(entry)
                    if isPublic {
                        Task {
                            await social.postActivity(
                                activityType: entry.workoutName ?? "Other",
                                distanceKm: entry.distanceKm,
                                durationMin: entry.durationMin,
                                avgWatts: entry.avgWatts
                            )
                        }
                    }
                }, onSaveGym: { session in
                    viewModel.addGymSession(session)
                }, previousGymSessions: viewModel.gymSessions,
                onLogKeto: { ppm in viewModel.addKetoPPM(date: Date(), ppm: ppm) })
            }
            .sheet(isPresented: $showStepsChart) {
                MetricDetailSheet(
                    title: "Steps",
                    systemImage: "figure.walk",
                    color: .blue,
                    data: viewModel.steps,
                    formatValue: { v in
                        v >= 1000 ? String(format: "%.1fk", v / 1000) : "\(Int(v))"
                    }
                )
            }
            .sheet(isPresented: $showHeartRateChart) {
                MetricDetailSheet(
                    title: "Resting Heart Rate",
                    systemImage: "heart.fill",
                    color: .red,
                    data: viewModel.heartRate,
                    formatValue: { "\(Int($0)) bpm" }
                )
            }
            .sheet(isPresented: $showWeightChart) {
                MetricDetailSheet(
                    title: "Weight",
                    systemImage: "scalemass.fill",
                    color: .brown,
                    data: viewModel.weightLog.map { DailyMetric(date: $0.date, value: weightUnit.fromKg($0.value)) },
                    formatValue: { weightUnit.formatDisplay($0) },
                    isLineChart: true,
                    onAddEntry: {
                        showWeightChart = false
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                            showWeightEntry = true
                        }
                    }
                )
            }
            .sheet(isPresented: $showWeightEntry) {
                WeightLogSheet(weightUnit: weightUnit) { kg in
                    Task { @MainActor in
                        try? await healthManager.saveWeight(kg: kg)
                        await viewModel.loadWeight(using: healthManager)
                    }
                }
            }
            .sheet(isPresented: $showBloodPressureEntry) {
                BloodPressureLogSheet { systolic, diastolic, date in
                    Task { @MainActor in
                        try? await healthManager.saveBloodPressure(systolic: systolic, diastolic: diastolic, date: date)
                        await viewModel.loadBloodPressure(using: healthManager)
                    }
                }
            }
            .sheet(isPresented: $showBloodPressureChart) {
                BloodPressureChartSheet(readings: viewModel.bloodPressureReadings) {
                    showBloodPressureChart = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                        showBloodPressureEntry = true
                    }
                }
            }
            .sheet(isPresented: $showKetoPPMEntry) {
                KetoPPMEntrySheet { ppm in
                    viewModel.addKetoPPM(date: Date(), ppm: ppm)
                }
            }
            .alert("Enable Weight in Apple Health", isPresented: $showWeightPermissionInfo) {
                Button("Open Settings") {
                    if let url = URL(string: "x-apple-health://") {
                        UIApplication.shared.open(url)
                    }
                }
                Button("OK", role: .cancel) { }
            } message: {
                Text("To see your weight data, open the Health app, go to Browse > Body Measurements > Weight > Data Sources & Access, and make sure HealthSync has read access enabled.")
            }
        }
    }
}

// MARK: - Keto PPM Entry Sheet

struct KetoPPMEntrySheet: View {
    let onSave: (Double) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var ppmText = ""

    private var parsedPPM: Double? {
        guard let v = Double(ppmText), v > 0 else { return nil }
        return v
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        TextField("e.g. 4.2", text: $ppmText)
                            .keyboardType(.decimalPad)
                            .font(.system(size: 44, weight: .light, design: .rounded))
                            .multilineTextAlignment(.center)
                        Text("PPM")
                            .font(.title.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Breath Acetone")
                }
            }
            .navigationTitle("Log Keto Reading")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if let ppm = parsedPPM {
                            onSave(ppm)
                            dismiss()
                        }
                    }
                    .disabled(parsedPPM == nil)
                }
            }
        }
    }
}

// MARK: - PR Card

private struct PRCard: View {
    let runningPRs: [RunningPR]
    let cyclingPRs: [CyclingPR]
    var steps: [DailyMetric] = []
    var walkingSpeed: [DailyMetric] = []
    var ketoPPMLog: [DailyMetric] = []
    var showKetoDays: Bool = false

    // Best single-day steps
    private var bestSteps: (value: Int, date: Date)? {
        guard let best = steps.max(by: { $0.value < $1.value }), best.value > 0 else { return nil }
        return (Int(best.value), best.date)
    }

    // Top walking speed from HealthKit (m/s -> km/h)
    private var topWalkingSpeed: (kmh: Double, date: Date)? {
        guard let best = walkingSpeed.max(by: { $0.value < $1.value }), best.value > 0 else { return nil }
        return (best.value * 3.6, best.date)
    }

    // Highest ketosis PPM
    private var bestKetoPPM: (value: Double, date: Date)? {
        guard showKetoDays,
              let best = ketoPPMLog.max(by: { $0.value < $1.value }), best.value > 0 else { return nil }
        return (best.value, best.date)
    }

    private var hasAnyPR: Bool {
        !runningPRs.isEmpty || !cyclingPRs.isEmpty || bestSteps != nil || topWalkingSpeed != nil || bestKetoPPM != nil
    }

    var body: some View {
        if hasAnyPR {
            VStack(alignment: .leading, spacing: 14) {
                if !runningPRs.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Label("Running", systemImage: "figure.run")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.green)
                        ForEach(runningPRs) { pr in
                            HStack {
                                Text(pr.label)
                                    .font(.caption.weight(.medium))
                                    .frame(width: 80, alignment: .leading)
                                if pr.label == "Longest Run" {
                                    Text(String(format: "%.1f km", pr.distanceKm))
                                        .font(.caption.weight(.semibold))
                                        .monospacedDigit()
                                    Text(pr.formattedTime)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                } else {
                                    Text(pr.formattedTime)
                                        .font(.caption.weight(.semibold))
                                        .monospacedDigit()
                                    Text(pr.formattedPace)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(pr.date.formatted(.dateTime.day().month(.abbreviated)))
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                            }
                        }
                    }
                }

                if !cyclingPRs.isEmpty {
                    if !runningPRs.isEmpty { Divider() }
                    VStack(alignment: .leading, spacing: 6) {
                        Label("Cycling", systemImage: "bicycle")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.orange)
                        ForEach(cyclingPRs) { pr in
                            HStack {
                                Text(pr.label)
                                    .font(.caption.weight(.medium))
                                    .frame(width: 90, alignment: .leading)
                                Text(pr.formattedValue)
                                    .font(.caption.weight(.semibold))
                                    .monospacedDigit()
                                Spacer()
                                Text(pr.date.formatted(.dateTime.day().month(.abbreviated)))
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                            }
                        }
                    }
                }

                if bestSteps != nil || topWalkingSpeed != nil {
                    if !runningPRs.isEmpty || !cyclingPRs.isEmpty { Divider() }
                    VStack(alignment: .leading, spacing: 6) {
                        Label("Steps", systemImage: "figure.walk")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.blue)
                        if let s = bestSteps {
                            prRow(label: "Most Steps", value: formatSteps(s.value), date: s.date)
                        }
                        if let sp = topWalkingSpeed {
                            prRow(label: "Top Speed", value: String(format: "%.1f km/h", sp.kmh), date: sp.date)
                        }
                    }
                }

                if let best = bestKetoPPM {
                    Divider()
                    VStack(alignment: .leading, spacing: 6) {
                        Label("Ketosis", systemImage: "leaf.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.green)
                        prRow(label: "Highest PPM", value: String(format: "%.0f PPM", best.value), date: best.date)
                    }
                }
            }
            .padding(12)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        }
    }

    private func prRow(label: String, value: String, date: Date) -> some View {
        HStack {
            Text(label)
                .font(.caption.weight(.medium))
                .frame(width: 110, alignment: .leading)
            Text(value)
                .font(.caption.weight(.semibold))
                .monospacedDigit()
            Spacer()
            Text(date.formatted(.dateTime.day().month(.abbreviated)))
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
    }

    private func formatSteps(_ value: Int) -> String {
        if value >= 1_000 {
            return String(format: "%.1fk", Double(value) / 1_000)
        }
        return "\(value)"
    }
}

// MARK: - Edit Dashboard Sheet

private struct EditDashboardSheet: View {
    @Binding var showSteps: Bool
    @Binding var showHeartRate: Bool
    @Binding var showHeartRateRange: Bool
    @Binding var showHRV: Bool
    @Binding var showVO2Max: Bool
    @Binding var showWeight: Bool
    @Binding var showBloodPressure: Bool
    @Binding var showKetoDays: Bool
    @Binding var showStockPrices: Bool
    @AppStorage("stockTickers") private var stockTickers = ""
    @AppStorage("streakType") private var streakType: String = StreakType.anyActivity.rawValue
    @EnvironmentObject private var viewModel: DashboardViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("Dashboard Cards") {
                    Toggle(isOn: $showSteps) {
                        Label("Steps", systemImage: "figure.walk")
                            .foregroundStyle(.blue)
                    }
                    Toggle(isOn: $showHeartRate) {
                        Label("Heart Rate", systemImage: "heart.fill")
                            .foregroundStyle(.red)
                    }
                    Toggle(isOn: $showHeartRateRange) {
                        Label("Heart Rate Range", systemImage: "heart.text.square")
                            .foregroundStyle(.pink)
                    }
                    Toggle(isOn: $showHRV) {
                        Label("HRV", systemImage: "waveform.path.ecg")
                            .foregroundStyle(.teal)
                    }
                    Toggle(isOn: $showVO2Max) {
                        Label("VO₂ Max", systemImage: "lungs.fill")
                            .foregroundStyle(.purple)
                    }
                    Toggle(isOn: $showWeight) {
                        Label("Weight", systemImage: "scalemass.fill")
                            .foregroundStyle(.brown)
                    }
                    Toggle(isOn: $showBloodPressure) {
                        Label("Blood Pressure", systemImage: "heart.text.square.fill")
                            .foregroundStyle(.red)
                    }
                    Toggle(isOn: $showKetoDays) {
                        Label("Days Keto", systemImage: "leaf.fill")
                            .foregroundStyle(.green)
                    }
                }

                Section {
                    Toggle(isOn: $showStockPrices) {
                        Label("Stock Prices", systemImage: "chart.line.uptrend.xyaxis")
                            .foregroundStyle(.green)
                    }
                    TextField("Tickers (e.g. AAPL, TSLA)", text: $stockTickers)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .onSubmit {
                            Task { await viewModel.loadStockQuotes() }
                        }
                } header: {
                    Text("Stocks")
                } footer: {
                    Text("Enter comma-separated ticker symbols. Prices update each time the app launches.")
                }

                Section("Streak Tracks") {
                    Picker("Count weeks with", selection: $streakType) {
                        ForEach(StreakType.allCases, id: \.self) { type in
                            Label(type.label, systemImage: type.icon).tag(type.rawValue)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }
            }
            .navigationTitle("Edit Dashboard")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: - Streak Type

enum StreakType: String, CaseIterable {
    case anyActivity = "any"
    case cycling     = "cycling"
    case running     = "running"
    case swimming    = "swimming"
    case gym         = "gym"

    var label: String {
        switch self {
        case .anyActivity: return "Any activity"
        case .cycling:     return "Cycling"
        case .running:     return "Running"
        case .swimming:    return "Swimming"
        case .gym:         return "Gym"
        }
    }

    var icon: String {
        switch self {
        case .anyActivity: return "flame.fill"
        case .cycling:     return "bicycle"
        case .running:     return "shoe.fill"
        case .swimming:    return "figure.water.fitness"
        case .gym:         return "dumbbell.fill"
        }
    }
}

// MARK: - Chart Settings Sheet

private struct ChartSettingsSheet: View {
    @AppStorage("chartShowSteps")       private var showSteps = true
    @AppStorage("chartShowHeartRate")   private var showHeartRate = true
    @AppStorage("chartShowVO2Max")      private var showVO2Max = true
    @AppStorage("chartShowHRV")         private var showHRV = true
    @AppStorage("chartShowWeight")      private var showWeight = true
    @AppStorage("chartShowExercise")    private var showExercise = true
    @AppStorage("chartShowCycling")     private var showCycling = true
    @AppStorage("chartShowRunning")     private var showRunning = true
    @AppStorage("chartShowSwimming")    private var showSwimming = true
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("Health Charts") {
                    Toggle(isOn: $showSteps) {
                        Label("Steps", systemImage: "figure.walk")
                            .foregroundStyle(.blue)
                    }
                    Toggle(isOn: $showHeartRate) {
                        Label("Resting Heart Rate", systemImage: "heart.fill")
                            .foregroundStyle(.red)
                    }
                    Toggle(isOn: $showVO2Max) {
                        Label("VO₂ Max", systemImage: "lungs.fill")
                            .foregroundStyle(.purple)
                    }
                    Toggle(isOn: $showHRV) {
                        Label("Heart Rate Variability", systemImage: "waveform.path.ecg")
                            .foregroundStyle(.teal)
                    }
                    Toggle(isOn: $showWeight) {
                        Label("Weight", systemImage: "scalemass.fill")
                            .foregroundStyle(.brown)
                    }
                }
                Section("Exercise Charts") {
                    Toggle(isOn: $showExercise) {
                        Label("Weekly Exercise Hours", systemImage: "clock.fill")
                            .foregroundStyle(.orange)
                    }
                    Toggle(isOn: $showCycling) {
                        Label("Cycling", systemImage: "bicycle")
                            .foregroundStyle(.orange)
                    }
                    Toggle(isOn: $showRunning) {
                        Label("Running", systemImage: "figure.run")
                            .foregroundStyle(.green)
                    }
                    Toggle(isOn: $showSwimming) {
                        Label("Swimming", systemImage: "figure.open.water.swim")
                            .foregroundStyle(.cyan)
                    }
                }
            }
            .navigationTitle("Visible Charts")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.large])
    }
}

// MARK: - Feature Request Sheet

private struct FeatureRequestSheet: View {
    @EnvironmentObject private var social: SocialManager
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var description = ""
    @State private var category = "General"
    @State private var submitted = false
    @State private var isSubmitting = false
    @State private var errorMessage: String?

    private let categories = ["General", "Health Charts", "Exercise", "Social", "Notifications", "Other"]

    var body: some View {
        NavigationStack {
            if submitted {
                VStack(spacing: 20) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 60))
                        .foregroundStyle(.green)
                    Text("Thank you!")
                        .font(.title2.weight(.bold))
                    Text("Your feature request has been submitted.")
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button("Done") { dismiss() }
                        .buttonStyle(.borderedProminent)
                        .tint(.blue)
                        .padding(.top)
                }
                .padding()
            } else {
                Form {
                    Section {
                        TextField("Feature title", text: $title)
                        Picker("Category", selection: $category) {
                            ForEach(categories, id: \.self) { Text($0) }
                        }
                    } header: {
                        Text("What would you like to see?")
                    }

                    Section {
                        TextEditor(text: $description)
                            .frame(minHeight: 120)
                    } header: {
                        Text("Description")
                    } footer: {
                        Text("Tell us more about the feature and how it would help you.")
                    }

                    Section {
                        Button {
                            Task { await submitRequest() }
                        } label: {
                            HStack {
                                Spacer()
                                if isSubmitting {
                                    ProgressView()
                                } else {
                                    Label("Submit Request", systemImage: "paperplane.fill")
                                        .font(.headline)
                                }
                                Spacer()
                            }
                        }
                        .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty || isSubmitting)
                    }

                    if let error = errorMessage {
                        Section {
                            Text(error)
                                .font(.caption)
                                .foregroundStyle(.red)
                        }
                    }
                }
            }
        }
        .navigationTitle("Request a Feature")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Cancel") { dismiss() }
            }
        }
        .presentationDetents([.large])
    }

    private func submitRequest() async {
        isSubmitting = true
        errorMessage = nil
        let success = await social.submitFeatureRequest(
            title: title,
            description: description,
            category: category
        )
        isSubmitting = false
        if success {
            withAnimation { submitted = true }
        } else {
            errorMessage = "Failed to submit. Please check your connection and try again."
        }
    }
}

// MARK: - Today Stat Card

struct TodayStatCard: View {
    let label: String
    let value: String
    let icon: String
    let color: Color
    var subtitle: String? = nil
    var subtitleColor: Color? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(label, systemImage: icon)
                .font(.caption.weight(.medium))
                .foregroundStyle(color)
                .lineLimit(1)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if let subtitle {
                    Spacer(minLength: 4)
                    Text(subtitle)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(subtitleColor ?? .secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
    }
}

/// Shows systolic and diastolic on separate lines, each independently classified
/// against the standard AHA chart (rather than one combined label), since the two
/// numbers can land in different categories.
struct BloodPressureStatCard: View {
    let systolic: Double?
    let diastolic: Double?
    let systolicCategory: (label: String, color: Color)?
    let diastolicCategory: (label: String, color: Color)?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Blood Pressure", systemImage: "heart.text.square.fill")
                .font(.caption.weight(.medium))
                .foregroundStyle(.red)
                .lineLimit(1)
            if let systolic, let diastolic, let systolicCategory, let diastolicCategory {
                VStack(alignment: .leading, spacing: 3) {
                    row(label: "Sys", value: systolic, category: systolicCategory)
                    row(label: "Dia", value: diastolic, category: diastolicCategory)
                }
            } else {
                Text("—")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.primary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    private func row(label: String, value: Double, category: (label: String, color: Color)) -> some View {
        HStack(spacing: 6) {
            Text(label)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
                .frame(width: 22, alignment: .leading)
            Text("\(Int(value.rounded()))")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
            Spacer(minLength: 4)
            Text(category.label)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(category.color)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }
}

// MARK: - Metric Detail Sheet

struct MetricDetailSheet: View {
    let title: String
    let systemImage: String
    let color: Color
    let data: [DailyMetric]
    let formatValue: (Double) -> String
    var isLineChart: Bool = false
    var onAddEntry: (() -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @State private var daysBack: Int = 0
    @State private var selectedDate: Date? = nil

    private let totalDays = 30
    private let visibleDays = 7
    private var maxOffset: Int { totalDays - visibleDays }

    private var visibleRange: ClosedRange<Date> {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let end = cal.date(byAdding: .day, value: -daysBack, to: today)!
        let start = cal.date(byAdding: .day, value: -(visibleDays - 1), to: end)!
        let displayEnd = cal.date(byAdding: .day, value: 1, to: end)!
        return start...displayEnd
    }

    private var rangeTitle: String {
        let fmt = DateFormatter()
        fmt.dateFormat = "d MMM"
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let end = cal.date(byAdding: .day, value: -daysBack, to: today)!
        let start = cal.date(byAdding: .day, value: -(visibleDays - 1), to: end)!
        if daysBack == 0 { return "\(fmt.string(from: start)) – Today" }
        return "\(fmt.string(from: start)) – \(fmt.string(from: end))"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    HStack {
                        Button {
                            withAnimation { daysBack = min(daysBack + 7, maxOffset) }
                        } label: {
                            Image(systemName: "chevron.left")
                        }
                        .disabled(daysBack >= maxOffset)

                        Spacer()
                        Text(rangeTitle)
                            .font(.subheadline.weight(.medium))
                        Spacer()

                        Button {
                            withAnimation { daysBack = max(daysBack - 7, 0) }
                        } label: {
                            Image(systemName: "chevron.right")
                        }
                        .disabled(daysBack == 0)
                    }
                    .padding(.horizontal)

                    ChartCard(
                        title: title,
                        systemImage: systemImage,
                        color: color,
                        data: data,
                        formatValue: formatValue,
                        visibleRange: visibleRange,
                        selectedDate: $selectedDate,
                        isLineChart: isLineChart
                    )
                }
                .padding()
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if let onAddEntry {
                    ToolbarItem(placement: .topBarLeading) {
                        Button { onAddEntry() } label: {
                            Image(systemName: "plus")
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

// MARK: - Profile Tab

struct ProfileTabView: View {
    @EnvironmentObject private var authManager: AuthManager
    @EnvironmentObject private var social: SocialManager
    @EnvironmentObject private var healthManager: HealthKitManager
    @EnvironmentObject private var supabaseAuth: SupabaseAuthManager
    @EnvironmentObject private var viewModel: DashboardViewModel
    @AppStorage("weightUnit") private var weightUnitRaw: String = WeightUnit.kg.rawValue
    @AppStorage("userDOB")    private var userDOBInterval: Double = Date(timeIntervalSince1970: 0).timeIntervalSince1970
    @AppStorage("userSex")    private var userSexRaw: String = BiologicalSex.male.rawValue
    @AppStorage("shareActivities") private var shareActivities = true
    @AppStorage("showStockPrices") private var showStockPrices = true
    @State private var showChartSettings = false
    @State private var showFeatureRequest = false
    @State private var showDeleteAccountConfirm = false
    @State private var isDeletingAccount = false
    @State private var deleteAccountError: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Sync Status") {
                    SyncStatusCard(
                        title: "Health",
                        systemImage: "heart.fill",
                        color: .red,
                        isSyncing: healthManager.isSyncing,
                        lastSyncDate: healthManager.lastSyncDate,
                        lastSyncCount: healthManager.lastSyncCount,
                        countLabel: "samples",
                        errorMessage: healthManager.errorMessage
                    )
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }

                Section("Account") {
                    if let user = authManager.currentUser {
                        if let name = user.fullName, !name.isEmpty {
                            LabeledContent("Name", value: name)
                        }
                        if let email = user.email, !email.isEmpty {
                            LabeledContent("Email", value: email)
                        }
                    }
                    NavigationLink {
                        FriendsView().environmentObject(social)
                    } label: {
                        Label("Friends", systemImage: "person.2.fill")
                    }
                    Button(role: .destructive) {
                        authManager.signOut()
                        supabaseAuth.signOut()
                    } label: {
                        Label("Sign Out", systemImage: "rectangle.portrait.and.arrow.right")
                    }
                    Button(role: .destructive) {
                        showDeleteAccountConfirm = true
                    } label: {
                        if isDeletingAccount {
                            HStack {
                                ProgressView().scaleEffect(0.8)
                                Text("Deleting Account…")
                            }
                        } else {
                            Label("Delete Account", systemImage: "trash")
                        }
                    }
                    .disabled(isDeletingAccount)
                }

                Section {
                    Button {
                        Task { await viewModel.backfillAllHistoryToPostgres(healthKitManager: healthManager) }
                    } label: {
                        if viewModel.isBackfillingHistory {
                            HStack {
                                ProgressView().scaleEffect(0.8)
                                Text("Backfilling…")
                            }
                        } else {
                            Label("Backfill All History to Postgres", systemImage: "icloud.and.arrow.up")
                        }
                    }
                    .disabled(viewModel.isBackfillingHistory)
                    if let message = viewModel.backfillHistoryMessage {
                        Text(message).font(.caption).foregroundStyle(.secondary)
                    }
                } footer: {
                    Text("One-time: pushes your full Apple Health history (as far back as it goes) plus all your existing gym sessions and exercise logs to Postgres. Ongoing syncing already happens automatically — this is only needed once, or if you want to re-sync everything.")
                }

                Section("Profile") {
                    DatePicker("Date of Birth", selection: Binding(
                        get: { Date(timeIntervalSince1970: userDOBInterval) },
                        set: { userDOBInterval = $0.timeIntervalSince1970 }
                    ), in: ...Date(), displayedComponents: .date)
                    Picker("Biological sex", selection: $userSexRaw) {
                        ForEach(BiologicalSex.allCases, id: \.rawValue) { sex in
                            Text(sex.displayName).tag(sex.rawValue)
                        }
                    }
                }

                Section {
                    Toggle(isOn: $shareActivities) {
                        Label("Share Activities", systemImage: shareActivities ? "eye" : "eye.slash")
                    }
                } header: {
                    Text("Privacy")
                } footer: {
                    Text(shareActivities
                         ? "Your activities will appear in friends' feeds."
                         : "Your activities are private and only visible to you.")
                }

                Section("Display") {
                    Picker("Weight unit", selection: $weightUnitRaw) {
                        ForEach(WeightUnit.allCases, id: \.rawValue) { unit in
                            Text(unit.displayName).tag(unit.rawValue)
                        }
                    }
                    Button {
                        showChartSettings = true
                    } label: {
                        Label("Visible Charts", systemImage: "chart.bar.xaxis")
                    }
                    Toggle(isOn: $showStockPrices) {
                        Label("Show Stock Prices", systemImage: "chart.line.uptrend.xyaxis")
                    }
                }

                Section {
                    Button {
                        showFeatureRequest = true
                    } label: {
                        Label("Request a Feature", systemImage: "lightbulb.fill")
                            .foregroundStyle(.yellow)
                    }
                } footer: {
                    Text("Got an idea? Let us know what you'd like to see in HealthSync.")
                }
            }
            .navigationTitle("Profile")
            .sheet(isPresented: $showChartSettings) {
                ChartSettingsSheet()
            }
            .sheet(isPresented: $showFeatureRequest) {
                FeatureRequestSheet()
                    .environmentObject(social)
            }
            .alert("Delete Account?", isPresented: $showDeleteAccountConfirm) {
                Button("Delete", role: .destructive) {
                    Task {
                        isDeletingAccount = true
                        let success = await social.deleteAccount()
                        isDeletingAccount = false
                        if success {
                            authManager.signOut()
                            supabaseAuth.signOut()
                        } else {
                            deleteAccountError = "Could not delete account. Please check your connection and try again."
                        }
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This permanently deletes your account, friends, and shared activity history. This cannot be undone.")
            }
            .alert("Error", isPresented: Binding(
                get: { deleteAccountError != nil },
                set: { if !$0 { deleteAccountError = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(deleteAccountError ?? "")
            }
        }
    }
}

// MARK: - Dashboard Feed Section

private struct DashboardFeedSection: View {
    let feed: [FeedItem]
    let isLoading: Bool

    /// Falls back to sample activity once loading has settled and the real feed is
    /// still empty (new accounts with no friends yet), so this preview is never blank.
    private var displayFeed: [FeedItem] {
        guard !isLoading else { return feed }
        return feed.isEmpty ? FeedItem.sampleFeed : feed
    }

    private var recentItems: [FeedItem] {
        Array(displayFeed.prefix(3))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Activity Feed", systemImage: "bolt.heart.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if !displayFeed.isEmpty {
                    NavigationLink {
                        FullFeedView(feed: displayFeed)
                    } label: {
                        Text("See All")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.blue)
                    }
                }
            }

            if isLoading && feed.isEmpty {
                HStack { Spacer(); ProgressView(); Spacer() }
                    .padding(.vertical, 8)
            } else if displayFeed.isEmpty {
                HStack {
                    Spacer()
                    VStack(spacing: 6) {
                        Image(systemName: "figure.run.circle")
                            .font(.title2)
                            .foregroundStyle(.secondary)
                        Text("No public activities yet")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(.vertical, 12)
            } else {
                ForEach(recentItems) { item in
                    DashboardFeedRow(item: item)
                }
            }
        }
        .padding(12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
    }
}

private struct DashboardFeedRow: View {
    let item: FeedItem

    private var icon: String {
        switch item.activityType.lowercased() {
        case "running":  return "figure.run"
        case "cycling":  return "bicycle"
        case "swimming": return "figure.pool.swim"
        case "walking":  return "figure.walk"
        case "hiking":   return "figure.hiking"
        case "gym":      return "dumbbell.fill"
        case "yoga":     return "figure.yoga"
        default:         return "figure.mixed.cardio"
        }
    }

    private var color: Color {
        switch item.activityType.lowercased() {
        case "running":  return .green
        case "cycling":  return .orange
        case "swimming": return .cyan
        case "walking":  return .blue
        case "hiking":   return .brown
        case "gym":      return .purple
        case "yoga":     return .teal
        default:         return .secondary
        }
    }

    private var durationText: String {
        let h = Int(item.durationMin) / 60
        let m = Int(item.durationMin) % 60
        return h > 0 ? "\(h)h \(m)min" : "\(m)min"
    }

    private var timeAgo: String {
        let minutes = Int(Date().timeIntervalSince(item.sharedAt) / 60)
        if minutes < 1 { return "just now" }
        if minutes < 60 { return "\(minutes)m ago" }
        let hours = minutes / 60
        if hours < 24 { return "\(hours)h ago" }
        return "\(hours / 24)d ago"
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.subheadline)
                .foregroundStyle(color)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(item.displayName)
                        .font(.caption.weight(.semibold))
                    Text(item.activityType.lowercased())
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .lineLimit(1)
                HStack(spacing: 8) {
                    if item.distanceKm > 0 {
                        Text(String(format: "%.1f km", item.distanceKm))
                            .font(.caption2)
                            .foregroundStyle(color)
                    }
                    Text(durationText)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(timeAgo)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
            Spacer()
        }
    }
}

private struct FullFeedView: View {
    let feed: [FeedItem]

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                ForEach(feed) { item in
                    DashboardFeedRow(item: item)
                        .padding()
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
                }
            }
            .padding()
        }
        .navigationTitle("Activity Feed")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Share Sheet

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
