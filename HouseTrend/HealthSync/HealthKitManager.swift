import Combine
import Foundation
import HealthKit
import UIKit

// MARK: - Data Models

struct HealthSample: Codable {
    let sampleType: String
    let value: Double
    let unit: String
    let startDate: String
    let endDate: String
    let deviceName: String?
    let sourceBundle: String?
    let metadata: [String: String]?
}

struct HealthPayload: Codable {
    let deviceId: String
    let appVersion: String
    let uploadTimestamp: String
    let samples: [HealthSample]
}

// MARK: - HealthKit Manager

@MainActor
class HealthKitManager: ObservableObject {

    private let store = HKHealthStore()

    @Published var isAuthorized = false
    @Published var isSyncing = false
    @Published var errorMessage: String?

    @Published var lastSyncDate: Date? = UserDefaults.standard.object(forKey: "healthLastSyncDate") as? Date
    @Published var lastSyncCount: Int = UserDefaults.standard.integer(forKey: "healthLastSyncCount")

    /// Set to the signed-in Apple user ID before any sync call.
    var userId: String = ""

    /// Incremented whenever HealthKit notifies us that body mass data changed.
    @Published var weightChangeToken: Int = 0
    private var weightObserverQuery: HKObserverQuery?

    private var syncedDatesKey: String {
        "syncedDates_\(userId.isEmpty ? "device" : userId)"
    }
    private var syncedDates: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: syncedDatesKey) ?? []) }
        set { UserDefaults.standard.set(Array(newValue), forKey: syncedDatesKey) }
    }

    private let readTypes: Set<HKSampleType> = {
        let types: [HKQuantityTypeIdentifier] = [
            .stepCount, .heartRate, .activeEnergyBurned, .basalEnergyBurned,
            .distanceWalkingRunning, .flightsClimbed, .heartRateVariabilitySDNN,
            .restingHeartRate, .oxygenSaturation, .bodyMass, .bodyFatPercentage,
            .height, .respiratoryRate, .bloodGlucose, .dietaryEnergyConsumed,
            .dietaryProtein, .dietaryCarbohydrates, .dietaryFatTotal,
            .appleExerciseTime, .appleStandTime, .vo2Max,
            .walkingHeartRateAverage, .walkingSpeed, .environmentalAudioExposure, .headphoneAudioExposure,
            .bloodPressureSystolic, .bloodPressureDiastolic,
        ]
        var set: Set<HKSampleType> = Set(types.compactMap { HKQuantityType.quantityType(forIdentifier: $0) })
        if let sleepType = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) { set.insert(sleepType) }
        if let mindfulType = HKObjectType.categoryType(forIdentifier: .mindfulSession) { set.insert(mindfulType) }
        // Note: HKCorrelationType (e.g. .bloodPressure) cannot itself be requested for
        // read authorization — only its constituent quantity types can. Requesting it
        // here is rejected by HealthKit, and any later query against the correlation
        // type crashes with "Authorization to read ... is disallowed". Blood pressure
        // history is fetched via the systolic/diastolic quantity types directly instead.
        set.insert(HKObjectType.workoutType())
        return set
    }()

    // MARK: - Authorization

    func requestAuthorization() async {
        guard HKHealthStore.isHealthDataAvailable() else {
            errorMessage = "HealthKit is not available on this device."
            return
        }
        var writeTypes = Set<HKSampleType>()
        if let bodyMass = HKQuantityType.quantityType(forIdentifier: .bodyMass) {
            writeTypes.insert(bodyMass)
        }
        if let systolic = HKQuantityType.quantityType(forIdentifier: .bloodPressureSystolic) {
            writeTypes.insert(systolic)
        }
        if let diastolic = HKQuantityType.quantityType(forIdentifier: .bloodPressureDiastolic) {
            writeTypes.insert(diastolic)
        }
        do {
            try await store.requestAuthorization(toShare: writeTypes, read: readTypes)
            isAuthorized = true
            errorMessage = nil
        } catch {
            errorMessage = "Authorization failed: \(error.localizedDescription)"
        }
    }

    // MARK: - Weight Observer

    /// Starts an HKObserverQuery for body mass so the app detects
    /// weight changes made in Apple Health or by other apps/devices.
    func startObservingWeight() {
        guard HKHealthStore.isHealthDataAvailable(),
              let bodyMassType = HKQuantityType.quantityType(forIdentifier: .bodyMass),
              weightObserverQuery == nil
        else { return }

        let query = HKObserverQuery(sampleType: bodyMassType, predicate: nil) { [weak self] _, _, _ in
            Task { @MainActor in
                self?.weightChangeToken += 1
            }
        }
        weightObserverQuery = query
        store.execute(query)
    }

    // MARK: - Sync
    func syncIfNeeded(endpoint: String, apiKey: String) async {
        let calendar = Calendar.current
        
        for daysBack in 1...7 {
            let targetDay = calendar.date(byAdding: .day, value: -daysBack, to: Date())!
            let startOfDay = calendar.startOfDay(for: targetDay)
            let endOfDay = calendar.date(byAdding: .day, value: 1, to: startOfDay)!
            let dateKey = String(ISO8601DateFormatter().string(from: startOfDay).prefix(10))
            
            guard !syncedDates.contains(dateKey) else { continue }
            
            print("syncIfNeeded: syncing \(dateKey)")
            isSyncing = true
            errorMessage = nil

            do {
                var allSamples: [HealthSample] = []
                for type in readTypes {
                    let samples = try await fetchSamples(type: type, from: startOfDay, to: endOfDay)
                    allSamples.append(contentsOf: samples)
                }
                guard !allSamples.isEmpty else { continue }
                let batches = allSamples.chunked(into: 500)
                for batch in batches {
                    let payload = HealthPayload(
                        deviceId: userId.isEmpty ? (UIDevice.current.identifierForVendor?.uuidString ?? "unknown") : userId,
                        appVersion: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0",
                        uploadTimestamp: ISO8601DateFormatter().string(from: Date()),
                        samples: batch
                    )
                    try await upload(payload: payload, endpoint: endpoint, apiKey: apiKey)
                }
                var dates = syncedDates
                dates.insert(dateKey)
                syncedDates = dates
                lastSyncDate = Date()
                UserDefaults.standard.set(lastSyncDate, forKey: "healthLastSyncDate")
                lastSyncCount = allSamples.count
                UserDefaults.standard.set(lastSyncCount, forKey: "healthLastSyncCount")
                print("✔ Synced \(dateKey) — \(allSamples.count) samples")
            } catch {
                print("✗ Failed \(dateKey): \(error)")
            }
        }
        isSyncing = false
    }
    func syncToLakehouse(
        endpoint: String,
        apiKey: String,
        allowOverwrite: Bool = false
    ) async {
        let calendar = Calendar.current
        let startOfYesterday = calendar.startOfDay(for: calendar.date(byAdding: .day, value: -1, to: Date())!)
        let endOfYesterday = calendar.startOfDay(for: Date())
        let dateKey = String(ISO8601DateFormatter().string(from: startOfYesterday).prefix(10))

        if syncedDates.contains(dateKey) && !allowOverwrite {
            errorMessage = "Already synced for \(dateKey)."
            return
        }

        isSyncing = true
        errorMessage = nil
        defer { isSyncing = false }

        do {
            var allSamples: [HealthSample] = []

            for type in readTypes {
                let samples = try await fetchSamples(type: type, from: startOfYesterday, to: endOfYesterday)
                allSamples.append(contentsOf: samples)
            }

            guard !allSamples.isEmpty else {
                lastSyncDate = Date()
                lastSyncCount = 0
                return
            }

            let batches = allSamples.chunked(into: 500)
            for batch in batches {
                let payload = HealthPayload(
                    deviceId: userId.isEmpty ? (UIDevice.current.identifierForVendor?.uuidString ?? "unknown") : userId,
                    appVersion: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0",
                    uploadTimestamp: ISO8601DateFormatter().string(from: Date()),
                    samples: batch
                )
                try await upload(payload: payload, endpoint: endpoint, apiKey: apiKey)
            }

            var dates = syncedDates
            dates.insert(dateKey)
            syncedDates = dates

            lastSyncDate = Date()
            UserDefaults.standard.set(lastSyncDate, forKey: "healthLastSyncDate")
            lastSyncCount = allSamples.count
            UserDefaults.standard.set(lastSyncCount, forKey: "healthLastSyncCount")

        } catch {
            errorMessage = "Sync failed: \(error.localizedDescription)"
        }
    }

    // MARK: - Fetch Samples
    func backfillLastSevenDays(endpoint: String, apiKey: String) async {
        let calendar = Calendar.current
        
        for daysBack in 1...7 {
            let targetDay = calendar.date(byAdding: .day, value: -daysBack, to: Date())!
            let startOfDay = calendar.startOfDay(for: targetDay)
            let endOfDay = calendar.date(byAdding: .day, value: 1, to: startOfDay)!
            let dateKey = String(ISO8601DateFormatter().string(from: startOfDay).prefix(10))
            
            isSyncing = true
            errorMessage = nil
            
            do {
                var allSamples: [HealthSample] = []
                for type in readTypes {
                    let samples = try await fetchSamples(type: type, from: startOfDay, to: endOfDay)
                    allSamples.append(contentsOf: samples)
                }
                
                guard !allSamples.isEmpty else { continue }
                
                let batches = allSamples.chunked(into: 500)
                for batch in batches {
                    let payload = HealthPayload(
                        deviceId: userId.isEmpty ? (UIDevice.current.identifierForVendor?.uuidString ?? "unknown") : userId,
                        appVersion: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0",
                        uploadTimestamp: ISO8601DateFormatter().string(from: Date()),
                        samples: batch
                    )
                    try await upload(payload: payload, endpoint: endpoint, apiKey: apiKey)
                }
                
                var dates = syncedDates
                dates.insert(dateKey)
                syncedDates = dates
                
                print("✔ Backfilled \(dateKey) — \(allSamples.count) samples")
                
            } catch {
                print("✗ Failed to backfill \(dateKey): \(error)")
            }
        }
        
        isSyncing = false
        lastSyncDate = Date()
        UserDefaults.standard.set(lastSyncDate, forKey: "healthLastSyncDate")
    }
    
    private func fetchSamples(type: HKSampleType, from start: Date, to end: Date) async throws -> [HealthSample] {
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
        let sortDescriptor = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: false)

        return try await withCheckedThrowingContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: type,
                predicate: predicate,
                limit: 10_000,
                sortDescriptors: [sortDescriptor]
            ) { _, samples, error in
                if let error = error {
                    continuation.resume(throwing: error)
                    return
                }
                let healthSamples = (samples ?? []).compactMap { self.convert(sample: $0) }
                continuation.resume(returning: healthSamples)
            }
            self.store.execute(query)
        }
    }

    private func convert(sample: HKSample) -> HealthSample? {
        let formatter = ISO8601DateFormatter()
        let start = formatter.string(from: sample.startDate)
        let end = formatter.string(from: sample.endDate)
        let device = sample.device?.name
        let source = sample.sourceRevision.source.bundleIdentifier

        var meta: [String: String]? = nil
        if let m = sample.metadata, !m.isEmpty {
            meta = m.compactMapValues { "\($0)" }
        }

        if let quantity = sample as? HKQuantitySample {
            let (value, unit) = bestUnit(for: quantity)
            return HealthSample(sampleType: quantity.quantityType.identifier, value: value, unit: unit,
                                startDate: start, endDate: end, deviceName: device, sourceBundle: source, metadata: meta)
        }

        if let category = sample as? HKCategorySample {
            return HealthSample(sampleType: category.categoryType.identifier, value: Double(category.value),
                                unit: "category", startDate: start, endDate: end, deviceName: device,
                                sourceBundle: source, metadata: meta)
        }

        return nil
    }

    private func bestUnit(for sample: HKQuantitySample) -> (Double, String) {
        let id = sample.quantityType.identifier
        let unitMap: [String: (HKUnit, String)] = [
            HKQuantityTypeIdentifier.stepCount.rawValue:                  (.count(), "count"),
            HKQuantityTypeIdentifier.heartRate.rawValue:                  (.init(from: "count/min"), "bpm"),
            HKQuantityTypeIdentifier.activeEnergyBurned.rawValue:         (.kilocalorie(), "kcal"),
            HKQuantityTypeIdentifier.basalEnergyBurned.rawValue:          (.kilocalorie(), "kcal"),
            HKQuantityTypeIdentifier.distanceWalkingRunning.rawValue:     (.meter(), "m"),
            HKQuantityTypeIdentifier.flightsClimbed.rawValue:             (.count(), "count"),
            HKQuantityTypeIdentifier.heartRateVariabilitySDNN.rawValue:   (.secondUnit(with: .milli), "ms"),
            HKQuantityTypeIdentifier.restingHeartRate.rawValue:           (.init(from: "count/min"), "bpm"),
            HKQuantityTypeIdentifier.oxygenSaturation.rawValue:           (.percent(), "%"),
            HKQuantityTypeIdentifier.bodyMass.rawValue:                   (.gramUnit(with: .kilo), "kg"),
            HKQuantityTypeIdentifier.bodyFatPercentage.rawValue:          (.percent(), "%"),
            HKQuantityTypeIdentifier.height.rawValue:                     (.meter(), "m"),
            HKQuantityTypeIdentifier.respiratoryRate.rawValue:            (.init(from: "count/min"), "breaths/min"),
            HKQuantityTypeIdentifier.bloodGlucose.rawValue:               (.init(from: "mg/dL"), "mg/dL"),
            HKQuantityTypeIdentifier.dietaryEnergyConsumed.rawValue:      (.kilocalorie(), "kcal"),
            HKQuantityTypeIdentifier.dietaryProtein.rawValue:             (.gramUnit(with: .none), "g"),
            HKQuantityTypeIdentifier.dietaryCarbohydrates.rawValue:       (.gramUnit(with: .none), "g"),
            HKQuantityTypeIdentifier.dietaryFatTotal.rawValue:            (.gramUnit(with: .none), "g"),
            HKQuantityTypeIdentifier.appleExerciseTime.rawValue:          (.minute(), "min"),
            HKQuantityTypeIdentifier.appleStandTime.rawValue:             (.minute(), "min"),
            HKQuantityTypeIdentifier.vo2Max.rawValue:                     (.init(from: "ml/kg·min"), "ml/kg/min"),
            HKQuantityTypeIdentifier.walkingHeartRateAverage.rawValue:    (.init(from: "count/min"), "bpm"),
            HKQuantityTypeIdentifier.environmentalAudioExposure.rawValue: (.init(from: "dBASPL"), "dB"),
            HKQuantityTypeIdentifier.headphoneAudioExposure.rawValue:     (.init(from: "dBASPL"), "dB"),
        ]
        if let (unit, label) = unitMap[id], sample.quantity.is(compatibleWith: unit) {
            return (sample.quantity.doubleValue(for: unit), label)
        }
        return (sample.quantity.doubleValue(for: .count()), "unknown")
    }

    // MARK: - Upload

    private func upload(payload: HealthPayload, endpoint: String, apiKey: String) async throws {
        guard let url = URL(string: endpoint) else { throw URLError(.badURL) }
        let data = try JSONEncoder().encode(payload)
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(apiKey, forHTTPHeaderField: "X-API-Key")
        request.httpBody = data
        request.timeoutInterval = 30
        let (_, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
    }

    // MARK: - Hourly Stats

    /// Fetches hourly-bucketed statistics for a date range.
    func fetchHourlyStats(
        identifier: HKQuantityTypeIdentifier,
        options:    HKStatisticsOptions,
        unit:       HKUnit,
        from start: Date,
        to end:     Date
    ) async -> [HourlyMetric] {
        guard HKHealthStore.isHealthDataAvailable(),
              let type = HKQuantityType.quantityType(forIdentifier: identifier)
        else { return [] }

        let cal    = Calendar.current
        let anchor = cal.startOfDay(for: start)

        return await withCheckedContinuation { continuation in
            let query = HKStatisticsCollectionQuery(
                quantityType:            type,
                quantitySamplePredicate: HKQuery.predicateForSamples(withStart: start, end: end),
                options:                 options,
                anchorDate:              anchor,
                intervalComponents:      DateComponents(hour: 1)
            )
            query.initialResultsHandler = { _, collection, _ in
                guard let collection else {
                    continuation.resume(returning: [])
                    return
                }
                var results: [HourlyMetric] = []
                collection.enumerateStatistics(from: start, to: end) { stats, _ in
                    let value: Double?
                    if options.contains(.cumulativeSum) {
                        value = stats.sumQuantity()?.doubleValue(for: unit)
                    } else if options.contains(.discreteAverage) {
                        value = stats.averageQuantity()?.doubleValue(for: unit)
                    } else if options.contains(.discreteMax) {
                        value = stats.maximumQuantity()?.doubleValue(for: unit)
                    } else if options.contains(.discreteMin) {
                        value = stats.minimumQuantity()?.doubleValue(for: unit)
                    } else {
                        value = stats.mostRecentQuantity()?.doubleValue(for: unit)
                    }
                    if let v = value, v > 0 {
                        let hour = cal.component(.hour, from: stats.startDate)
                        results.append(HourlyMetric(hour: hour, value: v, date: stats.startDate))
                    }
                }
                continuation.resume(returning: results)
            }
            self.store.execute(query)
        }
    }
}

extension Array {
    func chunked(into size: Int) -> [[Element]] {
        stride(from: 0, to: count, by: size).map {
            Array(self[$0..<Swift.min($0 + size, count)])
        }
    }
}

// MARK: - Dashboard HealthKit Queries

extension HealthKitManager {

    /// Fetches the last `days` days of all four dashboard health metrics concurrently.
    /// Uses HKStatisticsCollectionQuery so each metric is bucketed by calendar day
    /// in a single round-trip per type — no per-day looping required.
    func fetchDashboardMetrics(days: Int = 30) async -> (
        steps: [DailyMetric],
        heartRate: [DailyMetric],
        vo2Max: [DailyMetric],
        hrv: [DailyMetric]
    ) {
        async let stepsData = fetchDailyStats(
            identifier: .stepCount,
            options:    .cumulativeSum,
            unit:       .count(),
            days:       days
        )
        async let hrData = fetchDailyStats(
            identifier: .restingHeartRate,
            options:    .discreteAverage,
            unit:       HKUnit(from: "count/min"),
            days:       days
        )
        async let vo2Data = fetchDailyStats(
            identifier: .vo2Max,
            options:    .discreteMostRecent,
            unit:       HKUnit(from: "ml/kg·min"),
            days:       days
        )
        async let hrvData = fetchDailyStats(
            identifier: .heartRateVariabilitySDNN,
            options:    .discreteAverage,
            unit:       .secondUnit(with: .milli),
            days:       days
        )
        return await (stepsData, hrData, vo2Data, hrvData)
    }

    /// Lowest/highest beat-to-beat heart rate reading of each day (e.g. from a
    /// worn Watch) — distinct from restingHeartRate, which is a single daily value.
    func fetchHeartRateRange(days: Int = 30) async -> (min: [DailyMetric], max: [DailyMetric]) {
        async let minData = fetchDailyStats(
            identifier: .heartRate,
            options:    .discreteMin,
            unit:       HKUnit(from: "count/min"),
            days:       days
        )
        async let maxData = fetchDailyStats(
            identifier: .heartRate,
            options:    .discreteMax,
            unit:       HKUnit(from: "count/min"),
            days:       days
        )
        return await (minData, maxData)
    }

    func fetchWeightHistory(days: Int = 30) async -> [DailyMetric] {
        return await fetchDailyStats(
            identifier: .bodyMass,
            options:    .discreteMostRecent,
            unit:       .gramUnit(with: .kilo),
            days:       days
        )
    }

    /// Height barely changes for an adult, so this just grabs the single most
    /// recent sample ever recorded (in Apple Health, entered via the Health
    /// app's profile), rather than a daily series — used to compute BMI.
    func fetchLatestHeight() async -> Double? {
        guard HKHealthStore.isHealthDataAvailable(),
              let type = HKQuantityType.quantityType(forIdentifier: .height)
        else { return nil }

        return await withCheckedContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: type,
                predicate: nil,
                limit: 1,
                sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: false)]
            ) { _, samples, _ in
                let meters = (samples as? [HKQuantitySample])?.first?.quantity.doubleValue(for: .meter())
                continuation.resume(returning: meters)
            }
            self.store.execute(query)
        }
    }

    func fetchMacros(days: Int = 30) async -> (
        carbs: [DailyMetric],
        fat: [DailyMetric],
        protein: [DailyMetric]
    ) {
        async let carbsData = fetchDailyStats(
            identifier: .dietaryCarbohydrates,
            options: .cumulativeSum,
            unit: .gramUnit(with: .none),
            days: days
        )
        async let fatData = fetchDailyStats(
            identifier: .dietaryFatTotal,
            options: .cumulativeSum,
            unit: .gramUnit(with: .none),
            days: days
        )
        async let proteinData = fetchDailyStats(
            identifier: .dietaryProtein,
            options: .cumulativeSum,
            unit: .gramUnit(with: .none),
            days: days
        )
        return await (carbsData, fatData, proteinData)
    }

    func fetchWalkingSpeed(days: Int = 30) async -> [DailyMetric] {
        return await fetchDailyStats(
            identifier: .walkingSpeed,
            options:    .discreteMax,
            unit:       HKUnit.meter().unitDivided(by: .second()),
            days:       days
        )
    }

    func fetchExerciseMinutes(days: Int = 30) async -> [DailyMetric] {
        return await fetchDailyStats(
            identifier: .appleExerciseTime,
            options:    .cumulativeSum,
            unit:       .minute(),
            days:       days
        )
    }

    func fetchAllWorkouts(days: Int = 30) async -> [ZwiftActivity] {
        guard HKHealthStore.isHealthDataAvailable() else { return [] }
        let start = Calendar.current.date(byAdding: .day, value: -days, to: Date()) ?? Date()
        let predicate = HKQuery.predicateForSamples(withStart: start, end: Date(), options: .strictStartDate)
        return await withCheckedContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: .workoutType(),
                predicate: predicate,
                limit: HKObjectQueryNoLimit,
                sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)]
            ) { _, samples, _ in
                let workouts = (samples ?? []).compactMap { $0 as? HKWorkout }
                let activities = workouts.map { w -> ZwiftActivity in
                    let (type, name) = Self.classifyHKWorkout(w.workoutActivityType)
                    return ZwiftActivity(
                        activityId:   w.uuid.uuidString,
                        activityTs:   w.startDate,
                        distanceKm:   (w.totalDistance?.doubleValue(for: .meter()) ?? 0) / 1_000,
                        durationMin:  w.duration / 60,
                        avgWatts:     0,
                        activityType: type,
                        workoutName:  name,
                        source:       .healthKit
                    )
                }
                continuation.resume(returning: activities)
            }
            self.store.execute(query)
        }
    }

    private static func classifyHKWorkout(_ type: HKWorkoutActivityType) -> (ActivityType, String) {
        switch type {
        case .running:                          return (.running, "Running")
        case .walking:                          return (.other,   "Walking")
        case .hiking:                           return (.other,   "Hiking")
        case .cycling:                          return (.cycling, "Cycling")
        case .traditionalStrengthTraining,
             .functionalStrengthTraining:       return (.other,   "Strength Training")
        case .highIntensityIntervalTraining:    return (.other,   "HIIT")
        case .swimming:                         return (.swimming, "Swimming")
        case .yoga:                             return (.other,   "Yoga")
        case .rowing:                           return (.other,   "Rowing")
        case .elliptical:                       return (.other,   "Elliptical")
        case .stairClimbing:                    return (.other,   "Stair Climbing")
        case .pilates:                          return (.other,   "Pilates")
        case .crossTraining:                    return (.other,   "Cross Training")
        default:                                return (.other,   "Workout")
        }
    }

    func saveWeight(kg: Double) async throws {
        guard let type = HKQuantityType.quantityType(forIdentifier: .bodyMass) else { return }
        let quantity = HKQuantity(unit: .gramUnit(with: .kilo), doubleValue: kg)
        let sample   = HKQuantitySample(type: type, quantity: quantity, start: Date(), end: Date())
        try await store.save(sample)
    }

    /// Saves systolic + diastolic together as a single HKCorrelation (Apple's
    /// recommended way to record blood pressure), so it shows as one reading in
    /// the Health app rather than two unlinked quantity samples. `date` lets the
    /// caller log a past reading, not just "now".
    func saveBloodPressure(systolic: Double, diastolic: Double, date: Date) async throws {
        guard let systolicType = HKQuantityType.quantityType(forIdentifier: .bloodPressureSystolic),
              let diastolicType = HKQuantityType.quantityType(forIdentifier: .bloodPressureDiastolic),
              let correlationType = HKCorrelationType.correlationType(forIdentifier: .bloodPressure)
        else { return }

        let unit = HKUnit.millimeterOfMercury()
        let systolicSample = HKQuantitySample(
            type: systolicType,
            quantity: HKQuantity(unit: unit, doubleValue: systolic),
            start: date, end: date
        )
        let diastolicSample = HKQuantitySample(
            type: diastolicType,
            quantity: HKQuantity(unit: unit, doubleValue: diastolic),
            start: date, end: date
        )
        let correlation = HKCorrelation(
            type: correlationType,
            start: date, end: date,
            objects: [systolicSample, diastolicSample]
        )
        try await store.save(correlation)
    }

    /// Fetches paired systolic/diastolic readings for the last `days` days.
    /// Fetches systolic and diastolic samples independently (querying by the
    /// HKCorrelationType itself isn't possible — see the note on readTypes above)
    /// and pairs them up by their shared start date, since saveBloodPressure
    /// always saves both components with identical start/end timestamps.
    func fetchBloodPressureHistory(days: Int = 90) async -> [BloodPressureReading] {
        guard HKHealthStore.isHealthDataAvailable(),
              let systolicType = HKQuantityType.quantityType(forIdentifier: .bloodPressureSystolic),
              let diastolicType = HKQuantityType.quantityType(forIdentifier: .bloodPressureDiastolic)
        else { return [] }

        let start = Calendar.current.date(byAdding: .day, value: -days, to: Date()) ?? Date()
        let predicate = HKQuery.predicateForSamples(withStart: start, end: Date(), options: .strictStartDate)

        async let systolicSamples = fetchQuantitySamples(type: systolicType, predicate: predicate)
        async let diastolicSamples = fetchQuantitySamples(type: diastolicType, predicate: predicate)
        let (systolics, diastolics) = await (systolicSamples, diastolicSamples)

        // Keyed by minute, not exact Date equality — HouseTrend's own manual entry
        // (saveBloodPressure) gives both components byte-identical timestamps, but
        // readings written by other sources (e.g. a Withings device's correlation)
        // aren't guaranteed to match to the sub-second, which silently dropped
        // every externally-sourced reading from this pairing before.
        func minuteKey(_ date: Date) -> TimeInterval { (date.timeIntervalSince1970 / 60).rounded() }

        var diastolicByMinute: [TimeInterval: HKQuantitySample] = [:]
        for sample in diastolics { diastolicByMinute[minuteKey(sample.startDate)] = sample }

        let unit = HKUnit.millimeterOfMercury()
        return systolics.compactMap { systolicSample -> BloodPressureReading? in
            guard let diastolicSample = diastolicByMinute[minuteKey(systolicSample.startDate)] else { return nil }
            return BloodPressureReading(
                date: systolicSample.startDate,
                systolic: systolicSample.quantity.doubleValue(for: unit),
                diastolic: diastolicSample.quantity.doubleValue(for: unit)
            )
        }
    }

    private func fetchQuantitySamples(type: HKQuantityType, predicate: NSPredicate) async -> [HKQuantitySample] {
        await withCheckedContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: type,
                predicate: predicate,
                limit: HKObjectQueryNoLimit,
                sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)]
            ) { _, samples, _ in
                continuation.resume(returning: (samples as? [HKQuantitySample]) ?? [])
            }
            self.store.execute(query)
        }
    }

    /// Fetches running workouts recorded by Apple Watch for the last `days` days.
    func fetchRunningActivities(days: Int = 90) async -> [ZwiftActivity] {
        guard HKHealthStore.isHealthDataAvailable() else { return [] }
        let cal   = Calendar.current
        let start = cal.date(byAdding: .day, value: -days, to: Date()) ?? Date()
        let datePredicate = HKQuery.predicateForSamples(withStart: start, end: Date(), options: .strictStartDate)
        let typePredicate = HKQuery.predicateForWorkouts(with: .running)
        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [datePredicate, typePredicate])

        return await withCheckedContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: .workoutType(),
                predicate:  predicate,
                limit:      HKObjectQueryNoLimit,
                sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)]
            ) { _, samples, _ in
                let workouts = (samples ?? []).compactMap { $0 as? HKWorkout }
                let activities = workouts.map { workout -> ZwiftActivity in
                    let distanceKm = (workout.totalDistance?.doubleValue(for: .meter()) ?? 0) / 1_000
                    var avgHR: Int? = nil
                    if let hrType = HKQuantityType.quantityType(forIdentifier: .heartRate),
                       let avg = workout.statistics(for: hrType)?.averageQuantity() {
                        avgHR = Int(avg.doubleValue(for: HKUnit(from: "count/min")))
                    }
                    return ZwiftActivity(
                        activityId:       workout.uuid.uuidString,
                        activityTs:       workout.startDate,
                        distanceKm:       distanceKm,
                        durationMin:      workout.duration / 60,
                        avgWatts:         0,
                        activityType:     .running,
                        averageHeartRate: avgHR,
                        source:           .healthKit
                    )
                }
                continuation.resume(returning: activities)
            }
            self.store.execute(query)
        }
    }

    /// One `HKStatisticsCollectionQuery` that returns daily buckets for `days` days.
    private func fetchDailyStats(
        identifier: HKQuantityTypeIdentifier,
        options:    HKStatisticsOptions,
        unit:       HKUnit,
        days:       Int
    ) async -> [DailyMetric] {
        guard HKHealthStore.isHealthDataAvailable(),
              let type = HKQuantityType.quantityType(forIdentifier: identifier)
        else { return [] }

        let cal    = Calendar.current
        let now    = Date()
        let start  = cal.startOfDay(for: cal.date(byAdding: .day, value: -days, to: now)!)
        let end    = cal.startOfDay(for: cal.date(byAdding: .day, value: 1,    to: now)!)
        let anchor = cal.startOfDay(for: now)

        return await withCheckedContinuation { continuation in
            let query = HKStatisticsCollectionQuery(
                quantityType:             type,
                quantitySamplePredicate:  HKQuery.predicateForSamples(withStart: start, end: end),
                options:                  options,
                anchorDate:               anchor,
                intervalComponents:       DateComponents(day: 1)
            )
            query.initialResultsHandler = { _, collection, _ in
                guard let collection else { continuation.resume(returning: []); return }
                var results: [DailyMetric] = []
                collection.enumerateStatistics(from: start, to: end) { stats, _ in
                    let value: Double?
                    if options.contains(.cumulativeSum) {
                        value = stats.sumQuantity()?.doubleValue(for: unit)
                    } else if options.contains(.discreteAverage) {
                        value = stats.averageQuantity()?.doubleValue(for: unit)
                    } else if options.contains(.discreteMax) {
                        value = stats.maximumQuantity()?.doubleValue(for: unit)
                    } else if options.contains(.discreteMin) {
                        value = stats.minimumQuantity()?.doubleValue(for: unit)
                    } else {
                        value = stats.mostRecentQuantity()?.doubleValue(for: unit)
                    }
                    if let v = value, v > 0 {
                        results.append(DailyMetric(date: stats.startDate, value: v))
                    }
                }
                continuation.resume(returning: results)
            }
            self.store.execute(query)
        }
    }
}

