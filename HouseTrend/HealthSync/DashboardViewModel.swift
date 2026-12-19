import Combine
import SwiftUI
import HealthKit

// MARK: - Dashboard ViewModel

@MainActor
class DashboardViewModel: ObservableObject {

    @Published var steps:           [DailyMetric]   = []
    @Published var heartRate:       [DailyMetric]   = []
    @Published var heartRateMin:    [DailyMetric]   = []
    @Published var heartRateMax:    [DailyMetric]   = []
    @Published var vo2Max:          [DailyMetric]   = []
    @Published var hrv:             [DailyMetric]   = []
    @Published var weightLog:        [DailyMetric]   = []
    @Published var heightMeters:     Double?         = nil
    @Published var bloodPressureReadings: [BloodPressureReading] = []
    @Published var walkingSpeed:     [DailyMetric]   = []
    @Published var dailyCarbs:       [DailyMetric]   = []
    @Published var dailyFat:         [DailyMetric]   = []
    @Published var dailyProtein:     [DailyMetric]   = []
    @Published var cyclingActivities: [ZwiftActivity] = []
    @Published var runningActivities: [ZwiftActivity] = []
    @Published var swimmingActivities: [ZwiftActivity] = []
    var dailyRunning: [ZwiftActivity] {
        Self.aggregateByDay(runningActivities, activityType: .running)
    }
    var dailyCycling: [ZwiftActivity] {
        Self.aggregateByDay(cyclingActivities, activityType: .cycling)
    }
    var dailySwimming: [ZwiftActivity] {
        Self.aggregateByDay(swimmingActivities, activityType: .swimming)
    }

    private static func aggregateByDay(_ activities: [ZwiftActivity], activityType: ActivityType) -> [ZwiftActivity] {
        let cal = Calendar.current
        let grouped = Dictionary(grouping: activities) { cal.startOfDay(for: $0.activityTs) }
        return grouped.map { day, group in
            let totalDist = group.map(\.distanceKm).reduce(0, +)
            let totalDur  = group.map(\.durationMin).reduce(0, +)
            let totalWattMinutes = group.map { Double($0.avgWatts) * $0.durationMin }.reduce(0, +)
            let avgWatts = totalDur > 0 ? Int(totalWattMinutes / totalDur) : 0
            let hrEntries = group.compactMap(\.averageHeartRate)
            let avgHR = hrEntries.isEmpty ? nil : hrEntries.reduce(0, +) / hrEntries.count
            return ZwiftActivity(
                activityId: group.first!.activityId,
                activityTs: day,
                distanceKm: totalDist,
                durationMin: totalDur,
                avgWatts: avgWatts,
                activityType: activityType,
                averageHeartRate: avgHR,
                source: group.first!.source
            )
        }.sorted { $0.activityTs < $1.activityTs }
    }
    @Published var exerciseMinutes:   [DailyMetric]   = []
    @Published var healthKitWorkouts: [ZwiftActivity] = []
    @Published var isRefreshing  = false
    @Published var lastRefreshed: Date?
    @Published var uploadMessage: String? = nil
    @Published var manualExerciseLogs: [ZwiftActivity] = []
    @Published var runningPRs: [RunningPR] = []
    @Published var cyclingPRs: [CyclingPR] = []
    @Published var ketoLog: [KetoDay] = []
    @Published var gymSessions: [GymSession] = []
    @Published var ketoPPMLog: [DailyMetric] = []
    @Published var isBackfillingHistory = false
    @Published var backfillHistoryMessage: String?

    /// Reflects backupHealthMetricsToPostgres()'s actual outcome, for the
    /// Profile tab's Sync Status card — distinct from HealthKitManager's own
    /// isSyncing/lastSyncDate, which track unrelated, unused legacy sync paths.
    @Published var isSyncingToPostgres = false
    @Published var lastPostgresSyncDate: Date?
    @Published var lastPostgresSyncCount: Int = 0
    @Published var postgresSyncError: String?

    /// Set to the signed-in Apple user ID so each user gets their own cache slot.
    var userId: String = ""
    /// Set once from MainTabView's .task so addGymSession/addManualExercise etc. can
    /// back the local save up to Postgres. Backup is best-effort: if this is nil or
    /// has no session yet, the Postgres call is skipped silently — the local save
    /// (which is unconditional) always succeeds regardless.
    weak var supabaseAuth: SupabaseAuthManager?
    private var cacheKey: String { "dashboardCache_\(userId.isEmpty ? "default" : userId)" }
    private var manualExerciseKey: String { "manualExerciseLogs_\(userId.isEmpty ? "default" : userId)" }
    private var prKey: String { "runningPRs_\(userId.isEmpty ? "default" : userId)" }
    private var cyclingPRKey: String { "cyclingPRs_\(userId.isEmpty ? "default" : userId)" }
    private var ketoLogKey: String { "ketoLog_\(userId.isEmpty ? "default" : userId)" }
    private var gymSessionsKey: String { "gymSessions_\(userId.isEmpty ? "default" : userId)" }
    private var ketoPPMLogKey: String { "ketoPPMLog_\(userId.isEmpty ? "default" : userId)" }
    private let dayFormatter: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return f
    }()
    private let tsFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()

    // MARK: - Cache (health + Zwift only; food is now in SwiftData)

    struct CachedData: Codable {
        let steps: [DailyMetric]; let heartRate: [DailyMetric]; let vo2Max: [DailyMetric]
        let hrv: [DailyMetric]; let cyclingActivities: [ZwiftActivity]; let runningActivities: [ZwiftActivity]; let cachedAt: Date
    }

    func loadFromCache() {
        if let data  = UserDefaults.standard.data(forKey: cacheKey),
           let cache = try? JSONDecoder().decode(CachedData.self, from: data) {
            steps             = cache.steps
            heartRate         = cache.heartRate
            vo2Max            = cache.vo2Max
            hrv               = cache.hrv
            cyclingActivities = cache.cyclingActivities
            runningActivities = cache.runningActivities
            lastRefreshed     = cache.cachedAt
        }
        if let data = UserDefaults.standard.data(forKey: manualExerciseKey),
           let logs = try? JSONDecoder().decode([ZwiftActivity].self, from: data) {
            manualExerciseLogs = logs
        }
        if let data = UserDefaults.standard.data(forKey: prKey),
           let prs = try? JSONDecoder().decode([RunningPR].self, from: data) {
            runningPRs = prs
        }
        if let data = UserDefaults.standard.data(forKey: cyclingPRKey),
           let prs = try? JSONDecoder().decode([CyclingPR].self, from: data) {
            cyclingPRs = prs
        }
        if let data = UserDefaults.standard.data(forKey: ketoLogKey),
           let log = try? JSONDecoder().decode([KetoDay].self, from: data) {
            ketoLog = log
        }
        if let data = UserDefaults.standard.data(forKey: gymSessionsKey),
           let sessions = try? JSONDecoder().decode([GymSession].self, from: data) {
            gymSessions = sessions
        }
        if let data = UserDefaults.standard.data(forKey: ketoPPMLogKey),
           let readings = try? JSONDecoder().decode([DailyMetric].self, from: data) {
            ketoPPMLog = readings
        }
    }

    func toggleKeto(for date: Date, wasKeto: Bool) {
        let cal = Calendar.current
        let day = cal.startOfDay(for: date)
        let fmt = DateFormatter()
        fmt.dateFormat = "yyyy-MM-dd"
        let key = fmt.string(from: day)

        ketoLog.removeAll { $0.dateKey == key }
        ketoLog.append(KetoDay(dateKey: key, date: day, wasKeto: wasKeto))
        ketoLog.sort { $0.date < $1.date }

        if let data = try? JSONEncoder().encode(ketoLog) {
            UserDefaults.standard.set(data, forKey: ketoLogKey)
        }
    }

    func isKeto(for date: Date) -> Bool? {
        let cal = Calendar.current
        return ketoLog.first { cal.isDate($0.date, inSameDayAs: date) }?.wasKeto
    }

    func addKetoPPM(date: Date, ppm: Double) {
        let cal = Calendar.current
        let day = cal.startOfDay(for: date)
        ketoPPMLog.removeAll { cal.isDate($0.date, inSameDayAs: day) }
        ketoPPMLog.append(DailyMetric(date: day, value: ppm))
        ketoPPMLog.sort { $0.date < $1.date }
        if let data = try? JSONEncoder().encode(ketoPPMLog) {
            UserDefaults.standard.set(data, forKey: ketoPPMLogKey)
        }
    }

    func deleteKetoPPM(for date: Date) {
        let cal = Calendar.current
        ketoPPMLog.removeAll { cal.isDate($0.date, inSameDayAs: date) }
        if let data = try? JSONEncoder().encode(ketoPPMLog) {
            UserDefaults.standard.set(data, forKey: ketoPPMLogKey)
        }
    }

    func addManualExercise(_ entry: ZwiftActivity) {
        manualExerciseLogs.append(entry)
        if let data = try? JSONEncoder().encode(manualExerciseLogs) {
            UserDefaults.standard.set(data, forKey: manualExerciseKey)
        }
        updateRunningPRs()
        updateCyclingPRs()
        backupManualExerciseToPostgres(entry)
    }

    func addGymSession(_ session: GymSession) {
        gymSessions.append(session)
        if let data = try? JSONEncoder().encode(gymSessions) {
            UserDefaults.standard.set(data, forKey: gymSessionsKey)
        }
        backupGymSessionToPostgres(session)
    }

    func updateManualExercise(_ updated: ZwiftActivity) {
        if let idx = manualExerciseLogs.firstIndex(where: { $0.activityId == updated.activityId }) {
            manualExerciseLogs[idx] = updated
            if let data = try? JSONEncoder().encode(manualExerciseLogs) {
                UserDefaults.standard.set(data, forKey: manualExerciseKey)
            }
            updateRunningPRs()
            updateCyclingPRs()
            backupManualExerciseToPostgres(updated)
        }
    }

    func deleteManualExercise(activityId: String) {
        manualExerciseLogs.removeAll { $0.activityId == activityId }
        if let data = try? JSONEncoder().encode(manualExerciseLogs) {
            UserDefaults.standard.set(data, forKey: manualExerciseKey)
        }
        updateRunningPRs()
        updateCyclingPRs()
        deleteManualExerciseFromPostgres(activityId: activityId)
    }

    func updateGymSession(_ updated: GymSession) {
        if let idx = gymSessions.firstIndex(where: { $0.id == updated.id }) {
            gymSessions[idx] = updated
            if let data = try? JSONEncoder().encode(gymSessions) {
                UserDefaults.standard.set(data, forKey: gymSessionsKey)
            }
            backupGymSessionToPostgres(updated)
        }
    }

    func deleteGymSession(id: UUID) {
        gymSessions.removeAll { $0.id == id }
        deleteGymSessionFromPostgres(id: id)
        if let data = try? JSONEncoder().encode(gymSessions) {
            UserDefaults.standard.set(data, forKey: gymSessionsKey)
        }
    }

    // MARK: - Postgres backup (gym sessions / manual exercise logs)
    //
    // Best-effort: local save above always succeeds regardless of these. If
    // there's no Supabase session yet, these silently no-op — the next edit
    // that happens after signing in will catch the row up.

    private func backupManualExerciseToPostgres(_ entry: ZwiftActivity) {
        guard let supabaseAuth, !supabaseAuth.userId.isEmpty else { return }
        let values: [String: Any] = [
            "activity_id": entry.activityId,
            "user_id": supabaseAuth.userId,
            "activity_ts": ISO8601DateFormatter().string(from: entry.activityTs),
            "duration_s": Int(entry.durationMin * 60),
            "distance_m": entry.distanceKm * 1000,
            "avg_watts": Double(entry.avgWatts),
            "p95_watts": Double(entry.avgWatts) * 1.15,
            "max_watts": Double(entry.avgWatts) * 1.3,
            "activity_type": entry.activityType.rawValue,
        ]
        let accessToken = supabaseAuth.accessToken
        Task {
            try? await PostgresClient(accessToken: accessToken).upsert(
                table: "zwift_activity_summary",
                onConflict: "activity_id",
                values: values
            )
        }
    }

    private func deleteManualExerciseFromPostgres(activityId: String) {
        guard let supabaseAuth, !supabaseAuth.userId.isEmpty else { return }
        let accessToken = supabaseAuth.accessToken
        Task {
            try? await PostgresClient(accessToken: accessToken).delete(
                table: "zwift_activity_summary",
                filters: ["activity_id=eq.\(activityId)"]
            )
        }
    }

    private func backupGymSessionToPostgres(_ session: GymSession) {
        guard let supabaseAuth, !supabaseAuth.userId.isEmpty else { return }
        guard let exercisesData = try? JSONEncoder().encode(session.exercises),
              let exercisesJSON = try? JSONSerialization.jsonObject(with: exercisesData)
        else { return }
        let values: [String: Any] = [
            "id": session.id.uuidString,
            "user_id": supabaseAuth.userId,
            "session_date": ISO8601DateFormatter().string(from: session.date),
            "duration_min": session.durationMin,
            "name": session.name,
            "exercises": exercisesJSON,
        ]
        let accessToken = supabaseAuth.accessToken
        Task {
            try? await PostgresClient(accessToken: accessToken).upsert(
                table: "gym_sessions",
                onConflict: "id",
                values: values
            )
        }
    }

    private func deleteGymSessionFromPostgres(id: UUID) {
        guard let supabaseAuth, !supabaseAuth.userId.isEmpty else { return }
        let accessToken = supabaseAuth.accessToken
        Task {
            try? await PostgresClient(accessToken: accessToken).delete(
                table: "gym_sessions",
                filters: ["id=eq.\(id.uuidString)"]
            )
        }
    }

    /// Returns the most recent set for the given exercise name across all past sessions.
    func lastPerformance(for exerciseName: String, before date: Date) -> (weightKg: Double, reps: Int, sessionDate: Date)? {
        let normalised = exerciseName.lowercased()
        return gymSessions
            .filter { $0.date < date }
            .sorted { $0.date > $1.date }
            .lazy
            .compactMap { session -> (Double, Int, Date)? in
                guard let exercise = session.exercises.first(where: {
                    $0.name.lowercased().contains(normalised) ||
                    normalised.contains($0.name.lowercased())
                }) else { return nil }
                guard let heaviest = exercise.sets.max(by: { $0.weightKg < $1.weightKg }) else { return nil }
                return (heaviest.weightKg, heaviest.reps, session.date)
            }
            .first
    }

    func updateRunningPRs() {
        let allRuns = runningActivities + manualExerciseLogs.filter { $0.activityType == .running }
        runningPRs = RunningPR.estimatePRs(from: allRuns)
        if let data = try? JSONEncoder().encode(runningPRs) {
            UserDefaults.standard.set(data, forKey: prKey)
        }
    }

    func updateCyclingPRs() {
        let allRides = cyclingActivities + manualExerciseLogs.filter { $0.activityType == .cycling }
        cyclingPRs = CyclingPR.estimatePRs(from: allRides)
        if let data = try? JSONEncoder().encode(cyclingPRs) {
            UserDefaults.standard.set(data, forKey: cyclingPRKey)
        }
    }

    private func saveToCache() {
        let cache = CachedData(
            steps: steps, heartRate: heartRate, vo2Max: vo2Max, hrv: hrv,
            cyclingActivities: cyclingActivities, runningActivities: runningActivities, cachedAt: Date()
        )
        if let data = try? JSONEncoder().encode(cache) {
            UserDefaults.standard.set(data, forKey: cacheKey)
        }
    }

    // MARK: - HealthKit load (free, always fresh, no rate limiting)

    func loadHealthKit(using healthKitManager: HealthKitManager) async {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        async let metricsTask   = healthKitManager.fetchDashboardMetrics(days: 30)
        async let weightTask    = healthKitManager.fetchWeightHistory(days: 90)
        async let exerciseTask  = healthKitManager.fetchExerciseMinutes(days: 30)
        async let workoutsTask  = healthKitManager.fetchAllWorkouts(days: 30)
        async let macrosTask    = healthKitManager.fetchMacros(days: 30)
        async let walkSpeedTask = healthKitManager.fetchWalkingSpeed(days: 30)
        async let bpTask        = healthKitManager.fetchBloodPressureHistory(days: 90)
        async let hrRangeTask   = healthKitManager.fetchHeartRateRange(days: 30)
        async let heightTask    = healthKitManager.fetchLatestHeight()
        let (metrics, weight, exercise, workouts) = await (metricsTask, weightTask, exerciseTask, workoutsTask)
        let macros = await macrosTask
        let walkSpeed = await walkSpeedTask
        let bloodPressure = await bpTask
        let hrRange = await hrRangeTask
        let height = await heightTask
        heightMeters      = height
        steps             = metrics.steps
        heartRate         = metrics.heartRate
        heartRateMin      = hrRange.min
        heartRateMax      = hrRange.max
        vo2Max            = metrics.vo2Max
        hrv               = metrics.hrv
        weightLog         = weight
        bloodPressureReadings = bloodPressure
        walkingSpeed      = walkSpeed
        exerciseMinutes   = exercise
        healthKitWorkouts = workouts
        swimmingActivities = workouts.filter { $0.activityType == .swimming }
        dailyCarbs        = macros.carbs
        dailyFat          = macros.fat
        dailyProtein      = macros.protein
        checkTargetsAndNotify()
        backupHealthMetricsToPostgres()
    }

    // MARK: - Postgres backup (HealthKit-derived dashboard metrics)
    //
    // Best-effort, same pattern as the gym-session/exercise backup above: silently
    // skipped if there's no Supabase session yet. This only backs up the rolling
    // window loadHealthKit already fetches (30 days for most metrics, 90 for
    // weight) — it's a backup of what the dashboard currently shows, not a
    // one-time full-history export of everything ever recorded in Apple Health.

    private func backupHealthMetricsToPostgres() {
        guard let supabaseAuth else { return }

        // Snapshot the metric arrays now (before any awaiting below) — they're
        // @Published and could in principle change while the Task is suspended.
        let stepsSnapshot = steps
        let heartRateSnapshot = heartRate
        let vo2MaxSnapshot = vo2Max
        let hrvSnapshot = hrv
        let weightLogSnapshot = weightLog
        let walkingSpeedSnapshot = walkingSpeed
        let exerciseMinutesSnapshot = exerciseMinutes
        let dailyCarbsSnapshot = dailyCarbs
        let dailyFatSnapshot = dailyFat
        let dailyProteinSnapshot = dailyProtein
        let bloodPressureSnapshot = bloodPressureReadings
        let workoutsSnapshot = healthKitWorkouts
        let appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let dateFmt: DateFormatter = {
            let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return f
        }()

        Task {
            await MainActor.run {
                isSyncingToPostgres = true
                postgresSyncError = nil
            }

            // loadHealthKit (which calls this) runs on the same foreground/launch
            // event as HealthSyncRootView's own session-restore handler, with no
            // ordering guarantee between the two — so this used to silently find
            // supabaseAuth.userId still empty and bail out every time. Make the
            // backup responsible for its own session instead of assuming some
            // other, unrelated code path already restored it first.
            //
            // restoreSession() (not refreshSessionIfNeeded()) is the one that
            // actually works here: refreshSessionIfNeeded() early-exits if
            // accessToken is already empty — exactly the state on a cold
            // launch, before anything has restored a session yet this run.
            await supabaseAuth.restoreSession()
            guard !supabaseAuth.userId.isEmpty else {
                print("[Postgres] skipping health metrics backup — no Supabase session")
                await MainActor.run {
                    isSyncingToPostgres = false
                    postgresSyncError = "No Supabase session"
                }
                return
            }
            let uid = supabaseAuth.userId
            let accessToken = supabaseAuth.accessToken

            func rows(_ metrics: [DailyMetric], sampleType: String, unit: String) -> [[String: Any]] {
                metrics.map { m in
                    [
                        "user_id": uid,
                        "sample_type": sampleType,
                        "unit": unit,
                        "metric_date": dateFmt.string(from: m.date),
                        "total": m.value,
                        "avg": m.value,
                        "min": m.value,
                        "max": m.value,
                        "sample_count": 1,
                        "app_version": appVersion,
                    ]
                }
            }

            let rawMetricRows =
                rows(stepsSnapshot, sampleType: "steps", unit: "count") +
                rows(heartRateSnapshot, sampleType: "resting_heart_rate", unit: "bpm") +
                rows(vo2MaxSnapshot, sampleType: "vo2_max", unit: "ml/kg/min") +
                rows(hrvSnapshot, sampleType: "hrv", unit: "ms") +
                rows(weightLogSnapshot, sampleType: "weight", unit: "kg") +
                rows(walkingSpeedSnapshot, sampleType: "walking_speed", unit: "km/h") +
                rows(exerciseMinutesSnapshot, sampleType: "exercise_minutes", unit: "min") +
                rows(dailyCarbsSnapshot, sampleType: "carbs", unit: "g") +
                rows(dailyFatSnapshot, sampleType: "fat", unit: "g") +
                rows(dailyProteinSnapshot, sampleType: "protein", unit: "g") +
                rows(bloodPressureSnapshot.map { DailyMetric(date: $0.date, value: $0.systolic) }, sampleType: "blood_pressure_systolic", unit: "mmHg") +
                rows(bloodPressureSnapshot.map { DailyMetric(date: $0.date, value: $0.diastolic) }, sampleType: "blood_pressure_diastolic", unit: "mmHg")

            // Postgres rejects a single upsert statement that hits the same
            // (user_id, sample_type, metric_date) conflict key twice (error
            // 21000) — collapse same-day duplicates within one HealthKit
            // array (e.g. more than one blood pressure reading in a day) down
            // to one row per key, last one wins, before sending.
            var deduped: [String: [String: Any]] = [:]
            for row in rawMetricRows {
                guard let sampleType = row["sample_type"] as? String,
                      let metricDate = row["metric_date"] as? String
                else { continue }
                deduped["\(sampleType)|\(metricDate)"] = row
            }
            let allMetricRows = Array(deduped.values)

            let workoutRows: [[String: Any]] = workoutsSnapshot.map { w in
                [
                    "activity_id": w.activityId,
                    "user_id": uid,
                    "activity_ts": ISO8601DateFormatter().string(from: w.activityTs),
                    "duration_s": Int(w.durationMin * 60),
                    "distance_m": w.distanceKm * 1000,
                    "avg_watts": Double(w.avgWatts),
                    "p95_watts": Double(w.avgWatts) * 1.15,
                    "max_watts": Double(w.avgWatts) * 1.3,
                    "activity_type": w.activityType.rawValue,
                ]
            }

            print("[Postgres] backing up \(allMetricRows.count) health_daily_metrics row(s), \(workoutRows.count) workout row(s)")
            var failure: String?
            do {
                try await PostgresClient(accessToken: accessToken).upsertMany(
                    table: "health_daily_metrics",
                    onConflict: "user_id,sample_type,metric_date",
                    rows: allMetricRows
                )
                print("[Postgres] health_daily_metrics backup succeeded")
            } catch {
                print("[Postgres] health_daily_metrics backup failed: \(error)")
                failure = "Health metrics: \(error.localizedDescription)"
            }
            do {
                try await PostgresClient(accessToken: accessToken).upsertMany(
                    table: "zwift_activity_summary",
                    onConflict: "activity_id",
                    rows: workoutRows
                )
            } catch {
                print("[Postgres] zwift_activity_summary backup failed: \(error)")
                failure = (failure.map { $0 + "; " } ?? "") + "Workouts: \(error.localizedDescription)"
            }

            await MainActor.run {
                isSyncingToPostgres = false
                postgresSyncError = failure
                if failure == nil {
                    lastPostgresSyncDate = Date()
                    lastPostgresSyncCount = allMetricRows.count + workoutRows.count
                }
            }
        }
    }

    // MARK: - Postgres full-history backfill
    //
    // One-time, user-triggered (not automatic): pushes everything already local
    // (gym sessions / manual exercise logs created before the Postgres backup
    // existed) plus as much HealthKit history as Apple Health actually has,
    // ~10 years back. HealthKit just returns nothing for days before real data
    // exists, so asking for 10 years is safe on any device regardless of how
    // long it's actually had data. Uploads are chunked since a decade of daily
    // metrics across ten categories can be tens of thousands of rows.

    func backfillAllHistoryToPostgres(healthKitManager: HealthKitManager) async {
        guard let supabaseAuth, !supabaseAuth.userId.isEmpty else {
            backfillHistoryMessage = "Sign in first — no Supabase session yet."
            return
        }
        guard !isBackfillingHistory else { return }
        isBackfillingHistory = true
        backfillHistoryMessage = "Backfilling…"
        defer { isBackfillingHistory = false }

        let uid = supabaseAuth.userId
        let appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let dateFmt: DateFormatter = {
            let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return f
        }()
        let client = PostgresClient(accessToken: supabaseAuth.accessToken)

        func metricRows(_ metrics: [DailyMetric], sampleType: String, unit: String) -> [[String: Any]] {
            metrics.map { m in
                [
                    "user_id": uid, "sample_type": sampleType, "unit": unit,
                    "metric_date": dateFmt.string(from: m.date),
                    "total": m.value, "avg": m.value, "min": m.value, "max": m.value,
                    "sample_count": 1, "app_version": appVersion,
                ]
            }
        }

        func workoutRow(_ w: ZwiftActivity) -> [String: Any] {
            [
                "activity_id": w.activityId, "user_id": uid,
                "activity_ts": ISO8601DateFormatter().string(from: w.activityTs),
                "duration_s": Int(w.durationMin * 60), "distance_m": w.distanceKm * 1000,
                "avg_watts": Double(w.avgWatts), "p95_watts": Double(w.avgWatts) * 1.15,
                "max_watts": Double(w.avgWatts) * 1.3, "activity_type": w.activityType.rawValue,
            ]
        }

        var uploaded = 0

        // 1. Already-local gym sessions + manual exercise logs.
        let gymRows: [[String: Any]] = gymSessions.compactMap { session in
            guard let exercisesData = try? JSONEncoder().encode(session.exercises),
                  let exercisesJSON = try? JSONSerialization.jsonObject(with: exercisesData)
            else { return nil }
            return [
                "id": session.id.uuidString, "user_id": uid,
                "session_date": ISO8601DateFormatter().string(from: session.date),
                "duration_min": session.durationMin, "name": session.name,
                "exercises": exercisesJSON,
            ]
        }
        for batch in gymRows.chunked(into: 200) {
            try? await client.upsertMany(table: "gym_sessions", onConflict: "id", rows: batch)
            uploaded += batch.count
        }

        let localExerciseRows = manualExerciseLogs.map(workoutRow)
        for batch in localExerciseRows.chunked(into: 200) {
            try? await client.upsertMany(table: "zwift_activity_summary", onConflict: "activity_id", rows: batch)
            uploaded += batch.count
        }

        // 2. Full HealthKit history.
        let historyDays = 3650
        async let metricsTask     = healthKitManager.fetchDashboardMetrics(days: historyDays)
        async let weightTask      = healthKitManager.fetchWeightHistory(days: historyDays)
        async let exerciseMinTask = healthKitManager.fetchExerciseMinutes(days: historyDays)
        async let workoutsTask    = healthKitManager.fetchAllWorkouts(days: historyDays)
        async let macrosTask      = healthKitManager.fetchMacros(days: historyDays)
        async let walkSpeedTask   = healthKitManager.fetchWalkingSpeed(days: historyDays)

        let (metrics, weight, exerciseMin, workouts) = await (metricsTask, weightTask, exerciseMinTask, workoutsTask)
        let macros = await macrosTask
        let walkSpeed = await walkSpeedTask

        let allMetricRows =
            metricRows(metrics.steps, sampleType: "steps", unit: "count") +
            metricRows(metrics.heartRate, sampleType: "resting_heart_rate", unit: "bpm") +
            metricRows(metrics.vo2Max, sampleType: "vo2_max", unit: "ml/kg/min") +
            metricRows(metrics.hrv, sampleType: "hrv", unit: "ms") +
            metricRows(weight, sampleType: "weight", unit: "kg") +
            metricRows(walkSpeed, sampleType: "walking_speed", unit: "km/h") +
            metricRows(exerciseMin, sampleType: "exercise_minutes", unit: "min") +
            metricRows(macros.carbs, sampleType: "carbs", unit: "g") +
            metricRows(macros.fat, sampleType: "fat", unit: "g") +
            metricRows(macros.protein, sampleType: "protein", unit: "g")

        for batch in allMetricRows.chunked(into: 500) {
            try? await client.upsertMany(table: "health_daily_metrics", onConflict: "user_id,sample_type,metric_date", rows: batch)
            uploaded += batch.count
        }

        let healthKitWorkoutRows = workouts.map(workoutRow)
        for batch in healthKitWorkoutRows.chunked(into: 200) {
            try? await client.upsertMany(table: "zwift_activity_summary", onConflict: "activity_id", rows: batch)
            uploaded += batch.count
        }

        backfillHistoryMessage = "✔ Backfilled \(uploaded) rows to Postgres."
    }

    func loadWeight(using healthKitManager: HealthKitManager) async {
        weightLog = await healthKitManager.fetchWeightHistory(days: 90)
        checkTargetsAndNotify()
    }

    func loadBloodPressure(using healthKitManager: HealthKitManager) async {
        bloodPressureReadings = await healthKitManager.fetchBloodPressureHistory(days: 90)
    }

    // MARK: - Target notifications

    func checkTargetsAndNotify() {
        let ud  = UserDefaults.standard
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())

        func todayValue(_ metrics: [DailyMetric]) -> Double? {
            metrics.first { cal.isDate($0.date, inSameDayAs: today) }?.value
        }

        let todaySteps = todayValue(steps)
        let todayRhr   = todayValue(heartRate)
        print("[HealthSync] checkTargetsAndNotify — steps=\(todaySteps.map { "\($0)" } ?? "nil")  rhr=\(todayRhr.map { "\($0)" } ?? "nil")")

        // Steps
        let stepsTarget = ud.double(forKey: HealthTargets.stepsKey)
        print("[HealthSync] Checking targets: steps=\(todaySteps ?? -1) target=\(stepsTarget)")
        if stepsTarget > 0, ud.bool(forKey: HealthTargets.notifyStepsKey),
           let v = todaySteps, v >= stepsTarget {
            print("[HealthSync] Sending notification for steps")
            NotificationManager.shared.sendTargetHitNotification(
                metric: "steps", metricKey: HealthTargets.stepsKey,
                value: v, target: stepsTarget,
                formatValue: { v in v >= 1_000 ? String(format: "%.0fk", v / 1_000) : "\(Int(v))" }
            )
        }

        // RHR target (lower is better — notify when RHR drops strictly below goal)
        let rhrTarget = ud.double(forKey: HealthTargets.heartRateKey)
        print("[HealthSync] Checking targets: rhr=\(todayRhr ?? -1) target=\(rhrTarget)")
        if let v = todayRhr {
            print("[Notifications] RHR \(v) < target \(rhrTarget) = \(v < rhrTarget)")
        }
        if rhrTarget > 0, ud.bool(forKey: HealthTargets.notifyHeartRateKey),
           let v = todayRhr, v < rhrTarget {
            print("[HealthSync] Sending notification for RHR below target")
            NotificationManager.shared.sendTargetBelowNotification(
                metric: "resting heart rate", metricKey: HealthTargets.heartRateKey,
                value: v, target: rhrTarget,
                formatValue: { "\(Int($0)) bpm" }
            )
        }

        // High RHR warning (notify when RHR exceeds threshold)
        let highRhrThreshold = ud.double(forKey: HealthTargets.highRhrThresholdKey)
        if highRhrThreshold > 0, ud.bool(forKey: HealthTargets.notifyHighRhrKey),
           let v = todayRhr, v > highRhrThreshold {
            print("[HealthSync] Sending high RHR warning: \(v) > \(highRhrThreshold)")
            NotificationManager.shared.sendHighRhrWarning(rhr: v, threshold: highRhrThreshold)
        }

        // HRV
        let hrvTarget = ud.double(forKey: HealthTargets.hrvKey)
        if hrvTarget > 0, ud.bool(forKey: HealthTargets.notifyHrvKey),
           let v = todayValue(hrv), v >= hrvTarget {
            NotificationManager.shared.sendTargetHitNotification(
                metric: "HRV", metricKey: HealthTargets.hrvKey,
                value: v, target: hrvTarget,
                formatValue: { String(format: "%.0f ms", $0) }
            )
        }

        // VO₂ Max
        let vo2Target = ud.double(forKey: HealthTargets.vo2MaxKey)
        if vo2Target > 0, ud.bool(forKey: HealthTargets.notifyVo2MaxKey),
           let v = todayValue(vo2Max), v >= vo2Target {
            NotificationManager.shared.sendTargetHitNotification(
                metric: "VO₂ Max", metricKey: HealthTargets.vo2MaxKey,
                value: v, target: vo2Target,
                formatValue: { String(format: "%.1f ml/kg/min", $0) }
            )
        }

        // Weight (lower is better — notify when weight reaches or drops below goal)
        // weightLog and weightTarget are both in kg; format notification in preferred display unit.
        let weightTarget = ud.double(forKey: HealthTargets.weightKey)
        if weightTarget > 0, ud.bool(forKey: HealthTargets.notifyWeightKey),
           let v = todayValue(weightLog), v <= weightTarget {
            let unit = WeightUnit(rawValue: ud.string(forKey: "weightUnit") ?? "kg") ?? .kg
            NotificationManager.shared.sendTargetBelowNotification(
                metric: "weight", metricKey: HealthTargets.weightKey,
                value: v, target: weightTarget,
                formatValue: { unit.formatDisplay(unit.fromKg($0)) }
            )
        }

        // Zwift distance (sum all rides today)
        let zwiftDistTarget = ud.double(forKey: HealthTargets.zwiftDistKey)
        if zwiftDistTarget > 0, ud.bool(forKey: HealthTargets.notifyZwiftDistKey) {
            let totalDist = cyclingActivities
                .filter { cal.isDate($0.activityTs, inSameDayAs: today) }
                .map(\.distanceKm)
                .reduce(0, +)
            if totalDist >= zwiftDistTarget {
                NotificationManager.shared.sendTargetHitNotification(
                    metric: "Zwift distance", metricKey: HealthTargets.zwiftDistKey,
                    value: totalDist, target: zwiftDistTarget,
                    formatValue: { String(format: "%.1f km", $0) }
                )
            }
        }
    }


    // MARK: - Manual uploads (user-triggered, infrequent — Postgres write-only)

    func uploadHealthSample(entry: HealthManualEntry, value: Double, supabaseAuth: SupabaseAuthManager) async {
        let dateStr = dayFormatter.string(from: entry.date)
        let values: [String: Any] = [
            "user_id": supabaseAuth.userId,
            "sample_type": entry.sampleTypeClean,
            "unit": entry.unit,
            "metric_date": dateStr,
            "total": value,
            "avg": value,
            "min": value,
            "max": value,
            "sample_count": 1,
            "app_version": "1.0",
        ]
        do {
            try await PostgresClient(accessToken: supabaseAuth.accessToken).upsert(
                table: "health_daily_metrics",
                onConflict: "user_id,sample_type,metric_date",
                values: values
            )
            uploadMessage = "✔ \(entry.title) saved for \(entry.date.dashboardLabel)"
        } catch {
            uploadMessage = "Failed to save: \(error.localizedDescription)"
        }
    }

    func uploadZwiftActivity(
        entry: ZwiftManualEntry,
        distanceKm: Double, durationMin: Double, avgWatts: Int,
        activityType: String = "cycling",
        supabaseAuth: SupabaseAuthManager
    ) async {
        let activityId = "manual_\(Int(entry.date.timeIntervalSince1970))"
        let values: [String: Any] = [
            "activity_id": activityId,
            "user_id": supabaseAuth.userId,
            "activity_ts": tsFormatter.string(from: entry.date),
            "duration_s": Int(durationMin * 60),
            "distance_m": distanceKm * 1000,
            "avg_watts": Double(avgWatts),
            "p95_watts": Double(avgWatts) * 1.15,
            "max_watts": Double(avgWatts) * 1.3,
            "activity_type": activityType,
        ]
        do {
            try await PostgresClient(accessToken: supabaseAuth.accessToken).upsert(
                table: "zwift_activity_summary",
                onConflict: "activity_id",
                values: values
            )
            uploadMessage = "✔ Zwift ride saved for \(entry.date.dashboardLabel)"
        } catch {
            uploadMessage = "Failed to save: \(error.localizedDescription)"
        }
    }
}
