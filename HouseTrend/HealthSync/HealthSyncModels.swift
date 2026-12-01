import Foundation

// MARK: - Models

struct DailyMetric: Identifiable, Codable {
    let id: UUID
    let date: Date
    let value: Double
    init(date: Date, value: Double) {
        self.id = UUID()
        self.date = date
        self.value = value
    }
}

struct BloodPressureReading: Identifiable, Codable {
    let id: UUID
    let date: Date
    let systolic: Double
    let diastolic: Double
    init(date: Date, systolic: Double, diastolic: Double) {
        self.id = UUID()
        self.date = date
        self.systolic = systolic
        self.diastolic = diastolic
    }
}

struct HourlyMetric: Identifiable {
    let id = UUID()
    let hour: Int
    let value: Double
    let date: Date
}

struct HourlyComparison: Identifiable {
    let id = UUID()
    let hour: Int
    let todayValue: Double
    let averageValue: Double

    var isAboveAverage: Bool { todayValue >= averageValue }
}

enum ActivityType: String, Codable {
    case cycling
    case running
    case swimming
    case other
}

enum ActivitySource: String, Codable {
    case strava
    case healthKit
    case manual
    case photoScan

    var label: String {
        switch self {
        case .strava:    return "Strava"
        case .healthKit: return "Apple Watch"
        case .manual:    return "Manual"
        case .photoScan: return "Photo Scan"
        }
    }

    var icon: String {
        switch self {
        case .strava:    return "arrow.triangle.2.circlepath"
        case .healthKit: return "applewatch"
        case .manual:    return "pencil.circle"
        case .photoScan: return "camera.viewfinder"
        }
    }
}

struct ZwiftActivity: Identifiable, Codable {
    let id: UUID
    let activityId: String
    let activityTs: Date
    let distanceKm: Double
    let durationMin: Double
    let avgWatts: Int
    let activityType: ActivityType
    let averageHeartRate: Int?
    let workoutName: String?
    let source: ActivitySource

    init(activityId: String, activityTs: Date, distanceKm: Double, durationMin: Double,
         avgWatts: Int, activityType: ActivityType = .cycling, averageHeartRate: Int? = nil,
         workoutName: String? = nil, source: ActivitySource = .strava) {
        self.id              = UUID()
        self.activityId      = activityId
        self.activityTs      = activityTs
        self.distanceKm      = distanceKm
        self.durationMin     = durationMin
        self.avgWatts        = avgWatts
        self.activityType    = activityType
        self.averageHeartRate = averageHeartRate
        self.workoutName     = workoutName
        self.source          = source
    }

    // Custom decoder: new optional fields default safely so old cached records still decode.
    init(from decoder: Decoder) throws {
        let c            = try decoder.container(keyedBy: CodingKeys.self)
        id               = try c.decode(UUID.self,   forKey: .id)
        activityId       = try c.decode(String.self, forKey: .activityId)
        activityTs       = try c.decode(Date.self,   forKey: .activityTs)
        distanceKm       = try c.decode(Double.self, forKey: .distanceKm)
        durationMin      = try c.decode(Double.self, forKey: .durationMin)
        avgWatts         = try c.decode(Int.self,    forKey: .avgWatts)
        activityType     = (try? c.decode(ActivityType.self, forKey: .activityType)) ?? .cycling
        averageHeartRate = try? c.decode(Int.self,   forKey: .averageHeartRate)
        workoutName      = try? c.decode(String.self, forKey: .workoutName)
        source           = (try? c.decode(ActivitySource.self, forKey: .source)) ?? .strava
    }
}

// MARK: - Gym Session Models

struct GymSet: Identifiable, Codable {
    let id: UUID
    var reps: Int
    var weightKg: Double

    init(reps: Int = 10, weightKg: Double = 0) {
        self.id = UUID()
        self.reps = reps
        self.weightKg = weightKg
    }
}

struct GymExercise: Identifiable, Codable {
    let id: UUID
    var name: String
    var sets: [GymSet]
    var done: Bool

    init(name: String = "", sets: [GymSet] = [GymSet()], done: Bool = false) {
        self.id = UUID()
        self.name = name
        self.sets = sets
        self.done = done
    }

    enum CodingKeys: String, CodingKey {
        case id, name, sets, done
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        sets = try c.decode([GymSet].self, forKey: .sets)
        done = (try? c.decode(Bool.self, forKey: .done)) ?? false
    }

    var summary: String {
        guard !sets.isEmpty else { return "" }
        let maxWeight = sets.map(\.weightKg).max() ?? 0
        return "\(sets.count) × \(sets.first?.reps ?? 0) @ \(maxWeight > 0 ? String(format: "%.1f kg", maxWeight) : "BW")"
    }
}

struct GymSession: Identifiable, Codable {
    let id: UUID
    var date: Date
    var exercises: [GymExercise]
    var durationMin: Double
    /// Session name/label, e.g. "Light", "Heavy", "Push Day". Stored under the
    /// JSON key "note" so already-persisted/imported sessions (which only ever
    /// had a free-text note doing this same job) keep decoding correctly.
    var name: String

    enum CodingKeys: String, CodingKey {
        case id, date, exercises, durationMin
        case name = "note"
    }

    init(date: Date = Date(), exercises: [GymExercise] = [], durationMin: Double = 0, name: String = "") {
        self.id = UUID()
        self.date = date
        self.exercises = exercises
        self.durationMin = durationMin
        self.name = name
    }

    var exerciseCount: Int { exercises.count }
}

struct HealthManualEntry: Identifiable {
    let id: String
    let date: Date
    let sampleTypeClean: String
    let unit: String
    let title: String
    init(date: Date, sampleTypeClean: String, unit: String, title: String) {
        self.id = "\(sampleTypeClean)-\(date)"
        self.date = date
        self.sampleTypeClean = sampleTypeClean
        self.unit = unit
        self.title = title
    }
}

struct ZwiftManualEntry: Identifiable {
    let id: String
    let date: Date
    init(date: Date) {
        self.id = "\(date)"
        self.date = date
    }
}

// MARK: - Weight Unit

enum WeightUnit: String, CaseIterable {
    case kg    = "kg"
    case lbs   = "lbs"
    case stone = "stone"

    var displayName: String {
        switch self {
        case .kg:    return "Metric (kg)"
        case .lbs:   return "US (lbs)"
        case .stone: return "UK (st / lb)"
        }
    }

    var unitLabel: String {
        switch self {
        case .kg:    return "kg"
        case .lbs:   return "lbs"
        case .stone: return "st"
        }
    }

    // Convert kg from HealthKit into display-unit space
    func fromKg(_ kg: Double) -> Double {
        switch self {
        case .kg:    return kg
        case .lbs:   return kg * 2.20462
        case .stone: return kg / 6.35029
        }
    }

    // Convert a display-unit value back to kg for HealthKit storage
    func toKg(_ value: Double) -> Double {
        switch self {
        case .kg:    return value
        case .lbs:   return value / 2.20462
        case .stone: return value * 6.35029
        }
    }

    // Full formatted string — input is already in display-unit space
    func formatDisplay(_ value: Double) -> String {
        switch self {
        case .kg:
            return String(format: "%.1f kg", value)
        case .lbs:
            return String(format: "%.1f lbs", value)
        case .stone:
            let st  = Int(value)
            let lbs = Int((value - Double(st)) * 14)
            return "\(st) st \(lbs) lb"
        }
    }

    // Shorter label for chart y-axis
    func yAxisLabel(_ value: Double) -> String {
        switch self {
        case .kg, .lbs:
            return String(format: "%.0f", value)
        case .stone:
            let st  = Int(value)
            let lbs = Int((value - Double(st)) * 14)
            return lbs == 0 ? "\(st) st" : "\(st).\(lbs)"
        }
    }
}

// MARK: - Date Formatter

extension Date {
    var dashboardLabel: String {
        let day = Calendar.current.component(.day, from: self)
        let suffix: String
        switch day {
        case 11, 12, 13: suffix = "th"
        case _ where day % 10 == 1: suffix = "st"
        case _ where day % 10 == 2: suffix = "nd"
        case _ where day % 10 == 3: suffix = "rd"
        default: suffix = "th"
        }
        let weekday = Calendar.current.weekdaySymbols[Calendar.current.component(.weekday, from: self) - 1]
        return "\(weekday) \(day)\(suffix)"
    }
}

// MARK: - Running PR

struct RunningPR: Identifiable, Codable {
    var id: String { label }
    let label: String
    let distanceKm: Double
    let estimatedMinutes: Double
    let date: Date
    let sourceDistanceKm: Double

    var pacePerKm: Double { estimatedMinutes / distanceKm }

    var formattedTime: String {
        let totalSeconds = Int(estimatedMinutes * 60)
        let h = totalSeconds / 3600
        let m = (totalSeconds % 3600) / 60
        let s = totalSeconds % 60
        if h > 0 { return String(format: "%d:%02d:%02d", h, m, s) }
        return String(format: "%d:%02d", m, s)
    }

    var formattedPace: String {
        let paceSeconds = Int(pacePerKm * 60)
        return String(format: "%d:%02d /km", paceSeconds / 60, paceSeconds % 60)
    }

    static let standardDistances: [(label: String, km: Double)] = [
        ("1K",   1.0),
        ("5K",   5.0),
        ("10K",  10.0),
        ("Half", 21.0975),
        ("Marathon", 42.195),
    ]

    static func estimatePRs(from activities: [ZwiftActivity]) -> [RunningPR] {
        let runs = activities.filter { $0.activityType == .running && $0.distanceKm > 0 && $0.durationMin > 0 }
        guard !runs.isEmpty else { return [] }

        var bestByDistance: [String: RunningPR] = [:]

        for run in runs {
            let pacePerKm = run.durationMin / run.distanceKm

            for (label, targetKm) in standardDistances {
                guard run.distanceKm >= targetKm * 0.95 else { continue }
                let estimated = pacePerKm * targetKm

                if let existing = bestByDistance[label] {
                    if estimated < existing.estimatedMinutes {
                        bestByDistance[label] = RunningPR(
                            label: label, distanceKm: targetKm,
                            estimatedMinutes: estimated, date: run.activityTs,
                            sourceDistanceKm: run.distanceKm
                        )
                    }
                } else {
                    bestByDistance[label] = RunningPR(
                        label: label, distanceKm: targetKm,
                        estimatedMinutes: estimated, date: run.activityTs,
                        sourceDistanceKm: run.distanceKm
                    )
                }
            }
        }

        var results = standardDistances.compactMap { bestByDistance[$0.label] }

        if let longest = runs.max(by: { $0.distanceKm < $1.distanceKm }) {
            results.append(RunningPR(
                label: "Longest Run", distanceKm: longest.distanceKm,
                estimatedMinutes: longest.durationMin, date: longest.activityTs,
                sourceDistanceKm: longest.distanceKm
            ))
        }

        return results
    }
}

// MARK: - Cycling PR

struct CyclingPR: Identifiable, Codable {
    var id: String { label }
    let label: String
    let value: Double
    let unit: String
    let date: Date

    var formattedValue: String {
        switch unit {
        case "km":    return String(format: "%.1f km", value)
        case "km/h":  return String(format: "%.1f km/h", value)
        case "W":     return "\(Int(value)) W"
        case "min":
            let totalSeconds = Int(value * 60)
            let h = totalSeconds / 3600
            let m = (totalSeconds % 3600) / 60
            let s = totalSeconds % 60
            if h > 0 { return String(format: "%d:%02d:%02d", h, m, s) }
            return String(format: "%d:%02d", m, s)
        default:      return String(format: "%.1f", value)
        }
    }

    static func estimatePRs(from activities: [ZwiftActivity]) -> [CyclingPR] {
        let rides = activities.filter { $0.activityType == .cycling && $0.distanceKm > 0 && $0.durationMin > 0 }
        guard !rides.isEmpty else { return [] }

        var prs: [CyclingPR] = []

        // Longest ride
        if let longest = rides.max(by: { $0.distanceKm < $1.distanceKm }) {
            prs.append(CyclingPR(label: "Longest Ride", value: longest.distanceKm, unit: "km", date: longest.activityTs))
        }

        // Fastest speed (avg km/h)
        let withSpeed = rides.map { (activity: $0, speed: $0.distanceKm / ($0.durationMin / 60)) }
        if let fastest = withSpeed.max(by: { $0.speed < $1.speed }) {
            prs.append(CyclingPR(label: "Fastest Avg", value: fastest.speed, unit: "km/h", date: fastest.activity.activityTs))
        }

        // Best power
        let withPower = rides.filter { $0.avgWatts > 0 }
        if let bestPower = withPower.max(by: { $0.avgWatts < $1.avgWatts }) {
            prs.append(CyclingPR(label: "Best Power", value: Double(bestPower.avgWatts), unit: "W", date: bestPower.activityTs))
        }

        // Longest duration
        if let longestDur = rides.max(by: { $0.durationMin < $1.durationMin }) {
            prs.append(CyclingPR(label: "Longest Time", value: longestDur.durationMin, unit: "min", date: longestDur.activityTs))
        }

        return prs
    }
}

// MARK: - Keto Day

struct KetoDay: Identifiable, Codable {
    var id: String { dateKey }
    let dateKey: String
    let date: Date
    let wasKeto: Bool
}

// MARK: - Stock Quote

struct StockQuote: Identifiable, Codable {
    var id: String { symbol }
    let symbol: String
    let price: Double
    let changePercent: Double
    let fetchedAt: Date
}

// MARK: - Comparable clamp

extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
