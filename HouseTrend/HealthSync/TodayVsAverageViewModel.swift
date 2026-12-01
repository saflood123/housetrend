import Combine
import SwiftUI
import HealthKit

@MainActor
class TodayVsAverageViewModel: ObservableObject {

    @Published var stepsComparison: [HourlyComparison] = []
    @Published var heartRateComparison: [HourlyComparison] = []

    @Published var isLoading = false

    @Published var todayStepsTotal: Double = 0
    @Published var avgStepsTotal: Double = 0
    @Published var todayHRAvg: Double = 0
    @Published var avgHRAvg: Double = 0


    var hasStepsData: Bool { todayStepsTotal > 0 || avgStepsTotal > 0 }
    var hasHeartRateData: Bool { todayHRAvg > 0 || avgHRAvg > 0 }
    private let averageDays = 30

    func load(using manager: HealthKitManager) async {
        isLoading = true
        defer { isLoading = false }

        let cal = Calendar.current
        let now = Date()
        let startOfToday = cal.startOfDay(for: now)
        let thirtyDaysAgo = cal.date(byAdding: .day, value: -averageDays, to: startOfToday)!
        let currentHour = cal.component(.hour, from: now)

        async let todaySteps = manager.fetchHourlyStats(
            identifier: .stepCount, options: .cumulativeSum,
            unit: .count(), from: startOfToday, to: now
        )
        async let histSteps = manager.fetchHourlyStats(
            identifier: .stepCount, options: .cumulativeSum,
            unit: .count(), from: thirtyDaysAgo, to: startOfToday
        )
        async let todayHR = manager.fetchHourlyStats(
            identifier: .heartRate, options: .discreteAverage,
            unit: HKUnit(from: "count/min"), from: startOfToday, to: now
        )
        async let histHR = manager.fetchHourlyStats(
            identifier: .heartRate, options: .discreteAverage,
            unit: HKUnit(from: "count/min"), from: thirtyDaysAgo, to: startOfToday
        )
        let (tSteps, hSteps, tHR, hHR) =
            await (todaySteps, histSteps, todayHR, histHR)

        stepsComparison = makeCumulative(
            buildComparison(today: tSteps, history: hSteps, currentHour: currentHour)
        )
        heartRateComparison = buildComparison(today: tHR, history: hHR, currentHour: currentHour)
        todayStepsTotal = tSteps.map(\.value).reduce(0, +)
        avgStepsTotal = computeDailyAvgTotal(history: hSteps)
        todayHRAvg = tHR.isEmpty ? 0 : tHR.map(\.value).reduce(0, +) / Double(tHR.count)
        avgHRAvg = hHR.isEmpty ? 0 : hHR.map(\.value).reduce(0, +) / Double(hHR.count)
    }

    private func buildComparison(
        today: [HourlyMetric],
        history: [HourlyMetric],
        currentHour: Int
    ) -> [HourlyComparison] {
        let histByHour = Dictionary(grouping: history, by: \.hour)
        let avgByHour: [Int: Double] = histByHour.mapValues { metrics in
            let total = metrics.map(\.value).reduce(0, +)
            let dayCount = Set(metrics.map { Calendar.current.startOfDay(for: $0.date) }).count
            return dayCount > 0 ? total / Double(dayCount) : 0
        }

        let todayByHour = Dictionary(grouping: today, by: \.hour)
            .mapValues { $0.map(\.value).reduce(0, +) }

        var result: [HourlyComparison] = []
        for hour in 0...currentHour {
            result.append(HourlyComparison(
                hour: hour,
                todayValue: todayByHour[hour] ?? 0,
                averageValue: avgByHour[hour] ?? 0
            ))
        }
        return result
    }

    /// Converts per-hour values into a running cumulative total.
    private func makeCumulative(_ comparisons: [HourlyComparison]) -> [HourlyComparison] {
        var todayRunning: Double = 0
        var avgRunning: Double = 0
        return comparisons.map { point in
            todayRunning += point.todayValue
            avgRunning += point.averageValue
            return HourlyComparison(
                hour: point.hour,
                todayValue: todayRunning,
                averageValue: avgRunning
            )
        }
    }

    private func computeDailyAvgTotal(history: [HourlyMetric]) -> Double {
        let total = history.map(\.value).reduce(0, +)
        let dayCount = Set(history.map { Calendar.current.startOfDay(for: $0.date) }).count
        return dayCount > 0 ? total / Double(dayCount) : 0
    }
}
