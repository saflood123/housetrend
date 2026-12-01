import Foundation

// MARK: - Biological Sex

enum BiologicalSex: String, CaseIterable {
    case male   = "male"
    case female = "female"

    var displayName: String {
        switch self {
        case .male:   return "Male"
        case .female: return "Female"
        }
    }
}

// MARK: - Chart Line Mode

enum ChartLineMode: String {
    case target  = "target"
    case average = "average"
    case both    = "both"
}

// MARK: - Age-based health averages (population midpoint)

/// Typical values for a healthy adult at a given age and biological sex.
struct HealthAverages {
    let age: Int
    let sex: BiologicalSex

    var restingHeartRate: Double {
        switch age {
        case ..<30: return 60
        case 30..<40: return 62
        case 40..<50: return 64
        case 50..<60: return 66
        default: return 68
        }
    }

    // SDNN in ms. Women trend ~5 ms higher.
    var hrv: Double {
        let base: Double
        switch age {
        case ..<30: base = 65
        case 30..<40: base = 55
        case 40..<50: base = 45
        case 50..<60: base = 38
        default: base = 30
        }
        return sex == .female ? base + 5 : base
    }

    // ml/kg/min. Women ~12% lower than male norms.
    var vo2Max: Double {
        let base: Double
        switch age {
        case ..<30: base = 44
        case 30..<40: base = 42
        case 40..<50: base = 39
        case 50..<60: base = 36
        default: base = 33
        }
        return sex == .female ? (base * 0.88).rounded() : base
    }

    var steps: Double { 7500 }

    // Running pace (min/km) — higher value = slower
    var runningPace: Double {
        let base: Double
        switch age {
        case ..<30: base = 5.5
        case 30..<40: base = 5.8
        case 40..<50: base = 6.2
        case 50..<60: base = 6.8
        default: base = 7.5
        }
        return sex == .female ? base + 0.7 : base
    }

    // Cycling avg power (watts)
    var cyclingPower: Double {
        let base: Double
        switch age {
        case ..<30: base = 180
        case 30..<40: base = 175
        case 40..<50: base = 165
        case 50..<60: base = 150
        default: base = 135
        }
        return sex == .female ? (base * 0.75).rounded() : base
    }

    // Weekly exercise hours
    var weeklyExerciseHours: Double { 4.5 }

    var ageDecadeLabel: String {
        "\((age / 10) * 10)s"
    }
}

// MARK: - Fitness benchmarks (excellent / good / average thresholds)

/// Band thresholds per metric. Interpretation depends on direction:
/// - RHR:       lower is better → excellent is the upper bound of the excellent band
/// - HRV / VO₂ / Steps: higher is better → excellent is the lower bound of the excellent band
struct HealthBenchmarks {
    let age: Int
    let sex: BiologicalSex

    // RHR (bpm) — lower is better
    var rhr: (excellent: Double, good: Double, average: Double) {
        switch (sex, age) {
        case (.male,   ..<30):    return (52, 58, 65)
        case (.male,   30..<40):  return (54, 60, 66)
        case (.male,   40..<50):  return (55, 62, 68)
        case (.male,   50..<60):  return (56, 63, 70)
        case (.female, ..<30):    return (54, 60, 67)
        case (.female, 30..<40):  return (55, 61, 68)
        case (.female, 40..<50):  return (56, 63, 69)
        default:                  return (57, 64, 71)
        }
    }

    // HRV SDNN (ms) — higher is better
    var hrv: (excellent: Double, good: Double, average: Double) {
        switch (sex, age) {
        case (.male,   ..<30):    return (70, 55, 35)
        case (.male,   30..<40):  return (60, 45, 30)
        case (.male,   40..<50):  return (50, 38, 25)
        case (.male,   50..<60):  return (42, 32, 20)
        case (.female, ..<30):    return (75, 60, 40)
        case (.female, 30..<40):  return (65, 50, 33)
        case (.female, 40..<50):  return (55, 42, 28)
        default:                  return (45, 35, 22)
        }
    }

    // VO₂ Max (ml/kg/min) — higher is better
    var vo2Max: (excellent: Double, good: Double, average: Double) {
        switch (sex, age) {
        case (.male,   ..<30):    return (52, 44, 37)
        case (.male,   30..<40):  return (49, 42, 35)
        case (.male,   40..<50):  return (46, 38, 32)
        case (.male,   50..<60):  return (42, 35, 29)
        case (.female, ..<30):    return (47, 39, 32)
        case (.female, 30..<40):  return (44, 37, 30)
        case (.female, 40..<50):  return (41, 34, 27)
        default:                  return (37, 31, 24)
        }
    }

    // Steps — higher is better, age-independent
    var steps: (excellent: Double, good: Double, average: Double) {
        (excellent: 10_000, good: 7_500, average: 5_000)
    }

    // Running pace (min/km) — lower is better
    var runningPace: (excellent: Double, good: Double, average: Double) {
        switch (sex, age) {
        case (.male,   ..<30):    return (4.5, 5.2, 6.0)
        case (.male,   30..<40):  return (4.7, 5.5, 6.3)
        case (.male,   40..<50):  return (5.0, 5.8, 6.8)
        case (.male,   50..<60):  return (5.5, 6.3, 7.3)
        case (.female, ..<30):    return (5.2, 6.0, 7.0)
        case (.female, 30..<40):  return (5.5, 6.3, 7.3)
        case (.female, 40..<50):  return (5.8, 6.8, 7.8)
        default:                  return (6.2, 7.2, 8.5)
        }
    }

    // Cycling avg power (watts) — higher is better
    var cyclingPower: (excellent: Double, good: Double, average: Double) {
        switch (sex, age) {
        case (.male,   ..<30):    return (220, 180, 140)
        case (.male,   30..<40):  return (210, 175, 135)
        case (.male,   40..<50):  return (200, 165, 125)
        case (.male,   50..<60):  return (185, 150, 115)
        case (.female, ..<30):    return (165, 135, 105)
        case (.female, 30..<40):  return (158, 130, 100)
        case (.female, 40..<50):  return (150, 124, 95)
        default:                  return (140, 115, 88)
        }
    }

    // Weekly exercise hours — higher is better, age-independent
    var weeklyExerciseHours: (excellent: Double, good: Double, average: Double) {
        (excellent: 7.0, good: 4.5, average: 2.5)
    }

    // Weekly running distance (km) — higher is better
    var weeklyRunningDist: (excellent: Double, good: Double, average: Double) {
        switch (sex, age) {
        case (.male,   ..<30):    return (40, 25, 15)
        case (.male,   30..<40):  return (35, 22, 12)
        case (.male,   40..<50):  return (30, 20, 10)
        case (.male,   50..<60):  return (25, 16, 8)
        case (.female, ..<30):    return (35, 22, 12)
        case (.female, 30..<40):  return (30, 20, 10)
        case (.female, 40..<50):  return (25, 16, 8)
        default:                  return (20, 13, 6)
        }
    }

    // Weekly cycling distance (km) — higher is better
    var weeklyCyclingDist: (excellent: Double, good: Double, average: Double) {
        switch (sex, age) {
        case (.male,   ..<30):    return (150, 100, 50)
        case (.male,   30..<40):  return (140, 90, 45)
        case (.male,   40..<50):  return (130, 80, 40)
        case (.male,   50..<60):  return (110, 70, 35)
        case (.female, ..<30):    return (120, 80, 40)
        case (.female, 30..<40):  return (110, 75, 35)
        case (.female, 40..<50):  return (100, 65, 30)
        default:                  return (85, 55, 25)
        }
    }

    // Weekly swimming distance (km) — higher is better
    var weeklySwimmingDist: (excellent: Double, good: Double, average: Double) {
        switch (sex, age) {
        case (.male,   ..<30):    return (8, 5, 2.5)
        case (.male,   30..<40):  return (7, 4.5, 2)
        case (.male,   40..<50):  return (6, 3.5, 1.5)
        case (.male,   50..<60):  return (5, 3, 1.2)
        case (.female, ..<30):    return (7, 4.5, 2)
        case (.female, 30..<40):  return (6, 3.5, 1.5)
        case (.female, 40..<50):  return (5, 3, 1.2)
        default:                  return (4, 2.5, 1)
        }
    }

    // Breath acetone PPM — higher is deeper ketosis, age-independent
    var ketoPPM: (excellent: Double, good: Double, average: Double) {
        (excellent: 10.0, good: 5.0, average: 2.0)
    }
}
