import SwiftUI
import Charts
import UIKit
import HealthKit

// MARK: - Charts View

struct ChartsView: View {
    @EnvironmentObject private var viewModel: DashboardViewModel
    @EnvironmentObject var healthManager: HealthKitManager
    @EnvironmentObject var authManager: AuthManager
    @EnvironmentObject var socialManager: SocialManager
    @EnvironmentObject var supabaseAuth: SupabaseAuthManager
    @State private var showAccount = false
    @State private var showWeightEntry = false
    @State private var selectedDate: Date? = nil

    let totalDays = 90
    let visibleDays = 7
    var maxOffset: Int { totalDays - visibleDays }

    @State private var daysBack: Int = 0
    @State private var dragStartDaysBack: Int = 0
    @State private var activityTab: String = "cycling"
    @State private var showExerciseLog = false
    @State private var showZwiftLog = false
    @State private var zwiftLogDate = Date()
    @State private var zwiftLogActivityType: ActivityType = .cycling

    @AppStorage(HealthTargets.stepsKey)      private var targetSteps:      Double = HealthTargets.stepsDefault
    @AppStorage(HealthTargets.hrvKey)        private var targetHrv:        Double = HealthTargets.hrvDefault
    @AppStorage(HealthTargets.vo2MaxKey)     private var targetVo2Max:     Double = HealthTargets.vo2MaxDefault
    @AppStorage(HealthTargets.heartRateKey)  private var targetHeartRate:  Double = HealthTargets.heartRateDefault
    @AppStorage(HealthTargets.zwiftDistKey)     private var targetZwiftDist:     Double = HealthTargets.zwiftDistDefault
    @AppStorage(HealthTargets.zwiftPowerKey)    private var targetZwiftPower:    Double = HealthTargets.zwiftPowerDefault
    @AppStorage(HealthTargets.zwiftDurationKey) private var targetZwiftDuration: Double = HealthTargets.zwiftDurationDefault

    @AppStorage(HealthTargets.weightKey)         private var targetWeight:    Double = HealthTargets.weightDefault

    // Notification flags — reactive so the bell badge updates without reopening the sheet
    @AppStorage(HealthTargets.notifyStepsKey)     private var notifySteps:     Bool = false
    @AppStorage(HealthTargets.notifyHrvKey)       private var notifyHrv:       Bool = false
    @AppStorage(HealthTargets.notifyVo2MaxKey)    private var notifyVo2Max:    Bool = false
    @AppStorage(HealthTargets.notifyZwiftDistKey)  private var notifyZwiftDist:  Bool = false
    @AppStorage(HealthTargets.notifyHeartRateKey)  private var notifyHeartRate:  Bool = false
    @AppStorage(HealthTargets.runDistKey)      private var targetRunDist:     Double = HealthTargets.runDistDefault
    @AppStorage(HealthTargets.runDurationKey)  private var targetRunDuration: Double = HealthTargets.runDurationDefault
    @AppStorage(HealthTargets.runPaceKey)      private var targetRunPace:     Double = HealthTargets.runPaceDefault
    @AppStorage(HealthTargets.notifyRunDistKey)       private var notifyRunDist:       Bool = false
    @AppStorage(HealthTargets.notifyRunPaceKey)       private var notifyRunPace:       Bool = false
    @AppStorage(HealthTargets.exerciseHoursKey)       private var targetExerciseHours:      Double = HealthTargets.exerciseHoursDefault
    @AppStorage(HealthTargets.dailyExerciseHoursKey)  private var targetDailyExerciseHours: Double = HealthTargets.dailyExerciseHoursDefault
    @AppStorage(HealthTargets.notifyExerciseHoursKey) private var notifyExerciseHours: Bool = false
    @AppStorage(HealthTargets.notifyWeightKey)     private var notifyWeight:      Bool = false

    @AppStorage("weightUnit") private var weightUnitRaw: String = WeightUnit.kg.rawValue
    @AppStorage("userDOB")    private var userDOBInterval: Double = Date(timeIntervalSince1970: 0).timeIntervalSince1970
    @AppStorage("userSex")    private var userSexRaw: String = BiologicalSex.male.rawValue

    private var userAge: Int {
        let dob = Date(timeIntervalSince1970: userDOBInterval)
        return Calendar.current.dateComponents([.year], from: dob, to: Date()).year ?? 40
    }

    @AppStorage("chartShowSteps")       private var chartShowSteps = true
    @AppStorage("chartShowHeartRate")   private var chartShowHeartRate = true
    @AppStorage("chartShowVO2Max")      private var chartShowVO2Max = true
    @AppStorage("chartShowHRV")         private var chartShowHRV = true
    @AppStorage("chartShowWeight")      private var chartShowWeight = true
    @AppStorage("chartShowExercise")    private var chartShowExercise = true
    @AppStorage("chartShowCycling")     private var chartShowCycling = true
    @AppStorage("chartShowRunning")     private var chartShowRunning = true
    @AppStorage("chartShowSwimming")    private var chartShowSwimming = true

    @AppStorage(HealthTargets.swimDistKey)       private var targetSwimDist:     Double = HealthTargets.swimDistDefault
    @AppStorage(HealthTargets.swimDurationKey)   private var targetSwimDuration: Double = HealthTargets.swimDurationDefault
    @AppStorage(HealthTargets.notifySwimDistKey)  private var notifySwimDist:     Bool = false

    private var weightUnit: WeightUnit { WeightUnit(rawValue: weightUnitRaw) ?? .kg }
    private var userSex: BiologicalSex { BiologicalSex(rawValue: userSexRaw) ?? .male }
    private var healthAverages: HealthAverages { HealthAverages(age: userAge, sex: userSex) }
    private var healthBenchmarks: HealthBenchmarks { HealthBenchmarks(age: userAge, sex: userSex) }
    private var benchmarkAgeLabel: String { "\(healthAverages.ageDecadeLabel) \(userSex.displayName.lowercased())" }

    // weightLog contains raw kg from HealthKit — convert to the user's preferred display unit
    private var weightLogDisplay: [DailyMetric] {
        viewModel.weightLog.map { DailyMetric(date: $0.date, value: weightUnit.fromKg($0.value)) }
    }

    var visibleRange: ClosedRange<Date> {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let end = cal.date(byAdding: .day, value: -daysBack, to: today)!
        let start = cal.date(byAdding: .day, value: -(visibleDays - 1), to: end)!
        let displayEnd = cal.date(byAdding: .day, value: 1, to: end)!
        return start...displayEnd
    }

    var weekRangeTitle: String {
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
        ZStack(alignment: .bottomTrailing) {
            NavigationStack {
                ScrollView {
                    VStack(spacing: 20) {

                        if let date = selectedDate {
                            HStack {
                                Image(systemName: "calendar").foregroundStyle(.blue)
                                Text(date.dashboardLabel).font(.subheadline.weight(.medium))
                                Spacer()
                                Button { selectedDate = nil } label: {
                                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                                }
                            }
                            .padding()
                            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                        }

                        if let msg = viewModel.uploadMessage {
                            HStack(spacing: 8) {
                                Image(systemName: msg.hasPrefix("✔") ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                    .foregroundStyle(msg.hasPrefix("✔") ? .green : .red)
                                Text(msg).font(.caption)
                                Spacer()
                                Button { viewModel.uploadMessage = nil } label: {
                                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                                }
                            }
                            .padding().background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                        }

                        healthChartsSection
                        zwiftChartsSection

                        if let date = viewModel.lastRefreshed {
                            Text("Updated \(date.formatted(date: .abbreviated, time: .shortened))")
                                .font(.caption).foregroundStyle(.secondary)
                        }

                        Spacer().frame(height: 80)
                    }
                    .padding()
                }
                .navigationTitle(weekRangeTitle)
                .navigationBarTitleDisplayMode(.inline)
                .simultaneousGesture(
                    DragGesture(minimumDistance: 50, coordinateSpace: .local)
                        .onEnded { value in
                            guard abs(value.translation.width) > abs(value.translation.height) * 1.5 else { return }
                            if value.translation.width > 50 {
                                withAnimation(.easeOut(duration: 0.2)) {
                                    daysBack = (daysBack + 7).clamped(to: 0...maxOffset)
                                }
                            } else if value.translation.width < -50 {
                                withAnimation(.easeOut(duration: 0.2)) {
                                    daysBack = max(0, daysBack - 7)
                                }
                            }
                            dragStartDaysBack = daysBack
                        }
                )
                .sheet(isPresented: $showAccount) {
                    AccountSheet()
                        .environmentObject(authManager)
                        .environmentObject(socialManager)
                }
                .sheet(isPresented: $showExerciseLog) {
                    ExerciseLogSheet(onSave: { entry, isPublic in
                        viewModel.addManualExercise(entry)
                        if isPublic {
                            Task {
                                await socialManager.postActivity(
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
                .sheet(isPresented: $showZwiftLog) {
                    ZwiftLogSheet(
                        date: zwiftLogDate,
                        defaultActivityType: zwiftLogActivityType,
                        supabaseAuth: supabaseAuth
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
            }

        }
    }

    @ViewBuilder
    var healthChartsSection: some View {
        if chartShowSteps || chartShowHeartRate || chartShowVO2Max || chartShowHRV || chartShowWeight {
            HStack { Label("Health", systemImage: "heart.fill").font(.headline).foregroundStyle(.red); Spacer() }
        }
        if chartShowSteps {
            ChartCard(title: "Steps", systemImage: "figure.walk", color: .blue,
                      data: viewModel.steps, formatValue: { "\(Int($0))" },
                      visibleRange: visibleRange, selectedDate: $selectedDate,
                      yAxisLabel: { v in v >= 1000 ? "\(Int(v/1000))k" : "\(Int(v))" },
                      target: targetSteps > 0 ? targetSteps : nil,
                      targetKey: HealthTargets.stepsKey,
                      notifyEnabled: notifySteps, notifyKey: HealthTargets.notifyStepsKey,
                      averageForAge: healthAverages.steps, averageLabel: "avg",
                      benchmarks: healthBenchmarks.steps,
                      benchmarkHigherIsBetter: true,
                      benchmarkAgeLabel: "all ages")
        }
        if chartShowHeartRate {
            ChartCard(title: "Resting Heart Rate", systemImage: "heart.fill", color: .red,
                      data: viewModel.heartRate, formatValue: { "\(Int($0)) bpm" },
                      visibleRange: visibleRange, selectedDate: $selectedDate, yAxisLabel: nil,
                      target: targetHeartRate > 0 ? targetHeartRate : nil,
                      targetKey: HealthTargets.heartRateKey,
                      notifyEnabled: notifyHeartRate, notifyKey: HealthTargets.notifyHeartRateKey,
                      averageForAge: healthAverages.restingHeartRate,
                      averageLabel: "avg \(healthAverages.ageDecadeLabel)",
                      benchmarks: healthBenchmarks.rhr,
                      benchmarkHigherIsBetter: false,
                      benchmarkAgeLabel: benchmarkAgeLabel,
                      benchmarkUnit: " bpm")
        }
        if chartShowVO2Max {
            ChartCard(title: "VO2 Max", systemImage: "lungs.fill", color: .purple,
                      data: viewModel.vo2Max, formatValue: { String(format: "%.1f ml/kg/min", $0) },
                      visibleRange: visibleRange, selectedDate: $selectedDate, yAxisLabel: nil,
                      target: targetVo2Max > 0 ? targetVo2Max : nil,
                      targetKey: HealthTargets.vo2MaxKey,
                      notifyEnabled: notifyVo2Max, notifyKey: HealthTargets.notifyVo2MaxKey,
                      averageForAge: healthAverages.vo2Max,
                      averageLabel: "avg \(healthAverages.ageDecadeLabel)",
                      benchmarks: healthBenchmarks.vo2Max,
                      benchmarkHigherIsBetter: true,
                      benchmarkAgeLabel: benchmarkAgeLabel)
        }
        if chartShowHRV {
            ChartCard(title: "Heart Rate Variability", systemImage: "waveform.path.ecg", color: .teal,
                      data: viewModel.hrv, formatValue: { String(format: "%.0f ms", $0) },
                      visibleRange: visibleRange, selectedDate: $selectedDate, yAxisLabel: nil,
                      target: targetHrv > 0 ? targetHrv : nil,
                      targetKey: HealthTargets.hrvKey,
                      notifyEnabled: notifyHrv, notifyKey: HealthTargets.notifyHrvKey,
                      averageForAge: healthAverages.hrv,
                      averageLabel: "avg \(healthAverages.ageDecadeLabel)",
                      benchmarks: healthBenchmarks.hrv,
                      benchmarkHigherIsBetter: true,
                      benchmarkAgeLabel: benchmarkAgeLabel,
                      benchmarkUnit: " ms")
        }
        if chartShowWeight {
            ChartCard(title: "Weight", systemImage: "scalemass.fill", color: .brown,
                      data: weightLogDisplay,
                      formatValue: { weightUnit.formatDisplay($0) },
                      visibleRange: visibleRange, selectedDate: $selectedDate,
                      yAxisLabel: { weightUnit.yAxisLabel($0) },
                      target: targetWeight > 0 ? weightUnit.fromKg(targetWeight) : nil,
                      targetKey: HealthTargets.weightKey,
                      notifyEnabled: notifyWeight, notifyKey: HealthTargets.notifyWeightKey,
                      isLineChart: true,
                      targetTransformBeforeSave: { weightUnit.toKg($0) })
        }
    }

    @ViewBuilder
    var zwiftChartsSection: some View {
        HStack {
            Label("Exercise", systemImage: "figure.run").font(.headline).foregroundStyle(.orange)
            Spacer()
            Button {
                showExerciseLog = true
            } label: {
                Image(systemName: "plus.circle.fill")
                    .foregroundStyle(.orange)
                    .font(.title3)
            }
        }
        if chartShowExercise {
            WeeklyExerciseHoursChart(
                cyclingActivities: viewModel.cyclingActivities,
                runningActivities: viewModel.runningActivities,
                manualExerciseLogs: viewModel.manualExerciseLogs,
                exerciseMinutes: viewModel.exerciseMinutes,
                visibleRange: visibleRange,
                selectedDate: $selectedDate,
                target: targetExerciseHours > 0 ? targetExerciseHours : nil,
                targetKey: HealthTargets.exerciseHoursKey,
                dailyTarget: targetDailyExerciseHours > 0 ? targetDailyExerciseHours : nil,
                dailyTargetKey: HealthTargets.dailyExerciseHoursKey,
                notifyEnabled: notifyExerciseHours,
                notifyKey: HealthTargets.notifyExerciseHoursKey,
                benchmarks: healthBenchmarks.weeklyExerciseHours,
                benchmarkAgeLabel: "all ages"
            )
        }
        if chartShowCycling || chartShowRunning || chartShowSwimming {
            Picker("Activity", selection: $activityTab) {
                if chartShowCycling { Label("Cycling", systemImage: "bicycle").tag("cycling") }
                if chartShowRunning { Label("Running", systemImage: "figure.run").tag("running") }
                if chartShowSwimming { Label("Swimming", systemImage: "figure.open.water.swim").tag("swimming") }
            }
            .pickerStyle(.segmented)
            .padding(.top, 8)
        }

        let logCycling: (Date) -> Void = { date in
            zwiftLogDate = date; zwiftLogActivityType = .cycling; showZwiftLog = true
        }
        let logRunning: (Date) -> Void = { date in
            zwiftLogDate = date; zwiftLogActivityType = .running; showZwiftLog = true
        }

        if chartShowCycling && activityTab == "cycling" {
            ZwiftChartCard(title: "Distance", systemImage: "bicycle", color: .orange,
                           activities: viewModel.dailyCycling, value: \.distanceKm,
                           formatValue: { String(format: "%.1f km", $0) },
                           visibleRange: visibleRange, selectedDate: $selectedDate,
                           target: targetZwiftDist > 0 ? targetZwiftDist : nil,
                           targetKey: HealthTargets.zwiftDistKey,
                           notifyEnabled: notifyZwiftDist, notifyKey: HealthTargets.notifyZwiftDistKey,
                           emptyMessage: "No Zwift rides available",
                           onEmptyDayTap: logCycling, showTodayWeek: true,
                           benchmarks: healthBenchmarks.weeklyCyclingDist,
                           benchmarkHigherIsBetter: true,
                           benchmarkAgeLabel: benchmarkAgeLabel,
                           benchmarkUnit: " km")
            ZwiftChartCard(title: "Avg Power", systemImage: "bolt.fill", color: .yellow,
                           activities: viewModel.dailyCycling, value: { Double($0.avgWatts) },
                           formatValue: { "\(Int($0)) W" },
                           visibleRange: visibleRange, selectedDate: $selectedDate,
                           target: targetZwiftPower > 0 ? targetZwiftPower : nil,
                           targetKey: HealthTargets.zwiftPowerKey,
                           emptyMessage: "No Zwift rides available",
                           onEmptyDayTap: logCycling,
                           averageForAge: healthAverages.cyclingPower,
                           averageLabel: "avg \(healthAverages.ageDecadeLabel)",
                           benchmarks: healthBenchmarks.cyclingPower,
                           benchmarkHigherIsBetter: true,
                           benchmarkAgeLabel: benchmarkAgeLabel,
                           benchmarkUnit: " W")
            ZwiftChartCard(title: "Duration", systemImage: "clock.fill", color: .green,
                           activities: viewModel.dailyCycling, value: \.durationMin,
                           formatValue: { let h = Int($0) / 60; let m = Int($0) % 60; return h > 0 ? "\(h)h \(m)min" : "\(m)min" },
                           visibleRange: visibleRange, selectedDate: $selectedDate,
                           target: targetZwiftDuration > 0 ? targetZwiftDuration : nil,
                           targetKey: HealthTargets.zwiftDurationKey,
                           emptyMessage: "No Zwift rides available",
                           onEmptyDayTap: logCycling, showTodayWeek: true)
            if !viewModel.cyclingActivities.isEmpty {
                recentRidesSection
            }
        }
        if chartShowRunning && activityTab == "running" {
            ZwiftChartCard(title: "Distance", systemImage: "figure.run", color: .green,
                           activities: viewModel.dailyRunning, value: \.distanceKm,
                           formatValue: { String(format: "%.1f km", $0) },
                           visibleRange: visibleRange, selectedDate: $selectedDate,
                           target: targetRunDist > 0 ? targetRunDist : nil,
                           targetKey: HealthTargets.runDistKey,
                           notifyEnabled: notifyRunDist, notifyKey: HealthTargets.notifyRunDistKey,
                           emptyMessage: "No runs available",
                           onEmptyDayTap: logRunning, showTodayWeek: true,
                           benchmarks: healthBenchmarks.weeklyRunningDist,
                           benchmarkHigherIsBetter: true,
                           benchmarkAgeLabel: benchmarkAgeLabel,
                           benchmarkUnit: " km")
            ZwiftChartCard(title: "Duration", systemImage: "clock.fill", color: .teal,
                           activities: viewModel.dailyRunning, value: \.durationMin,
                           formatValue: { let h = Int($0) / 60; let m = Int($0) % 60; return h > 0 ? "\(h)h \(m)min" : "\(m)min" },
                           visibleRange: visibleRange, selectedDate: $selectedDate,
                           target: targetRunDuration > 0 ? targetRunDuration : nil,
                           targetKey: HealthTargets.runDurationKey,
                           emptyMessage: "No runs available",
                           onEmptyDayTap: logRunning, showTodayWeek: true)
            ZwiftChartCard(title: "Pace", systemImage: "speedometer", color: .mint,
                           activities: viewModel.dailyRunning,
                           value: { $0.distanceKm > 0 ? $0.durationMin / $0.distanceKm : 0 },
                           formatValue: { v in
                               let mins = Int(v); let secs = Int((v - Double(mins)) * 60)
                               return String(format: "%d:%02d /km", mins, secs)
                           },
                           visibleRange: visibleRange, selectedDate: $selectedDate,
                           target: targetRunPace > 0 ? targetRunPace : nil,
                           targetKey: HealthTargets.runPaceKey,
                           notifyEnabled: notifyRunPace, notifyKey: HealthTargets.notifyRunPaceKey,
                           emptyMessage: "No runs available",
                           onEmptyDayTap: logRunning,
                           averageForAge: healthAverages.runningPace,
                           averageLabel: "avg \(healthAverages.ageDecadeLabel)",
                           benchmarks: healthBenchmarks.runningPace,
                           benchmarkHigherIsBetter: false,
                           benchmarkAgeLabel: benchmarkAgeLabel,
                           benchmarkUnit: " min/km")
            if viewModel.dailyRunning.contains(where: { $0.averageHeartRate != nil }) {
                ZwiftChartCard(title: "Heart Rate", systemImage: "heart.fill", color: .red,
                               activities: viewModel.dailyRunning.filter { $0.averageHeartRate != nil },
                               value: { Double($0.averageHeartRate ?? 0) },
                               formatValue: { "\(Int($0)) bpm" },
                               visibleRange: visibleRange, selectedDate: $selectedDate,
                               emptyMessage: "No HR data available",
                               onEmptyDayTap: logRunning)
            }
            if !viewModel.runningActivities.isEmpty {
                recentRunsSection
            }
        }
        if chartShowSwimming && activityTab == "swimming" {
            ZwiftChartCard(title: "Distance", systemImage: "figure.open.water.swim", color: .cyan,
                           activities: viewModel.dailySwimming, value: \.distanceKm,
                           formatValue: { String(format: "%.2f km", $0) },
                           visibleRange: visibleRange, selectedDate: $selectedDate,
                           target: targetSwimDist > 0 ? targetSwimDist : nil,
                           targetKey: HealthTargets.swimDistKey,
                           notifyEnabled: notifySwimDist, notifyKey: HealthTargets.notifySwimDistKey,
                           emptyMessage: "No swims recorded",
                           showTodayWeek: true,
                           benchmarks: healthBenchmarks.weeklySwimmingDist,
                           benchmarkHigherIsBetter: true,
                           benchmarkAgeLabel: benchmarkAgeLabel,
                           benchmarkUnit: " km")
            ZwiftChartCard(title: "Duration", systemImage: "clock.fill", color: .blue,
                           activities: viewModel.dailySwimming, value: \.durationMin,
                           formatValue: { let h = Int($0) / 60; let m = Int($0) % 60; return h > 0 ? "\(h)h \(m)min" : "\(m)min" },
                           visibleRange: visibleRange, selectedDate: $selectedDate,
                           target: targetSwimDuration > 0 ? targetSwimDuration : nil,
                           targetKey: HealthTargets.swimDurationKey,
                           emptyMessage: "No swims recorded",
                           showTodayWeek: true)
            if viewModel.dailySwimming.contains(where: { $0.averageHeartRate != nil }) {
                ZwiftChartCard(title: "Heart Rate", systemImage: "heart.fill", color: .red,
                               activities: viewModel.dailySwimming.filter { $0.averageHeartRate != nil },
                               value: { Double($0.averageHeartRate ?? 0) },
                               formatValue: { "\(Int($0)) bpm" },
                               visibleRange: visibleRange, selectedDate: $selectedDate,
                               emptyMessage: "No HR data available")
            }
            if !viewModel.swimmingActivities.isEmpty {
                recentSwimSection
            }
        }
    }

    @ViewBuilder
    var recentSwimSection: some View {
        let recent = viewModel.swimmingActivities
            .sorted { $0.activityTs > $1.activityTs }
            .prefix(5)
        VStack(alignment: .leading, spacing: 8) {
            Text("Recent Swims").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            ForEach(Array(recent)) { activity in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(activity.activityTs.dashboardLabel)
                            Text(activity.activityTs, style: .time)
                                .foregroundStyle(.secondary)
                        }
                        .font(.subheadline.weight(.medium))
                        HStack(spacing: 8) {
                            Text(String(format: "%.0f m", activity.distanceKm * 1000))
                            let h = Int(activity.durationMin) / 60
                            let m = Int(activity.durationMin) % 60
                            Text(h > 0 ? "\(h)h \(m)m" : "\(m)m")
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if let hr = activity.averageHeartRate {
                        Text("\(hr) bpm")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                    SourceBadge(source: activity.source)
                }
                .padding(.vertical, 2)
            }
        }
        .padding(.top, 4)
    }

    @ViewBuilder
    var recentRidesSection: some View {
        let recent = viewModel.cyclingActivities
            .sorted { $0.activityTs > $1.activityTs }
            .prefix(5)
        VStack(alignment: .leading, spacing: 8) {
            Text("Recent Rides").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            ForEach(Array(recent)) { activity in
                RecentRideRow(activity: activity)
            }
        }
        .padding(.top, 4)
    }

    @ViewBuilder
    var recentRunsSection: some View {
        let recent = viewModel.runningActivities
            .sorted { $0.activityTs > $1.activityTs }
            .prefix(5)
        VStack(alignment: .leading, spacing: 8) {
            Text("Recent Runs").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            ForEach(Array(recent)) { activity in
                RecentRunRow(activity: activity)
            }
        }
        .padding(.top, 4)
    }
}

/// Applies a fixed y-axis domain when provided; otherwise lets Swift Charts auto-scale.
private struct LineChartYScale: ViewModifier {
    let domain: ClosedRange<Double>?
    func body(content: Content) -> some View {
        if let domain {
            content.chartYScale(domain: domain)
        } else {
            content
        }
    }
}

// MARK: - Health Chart Card

struct ChartCard: View {
    let title: String
    let systemImage: String
    let color: Color
    let data: [DailyMetric]
    let formatValue: (Double) -> String
    let visibleRange: ClosedRange<Date>
    @Binding var selectedDate: Date?
    var yAxisLabel: ((Double) -> String)?
    var target: Double? = nil
    var targetKey: String? = nil
    var notifyEnabled: Bool = false
    var notifyKey: String? = nil
    var isLineChart: Bool = false
    var averageForAge: Double? = nil
    var averageLabel: String = ""
    // Benchmark info forwarded to SetTargetSheet
    var benchmarks: (excellent: Double, good: Double, average: Double)? = nil
    var benchmarkHigherIsBetter: Bool = true
    var benchmarkAgeLabel: String = ""
    var benchmarkUnit: String = ""
    var benchmarkNote: String? = nil
    // Converts the display-unit value entered in SetTargetSheet back to the storage unit
    // before writing to UserDefaults. Nil means store as-is (default for all non-weight charts).
    var targetTransformBeforeSave: ((Double) -> Double)? = nil

    @State private var showTargetSheet = false
    @State private var toastMessage: String? = nil
    // Persisted across sheet open/close via UserDefaults; key: "chart_line_mode_<targetKey>"
    @State private var lineModeRaw: String = "target"

    private var lineMode: ChartLineMode { ChartLineMode(rawValue: lineModeRaw) ?? .target }

    private func loadLineMode() {
        guard let key = targetKey else { lineModeRaw = "average"; return }
        lineModeRaw = UserDefaults.standard.string(forKey: "chart_line_mode_\(key)") ?? "target"
    }

    var visibleData: [DailyMetric] { data.filter { visibleRange.contains($0.date) } }
    var average: Double {
        guard !visibleData.isEmpty else { return 0 }
        return visibleData.map(\.value).reduce(0, +) / Double(visibleData.count)
    }
    var selectedMetric: DailyMetric? {
        guard let sel = selectedDate else { return nil }
        return data.first { Calendar.current.isDate($0.date, inSameDayAs: sel) }
    }
    /// Most recent data point across all data (not just visible range).
    private var latestMetric: DailyMetric? {
        data.max(by: { $0.date < $1.date })
    }
    /// Y-axis range for line charts — centers on the data midpoint with fixed padding
    /// (~20 units above/below), similar to how Apple Health displays weight.
    private var lineChartYDomain: ClosedRange<Double>? {
        guard isLineChart, !visibleData.isEmpty else { return nil }
        let values = visibleData.map(\.value)
        var lo = values.min()!
        var hi = values.max()!
        if let t = target { lo = min(lo, t); hi = max(hi, t) }
        let mid = (lo + hi) / 2
        let halfRange = max((hi - lo) / 2, 1) + 20
        return (mid - halfRange)...(mid + halfRange)
    }
    var headerLabel: String {
        if selectedDate != nil { return selectedDate!.dashboardLabel }
        if !visibleData.isEmpty { return "avg" }
        if let latest = latestMetric { return latest.date.dashboardLabel }
        return "avg"
    }
    var headerValue: String {
        if let m = selectedMetric { return formatValue(m.value) }
        if !visibleData.isEmpty { return formatValue(average) }
        // No data in visible range — fall back to the most recent reading
        if let latest = latestMetric { return formatValue(latest.value) }
        return "—"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                if targetKey != nil {
                    Button { showTargetSheet = true } label: {
                        Label(title, systemImage: systemImage).font(.headline).foregroundStyle(color)
                    }
                    .buttonStyle(.plain)
                } else {
                    Label(title, systemImage: systemImage).font(.headline).foregroundStyle(color)
                }
                Spacer()
                VStack(alignment: .trailing) {
                    Text(headerLabel).font(.caption).foregroundStyle(.secondary)
                    Text(headerValue).font(.subheadline.weight(.semibold))
                }
            }

            // Show the chart whenever there is data OR a reference line to display.
            // "No data" text is only shown when there is nothing at all to render.
            if data.isEmpty && averageForAge == nil && target == nil {
                Text("No data available")
                    .font(.subheadline).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 150, alignment: .center)
            } else {
                Chart {
                    ForEach(data.filter { $0.date >= visibleRange.lowerBound && $0.date <= visibleRange.upperBound }) { metric in
                        if isLineChart {
                            LineMark(x: .value("Date", metric.date, unit: .day),
                                     y: .value(title, metric.value))
                                .foregroundStyle(color)
                                .interpolationMethod(.catmullRom)
                            PointMark(x: .value("Date", metric.date, unit: .day),
                                      y: .value(title, metric.value))
                                .foregroundStyle(
                                    selectedDate == nil || Calendar.current.isDate(metric.date, inSameDayAs: selectedDate!)
                                        ? color : color.opacity(0.25)
                                )
                                .symbolSize(
                                    selectedDate != nil && Calendar.current.isDate(metric.date, inSameDayAs: selectedDate!) ? 80 : 36
                                )
                        } else {
                            BarMark(x: .value("Date", metric.date, unit: .day),
                                    y: .value(title, metric.value), width: .ratio(0.6))
                                .foregroundStyle(
                                    selectedDate == nil || Calendar.current.isDate(metric.date, inSameDayAs: selectedDate!)
                                        ? color.gradient : color.opacity(0.3).gradient
                                )
                                .cornerRadius(4)
                        }
                    }
                    if let target, lineMode == .target || lineMode == .both {
                        RuleMark(y: .value("Target", target))
                            .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 3]))
                            .foregroundStyle(.orange.opacity(0.8))
                            .annotation(position: .trailing, alignment: .leading) {
                                Text((yAxisLabel?(target) ?? "\(Int(target))") + " goal")
                                    .font(.caption2)
                                    .foregroundStyle(.orange)
                            }
                    }
                    if let avg = averageForAge, lineMode == .average || lineMode == .both {
                        RuleMark(y: .value("Average", avg))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                            .foregroundStyle(.gray.opacity(0.75))
                            .annotation(position: .top, alignment: .leading) {
                                Text(averageLabel.isEmpty ? "avg" : averageLabel)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                    }
                }
                .frame(height: 180)
                .animation(.easeInOut(duration: 0.3), value: lineModeRaw)
                .chartXScale(domain: visibleRange)
                .modifier(LineChartYScale(domain: lineChartYDomain))
                .chartXAxis {
                    AxisMarks(values: .stride(by: .day, count: 1)) { value in
                        if let date = value.as(Date.self) {
                            AxisValueLabel {
                                VStack(spacing: 2) {
                                    if Calendar.current.isDateInToday(date) {
                                        Text("Today")
                                            .font(.system(size: 9, weight: .bold))
                                            .foregroundStyle(.blue)
                                    } else {
                                        Text(date, format: .dateTime.weekday(.narrow))
                                            .font(.system(size: 10)).foregroundStyle(.secondary)
                                        Text(date, format: .dateTime.day())
                                            .font(.system(size: 10, weight: .medium))
                                    }
                                }
                            }
                        }
                        AxisGridLine()
                    }
                }
                .chartYAxis {
                    AxisMarks { value in
                        if let yAxisLabel, let v = value.as(Double.self) {
                            AxisValueLabel { Text(yAxisLabel(v)).font(.caption) }
                        } else { AxisValueLabel().font(.caption) }
                        AxisGridLine()
                    }
                }
                .chartOverlay { proxy in
                    GeometryReader { _ in
                        Rectangle().fill(.clear).contentShape(Rectangle())
                            .onTapGesture { location in
                                guard let date = proxy.value(atX: location.x, as: Date.self) else { return }
                                let nearest = data.min(by: {
                                    abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date))
                                })
                                if let nearest, abs(nearest.date.timeIntervalSince(date)) < 43200 {
                                    if let sel = selectedDate, Calendar.current.isDate(sel, inSameDayAs: nearest.date) {
                                        selectedDate = nil
                                    } else {
                                        selectedDate = nearest.date
                                    }
                                }
                            }
                    }
                }
                .overlay {
                    if lineMode != .average, target != nil {
                        HStack(spacing: 4) {
                            Image(systemName: "target")
                                .font(.system(size: 30, weight: .ultraLight))
                                .foregroundStyle(Color.orange.opacity(0.15))
                            if notifyEnabled {
                                Image(systemName: "bell.fill")
                                    .font(.system(size: 22, weight: .ultraLight))
                                    .foregroundStyle(Color.blue.opacity(0.15))
                            }
                        }
                        .allowsHitTesting(false)
                    }
                }
            }
        }
        .padding().background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .overlay(alignment: .bottom) {
            if let msg = toastMessage {
                Text(msg)
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(.ultraThinMaterial, in: Capsule())
                    .padding(.bottom, 8)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: toastMessage)
        .onAppear { loadLineMode() }
        .onChange(of: showTargetSheet) { _, isShowing in
            if !isShowing { loadLineMode() }
        }
        .sheet(isPresented: $showTargetSheet) {
            if let key = targetKey {
                SetTargetSheet(
                    title: title, currentTarget: target, targetKey: key,
                    notifyKey: notifyKey, formatValue: formatValue,
                    transformBeforeSave: targetTransformBeforeSave,
                    benchmarks: benchmarks,
                    benchmarkHigherIsBetter: benchmarkHigherIsBetter,
                    benchmarkAgeLabel: benchmarkAgeLabel,
                    benchmarkUnit: benchmarkUnit,
                    benchmarkNote: benchmarkNote,
                    averageForAge: averageForAge
                ) { result in
                    if let v = result {
                        let label = yAxisLabel?(v) ?? formatValue(v)
                        toastMessage = "Target set: \(label)"
                    } else {
                        toastMessage = "Target removed"
                    }
                    Task { @MainActor in
                        try? await Task.sleep(for: .seconds(2))
                        toastMessage = nil
                    }
                }
            }
        }
    }
}

// MARK: - Zwift Chart Card

struct ZwiftChartCard: View {
    let title: String
    let systemImage: String
    let color: Color
    let activities: [ZwiftActivity]
    let value: (ZwiftActivity) -> Double
    let formatValue: (Double) -> String
    let visibleRange: ClosedRange<Date>
    @Binding var selectedDate: Date?
    var target: Double? = nil
    var targetKey: String? = nil
    var notifyEnabled: Bool = false
    var notifyKey: String? = nil
    var emptyMessage: String = "No activities available"
    var onEmptyDayTap: ((Date) -> Void)? = nil
    var showTodayWeek: Bool = false
    var averageForAge: Double? = nil
    var averageLabel: String = ""
    var benchmarks: (excellent: Double, good: Double, average: Double)? = nil
    var benchmarkHigherIsBetter: Bool = true
    var benchmarkAgeLabel: String = ""
    var benchmarkUnit: String = ""

    @State private var showTargetSheet = false
    @State private var toastMessage: String? = nil
    @State private var lineModeRaw: String = "target"

    private var lineMode: ChartLineMode { ChartLineMode(rawValue: lineModeRaw) ?? .target }

    private func loadLineMode() {
        guard let key = targetKey else { lineModeRaw = "average"; return }
        lineModeRaw = UserDefaults.standard.string(forKey: "chart_line_mode_\(key)") ?? "target"
    }

    var visibleActivities: [ZwiftActivity] { activities.filter { visibleRange.contains($0.activityTs) } }
    var average: Double {
        guard !visibleActivities.isEmpty else { return 0 }
        return visibleActivities.map(value).reduce(0, +) / Double(visibleActivities.count)
    }
    var selectedActivity: ZwiftActivity? {
        guard let sel = selectedDate else { return nil }
        return activities.first { Calendar.current.isDate($0.activityTs, inSameDayAs: sel) }
    }
    var todayTotal: Double {
        visibleActivities.filter { Calendar.current.isDateInToday($0.activityTs) }.map(value).reduce(0, +)
    }
    var weekTotal: Double {
        visibleActivities.map(value).reduce(0, +)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                if targetKey != nil {
                    Button { showTargetSheet = true } label: {
                        Label(title, systemImage: systemImage).font(.headline).foregroundStyle(color)
                    }
                    .buttonStyle(.plain)
                } else {
                    Label(title, systemImage: systemImage).font(.headline).foregroundStyle(color)
                }
                Spacer()
                if showTodayWeek {
                    HStack(spacing: 16) {
                        VStack(alignment: .trailing, spacing: 1) {
                            Text("Today").font(.caption).foregroundStyle(.secondary)
                            Text(formatValue(todayTotal)).font(.subheadline.weight(.semibold))
                        }
                        VStack(alignment: .trailing, spacing: 1) {
                            Text("Week").font(.caption).foregroundStyle(.secondary)
                            Text(formatValue(weekTotal)).font(.subheadline.weight(.semibold))
                        }
                    }
                } else {
                    VStack(alignment: .trailing) {
                        Text(selectedDate?.dashboardLabel ?? "avg").font(.caption).foregroundStyle(.secondary)
                        Text(selectedActivity.map { formatValue(value($0)) } ?? formatValue(average))
                            .font(.subheadline.weight(.semibold))
                    }
                }
            }

            if activities.isEmpty {
                Text(emptyMessage)
                    .font(.subheadline).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 150, alignment: .center)
            } else {
                Chart {
                    ForEach(activities.filter { $0.activityTs >= visibleRange.lowerBound && $0.activityTs <= visibleRange.upperBound }) { activity in
                        BarMark(x: .value("Date", activity.activityTs, unit: .day),
                                y: .value(title, value(activity)), width: .ratio(0.6))
                            .foregroundStyle(
                                selectedDate == nil || Calendar.current.isDate(activity.activityTs, inSameDayAs: selectedDate!)
                                    ? color.gradient : color.opacity(0.3).gradient
                            )
                            .cornerRadius(4)
                    }
                    if let target, lineMode == .target || lineMode == .both {
                        RuleMark(y: .value("Target", target))
                            .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 3]))
                            .foregroundStyle(.orange.opacity(0.8))
                            .annotation(position: .trailing, alignment: .leading) {
                                Text(formatValue(target) + " goal")
                                    .font(.caption2)
                                    .foregroundStyle(.orange)
                            }
                    }
                    if let avg = averageForAge, lineMode == .average || lineMode == .both {
                        RuleMark(y: .value("Average", avg))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                            .foregroundStyle(.gray.opacity(0.75))
                            .annotation(position: .top, alignment: .leading) {
                                Text(averageLabel.isEmpty ? "avg" : averageLabel)
                                    .font(.caption2)
                                    .foregroundStyle(.gray)
                            }
                    }
                }
                .frame(height: 180)
                .onAppear { loadLineMode() }
                .chartXScale(domain: visibleRange)
                .chartXAxis {
                    AxisMarks(values: .stride(by: .day, count: 1)) { value in
                        if let date = value.as(Date.self) {
                            AxisValueLabel {
                                VStack(spacing: 2) {
                                    if Calendar.current.isDateInToday(date) {
                                        Text("Today")
                                            .font(.system(size: 9, weight: .bold))
                                            .foregroundStyle(.blue)
                                    } else {
                                        Text(date, format: .dateTime.weekday(.narrow))
                                            .font(.system(size: 10)).foregroundStyle(.secondary)
                                        Text(date, format: .dateTime.day())
                                            .font(.system(size: 10, weight: .medium))
                                    }
                                }
                            }
                        }
                        AxisGridLine()
                    }
                }
                .chartYAxis { AxisMarks { _ in AxisValueLabel().font(.caption); AxisGridLine() } }
                .chartOverlay { proxy in
                    GeometryReader { _ in
                        Rectangle().fill(.clear).contentShape(Rectangle())
                            .onTapGesture { location in
                                guard let date = proxy.value(atX: location.x, as: Date.self) else { return }
                                let nearest = activities.min(by: {
                                    abs($0.activityTs.timeIntervalSince(date)) < abs($1.activityTs.timeIntervalSince(date))
                                })
                                if let nearest, abs(nearest.activityTs.timeIntervalSince(date)) < 43200 {
                                    if let sel = selectedDate, Calendar.current.isDate(sel, inSameDayAs: nearest.activityTs) {
                                        selectedDate = nil
                                    } else {
                                        selectedDate = nearest.activityTs
                                    }
                                } else if let onEmptyDayTap {
                                    let day = Calendar.current.startOfDay(for: date)
                                    if visibleRange.contains(day) { onEmptyDayTap(day) }
                                }
                            }
                    }
                }
                .overlay {
                    if target != nil {
                        HStack(spacing: 4) {
                            Image(systemName: "target")
                                .font(.system(size: 30, weight: .ultraLight))
                                .foregroundStyle(Color.orange.opacity(0.15))
                            if notifyEnabled {
                                Image(systemName: "bell.fill")
                                    .font(.system(size: 22, weight: .ultraLight))
                                    .foregroundStyle(Color.blue.opacity(0.15))
                            }
                        }
                        .allowsHitTesting(false)
                    }
                }
            }
        }
        .padding().background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .overlay(alignment: .bottom) {
            if let msg = toastMessage {
                Text(msg)
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(.ultraThinMaterial, in: Capsule())
                    .padding(.bottom, 8)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: toastMessage)
        .sheet(isPresented: $showTargetSheet) {
            if let key = targetKey {
                SetTargetSheet(title: title, currentTarget: target, targetKey: key,
                               notifyKey: notifyKey, formatValue: formatValue,
                               benchmarks: benchmarks,
                               benchmarkHigherIsBetter: benchmarkHigherIsBetter,
                               benchmarkAgeLabel: benchmarkAgeLabel,
                               benchmarkUnit: benchmarkUnit,
                               averageForAge: averageForAge) { result in
                    if let v = result {
                        toastMessage = "Target set: \(formatValue(v))"
                    } else {
                        toastMessage = "Target removed"
                    }
                    Task { @MainActor in
                        try? await Task.sleep(for: .seconds(2))
                        toastMessage = nil
                    }
                }
            }
        }
    }
}

// MARK: - Exercise Today / Week Summary Card

struct ExerciseTodayWeekCard: View {
    let cyclingActivities: [ZwiftActivity]
    let runningActivities: [ZwiftActivity]
    let swimmingActivities: [ZwiftActivity]
    let manualExerciseLogs: [ZwiftActivity]
    let exerciseMinutes: [DailyMetric]
    let healthKitWorkouts: [ZwiftActivity]
    let steps: [DailyMetric]
    let gymSessions: [GymSession]
    @Binding var daysBack: Int
    var onEditActivity: ((ZwiftActivity) -> Void)? = nil
    var onDeleteActivity: ((String) -> Void)? = nil
    var onEditGymSession: ((GymSession) -> Void)? = nil
    var onDeleteGymSession: ((UUID) -> Void)? = nil
    var benchmarks: HealthBenchmarks? = nil

    @State private var editingActivity: ZwiftActivity? = nil
    @State private var editingGymSession: GymSession? = nil
    @State private var showThisWeek = false

    private var selectedDay: Date {
        cal.date(byAdding: .day, value: -daysBack, to: cal.startOfDay(for: Date()))!
    }

    private let cal = Calendar.current

    private var isToday: Bool { cal.isDateInToday(selectedDay) }

    private var monthAgo: Date { cal.date(byAdding: .month, value: -1, to: Date())! }

    private var hasActivityInPastMonth: Bool {
        let allActivities = cyclingActivities + runningActivities + swimmingActivities + manualExerciseLogs + healthKitWorkouts
        return allActivities.contains { $0.activityTs >= monthAgo }
    }

    private var hasCyclingInPastMonth: Bool {
        cyclingActivities.contains { $0.activityTs >= monthAgo }
    }
    private var hasRunningInPastMonth: Bool {
        runningActivities.contains { $0.activityTs >= monthAgo }
    }
    private var hasSwimmingInPastMonth: Bool {
        swimmingActivities.contains { $0.activityTs >= monthAgo }
    }

    private var weekStart: Date {
        cal.date(byAdding: .day, value: -6, to: cal.startOfDay(for: Date()))!
    }
    private var weekEnd: Date {
        cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: Date()))!
    }

    private func isSelectedDay(_ date: Date) -> Bool {
        cal.isDate(date, inSameDayAs: selectedDay)
    }

    private func hkMinutes(forDay: Bool) -> Double {
        if forDay {
            return exerciseMinutes.first { isSelectedDay($0.date) }?.value ?? 0
        }
        return exerciseMinutes.filter { $0.date >= weekStart && $0.date < weekEnd }.map(\.value).reduce(0, +)
    }

    private func workoutMinutes(_ activities: [ZwiftActivity], forDay: Bool) -> Double {
        if forDay { return activities.filter { isSelectedDay($0.activityTs) }.map(\.durationMin).reduce(0, +) }
        return activities.filter { $0.activityTs >= weekStart && $0.activityTs < weekEnd }.map(\.durationMin).reduce(0, +)
    }

    private func workoutDistance(_ activities: [ZwiftActivity], forDay: Bool) -> Double {
        if forDay { return activities.filter { isSelectedDay($0.activityTs) }.map(\.distanceKm).reduce(0, +) }
        return activities.filter { $0.activityTs >= weekStart && $0.activityTs < weekEnd }.map(\.distanceKm).reduce(0, +)
    }

    private func stepsValue(forDay: Bool) -> Double {
        if forDay { return steps.first { isSelectedDay($0.date) }?.value ?? 0 }
        return steps.filter { $0.date >= weekStart && $0.date < weekEnd }.map(\.value).reduce(0, +)
    }

    private func formatTime(_ minutes: Double) -> String {
        guard minutes > 0 else { return "—" }
        let h = Int(minutes) / 60, m = Int(minutes) % 60
        if h == 0 { return "\(m)m" }
        return m == 0 ? "\(h)h" : "\(h)h \(m)m"
    }

    private func formatDist(_ km: Double) -> String {
        guard km > 0 else { return "" }
        return String(format: "%.1f km", km)
    }

    private func formatSteps(_ value: Double) -> String {
        guard value > 0 else { return "—" }
        if value >= 1_000 { return String(format: "%.1fk", value / 1_000) }
        return "\(Int(value))"
    }

    private func weekTotal() -> Double {
        let hk      = hkMinutes(forDay: false)
        let cycling = workoutMinutes(cyclingActivities, forDay: false)
        let running = workoutMinutes(runningActivities, forDay: false)
        let manual  = workoutMinutes(manualExerciseLogs, forDay: false)
        return cycling + max(running, hk) + manual
    }

    // Build today's per-type rows from actual HealthKit workouts
    private struct WorkoutRow: Identifiable {
        let id = UUID()
        let name: String
        let icon: String
        let color: Color
        let minutes: Double
        let source: ActivitySource
        let activityId: String?
    }

    private func dayRows() -> [WorkoutRow] {
        let hkDay = healthKitWorkouts.filter { isSelectedDay($0.activityTs) }

        var byName: [String: Double] = [:]
        for w in hkDay { byName[w.workoutName ?? "Workout", default: 0] += w.durationMin }

        var rows = byName.map { name, mins -> WorkoutRow in
            WorkoutRow(name: name, icon: Self.icon(for: name), color: Self.color(for: name), minutes: mins, source: .healthKit, activityId: nil)
        }.sorted { $0.minutes > $1.minutes }

        let manualDay = manualExerciseLogs.filter { isSelectedDay($0.activityTs) }
        for log in manualDay {
            rows.append(WorkoutRow(
                name: log.workoutName ?? "Manual",
                icon: Self.icon(for: log.workoutName ?? "Manual"),
                color: Self.color(for: log.workoutName ?? "Manual"),
                minutes: log.durationMin,
                source: .manual,
                activityId: log.activityId
            ))
        }

        return rows
    }

    private static func icon(for name: String) -> String {
        if name.hasPrefix("Gym") {
            return name.localizedCaseInsensitiveContains("legs") ? "🦵" : "dumbbell.fill"
        }
        switch name {
        case "Running":           return "figure.run"
        case "Walking":           return "figure.walk"
        case "Hiking":            return "figure.hiking"
        case "Cycling":           return "bicycle"
        case "Swimming":          return "figure.open.water.swim"
        case "Strength Training": return "figure.strengthtraining.traditional"
        case "HIIT":              return "bolt.heart.fill"
        case "Yoga":              return "figure.yoga"
        case "Rowing":            return "figure.rowing"
        case "Elliptical":        return "figure.elliptical"
        case "Stair Climbing":    return "figure.stair.stepper"
        case "Pilates":           return "figure.pilates"
        case "Cross Training":    return "figure.cross.training"
        default:                  return "figure.mixed.cardio"
        }
    }

    private static func color(for name: String) -> Color {
        if name.hasPrefix("Gym") { return .purple }
        switch name {
        case "Running", "Walking", "Hiking": return .green
        case "Cycling":                      return .orange
        case "Swimming":                     return .blue
        case "Strength Training", "Pilates": return .purple
        case "HIIT":                         return .red
        case "Yoga":                         return .teal
        case "Rowing", "Elliptical",
             "Stair Climbing",
             "Cross Training":               return .brown
        default:                             return .gray
        }
    }

    @ViewBuilder
    private func sourceMetricRow(icon: String, color: Color, label: String,
                                 detail: String, trailing: String, source: ActivitySource?) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .foregroundStyle(color)
                .frame(width: 18)
            Text(label)
            if let source { SourceBadge(source: source) }
            Spacer()
            if !detail.isEmpty {
                Text(detail)
                    .foregroundStyle(.secondary)
                    .font(.caption)
            }
            Text(trailing)
                .fontWeight(trailing == "—" ? .regular : .medium)
                .foregroundStyle(trailing == "—" ? .secondary : .primary)
        }
        .font(.subheadline)
    }

    @ViewBuilder
    private func metricRow(icon: String, color: Color, label: String,
                           detail: String, trailing: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .foregroundStyle(color)
                .frame(width: 18)
            Text(label)
            Spacer()
            if !detail.isEmpty {
                Text(detail)
                    .foregroundStyle(.secondary)
                    .font(.caption)
            }
            Text(trailing)
                .fontWeight(trailing == "—" ? .regular : .medium)
                .foregroundStyle(trailing == "—" ? .secondary : .primary)
        }
        .font(.subheadline)
    }

    @ViewBuilder
    private func weekMetricRow(icon: String, color: Color, label: String,
                               dist: Double, mins: Double) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .foregroundStyle(color)
                .frame(width: 18)
            Text(label)
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                HStack(spacing: 4) {
                    if dist > 0 { Text(formatDist(dist)).font(.caption).foregroundStyle(.secondary) }
                    Text(formatTime(mins))
                        .fontWeight(mins > 0 ? .medium : .regular)
                        .foregroundStyle(mins > 0 ? .primary : .secondary)
                }
                if mins > 0 {
                    Text("avg \(formatTime(mins / 7))/day")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .font(.subheadline)
    }

    @ViewBuilder
    private func weekStepsRow(total: Double) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "figure.walk")
                .foregroundStyle(.blue)
                .frame(width: 18)
            Text("Steps")
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(formatSteps(total))
                    .fontWeight(total > 0 ? .medium : .regular)
                    .foregroundStyle(total > 0 ? .primary : .secondary)
                if total > 0 {
                    Text("avg \(formatSteps(total / 7))/day")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .font(.subheadline)
    }

    private func performanceBadge(value: Double, benchmark: (excellent: Double, good: Double, average: Double), higherIsBetter: Bool) -> some View {
        let tier: (String, Color)
        if higherIsBetter {
            if value >= benchmark.excellent { tier = ("Excellent", .green) }
            else if value >= benchmark.good { tier = ("Good", .blue) }
            else if value >= benchmark.average { tier = ("Average", .orange) }
            else { tier = ("Below Avg", .red) }
        } else {
            if value <= benchmark.excellent { tier = ("Excellent", .green) }
            else if value <= benchmark.good { tier = ("Good", .blue) }
            else if value <= benchmark.average { tier = ("Average", .orange) }
            else { tier = ("Below Avg", .red) }
        }
        return Text(tier.0)
            .font(.system(size: 9, weight: .semibold))
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(tier.1.opacity(0.15), in: Capsule())
            .foregroundStyle(tier.1)
    }

    private var dayLabel: String {
        if isToday { return "Today" }
        let fmt = DateFormatter()
        fmt.dateFormat = "EEEE d MMM"
        return fmt.string(from: selectedDay)
    }

    var body: some View {
        if hasActivityInPastMonth {
            cardContent
        }
    }

    private var cardContent: some View {
        let rows      = dayRows()
        let dayMins   = max(rows.map(\.minutes).reduce(0, +), hkMinutes(forDay: true))
        let week      = weekTotal()

        return VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 12) {
                    Button {
                        withAnimation { daysBack = min(29, daysBack + 1) }
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }

                    Text(dayLabel)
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
                                .background(.orange.opacity(0.12), in: Capsule())
                                .foregroundStyle(.orange)
                        }
                    }

                    Text(formatTime(dayMins))
                        .font(.title2.weight(.bold))
                        .foregroundStyle(dayMins == 0 ? .secondary : .primary)
                        .contentTransition(.numericText())
                }
                if hasCyclingInPastMonth {
                    sourceMetricRow(icon: "bicycle", color: .orange, label: "Cycling",
                                   detail: formatDist(workoutDistance(cyclingActivities, forDay: true)),
                                   trailing: formatTime(workoutMinutes(cyclingActivities, forDay: true)),
                                   source: cyclingActivities.first { isSelectedDay($0.activityTs) }?.source)
                }
                if hasRunningInPastMonth {
                    sourceMetricRow(icon: "figure.run", color: .green, label: "Running",
                                   detail: formatDist(workoutDistance(runningActivities, forDay: true)),
                                   trailing: formatTime(workoutMinutes(runningActivities, forDay: true)),
                                   source: runningActivities.first { isSelectedDay($0.activityTs) }?.source)
                }
                if hasSwimmingInPastMonth {
                    sourceMetricRow(icon: "figure.open.water.swim", color: .cyan, label: "Swimming",
                                   detail: formatDist(workoutDistance(swimmingActivities, forDay: true)),
                                   trailing: formatTime(workoutMinutes(swimmingActivities, forDay: true)),
                                   source: swimmingActivities.first { isSelectedDay($0.activityTs) }?.source)
                }
                metricRow(icon: "figure.walk", color: .blue, label: "Steps",
                          detail: "",
                          trailing: formatSteps(stepsValue(forDay: true)))
                let otherRows = rows.filter { !["Cycling", "Running", "Swimming"].contains($0.name) }
                if !otherRows.isEmpty {
                    ForEach(otherRows) { row in
                        HStack(spacing: 8) {
                            Group {
                                if row.icon == "🦵" {
                                    LegCurlIcon()
                                        .frame(width: 14, height: 14)
                                        .foregroundStyle(row.color)
                                } else {
                                    Image(systemName: row.icon)
                                        .foregroundStyle(row.color)
                                }
                            }
                            .frame(width: 18)
                            Text(row.name)
                            Spacer()
                            SourceBadge(source: row.source)
                            Text(formatTime(row.minutes))
                                .foregroundStyle(.secondary)
                            if row.source == .manual {
                                Image(systemName: "chevron.right")
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        .font(.subheadline)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            guard row.source == .manual, let actId = row.activityId else { return }
                            // Check if it's a gym session
                            if let session = gymSessions.first(where: {
                                cal.isDate($0.date, inSameDayAs: selectedDay) &&
                                manualExerciseLogs.first(where: { $0.activityId == actId })?.workoutName?.hasPrefix("Gym") == true
                            }) {
                                editingGymSession = session
                            } else if let activity = manualExerciseLogs.first(where: { $0.activityId == actId }) {
                                editingActivity = activity
                            }
                        }
                        .swipeActions(edge: .trailing) {
                            if row.source == .manual, let actId = row.activityId {
                                Button(role: .destructive) {
                                    // Delete gym session if applicable
                                    if let session = gymSessions.first(where: {
                                        cal.isDate($0.date, inSameDayAs: selectedDay) &&
                                        manualExerciseLogs.first(where: { $0.activityId == actId })?.workoutName?.hasPrefix("Gym") == true
                                    }) {
                                        onDeleteGymSession?(session.id)
                                    }
                                    onDeleteActivity?(actId)
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                        }
                    }
                }
            }

            Divider()

            // This Week
            VStack(alignment: .leading, spacing: 8) {
                Button {
                    withAnimation { showThisWeek.toggle() }
                } label: {
                    HStack(alignment: .firstTextBaseline) {
                        Text("This Week")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Text("(last 7 days)")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                        Spacer()
                        if let bm = benchmarks, week > 0 {
                            performanceBadge(value: week / 60.0, benchmark: bm.weeklyExerciseHours, higherIsBetter: true)
                        }
                        Text(week == 0 ? "No activity" : formatTime(week))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(week == 0 ? .secondary : .primary)
                            .contentTransition(.numericText())
                        Image(systemName: showThisWeek ? "chevron.up" : "chevron.down")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
                if showThisWeek {
                    if hasCyclingInPastMonth {
                        let cycDist = workoutDistance(cyclingActivities, forDay: false)
                        HStack(spacing: 4) {
                            weekMetricRow(icon: "bicycle", color: .orange, label: "Cycling",
                                          dist: cycDist,
                                          mins: workoutMinutes(cyclingActivities, forDay: false))
                            if let bm = benchmarks, cycDist > 0 {
                                performanceBadge(value: cycDist, benchmark: bm.weeklyCyclingDist, higherIsBetter: true)
                            }
                        }
                    }
                    if hasRunningInPastMonth {
                        let runDist = workoutDistance(runningActivities, forDay: false)
                        HStack(spacing: 4) {
                            weekMetricRow(icon: "figure.run", color: .green, label: "Running",
                                          dist: runDist,
                                          mins: workoutMinutes(runningActivities, forDay: false))
                            if let bm = benchmarks, runDist > 0 {
                                performanceBadge(value: runDist, benchmark: bm.weeklyRunningDist, higherIsBetter: true)
                            }
                        }
                    }
                    if hasSwimmingInPastMonth {
                        let swimDist = workoutDistance(swimmingActivities, forDay: false)
                        HStack(spacing: 4) {
                            weekMetricRow(icon: "figure.open.water.swim", color: .cyan, label: "Swimming",
                                          dist: swimDist,
                                          mins: workoutMinutes(swimmingActivities, forDay: false))
                            if let bm = benchmarks, swimDist > 0 {
                                performanceBadge(value: swimDist, benchmark: bm.weeklySwimmingDist, higherIsBetter: true)
                            }
                        }
                    }
                    let weekManual = manualExerciseLogs.filter { $0.activityTs >= weekStart && $0.activityTs < weekEnd }
                    let manualByName = Dictionary(grouping: weekManual) { $0.workoutName ?? "Other" }
                    ForEach(manualByName.keys.sorted(), id: \.self) { name in
                        let items = manualByName[name]!
                        let mins = items.map(\.durationMin).reduce(0, +)
                        let dist = items.map(\.distanceKm).reduce(0, +)
                        weekMetricRow(icon: Self.icon(for: name), color: Self.color(for: name), label: name,
                                      dist: dist, mins: mins)
                    }
                    weekStepsRow(total: stepsValue(forDay: false))
                }
            }
        }
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 50, coordinateSpace: .local)
                .onEnded { value in
                    guard abs(value.translation.width) > abs(value.translation.height) * 1.5 else { return }
                    if value.translation.width < -50 {
                        withAnimation(.easeOut(duration: 0.2)) { daysBack = min(29, daysBack + 1) }
                    } else if value.translation.width > 50 {
                        withAnimation(.easeOut(duration: 0.2)) { daysBack = max(0, daysBack - 1) }
                    }
                }
        )
        .sheet(item: $editingActivity) { activity in
            EditActivitySheet(activity: activity) { updated in
                onEditActivity?(updated)
            } onDelete: {
                onDeleteActivity?(activity.activityId)
            }
        }
        .sheet(item: $editingGymSession) { session in
            EditGymSessionSheet(session: session, previousGymSessions: gymSessions) { updated in
                onEditGymSession?(updated)
            } onDelete: {
                // Also delete the matching ZwiftActivity
                if let matching = manualExerciseLogs.first(where: {
                    cal.isDate($0.activityTs, inSameDayAs: session.date) &&
                    ($0.workoutName?.hasPrefix("Gym") == true)
                }) {
                    onDeleteActivity?(matching.activityId)
                }
                onDeleteGymSession?(session.id)
            }
        }
    }
}

// MARK: - Edit Activity Sheet

struct EditActivitySheet: View {
    let activity: ZwiftActivity
    let onSave: (ZwiftActivity) -> Void
    let onDelete: () -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var date: Date
    @State private var hours: Int
    @State private var minutes: Int
    @State private var distanceText: String
    @State private var note: String
    @State private var showDeleteConfirm = false

    init(activity: ZwiftActivity, onSave: @escaping (ZwiftActivity) -> Void, onDelete: @escaping () -> Void) {
        self.activity = activity
        self.onSave = onSave
        self.onDelete = onDelete
        _date = State(initialValue: activity.activityTs)
        _hours = State(initialValue: Int(activity.durationMin) / 60)
        _minutes = State(initialValue: Int(activity.durationMin) % 60)
        _distanceText = State(initialValue: activity.distanceKm > 0 ? String(format: "%.1f", activity.distanceKm) : "")
        // Extract note from workoutName (after " — ")
        let parts = (activity.workoutName ?? "").components(separatedBy: " — ")
        _note = State(initialValue: parts.count > 1 ? parts.dropFirst().joined(separator: " — ") : "")
    }

    private var isValid: Bool { hours > 0 || minutes > 0 }

    var body: some View {
        NavigationStack {
            Form {
                Section("Date") {
                    DatePicker("Date", selection: $date, in: ...Date(), displayedComponents: .date)
                }
                Section("Duration") {
                    Stepper("\(hours) hr\(hours == 1 ? "" : "s")", value: $hours, in: 0...12)
                    Stepper("\(minutes) min", value: $minutes, in: 0...55, step: 5)
                }
                if activity.distanceKm > 0 || activity.activityType == .running || activity.activityType == .cycling {
                    Section("Distance (km)") {
                        TextField("e.g. 5.0", text: $distanceText)
                            .keyboardType(.decimalPad)
                    }
                }
                Section("Note") {
                    TextField("Note", text: $note)
                }
                Section {
                    Button(role: .destructive) {
                        showDeleteConfirm = true
                    } label: {
                        Label("Delete Activity", systemImage: "trash")
                    }
                }
            }
            .navigationTitle("Edit Activity")
            .navigationBarTitleDisplayMode(.inline)
            .confirmationDialog("Delete this activity?", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    onDelete()
                    dismiss()
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save") {
                        let baseName = (activity.workoutName ?? "").components(separatedBy: " — ").first ?? "Workout"
                        let trimmedNote = note.trimmingCharacters(in: .whitespaces)
                        let name = trimmedNote.isEmpty ? baseName : "\(baseName) — \(trimmedNote)"
                        let updated = ZwiftActivity(
                            activityId: activity.activityId,
                            activityTs: date,
                            distanceKm: Double(distanceText) ?? 0,
                            durationMin: Double(hours * 60 + minutes),
                            avgWatts: activity.avgWatts,
                            activityType: activity.activityType,
                            workoutName: name,
                            source: .manual
                        )
                        onSave(updated)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(!isValid)
                }
            }
        }
    }
}

// MARK: - Edit Gym Session Sheet

struct EditGymSessionSheet: View {
    let session: GymSession
    var previousGymSessions: [GymSession] = []
    let onSave: (GymSession) -> Void
    let onDelete: () -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var date: Date
    @State private var hours: Int
    @State private var minutes: Int
    @State private var exercises: [GymExercise]
    @State private var name: String
    @State private var showDeleteConfirm = false

    private static let commonExercises = [
        "Bench Press", "Squat", "Deadlift", "Overhead Press",
        "Barbell Row", "Pull-up", "Lat Pulldown", "Leg Press",
        "Leg Curl", "Leg Extension", "Bicep Curl", "Tricep Extension",
        "Lateral Raise", "Face Pull", "Cable Fly", "Dumbbell Row",
        "Romanian Deadlift", "Hip Thrust", "Calf Raise", "Plank"
    ]

    private static let commonSessionNames = [
        "Legs (Light)", "Legs (Heavy)",
        "Arms (Light)", "Arms (Heavy)",
        "Full Body (Light)", "Full Body (Heavy)",
        "Torso",
    ]

    init(session: GymSession, previousGymSessions: [GymSession] = [], onSave: @escaping (GymSession) -> Void, onDelete: @escaping () -> Void) {
        self.session = session
        self.previousGymSessions = previousGymSessions
        self.onSave = onSave
        self.onDelete = onDelete
        _date = State(initialValue: session.date)
        _hours = State(initialValue: Int(session.durationMin) / 60)
        _minutes = State(initialValue: Int(session.durationMin) % 60)
        _exercises = State(initialValue: session.exercises)
        _name = State(initialValue: session.name)
    }

    private var isValid: Bool {
        !exercises.isEmpty && exercises.allSatisfy { !$0.name.isEmpty }
    }

    private func lastUsedSets(forExerciseNamed exerciseName: String) -> [GymSet]? {
        for session in previousGymSessions.sorted(by: { $0.date > $1.date }) {
            if let match = session.exercises.first(where: { $0.name == exerciseName }) {
                return match.sets.map { GymSet(reps: $0.reps, weightKg: $0.weightKg) }
            }
        }
        return nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Date") {
                    DatePicker("Date", selection: $date, in: ...Date(), displayedComponents: .date)
                }
                Section("Duration") {
                    Stepper("\(hours) hr\(hours == 1 ? "" : "s")", value: $hours, in: 0...12)
                    Stepper("\(minutes) min", value: $minutes, in: 0...55, step: 5)
                }

                ForEach($exercises) { $exercise in
                    Section {
                        HStack {
                            TextField("Exercise name", text: $exercise.name)
                            Menu {
                                ForEach(Self.commonExercises, id: \.self) { name in
                                    Button(name) {
                                        exercise.name = name
                                        if let sets = lastUsedSets(forExerciseNamed: name) {
                                            exercise.sets = sets
                                        }
                                    }
                                }
                            } label: {
                                Image(systemName: "list.bullet")
                                    .foregroundStyle(.secondary)
                            }
                        }

                        ForEach($exercise.sets) { $set in
                            let setIndex = exercise.sets.firstIndex(where: { $0.id == set.id }) ?? 0
                            VStack(spacing: 4) {
                                HStack {
                                    Text("Set \(setIndex + 1)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .frame(width: 40, alignment: .leading)
                                    Text("\(set.reps) reps")
                                    Spacer()
                                    RepeatButton(systemName: "minus.circle.fill") {
                                        $set.wrappedValue.reps = max(0, set.reps - 1)
                                    }
                                    RepeatButton(systemName: "plus.circle.fill") {
                                        $set.wrappedValue.reps = min(100, set.reps + 1)
                                    }
                                }
                                if set.weightKg > 0 {
                                    HStack {
                                        Spacer().frame(width: 40)
                                        Text(String(format: "%.1f kg", set.weightKg))
                                        Spacer()
                                        RepeatButton(systemName: "minus.circle.fill") {
                                            $set.wrappedValue.weightKg = max(0, set.weightKg - 0.5)
                                        }
                                        RepeatButton(systemName: "plus.circle.fill") {
                                            $set.wrappedValue.weightKg = min(500, set.weightKg + 0.5)
                                        }
                                    }
                                } else {
                                    HStack {
                                        Spacer().frame(width: 40)
                                        Button("Add weight") {
                                            $set.wrappedValue.weightKg = 5.0
                                        }
                                        .font(.caption)
                                        .foregroundStyle(.orange)
                                        .buttonStyle(.plain)
                                        Spacer()
                                    }
                                }
                            }
                        }

                        HStack {
                            Button {
                                let lastSet = exercise.sets.last
                                exercise.sets.append(GymSet(
                                    reps: lastSet?.reps ?? 10,
                                    weightKg: lastSet?.weightKg ?? 0
                                ))
                            } label: {
                                Label("Add Set", systemImage: "plus.circle.fill")
                                    .font(.subheadline)
                            }
                            .buttonStyle(.borderless)
                            Spacer()
                            if exercise.sets.count > 1 {
                                Button {
                                    exercise.sets.removeLast()
                                } label: {
                                    Label("Remove", systemImage: "minus.circle")
                                        .font(.subheadline)
                                        .foregroundStyle(.red)
                                }
                                .buttonStyle(.borderless)
                            }
                        }
                    } header: {
                        HStack {
                            Button {
                                exercise.done.toggle()
                            } label: {
                                Image(systemName: exercise.done ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(exercise.done ? .green : .secondary)
                            }
                            .buttonStyle(.plain)
                            Text(exercise.name.isEmpty ? "Exercise" : exercise.name)
                                .strikethrough(exercise.done)
                                .foregroundStyle(exercise.done ? .secondary : .primary)
                            Spacer()
                            if !exercise.sets.isEmpty {
                                Text(exercise.summary)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .onDelete { indices in
                    exercises.remove(atOffsets: indices)
                }

                Section {
                    Button {
                        exercises.append(GymExercise())
                    } label: {
                        Label("Add Exercise", systemImage: "plus.circle.fill")
                            .foregroundStyle(.orange)
                    }
                }

                Section("Name") {
                    HStack {
                        TextField("e.g. Light, Heavy, Push Day", text: $name)
                        Menu {
                            Button {
                                name = ""
                            } label: {
                                Label("Add New", systemImage: "plus")
                            }
                            Divider()
                            ForEach(Self.commonSessionNames, id: \.self) { suggestion in
                                Button(suggestion) { name = suggestion }
                            }
                        } label: {
                            Image(systemName: "list.bullet")
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Section {
                    Button(role: .destructive) {
                        showDeleteConfirm = true
                    } label: {
                        Label("Delete Session", systemImage: "trash")
                    }
                }
            }
            .navigationTitle("Edit Gym Session")
            .navigationBarTitleDisplayMode(.inline)
            .confirmationDialog("Delete this gym session?", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    onDelete()
                    dismiss()
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save") {
                        var updated = session
                        updated.date = date
                        updated.durationMin = Double(hours * 60 + minutes)
                        updated.exercises = exercises
                        updated.name = name.trimmingCharacters(in: .whitespaces)
                        onSave(updated)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(!isValid)
                }
            }
        }
    }
}

// MARK: - Weekly Exercise Hours Chart

struct WeeklyExerciseHoursChart: View {
    let cyclingActivities: [ZwiftActivity]
    let runningActivities: [ZwiftActivity]
    let manualExerciseLogs: [ZwiftActivity]
    let exerciseMinutes: [DailyMetric]
    let visibleRange: ClosedRange<Date>
    @Binding var selectedDate: Date?
    var target: Double? = nil
    var targetKey: String? = nil
    var dailyTarget: Double? = nil
    var dailyTargetKey: String? = nil
    var notifyEnabled: Bool = false
    var notifyKey: String? = nil
    var benchmarks: (excellent: Double, good: Double, average: Double)? = nil
    var benchmarkAgeLabel: String = ""

    @State private var showTargetSheet = false
    @State private var showDailyTargetSheet = false
    @State private var toastMessage: String? = nil

    private struct DayTotal: Identifiable {
        let id: Date  // start of day
        let hours: Double
    }

    private var allActivities: [ZwiftActivity] { cyclingActivities + runningActivities + manualExerciseLogs }

    private var dayTotals: [DayTotal] {
        let cal = Calendar.current
        var result: [DayTotal] = []
        var day = cal.startOfDay(for: visibleRange.lowerBound)
        let end = cal.startOfDay(for: visibleRange.upperBound)
        while day < end {
            let next = cal.date(byAdding: .day, value: 1, to: day)!
            let inDay: (ZwiftActivity) -> Bool = { $0.activityTs >= day && $0.activityTs < next }
            let cyclingHours = cyclingActivities.filter(inDay).map { $0.durationMin / 60.0 }.reduce(0, +)
            let runningHours = runningActivities.filter(inDay).map { $0.durationMin / 60.0 }.reduce(0, +)
            let manualHours  = manualExerciseLogs.filter(inDay).map { $0.durationMin / 60.0 }.reduce(0, +)
            let hkHours      = (exerciseMinutes.first { cal.isDate($0.date, inSameDayAs: day) }?.value ?? 0) / 60.0
            // Running and manual are already captured by the HK exercise ring, so take the max to avoid double-counting.
            let hours = cyclingHours + max(runningHours, hkHours) + manualHours
            result.append(DayTotal(id: day, hours: hours))
            day = next
        }
        return result
    }

    private var runningTotal: Double { dayTotals.map(\.hours).reduce(0, +) }

    private var todayHours: Double {
        dayTotals.first { Calendar.current.isDateInToday($0.id) }?.hours ?? 0
    }

    private var selectedDayHours: Double? {
        guard let sel = selectedDate else { return nil }
        let day = dayTotals.first { Calendar.current.isDate($0.id, inSameDayAs: sel) }
        return day.map(\.hours)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                if targetKey != nil {
                    Button { showTargetSheet = true } label: {
                        Label("Exercise Hours", systemImage: "clock.fill")
                            .font(.headline).foregroundStyle(.indigo)
                    }
                    .buttonStyle(.plain)
                } else {
                    Label("Exercise Hours", systemImage: "clock.fill")
                        .font(.headline).foregroundStyle(.indigo)
                }
                Spacer()
                HStack(spacing: 16) {
                    VStack(alignment: .trailing, spacing: 1) {
                        Text("Today").font(.caption).foregroundStyle(.secondary)
                        Text(String(format: "%.1f hrs", todayHours))
                            .font(.subheadline.weight(.semibold))
                    }
                    VStack(alignment: .trailing, spacing: 1) {
                        Text("Week").font(.caption).foregroundStyle(.secondary)
                        Text(String(format: "%.1f hrs", runningTotal))
                            .font(.subheadline.weight(.semibold))
                    }
                }
            }

            if runningTotal == 0 {
                Text("No exercise data available")
                    .font(.subheadline).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 150, alignment: .center)
            } else {
                Chart {
                    ForEach(dayTotals) { day in
                        BarMark(
                            x: .value("Date", day.id, unit: .day),
                            y: .value("Hours", day.hours),
                            width: .ratio(0.6)
                        )
                        .foregroundStyle(
                            selectedDate == nil || Calendar.current.isDate(day.id, inSameDayAs: selectedDate!)
                                ? Color.indigo.gradient
                                : Color.indigo.opacity(0.3).gradient
                        )
                        .cornerRadius(4)
                    }
                    if let dailyTarget {
                        RuleMark(y: .value("Daily Target", dailyTarget))
                            .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                            .foregroundStyle(.teal.opacity(0.8))
                            .annotation(position: .trailing, alignment: .leading) {
                                Text(String(format: "%.1f d", dailyTarget))
                                    .font(.caption2)
                                    .foregroundStyle(.teal)
                            }
                    }
                    if let target {
                        RuleMark(y: .value("Weekly Target", target))
                            .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 3]))
                            .foregroundStyle(.orange.opacity(0.8))
                            .annotation(position: .trailing, alignment: .leading) {
                                Text(String(format: "%.1f wk", target))
                                    .font(.caption2)
                                    .foregroundStyle(.orange)
                            }
                    }
                }
                .frame(height: 180)
                .chartYScale(domain: 0...7)
                .chartXScale(domain: visibleRange)
                .chartXAxis {
                    AxisMarks(values: .stride(by: .day, count: 1)) { value in
                        if let date = value.as(Date.self) {
                            AxisValueLabel {
                                VStack(spacing: 2) {
                                    if Calendar.current.isDateInToday(date) {
                                        Text("Today")
                                            .font(.system(size: 9, weight: .bold))
                                            .foregroundStyle(.blue)
                                    } else {
                                        Text(date, format: .dateTime.weekday(.narrow))
                                            .font(.system(size: 10)).foregroundStyle(.secondary)
                                        Text(date, format: .dateTime.day())
                                            .font(.system(size: 10, weight: .medium))
                                    }
                                }
                            }
                        }
                        AxisGridLine()
                    }
                }
                .chartYAxis {
                    AxisMarks(values: [1.0, 2.0, 3.0, 4.0, 5.0, 6.0, 7.0]) { value in
                        if let v = value.as(Double.self) {
                            AxisValueLabel { Text("\(Int(v))").font(.caption) }
                        }
                        AxisGridLine()
                    }
                }
                .chartOverlay { proxy in
                    GeometryReader { _ in
                        Rectangle().fill(.clear).contentShape(Rectangle())
                            .onTapGesture { location in
                                guard let date = proxy.value(atX: location.x, as: Date.self) else { return }
                                let nearest = allActivities.min(by: {
                                    abs($0.activityTs.timeIntervalSince(date)) < abs($1.activityTs.timeIntervalSince(date))
                                })
                                if let nearest, abs(nearest.activityTs.timeIntervalSince(date)) < 43200 {
                                    if let sel = selectedDate, Calendar.current.isDate(sel, inSameDayAs: nearest.activityTs) {
                                        selectedDate = nil
                                    } else {
                                        selectedDate = nearest.activityTs
                                    }
                                }
                            }
                    }
                }
                .overlay {
                    if target != nil {
                        HStack(spacing: 4) {
                            Image(systemName: "target")
                                .font(.system(size: 30, weight: .ultraLight))
                                .foregroundStyle(Color.orange.opacity(0.15))
                            if notifyEnabled {
                                Image(systemName: "bell.fill")
                                    .font(.system(size: 22, weight: .ultraLight))
                                    .foregroundStyle(Color.blue.opacity(0.15))
                            }
                        }
                        .allowsHitTesting(false)
                    }
                }
            }
        }
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .overlay(alignment: .bottom) {
            if let msg = toastMessage {
                Text(msg)
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(.ultraThinMaterial, in: Capsule())
                    .padding(.bottom, 8)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: toastMessage)
        .sheet(isPresented: $showTargetSheet) {
            if let key = targetKey {
                SetTargetSheet(title: "Weekly Exercise Hours", currentTarget: target, targetKey: key,
                               notifyKey: notifyKey,
                               formatValue: { String(format: "%.1f hrs", $0) },
                               benchmarks: benchmarks,
                               benchmarkHigherIsBetter: true,
                               benchmarkAgeLabel: benchmarkAgeLabel,
                               benchmarkUnit: " hrs") { result in
                    if let v = result {
                        toastMessage = "Weekly target: \(String(format: "%.1f hrs", v))"
                    } else {
                        toastMessage = "Weekly target removed"
                    }
                    Task { @MainActor in
                        try? await Task.sleep(for: .seconds(2))
                        toastMessage = nil
                    }
                }
            }
        }
        .sheet(isPresented: $showDailyTargetSheet) {
            if let key = dailyTargetKey {
                SetTargetSheet(title: "Daily Exercise Hours", currentTarget: dailyTarget, targetKey: key,
                               notifyKey: nil,
                               formatValue: { String(format: "%.1f hrs", $0) }) { result in
                    if let v = result {
                        toastMessage = "Daily target: \(String(format: "%.1f hrs", v))"
                    } else {
                        toastMessage = "Daily target removed"
                    }
                    Task { @MainActor in
                        try? await Task.sleep(for: .seconds(2))
                        toastMessage = nil
                    }
                }
            }
        }
    }
}

// MARK: - Health Manual Entry Sheet

struct HealthManualEntrySheet: View {
    let entry: HealthManualEntry
    let onSave: (Double) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var valueText: String = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(entry.date.dashboardLabel).font(.headline)
                    Text(entry.title).foregroundStyle(.secondary)
                }
                Section("Enter value (\(entry.unit))") {
                    TextField("e.g. \(entry.sampleTypeClean == "StepCount" ? "8500" : "60")",
                              text: $valueText).keyboardType(.decimalPad)
                }
                Section {
                    Text("Saves directly to Postgres and refreshes the chart.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Manual Entry").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save") {
                        if let v = Double(valueText) { onSave(v); dismiss() }
                    }.disabled(Double(valueText) == nil)
                }
            }
        }
    }
}

// MARK: - Zwift Manual Entry Sheet

struct ZwiftManualEntrySheet: View {
    let entry: ZwiftManualEntry
    let onSave: (Double, Double, Int) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var distanceText = ""
    @State private var durationText = ""
    @State private var wattsText = ""
    var canSave: Bool { Double(distanceText) != nil && Double(durationText) != nil && Int(wattsText) != nil }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(entry.date.dashboardLabel).font(.headline)
                    Text("Zwift Ride").foregroundStyle(.secondary)
                }
                Section("Ride details") {
                    HStack {
                        Text("Distance (km)"); Spacer()
                        TextField("e.g. 30.5", text: $distanceText)
                            .keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 100)
                    }
                    HStack {
                        Text("Duration (min)"); Spacer()
                        TextField("e.g. 60", text: $durationText)
                            .keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 100)
                    }
                    HStack {
                        Text("Avg Power (W)"); Spacer()
                        TextField("e.g. 200", text: $wattsText)
                            .keyboardType(.numberPad).multilineTextAlignment(.trailing).frame(width: 100)
                    }
                }
                Section {
                    Text("Saves directly to Postgres and refreshes the chart.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Manual Zwift Entry").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save") {
                        if let d = Double(distanceText), let dur = Double(durationText), let w = Int(wattsText) {
                            onSave(d, dur, w); dismiss()
                        }
                    }.disabled(!canSave)
                }
            }
        }
    }
}

// MARK: - Recent Ride Row

struct RecentRideRow: View {
    let activity: ZwiftActivity
    @EnvironmentObject private var social: SocialManager
    @State private var showShare = false
    @State private var shareConfirmed = false

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(activity.activityTs, style: .date)
                    Text(activity.activityTs, style: .time)
                        .foregroundStyle(.secondary)
                }
                .font(.subheadline.weight(.medium))
                HStack(spacing: 8) {
                    let hours = Int(activity.durationMin) / 60
                    let mins  = Int(activity.durationMin) % 60
                    let dur   = hours > 0 ? "\(hours)h \(mins)min" : "\(mins)min"
                    Label(String(format: "%.1f km", activity.distanceKm), systemImage: "bicycle")
                    Label(dur, systemImage: "clock")
                    Label("\(activity.avgWatts)W", systemImage: "bolt.fill")
                }
                .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if shareConfirmed {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            } else if !social.friends.isEmpty || social.sessionToken != nil {
                Button {
                    showShare = true
                } label: {
                    Image(systemName: "square.and.arrow.up")
                        .foregroundStyle(.orange)
                }
                .buttonStyle(.plain)
            }
        }
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        .sheet(isPresented: $showShare) {
            ShareRideSheet(activity: activity) { _ in
                shareConfirmed = true
            }
            .environmentObject(social)
        }
    }
}

// MARK: - Recent Run Row

struct RecentRunRow: View {
    let activity: ZwiftActivity

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(activity.activityTs, style: .date)
                    Text(activity.activityTs, style: .time)
                        .foregroundStyle(.secondary)
                }
                .font(.subheadline.weight(.medium))
                HStack(spacing: 8) {
                    let hours = Int(activity.durationMin) / 60
                    let mins  = Int(activity.durationMin) % 60
                    let dur   = hours > 0 ? "\(hours)h \(mins)min" : "\(mins)min"
                    let paceRaw = activity.distanceKm > 0 ? activity.durationMin / activity.distanceKm : 0
                    let paceMin = Int(paceRaw)
                    let paceSec = Int((paceRaw - Double(paceMin)) * 60)
                    Label(String(format: "%.1f km", activity.distanceKm), systemImage: "figure.run")
                    Label(dur, systemImage: "clock")
                    Label(String(format: "%d:%02d /km", paceMin, paceSec), systemImage: "speedometer")
                    if let hr = activity.averageHeartRate {
                        Label("\(hr) bpm", systemImage: "heart.fill").foregroundStyle(.red)
                    }
                }
                .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
    }
}

// MARK: - Account Sheet

struct AccountSheet: View {
    @EnvironmentObject private var authManager: AuthManager
    @EnvironmentObject private var social: SocialManager
    @EnvironmentObject private var supabaseAuth: SupabaseAuthManager
    @Environment(\.dismiss) private var dismiss
    @AppStorage("weightUnit") private var weightUnitRaw: String = WeightUnit.kg.rawValue
    @AppStorage("userDOB")    private var userDOBInterval: Double = Date(timeIntervalSince1970: 0).timeIntervalSince1970
    @AppStorage("userSex")    private var userSexRaw: String = BiologicalSex.male.rawValue

    var body: some View {
        NavigationStack {
            Form {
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
                        dismiss()
                    } label: {
                        Label("Sign Out", systemImage: "rectangle.portrait.and.arrow.right")
                    }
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

                Section("Display") {
                    Picker("Weight unit", selection: $weightUnitRaw) {
                        ForEach(WeightUnit.allCases, id: \.rawValue) { unit in
                            Text(unit.displayName).tag(unit.rawValue)
                        }
                    }
                }

            }
            .navigationTitle("Account")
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

// MARK: - Zwift Log Sheet (saves to Postgres)

struct ZwiftLogSheet: View {
    let date: Date
    let defaultActivityType: ActivityType
    let supabaseAuth: SupabaseAuthManager
    @Environment(\.dismiss) private var dismiss

    enum LogType: String, CaseIterable {
        case cycling = "Cycling"
        case running = "Running"
        case walking = "Walking"
    }

    @State private var logType: LogType = .cycling
    @State private var durationText = ""
    @State private var distanceText = ""
    @State private var wattsText = ""
    @State private var isSaving = false
    @State private var errorMessage: String?

    private var durationMin: Double? {
        guard let v = Double(durationText), v > 0 else { return nil }
        return v
    }

    init(date: Date, defaultActivityType: ActivityType, supabaseAuth: SupabaseAuthManager) {
        self.date = date
        self.defaultActivityType = defaultActivityType
        self.supabaseAuth = supabaseAuth
        _logType = State(initialValue: defaultActivityType == .running ? .running : .cycling)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Activity") {
                    Picker("Type", selection: $logType) {
                        ForEach(LogType.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    LabeledContent("Date") {
                        Text(date, style: .date).foregroundStyle(.secondary)
                    }
                }
                Section("Details") {
                    HStack {
                        TextField("0", text: $durationText).keyboardType(.decimalPad)
                        Text("minutes").foregroundStyle(.secondary)
                    }
                    HStack {
                        TextField("0.0", text: $distanceText).keyboardType(.decimalPad)
                        Text("km").foregroundStyle(.secondary)
                    }
                    if logType == .cycling {
                        HStack {
                            TextField("optional", text: $wattsText).keyboardType(.numberPad)
                            Text("avg watts").foregroundStyle(.secondary)
                        }
                    }
                }
                if let error = errorMessage {
                    Section {
                        Text(error).foregroundStyle(.red).font(.caption)
                    }
                }
            }
            .navigationTitle("Log \(logType.rawValue)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    if isSaving {
                        ProgressView().scaleEffect(0.8)
                    } else {
                        Button("Save") { Task { await save() } }
                            .fontWeight(.semibold)
                            .disabled(durationMin == nil)
                    }
                }
            }
        }
    }

    private func save() async {
        guard let durationMin else { return }
        isSaving = true
        errorMessage = nil
        let activityId = "manual_\(Int(date.timeIntervalSince1970))_\(UUID().uuidString.prefix(8))"
        let fmt = DateFormatter()
        fmt.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        fmt.locale = Locale(identifier: "en_US_POSIX")
        let distM = (Double(distanceText) ?? 0) * 1000
        let watts = Int(wattsText) ?? 0
        let values: [String: Any] = [
            "activity_id": activityId,
            "user_id": supabaseAuth.userId,
            "activity_ts": fmt.string(from: date),
            "duration_s": Int(durationMin * 60),
            "distance_m": distM,
            "avg_watts": Double(watts),
            "p95_watts": Double(watts) * 1.15,
            "max_watts": Double(watts) * 1.3,
            "activity_type": logType.rawValue.lowercased(),
        ]
        do {
            try await PostgresClient(accessToken: supabaseAuth.accessToken).upsert(
                table: "zwift_activity_summary",
                onConflict: "activity_id",
                values: values
            )
            dismiss()
        } catch {
            errorMessage = "Save failed: \(error.localizedDescription)"
            isSaving = false
        }
    }
}

// MARK: - Exercise Log Sheet

enum ManualExerciseType: String, CaseIterable {
    case running  = "Running"
    case cycling  = "Cycling"
    case swimming = "Swimming"
    case walking  = "Walking"
    case hiking   = "Hiking"
    case gym      = "Gym"
    case yoga     = "Yoga"
    case other    = "Other"

    var icon: String {
        switch self {
        case .running:  return "figure.run"
        case .cycling:  return "bicycle"
        case .swimming: return "figure.pool.swim"
        case .walking:  return "figure.walk"
        case .hiking:   return "figure.hiking"
        case .gym:      return "dumbbell.fill"
        case .yoga:     return "figure.yoga"
        case .other:    return "figure.mixed.cardio"
        }
    }

    var activityType: ActivityType {
        switch self {
        case .running:  return .running
        case .cycling:  return .cycling
        default:        return .other
        }
    }

    var showsDistance: Bool {
        switch self {
        case .running, .cycling, .swimming, .walking, .hiking: return true
        case .gym, .yoga, .other: return false
        }
    }
}

struct ExerciseLogSheet: View {
    let onSave: (ZwiftActivity, Bool) -> Void
    var onSaveGym: ((GymSession) -> Void)? = nil
    var previousGymSessions: [GymSession] = []
    var onLogKeto: ((Double) -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @AppStorage("shareActivities") private var shareActivities = true

    @State private var date = Date()
    @State private var hours = 0
    @State private var minutes = 30
    @State private var exerciseType: ManualExerciseType = .running
    @State private var distanceText = ""
    @State private var name = ""
    @State private var isPublic = true

    // Gym-specific state
    @State private var gymExercises: [GymExercise] = []
    @State private var showAddExercise = false
    @State private var showCustomNameAlert = false
    @State private var customNameInput = ""

    private var isGym: Bool { exerciseType == .gym }

    private var isValid: Bool {
        if isGym {
            return !gymExercises.isEmpty && gymExercises.allSatisfy { !$0.name.isEmpty }
        }
        return hours > 0 || minutes > 0
    }

    private static let commonExercises = [
        "Bench Press", "Squat", "Deadlift", "Overhead Press",
        "Barbell Row", "Pull-up", "Lat Pulldown", "Leg Press",
        "Leg Curl", "Leg Extension", "Bicep Curl", "Tricep Extension",
        "Lateral Raise", "Face Pull", "Cable Fly", "Dumbbell Row",
        "Romanian Deadlift", "Hip Thrust", "Calf Raise", "Plank"
    ]

    static let commonSessionNames = [
        "Legs (Light)", "Legs (Heavy)",
        "Arms (Light)", "Arms (Heavy)",
        "Full Body (Light)", "Full Body (Heavy)",
        "Torso",
    ]

    var body: some View {
        NavigationStack {
            Form {
                Section("Time") {
                    DatePicker("Time", selection: $date, in: ...Date(), displayedComponents: [.hourAndMinute])
                }
                Section("Activity") {
                    Picker("Type", selection: $exerciseType) {
                        ForEach(ManualExerciseType.allCases, id: \.self) { type in
                            Label(type.rawValue, systemImage: type.icon).tag(type)
                        }
                    }

                }

                if isGym {
                    gymExercisesSection
                } else {
                    Section("Duration") {
                        Stepper("\(hours) hr\(hours == 1 ? "" : "s")", value: $hours, in: 0...12)
                        Stepper("\(minutes) min", value: $minutes, in: 0...55, step: 5)
                    }
                    if exerciseType.showsDistance {
                        Section("Distance (km)") {
                            TextField("e.g. 5.0", text: $distanceText)
                                .keyboardType(.decimalPad)
                        }
                    }
                }

                nameSection
                Section {
                    Toggle(isOn: $isPublic) {
                        Label("Share to Feed", systemImage: isPublic ? "eye" : "eye.slash")
                    }
                } footer: {
                    Text(isPublic ? "Your friends will see this activity in their feed." : "Only you will see this activity.")
                }
            }
            .navigationTitle("Log Exercise")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { isPublic = shareActivities }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save") {
                        if isGym {
                            saveGymSession()
                        } else {
                            saveRegularExercise()
                        }
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(!isValid)
                }
            }
        }
    }

    // MARK: - Gym Exercises Section

    /// Selecting a name always sets it, and also copies exercises/sets/duration
    /// from the most recent previous session with that same name, if one exists
    /// (first time picking a given name, there's nothing to copy yet — that's fine,
    /// it just starts blank under that name).
    private func copySession(named label: String) {
        name = label
        guard let session = previousGymSessions
            .sorted(by: { $0.date > $1.date })
            .first(where: { ($0.name.isEmpty ? "Untitled" : $0.name) == label })
        else { return }
        // Deep copy exercises with fresh IDs
        gymExercises = session.exercises.map { ex in
            GymExercise(name: ex.name, sets: ex.sets.map { s in
                GymSet(reps: s.reps, weightKg: s.weightKg)
            })
        }
    }

    /// Finds the reps/weight from the most recent previous occurrence of an
    /// exercise with this exact name, regardless of which session it was logged
    /// under, so switching an exercise's name always recalls what was last lifted.
    private func lastUsedSets(forExerciseNamed exerciseName: String) -> [GymSet]? {
        for session in previousGymSessions.sorted(by: { $0.date > $1.date }) {
            if let match = session.exercises.first(where: { $0.name == exerciseName }) {
                return match.sets.map { GymSet(reps: $0.reps, weightKg: $0.weightKg) }
            }
        }
        return nil
    }

    @ViewBuilder
    private var nameSection: some View {
        Section(isGym ? "Name" : "Note") {
            if isGym {
                Menu {
                    Button {
                        customNameInput = ""
                        showCustomNameAlert = true
                    } label: {
                        Label("Add New", systemImage: "plus")
                    }
                    Divider()
                    ForEach(Self.commonSessionNames, id: \.self) { suggestion in
                        Button(suggestion) { copySession(named: suggestion) }
                    }
                } label: {
                    HStack {
                        Text(name.isEmpty ? "Choose a name" : name)
                            .foregroundStyle(name.isEmpty ? .secondary : .primary)
                        Spacer()
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Text("Picking a name copies exercises/sets from your most recent session with that name, if any.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                TextField("e.g. Legs day, easy recovery run", text: $name)
            }
        }
        .alert("New Session Name", isPresented: $showCustomNameAlert) {
            TextField("e.g. Push Day", text: $customNameInput)
            Button("Cancel", role: .cancel) {}
            Button("Save") {
                name = customNameInput.trimmingCharacters(in: .whitespaces)
                gymExercises = []
            }
        }
    }

    @ViewBuilder
    private var gymExercisesSection: some View {

        ForEach($gymExercises) { $exercise in
            Section {
                // Exercise name with suggestions
                HStack {
                    TextField("Exercise name", text: $exercise.name)
                    Menu {
                        ForEach(Self.commonExercises, id: \.self) { name in
                            Button(name) {
                                exercise.name = name
                                if let sets = lastUsedSets(forExerciseNamed: name) {
                                    exercise.sets = sets
                                }
                            }
                        }
                    } label: {
                        Image(systemName: "list.bullet")
                            .foregroundStyle(.secondary)
                    }
                }

                // Sets
                ForEach($exercise.sets) { $set in
                    let setIndex = exercise.sets.firstIndex(where: { $0.id == set.id }) ?? 0
                    VStack(spacing: 4) {
                        HStack {
                            Text("Set \(setIndex + 1)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .frame(width: 40, alignment: .leading)
                            Text("\(set.reps) reps")
                            Spacer()
                            RepeatButton(systemName: "minus.circle.fill") {
                                $set.wrappedValue.reps = max(0, set.reps - 1)
                            }
                            RepeatButton(systemName: "plus.circle.fill") {
                                $set.wrappedValue.reps = min(100, set.reps + 1)
                            }
                        }
                        if set.weightKg > 0 {
                            HStack {
                                Spacer().frame(width: 40)
                                Text(String(format: "%.1f kg", set.weightKg))
                                Spacer()
                                RepeatButton(systemName: "minus.circle.fill") {
                                    $set.wrappedValue.weightKg = max(0, set.weightKg - 0.5)
                                }
                                RepeatButton(systemName: "plus.circle.fill") {
                                    $set.wrappedValue.weightKg = min(500, set.weightKg + 0.5)
                                }
                            }
                        } else {
                            HStack {
                                Spacer().frame(width: 40)
                                Button("Add weight") {
                                    $set.wrappedValue.weightKg = 5.0
                                }
                                .font(.caption)
                                .foregroundStyle(.orange)
                                .buttonStyle(.plain)
                                Spacer()
                            }
                        }
                    }
                }

                HStack {
                    Button {
                        let lastSet = exercise.sets.last
                        exercise.sets.append(GymSet(
                            reps: lastSet?.reps ?? 10,
                            weightKg: lastSet?.weightKg ?? 0
                        ))
                    } label: {
                        Label("Add Set", systemImage: "plus.circle.fill")
                            .font(.subheadline)
                    }
                    .buttonStyle(.borderless)
                    Spacer()
                    if exercise.sets.count > 1 {
                        Button {
                            exercise.sets.removeLast()
                        } label: {
                            Label("Remove", systemImage: "minus.circle")
                                .font(.subheadline)
                                .foregroundStyle(.red)
                        }
                        .buttonStyle(.borderless)
                    }
                }
            } header: {
                HStack {
                    Button {
                        exercise.done.toggle()
                    } label: {
                        Image(systemName: exercise.done ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(exercise.done ? .green : .secondary)
                    }
                    .buttonStyle(.plain)
                    Text(exercise.name.isEmpty ? "Exercise" : exercise.name)
                        .strikethrough(exercise.done)
                        .foregroundStyle(exercise.done ? .secondary : .primary)
                    Spacer()
                    if !exercise.sets.isEmpty {
                        Text(exercise.summary)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Button {
                        if let idx = gymExercises.firstIndex(where: { $0.id == exercise.id }) {
                            gymExercises.remove(at: idx)
                        }
                    } label: {
                        Image(systemName: "trash")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
            }
        }
        .onDelete { indices in
            gymExercises.remove(atOffsets: indices)
        }

        if !name.trimmingCharacters(in: .whitespaces).isEmpty {
            Section {
                Button {
                    gymExercises.append(GymExercise())
                } label: {
                    Label("Add Exercise", systemImage: "plus.circle.fill")
                        .foregroundStyle(.orange)
                }
            }
        }
    }

    // MARK: - Save Helpers

    private func saveRegularExercise() {
        let trimmedNote = name.trimmingCharacters(in: .whitespaces)
        let workoutName = trimmedNote.isEmpty
            ? exerciseType.rawValue
            : "\(exerciseType.rawValue) — \(trimmedNote)"
        let entry = ZwiftActivity(
            activityId: "manual_\(UUID().uuidString)",
            activityTs: date,
            distanceKm: Double(distanceText) ?? 0,
            durationMin: Double(hours * 60 + minutes),
            avgWatts: 0,
            activityType: exerciseType.activityType,
            workoutName: workoutName,
            source: .manual
        )
        onSave(entry, isPublic)
    }

    private func saveGymSession() {
        let totalMin = 0.0
        let trimmedName = name.trimmingCharacters(in: .whitespaces)

        // Save the detailed gym session
        let session = GymSession(
            date: date,
            exercises: gymExercises,
            durationMin: totalMin,
            name: trimmedName
        )
        onSaveGym?(session)

        // Also save a ZwiftActivity so it shows in the existing activity tracking
        let exerciseCount = "\(gymExercises.count) exercise\(gymExercises.count == 1 ? "" : "s")"
        let workoutName = trimmedName.isEmpty
            ? "Gym — \(exerciseCount)"
            : "Gym — \(trimmedName)"
        let entry = ZwiftActivity(
            activityId: "manual_\(UUID().uuidString)",
            activityTs: date,
            distanceKm: 0,
            durationMin: totalMin,
            avgWatts: 0,
            activityType: .other,
            workoutName: workoutName,
            source: .manual
        )
        onSave(entry, isPublic)
    }
}

// MARK: - Source Badge

struct SourceBadge: View {
    let source: ActivitySource

    var body: some View {
        HStack(spacing: 2) {
            Image(systemName: source.icon)
            Text(source.label)
        }
        .font(.system(size: 9, weight: .medium))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 5)
        .padding(.vertical, 2)
        .background(Color.secondary.opacity(0.12), in: Capsule())
    }
}

// MARK: - Weight Log Sheet

struct WeightLogSheet: View {
    let weightUnit: WeightUnit
    let onSave: (Double) -> Void   // always receives kg
    @Environment(\.dismiss) private var dismiss

    @State private var valueText  = ""   // used for kg and lbs
    @State private var stonesText = ""   // stone component
    @State private var lbsText    = "0"  // pounds component (0–13)

    private var parsedKg: Double? {
        if weightUnit == .stone {
            guard let st = Double(stonesText), st >= 0 else { return nil }
            let lb = Double(lbsText) ?? 0
            guard lb >= 0, lb < 14 else { return nil }
            return weightUnit.toKg(st + lb / 14.0)
        } else {
            guard let v = Double(valueText), v > 0 else { return nil }
            return weightUnit.toKg(v)
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if weightUnit == .stone {
                        HStack(spacing: 20) {
                            VStack(spacing: 4) {
                                TextField("13", text: $stonesText)
                                    .keyboardType(.numberPad)
                                    .font(.system(size: 44, weight: .light, design: .rounded))
                                    .multilineTextAlignment(.center)
                                Text("st")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity)

                            Text("+")
                                .font(.title2)
                                .foregroundStyle(.secondary)

                            VStack(spacing: 4) {
                                TextField("4", text: $lbsText)
                                    .keyboardType(.numberPad)
                                    .font(.system(size: 44, weight: .light, design: .rounded))
                                    .multilineTextAlignment(.center)
                                Text("lb")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .padding(.vertical, 8)
                    } else {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            TextField("0.0", text: $valueText)
                                .keyboardType(.decimalPad)
                                .font(.system(size: 48, weight: .light, design: .rounded))
                                .multilineTextAlignment(.center)
                            Text(weightUnit.unitLabel)
                                .font(.title.weight(.medium))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 4)
                    }
                } footer: {
                    Text("Saves to Apple Health — appears in both HealthSync and the Health app.")
                }
            }
            .navigationTitle("Log Weight")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading)  { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save") {
                        if let kg = parsedKg { onSave(kg); dismiss() }
                    }
                    .fontWeight(.semibold)
                    .disabled(parsedKg == nil)
                }
            }
        }
        .presentationDetents([.medium])
    }
}

// MARK: - Blood Pressure Log Sheet

struct BloodPressureLogSheet: View {
    /// (systolic, diastolic, date) — date lets this log a past reading, not just now.
    let onSave: (Double, Double, Date) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var systolicText = ""
    @State private var diastolicText = ""
    @State private var date = Date()

    private var parsed: (systolic: Double, diastolic: Double)? {
        guard let systolic = Double(systolicText), systolic > 0,
              let diastolic = Double(diastolicText), diastolic > 0
        else { return nil }
        return (systolic, diastolic)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        VStack(spacing: 4) {
                            TextField("120", text: $systolicText)
                                .keyboardType(.numberPad)
                                .font(.system(size: 44, weight: .light, design: .rounded))
                                .multilineTextAlignment(.center)
                            Text("Systolic")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Text("/")
                            .font(.system(size: 36, weight: .light))
                            .foregroundStyle(.secondary)
                        VStack(spacing: 4) {
                            TextField("80", text: $diastolicText)
                                .keyboardType(.numberPad)
                                .font(.system(size: 44, weight: .light, design: .rounded))
                                .multilineTextAlignment(.center)
                            Text("Diastolic")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
                }

                Section("Date & Time") {
                    DatePicker("When", selection: $date, in: ...Date(), displayedComponents: [.date, .hourAndMinute])
                }
            }
            .navigationTitle("Log Blood Pressure")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading)  { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save") {
                        if let parsed { onSave(parsed.systolic, parsed.diastolic, date); dismiss() }
                    }
                    .fontWeight(.semibold)
                    .disabled(parsed == nil)
                }
            }
        }
        .presentationDetents([.medium])
    }
}

// MARK: - Blood Pressure Chart Sheet

/// Plots systolic + diastolic over time against shaded background bands for the
/// standard AHA ranges, so it's visually obvious how a reading sits relative to
/// "healthy" vs "unhealthy" — not just a bare line chart. Bands are drawn using
/// the systolic thresholds (both lines share one mmHg axis, so one consistent set
/// of reference bands reads more clearly than overlaying two different scales).
struct BloodPressureChartSheet: View {
    let readings: [BloodPressureReading]
    var onAddReading: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss

    private struct Zone {
        let low: Double
        let high: Double
        let color: Color
        let label: String
    }

    private static let zones: [Zone] = [
        Zone(low: 50,  high: 90,  color: .blue,   label: "Low"),
        Zone(low: 90,  high: 120, color: .green,  label: "Normal"),
        Zone(low: 120, high: 130, color: .yellow, label: "Elevated"),
        Zone(low: 130, high: 140, color: .orange, label: "Stage 1"),
        Zone(low: 140, high: 190, color: .red,    label: "Stage 2+"),
    ]

    private var sortedReadings: [BloodPressureReading] {
        readings.sorted { $0.date < $1.date }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if sortedReadings.isEmpty {
                        Text("No readings yet in the last 90 days.")
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 40)
                    } else {
                        Chart {
                            ForEach(Self.zones, id: \.label) { zone in
                                RectangleMark(
                                    xStart: .value("Start", sortedReadings.first!.date),
                                    xEnd: .value("End", sortedReadings.last!.date),
                                    yStart: .value("Low", zone.low),
                                    yEnd: .value("High", zone.high)
                                )
                                .foregroundStyle(zone.color.opacity(0.12))
                            }
                            ForEach(sortedReadings) { reading in
                                LineMark(
                                    x: .value("Date", reading.date),
                                    y: .value("Systolic", reading.systolic),
                                    series: .value("Series", "Systolic")
                                )
                                .foregroundStyle(.red)
                                PointMark(
                                    x: .value("Date", reading.date),
                                    y: .value("Systolic", reading.systolic)
                                )
                                .foregroundStyle(.red)
                            }
                            ForEach(sortedReadings) { reading in
                                LineMark(
                                    x: .value("Date", reading.date),
                                    y: .value("Diastolic", reading.diastolic),
                                    series: .value("Series", "Diastolic")
                                )
                                .foregroundStyle(.blue)
                                PointMark(
                                    x: .value("Date", reading.date),
                                    y: .value("Diastolic", reading.diastolic)
                                )
                                .foregroundStyle(.blue)
                            }
                        }
                        .chartYScale(domain: 50...190)
                        .frame(height: 260)
                        .padding()
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))

                        HStack(spacing: 16) {
                            Label("Systolic", systemImage: "circle.fill")
                                .foregroundStyle(.red)
                            Label("Diastolic", systemImage: "circle.fill")
                                .foregroundStyle(.blue)
                        }
                        .font(.caption)
                        .frame(maxWidth: .infinity)

                        VStack(alignment: .leading, spacing: 6) {
                            Text("Background bands (systolic reference)")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            ForEach(Self.zones, id: \.label) { zone in
                                HStack(spacing: 8) {
                                    Circle().fill(zone.color).frame(width: 8, height: 8)
                                    Text(zone.label)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .padding()
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                    }
                }
                .padding()
            }
            .navigationTitle("Blood Pressure History")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if let onAddReading {
                    ToolbarItem(placement: .topBarLeading) {
                        Button { onAddReading() } label: {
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

// MARK: - Set Target Sheet

/// Goal-setting sheet with age benchmarks, quick-set buttons, custom input,
/// and a chart line-mode picker. nil result from onComplete means "target removed".
struct SetTargetSheet: View {
    let title: String
    let currentTarget: Double?
    let targetKey: String
    var notifyKey: String? = nil
    let formatValue: (Double) -> String
    var transformBeforeSave: ((Double) -> Double)? = nil
    // Benchmark data (nil = no benchmarks for this metric, e.g. weight/alcohol custom)
    var benchmarks: (excellent: Double, good: Double, average: Double)? = nil
    var benchmarkHigherIsBetter: Bool = true
    var benchmarkAgeLabel: String = ""  // e.g. "40s male"
    var benchmarkUnit: String = ""      // e.g. " bpm", " ms", ""
    var benchmarkNote: String? = nil    // plain-text note, e.g. for alcohol guidelines
    var averageForAge: Double? = nil    // shows line-mode picker only when set
    let onComplete: (Double?) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var editedValue: Double
    @State private var notifyEnabled: Bool
    @State private var notificationsDenied = false
    @State private var lineModeRaw: String

    init(title: String,
         currentTarget: Double?,
         targetKey: String,
         notifyKey: String? = nil,
         formatValue: @escaping (Double) -> String,
         transformBeforeSave: ((Double) -> Double)? = nil,
         benchmarks: (excellent: Double, good: Double, average: Double)? = nil,
         benchmarkHigherIsBetter: Bool = true,
         benchmarkAgeLabel: String = "",
         benchmarkUnit: String = "",
         benchmarkNote: String? = nil,
         averageForAge: Double? = nil,
         onComplete: @escaping (Double?) -> Void) {
        self.title                    = title
        self.currentTarget            = currentTarget
        self.targetKey                = targetKey
        self.notifyKey                = notifyKey
        self.formatValue              = formatValue
        self.transformBeforeSave      = transformBeforeSave
        self.benchmarks               = benchmarks
        self.benchmarkHigherIsBetter  = benchmarkHigherIsBetter
        self.benchmarkAgeLabel        = benchmarkAgeLabel
        self.benchmarkUnit            = benchmarkUnit
        self.benchmarkNote            = benchmarkNote
        self.averageForAge            = averageForAge
        self.onComplete               = onComplete
        _editedValue   = State(initialValue: currentTarget ?? 0)
        let stored = notifyKey.map { UserDefaults.standard.bool(forKey: $0) } ?? false
        _notifyEnabled = State(initialValue: stored)
        let mode = UserDefaults.standard.string(forKey: "chart_line_mode_\(targetKey)") ?? "target"
        _lineModeRaw   = State(initialValue: mode)
    }

    // MARK: - Benchmark range strings

    private func fmtBand(_ v: Double) -> String { "\(Int(v))\(benchmarkUnit)" }

    private var excellentRange: String {
        guard let bm = benchmarks else { return "" }
        return benchmarkHigherIsBetter ? "> \(fmtBand(bm.excellent))" : "< \(fmtBand(bm.excellent))"
    }
    private var goodRange: String {
        guard let bm = benchmarks else { return "" }
        return benchmarkHigherIsBetter
            ? "\(fmtBand(bm.good))–\(fmtBand(bm.excellent))"
            : "\(fmtBand(bm.excellent))–\(fmtBand(bm.good))"
    }
    private var averageRange: String {
        guard let bm = benchmarks else { return "" }
        return benchmarkHigherIsBetter
            ? "\(fmtBand(bm.average))–\(fmtBand(bm.good))"
            : "\(fmtBand(bm.good))–\(fmtBand(bm.average))"
    }

    var body: some View {
        NavigationStack {
            Form {

                // MARK: Section 1 — Age benchmarks
                if let bm = benchmarks {
                    Section {
                        benchmarkRow(label: "Excellent", range: excellentRange, color: .green)
                        benchmarkRow(label: "Good",      range: goodRange,      color: .blue)
                        benchmarkRow(label: "Average",   range: averageRange,   color: .orange)
                    } header: {
                        Text("Age benchmarks · \(benchmarkAgeLabel)")
                    }

                    // MARK: Section 2 — Quick set
                    Section("Quick set") {
                        HStack(spacing: 8) {
                            quickSetButton(label: "Average",   value: bm.average,   color: .orange)
                            quickSetButton(label: "Good",      value: bm.good,      color: .blue)
                            quickSetButton(label: "Excellent", value: bm.excellent, color: .green)
                        }
                        .padding(.vertical, 4)
                    }
                } else if let note = benchmarkNote {
                    Section("Reference") {
                        Text(note).font(.subheadline).foregroundStyle(.secondary)
                    }
                }

                // MARK: Section 3 — Custom target
                Section {
                    TextField("0", value: $editedValue, format: .number)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.center)
                        .font(.system(size: 48, weight: .light, design: .rounded))
                        .padding(.vertical, 8)
                } header: {
                    Text("Custom target")
                } footer: {
                    Text("Sets the dashed goal line on the \(title) chart.")
                }

                if editedValue > 0, notifyKey != nil {
                    Section {
                        Toggle(isOn: $notifyEnabled) {
                            Label("Notify me when I hit this",
                                  systemImage: notifyEnabled ? "bell.fill" : "bell")
                        }
                        .onChange(of: notifyEnabled) { _, on in
                            if on {
                                Task {
                                    let denied = await NotificationManager.shared.openSettingsIfDenied()
                                    if denied { notificationsDenied = true }
                                    else { notificationsDenied = false; NotificationManager.shared.requestPermission() }
                                }
                            } else {
                                notificationsDenied = false
                            }
                        }
                    } footer: {
                        if notificationsDenied {
                            Label("Enable notifications in Settings to use this feature.",
                                  systemImage: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange).font(.caption)
                        }
                    }
                }

                // MARK: Section 4 — Chart line mode (only when an age average exists)
                if averageForAge != nil {
                    Section {
                        Picker("Show on chart", selection: $lineModeRaw) {
                            Text("My target").tag("target")
                            Text("Age avg").tag("average")
                            Text("Both").tag("both")
                        }
                        .pickerStyle(.segmented)
                    } header: {
                        Text("Show on chart")
                    } footer: {
                        Text("Controls which reference line appears on the \(title) chart.")
                    }
                }

                if currentTarget != nil {
                    Section {
                        Button("Remove target", role: .destructive) {
                            UserDefaults.standard.set(0.0, forKey: targetKey)
                            if let key = notifyKey { UserDefaults.standard.set(false, forKey: key) }
                            UserDefaults.standard.set("average", forKey: "chart_line_mode_\(targetKey)")
                            onComplete(nil)
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle("\(title) goal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save") {
                        let v = max(0, editedValue)
                        let stored = transformBeforeSave?(v) ?? v
                        UserDefaults.standard.set(stored, forKey: targetKey)
                        if let key = notifyKey {
                            UserDefaults.standard.set(notifyEnabled && !notificationsDenied, forKey: key)
                        }
                        UserDefaults.standard.set(lineModeRaw, forKey: "chart_line_mode_\(targetKey)")
                        onComplete(v > 0 ? v : nil)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(editedValue <= 0)
                }
            }
        }
        .presentationDetents([.large])
    }

    // MARK: - Sub-views

    @ViewBuilder
    private func benchmarkRow(label: String, range: String, color: Color) -> some View {
        HStack(spacing: 10) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(label).font(.subheadline)
            Spacer()
            Text(range).font(.subheadline).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func quickSetButton(label: String, value: Double, color: Color) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.15)) { editedValue = value }
        } label: {
            VStack(spacing: 3) {
                Text(label).font(.caption2.weight(.semibold))
                Text(fmtBand(value)).font(.caption2).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(color.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
            .foregroundStyle(color)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Weight TextField (clears on focus)

private struct WeightTextField: View {
    @Binding var weightKg: Double
    @State private var text: String = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField("0", text: $text)
            .keyboardType(.decimalPad)
            .multilineTextAlignment(.trailing)
            .focused($isFocused)
            .onAppear {
                text = weightKg > 0 ? formatWeight(weightKg) : ""
            }
            .onChange(of: isFocused) { _, focused in
                if focused {
                    text = ""
                } else if let val = Double(text), val > 0 {
                    weightKg = val
                } else {
                    text = weightKg > 0 ? formatWeight(weightKg) : ""
                }
            }
            .onChange(of: text) { _, newValue in
                if let val = Double(newValue) {
                    weightKg = val
                }
            }
    }

    private func formatWeight(_ v: Double) -> String {
        v.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(v))" : String(format: "%.1f", v)
    }
}

// MARK: - Repeat Button (long-press accelerating)

private struct RepeatButton: View {
    let systemName: String
    let action: () -> Void

    @State private var isPressed = false

    var body: some View {
        Image(systemName: systemName)
            .font(.title2)
            .foregroundStyle(.secondary)
            .padding(4)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        if !isPressed {
                            isPressed = true
                            action()
                        }
                    }
                    .onEnded { _ in
                        isPressed = false
                    }
            )
            .task(id: isPressed) {
                guard isPressed else { return }
                // Initial delay before repeating
                try? await Task.sleep(for: .milliseconds(400))
                var count = 0
                while !Task.isCancelled {
                    action()
                    count += 1
                    // Accelerate: slow → medium → fast
                    let interval: Duration = if count < 5 {
                        .milliseconds(200)
                    } else if count < 15 {
                        .milliseconds(100)
                    } else {
                        .milliseconds(40)
                    }
                    try? await Task.sleep(for: interval)
                }
            }
    }
}
