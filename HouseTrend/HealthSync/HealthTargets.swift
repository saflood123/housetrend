import Foundation

/// AppStorage key strings, notification keys, and default values for
/// user health/activity targets. Views and the view-model read and write
/// directly via @AppStorage or UserDefaults.standard — no shared object needed.
enum HealthTargets {
    // MARK: Target value keys
    static let stepsKey         = "target_steps"
    static let hrvKey           = "target_hrv"
    static let vo2MaxKey        = "target_vo2max"
    static let heartRateKey     = "target_heart_rate"
    static let zwiftDistKey      = "target_zwift_distance"
    static let zwiftPowerKey     = "target_zwift_power"
    static let zwiftDurationKey  = "target_zwift_duration"
    static let runDistKey           = "target_run_distance"
    static let runDurationKey       = "target_run_duration"
    static let runPaceKey           = "target_run_pace"
    static let exerciseHoursKey      = "target_exercise_hours"
    static let dailyExerciseHoursKey = "target_daily_exercise_hours"

    // MARK: Notification enabled keys (Bool, default false)
    static let notifyStepsKey      = "notify_steps"
    static let notifyHrvKey        = "notify_hrv"
    static let notifyVo2MaxKey     = "notify_vo2max"
    static let notifyZwiftDistKey  = "notify_zwift_distance"
    static let notifyRunDistKey         = "notify_run_distance"
    static let notifyRunPaceKey         = "notify_run_pace"
    static let notifyExerciseHoursKey   = "notify_exercise_hours"
    static let notifyHeartRateKey  = "notify_heartrate"
    static let notifyHighRhrKey    = "notify_high_rhr"
    // MARK: High RHR alert threshold
    static let highRhrThresholdKey:     String = "high_rhr_threshold"
    static let highRhrThresholdDefault: Double = 70

    static let weightKey         = "target_weight"
    static let notifyWeightKey   = "notify_weight"

    static let ketoCarbKey       = "target_keto_carbs"
    static let notifyKetoCarbKey = "notify_keto_carbs"
    static let ketoPPMKey        = "target_keto_ppm"
    static let notifyKetoPPMKey  = "notify_keto_ppm"

    static let swimDistKey       = "target_swim_distance"
    static let swimDurationKey   = "target_swim_duration"
    static let notifySwimDistKey = "notify_swim_distance"

    static let stepsDefault:        Double = 10_000
    static let hrvDefault:          Double = 50
    static let vo2MaxDefault:       Double = 45
    static let heartRateDefault:    Double = 60
    static let weightDefault:       Double = 75
    static let zwiftDistDefault:     Double = 30
    static let zwiftPowerDefault:    Double = 200
    static let zwiftDurationDefault: Double = 60
    static let runDistDefault:           Double = 5.0
    static let runDurationDefault:       Double = 30.0
    static let runPaceDefault:           Double = 6.0
    static let exerciseHoursDefault:      Double = 5.0
    static let dailyExerciseHoursDefault: Double = 1.0
    static let ketoCarbDefault:          Double = 20.0
    static let ketoPPMDefault:           Double = 5.0
    static let swimDistDefault:          Double = 1.0
    static let swimDurationDefault:      Double = 30.0
}
