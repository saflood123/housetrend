import SwiftUI
import Charts

struct TodayVsAverageSheet: View {
    @StateObject private var vm = TodayVsAverageViewModel()
    @EnvironmentObject private var healthManager: HealthKitManager
    @EnvironmentObject private var viewModel: DashboardViewModel
    @AppStorage("userDOB") private var userDOBInterval: Double = Date(timeIntervalSince1970: 0).timeIntervalSince1970
    @AppStorage("userSex") private var userSexRaw: String = BiologicalSex.male.rawValue

    private var userAge: Int {
        let dob = Date(timeIntervalSince1970: userDOBInterval)
        return Calendar.current.dateComponents([.year], from: dob, to: Date()).year ?? 40
    }

    private var userSex: BiologicalSex { BiologicalSex(rawValue: userSexRaw) ?? .male }
    private var averages: HealthAverages { HealthAverages(age: userAge, sex: userSex) }
    private var benchmarks: HealthBenchmarks { HealthBenchmarks(age: userAge, sex: userSex) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    // MARK: - Today vs Your Average
                    sectionHeader("Today vs Your Average")
                    summaryCards

                    if vm.isLoading {
                        ProgressView("Loading hourly data...")
                            .padding()
                    }

                    if vm.hasStepsData {
                        comparisonChart(
                            title: "Steps",
                            icon: "figure.walk",
                            color: .blue,
                            data: vm.stepsComparison,
                            formatValue: { v in
                                v >= 1000 ? String(format: "%.1fk", v / 1000) : "\(Int(v))"
                            },
                            invertColors: false
                        )
                    }

                    if vm.hasHeartRateData {
                        comparisonChart(
                            title: "Heart Rate",
                            icon: "heart.fill",
                            color: .red,
                            data: vm.heartRateComparison,
                            formatValue: { "\(Int($0)) bpm" },
                            invertColors: true
                        )
                    }

                    // MARK: - You vs Men Your Age
                    sectionHeader("You vs \(userSex == .male ? "Men" : "Women") in their \(averages.ageDecadeLabel)")
                    benchmarkCards
                }
                .padding()
            }
            .navigationTitle("Progress")
            .navigationBarTitleDisplayMode(.inline)
        }
        .task {
            await vm.load(using: healthManager)
        }
    }

    @ViewBuilder
    private func sectionHeader(_ title: String) -> some View {
        HStack {
            Text(title)
                .font(.headline)
            Spacer()
        }
    }

    // MARK: - Summary Cards

    @ViewBuilder
    private var summaryCards: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 100))], spacing: 12) {
            if vm.hasStepsData {
                summaryCard(
                    label: "Steps", icon: "figure.walk",
                    todayValue: vm.todayStepsTotal,
                    avgValue: vm.avgStepsTotal,
                    format: { v in v >= 1000 ? String(format: "%.1fk", v / 1000) : "\(Int(v))" },
                    higherIsBetter: true
                )
            }
            if vm.hasHeartRateData {
                summaryCard(
                    label: "HR", icon: "heart.fill",
                    todayValue: vm.todayHRAvg,
                    avgValue: vm.avgHRAvg,
                    format: { "\(Int($0))" },
                    higherIsBetter: false
                )
            }

        }
    }

    @ViewBuilder
    private func summaryCard(
        label: String, icon: String,
        todayValue: Double, avgValue: Double,
        format: (Double) -> String,
        higherIsBetter: Bool
    ) -> some View {
        let delta = todayValue - avgValue
        let isGood = higherIsBetter ? delta >= 0 : delta <= 0
        let statusColor: Color = avgValue == 0 ? .secondary : (isGood ? .green : .red)
        let arrow = delta >= 0 ? "arrow.up.right" : "arrow.down.right"

        VStack(alignment: .leading, spacing: 6) {
            Label(label, systemImage: icon)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Text(format(todayValue))
                .font(.subheadline.weight(.semibold))
            if avgValue > 0 {
                HStack(spacing: 2) {
                    Image(systemName: arrow)
                        .font(.caption2)
                    Text("vs \(format(avgValue))")
                        .font(.caption2)
                }
                .foregroundStyle(statusColor)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - Comparison Chart

    @ViewBuilder
    private func comparisonChart(
        title: String,
        icon: String,
        color: Color,
        data: [HourlyComparison],
        formatValue: @escaping (Double) -> String,
        invertColors: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            chartHeader(title: title, icon: icon, color: color, data: data, invertColors: invertColors)
            chartBody(color: color, data: data, invertColors: invertColors)
            chartLegend(color: color)
        }
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    @ViewBuilder
    private func chartHeader(
        title: String, icon: String, color: Color,
        data: [HourlyComparison], invertColors: Bool
    ) -> some View {
        HStack {
            Label(title, systemImage: icon)
                .font(.headline)
                .foregroundStyle(color)
            Spacer()
            if let last = data.last, last.averageValue > 0 {
                let delta = last.todayValue - last.averageValue
                let pct = abs(delta / last.averageValue) * 100
                let isGood = invertColors ? delta <= 0 : delta >= 0
                HStack(spacing: 4) {
                    Image(systemName: delta >= 0
                          ? "arrow.up.circle.fill"
                          : "arrow.down.circle.fill")
                    Text(String(format: "%.0f%%", pct))
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(isGood ? .green : .red)
            }
        }
    }

    @ViewBuilder
    private func chartBody(
        color: Color, data: [HourlyComparison], invertColors: Bool
    ) -> some View {
        Chart {
            ForEach(data) { point in
                AreaMark(
                    x: .value("Hour", point.hour),
                    y: .value("Average", point.averageValue)
                )
                .foregroundStyle(
                    .linearGradient(
                        colors: [color.opacity(0.15), color.opacity(0.05)],
                        startPoint: .top, endPoint: .bottom
                    )
                )
                .interpolationMethod(.catmullRom)

                LineMark(
                    x: .value("Hour", point.hour),
                    y: .value("Average", point.averageValue)
                )
                .foregroundStyle(color.opacity(0.5))
                .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                .interpolationMethod(.catmullRom)
            }

            ForEach(data) { point in
                let pointColor = pointStatusColor(point: point, invertColors: invertColors)

                LineMark(
                    x: .value("Hour", point.hour),
                    y: .value("Today", point.todayValue)
                )
                .foregroundStyle(pointColor)
                .lineStyle(StrokeStyle(lineWidth: 2.5))
                .interpolationMethod(.catmullRom)

                PointMark(
                    x: .value("Hour", point.hour),
                    y: .value("Today", point.todayValue)
                )
                .foregroundStyle(pointColor)
                .symbolSize(point.hour == data.last?.hour ? 40 : 16)
            }
        }
        .frame(height: 180)
        .chartXAxis {
            AxisMarks(values: .stride(by: 3)) { value in
                if let hour = value.as(Int.self) {
                    AxisValueLabel {
                        Text(hourLabel(hour))
                            .font(.caption2)
                    }
                }
                AxisGridLine()
            }
        }
        .chartYAxis {
            AxisMarks { _ in
                AxisValueLabel().font(.caption)
                AxisGridLine()
            }
        }
    }

    @ViewBuilder
    private func chartLegend(color: Color) -> some View {
        HStack(spacing: 16) {
            HStack(spacing: 4) {
                Circle().fill(.green).frame(width: 8, height: 8)
                Text("Today").font(.caption2)
            }
            HStack(spacing: 4) {
                RoundedRectangle(cornerRadius: 1)
                    .fill(color.opacity(0.5))
                    .frame(width: 16, height: 2)
                Text("30-day avg").font(.caption2)
            }
        }
    }

    // MARK: - Benchmark Cards (vs age group)

    private func weeklyStats() -> WeeklyStats {
        let cal = Calendar.current
        let now = Date()
        let weekStart = cal.date(from: cal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: now))!

        var totalMin: Double = 0
        for a in viewModel.cyclingActivities where a.activityTs >= weekStart { totalMin += a.durationMin }
        for a in viewModel.runningActivities where a.activityTs >= weekStart { totalMin += a.durationMin }
        for a in viewModel.swimmingActivities where a.activityTs >= weekStart { totalMin += a.durationMin }
        for a in viewModel.manualExerciseLogs where a.activityTs >= weekStart { totalMin += a.durationMin }

        var cyclingKm: Double = 0
        for a in viewModel.cyclingActivities where a.activityTs >= weekStart { cyclingKm += a.distanceKm }

        var runningKm: Double = 0
        for a in viewModel.runningActivities where a.activityTs >= weekStart { runningKm += a.distanceKm }

        let gymCount = viewModel.gymSessions.filter { $0.date >= weekStart }.count

        let last7Steps = viewModel.steps.suffix(7)
        let avgSteps = last7Steps.isEmpty ? 0 : last7Steps.map(\.value).reduce(0, +) / Double(last7Steps.count)

        let last7HR = viewModel.heartRate.suffix(7)
        let avgHR = last7HR.isEmpty ? 0 : last7HR.map(\.value).reduce(0, +) / Double(last7HR.count)

        return WeeklyStats(
            exerciseHrs: totalMin / 60.0,
            gymCount: gymCount,
            cyclingKm: cyclingKm,
            runningKm: runningKm,
            avgSteps: avgSteps,
            avgHR: avgHR
        )
    }

    @ViewBuilder
    private var benchmarkCards: some View {
        let stats = weeklyStats()
        VStack(spacing: 12) {
            benchmarkBar(label: "Weekly Exercise", icon: "figure.run", color: .green,
                         value: stats.exerciseHrs, unit: "hrs",
                         benchmark: benchmarks.weeklyExerciseHours, higherIsBetter: true)
            benchmarkBar(label: "Gym Sessions", icon: "dumbbell.fill", color: .purple,
                         value: Double(stats.gymCount), unit: "/wk",
                         benchmark: (excellent: 5, good: 3, average: 2), higherIsBetter: true)
            benchmarkBar(label: "Daily Steps", icon: "figure.walk", color: .blue,
                         value: stats.avgSteps, unit: "avg",
                         benchmark: benchmarks.steps, higherIsBetter: true)
            if stats.avgHR > 0 {
                benchmarkBar(label: "Resting HR", icon: "heart.fill", color: .red,
                             value: stats.avgHR, unit: "bpm",
                             benchmark: benchmarks.rhr, higherIsBetter: false)
            }
            if stats.cyclingKm > 0 {
                benchmarkBar(label: "Weekly Cycling", icon: "bicycle", color: .orange,
                             value: stats.cyclingKm, unit: "km",
                             benchmark: benchmarks.weeklyCyclingDist, higherIsBetter: true)
            }
            if stats.runningKm > 0 {
                benchmarkBar(label: "Weekly Running", icon: "figure.run", color: .green,
                             value: stats.runningKm, unit: "km",
                             benchmark: benchmarks.weeklyRunningDist, higherIsBetter: true)
            }
        }
    }

    @ViewBuilder
    private func benchmarkBar(
        label: String, icon: String, color: Color,
        value: Double, unit: String,
        benchmark: (excellent: Double, good: Double, average: Double),
        higherIsBetter: Bool
    ) -> some View {
        let rating = benchmarkRating(value: value, benchmark: benchmark, higherIsBetter: higherIsBetter)
        let maxVal = higherIsBetter
            ? max(value, benchmark.excellent) * 1.2
            : benchmark.average * 1.3
        let barFraction = higherIsBetter
            ? min(value / maxVal, 1.0)
            : min(benchmark.average / maxVal, 1.0) // for lower-is-better, show relative position

        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(label, systemImage: icon)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(color)
                Spacer()
                Text(formatBenchmarkValue(value, unit: unit))
                    .font(.subheadline.weight(.semibold))
                Text(rating.label)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(rating.color)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(rating.color.opacity(0.15), in: Capsule())
            }

            // Bar chart with benchmark zones
            GeometryReader { geo in
                let w = geo.size.width
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color(.systemGray5))
                        .frame(height: 8)

                    if higherIsBetter {
                        let avgPos = benchmark.average / maxVal * w
                        let goodPos = benchmark.good / maxVal * w
                        let exPos = benchmark.excellent / maxVal * w
                        benchmarkMarker(at: avgPos, label: "Avg", color: .secondary)
                        benchmarkMarker(at: goodPos, label: "Good", color: .yellow)
                        benchmarkMarker(at: exPos, label: "", color: .green)
                    }

                    RoundedRectangle(cornerRadius: 4)
                        .fill(rating.color.gradient)
                        .frame(width: max(barFraction * w, 4), height: 8)
                }
            }
            .frame(height: 8)

            thresholdRow(benchmark: benchmark, unit: unit, higherIsBetter: higherIsBetter)
        }
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    private func thresholdItems(
        benchmark: (excellent: Double, good: Double, average: Double),
        higherIsBetter: Bool
    ) -> [(String, String, Color)] {
        let t = expandedThresholds(benchmark: benchmark, higherIsBetter: higherIsBetter)
        if higherIsBetter {
            return [
                ("Athlete",   "\(fmtShort(t.athlete))+",  .purple),
                ("Excellent", fmtShort(t.excellent),       .green),
                ("Good",      fmtShort(t.good),            .blue),
                ("Above Avg", fmtShort(t.aboveAvg),        .teal),
                ("Average",   fmtShort(t.average),         .yellow),
                ("Below Avg", fmtShort(t.belowAvg),        .orange),
                ("Poor",      "<\(fmtShort(t.belowAvg))",  .red),
            ]
        } else {
            return [
                ("Poor",      ">\(fmtShort(t.belowAvg))",   .red),
                ("Below Avg", fmtShort(t.belowAvg),         .orange),
                ("Average",   fmtShort(t.average),          .yellow),
                ("Above Avg", fmtShort(t.aboveAvg),         .teal),
                ("Good",      fmtShort(t.good),             .blue),
                ("Excellent", fmtShort(t.excellent),        .green),
                ("Athlete",   "<\(fmtShort(t.athlete))",   .purple),
            ]
        }
    }

    @ViewBuilder
    private func thresholdRow(
        benchmark: (excellent: Double, good: Double, average: Double),
        unit: String, higherIsBetter: Bool
    ) -> some View {
        let items = thresholdItems(benchmark: benchmark, higherIsBetter: higherIsBetter)
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    thresholdPill(
                        label: item.0,
                        value: item.1,
                        color: item.2
                    )
                }
            }
        }
        .font(.caption2)
        .transition(.opacity.combined(with: .move(edge: .top)))
    }

    @ViewBuilder
    private func thresholdPill(label: String, value: String, color: Color) -> some View {
        VStack(spacing: 2) {
            Text(label)
                .foregroundStyle(color)
                .fontWeight(.semibold)
            Text(value)
                .foregroundStyle(.secondary)
        }
    }

    private func fmtShort(_ v: Double) -> String {
        if v >= 1000 { return String(format: "%.1fk", v / 1000) }
        if v == Double(Int(v)) { return "\(Int(v))" }
        return String(format: "%.1f", v)
    }

    @ViewBuilder
    private func benchmarkMarker(at x: CGFloat, label: String, color: Color) -> some View {
        Rectangle()
            .fill(color)
            .frame(width: 1.5, height: 14)
            .offset(x: x, y: -3)
    }

    private func formatBenchmarkValue(_ value: Double, unit: String) -> String {
        if value >= 1000 {
            return String(format: "%.1fk %@", value / 1000, unit)
        } else if value == Double(Int(value)) {
            return "\(Int(value)) \(unit)"
        } else {
            return String(format: "%.1f %@", value, unit)
        }
    }

    private struct BenchmarkRating {
        let label: String
        let color: Color
    }

    /// Derives 7 thresholds from the 3 benchmarks (excellent/good/average):
    /// Athlete > Excellent > Good > Above Avg > Average > Below Avg > Poor
    private func expandedThresholds(
        benchmark: (excellent: Double, good: Double, average: Double),
        higherIsBetter: Bool
    ) -> (athlete: Double, excellent: Double, good: Double, aboveAvg: Double, average: Double, belowAvg: Double) {
        let ex = benchmark.excellent
        let gd = benchmark.good
        let av = benchmark.average
        if higherIsBetter {
            // higher is better: athlete > excellent > good > aboveAvg > average > belowAvg > poor
            let gap = ex - gd
            let athlete = ex + gap * 0.6
            let aboveAvg = (gd + av) / 2.0
            let belowAvg = av - (av - gd) * 0.4
            return (athlete, ex, gd, aboveAvg, av, belowAvg)
        } else {
            // lower is better: athlete < excellent < good < aboveAvg < average < belowAvg < poor
            // e.g. RHR male 50s: excellent=56, good=63, average=70
            let gap = gd - ex  // e.g. 7
            let athlete = ex - gap * 0.6  // e.g. 56 - 4.2 = ~52
            let aboveAvg = (gd + av) / 2.0  // e.g. 66.5
            let belowAvg = av + gap  // e.g. 70 + 7 = 77
            return (athlete, ex, gd, aboveAvg, av, belowAvg)
        }
    }

    private func benchmarkRating(
        value: Double,
        benchmark: (excellent: Double, good: Double, average: Double),
        higherIsBetter: Bool
    ) -> BenchmarkRating {
        let t = expandedThresholds(benchmark: benchmark, higherIsBetter: higherIsBetter)
        // Use midpoints between tiers so values near a boundary get the closer rating
        if higherIsBetter {
            let midAthEx  = (t.athlete + t.excellent) / 2
            let midExGd   = (t.excellent + t.good) / 2
            let midGdAA   = (t.good + t.aboveAvg) / 2
            let midAAAv   = (t.aboveAvg + t.average) / 2
            let midAvBA   = (t.average + t.belowAvg) / 2
            if value >= midAthEx  { return BenchmarkRating(label: "Athlete",    color: .purple) }
            if value >= midExGd   { return BenchmarkRating(label: "Excellent",  color: .green) }
            if value >= midGdAA   { return BenchmarkRating(label: "Good",       color: .blue) }
            if value >= midAAAv   { return BenchmarkRating(label: "Above Avg",  color: .teal) }
            if value >= midAvBA   { return BenchmarkRating(label: "Average",    color: .yellow) }
            if value >= t.belowAvg { return BenchmarkRating(label: "Below Avg", color: .orange) }
            return BenchmarkRating(label: "Poor", color: .red)
        } else {
            let midAthEx  = (t.athlete + t.excellent) / 2
            let midExGd   = (t.excellent + t.good) / 2
            let midGdAA   = (t.good + t.aboveAvg) / 2
            let midAAAv   = (t.aboveAvg + t.average) / 2
            let midAvBA   = (t.average + t.belowAvg) / 2
            if value <= midAthEx  { return BenchmarkRating(label: "Athlete",    color: .purple) }
            if value <= midExGd   { return BenchmarkRating(label: "Excellent",  color: .green) }
            if value <= midGdAA   { return BenchmarkRating(label: "Good",       color: .blue) }
            if value <= midAAAv   { return BenchmarkRating(label: "Above Avg",  color: .teal) }
            if value <= midAvBA   { return BenchmarkRating(label: "Average",    color: .yellow) }
            if value <= t.belowAvg { return BenchmarkRating(label: "Below Avg", color: .orange) }
            return BenchmarkRating(label: "Poor", color: .red)
        }
    }

    // MARK: - Helpers

    private func pointStatusColor(point: HourlyComparison, invertColors: Bool) -> Color {
        if invertColors {
            return point.isAboveAverage ? Color.red : Color.green
        } else {
            return point.isAboveAverage ? Color.green : Color.red
        }
    }

    private func hourLabel(_ hour: Int) -> String {
        let fmt = DateFormatter()
        fmt.dateFormat = "ha"
        let cal = Calendar.current
        let date = cal.date(bySettingHour: hour, minute: 0, second: 0, of: Date())!
        return fmt.string(from: date).lowercased()
    }
}

private struct WeeklyStats {
    let exerciseHrs: Double
    let gymCount: Int
    let cyclingKm: Double
    let runningKm: Double
    let avgSteps: Double
    let avgHR: Double
}
