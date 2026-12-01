import SwiftUI

// MARK: - Insights Card

struct InsightsCard: View {
    @ObservedObject var viewModel: InsightsViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Header
            HStack {
                Label("Training Insights", systemImage: "brain.head.profile")
                    .font(.headline).foregroundStyle(.indigo)
                Spacer()
                if !viewModel.dataConfidence.isEmpty {
                    confidenceBadge
                }
            }

            if viewModel.isLoading {
                ProgressView("Loading insights…")
                    .frame(maxWidth: .infinity, minHeight: 80, alignment: .center)
            } else if let err = viewModel.errorMessage {
                Label(err, systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 60, alignment: .center)
            } else if !viewModel.hasData {
                noDataContent
            } else if !viewModel.modelReady {
                notReadyContent
            } else {
                readyContent
            }
        }
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    // MARK: - No data

    private var noDataContent: some View {
        VStack(spacing: 6) {
            Image(systemName: "clock.badge.questionmark")
                .font(.title2).foregroundStyle(.secondary)
            Text("Insights coming soon")
                .font(.subheadline.weight(.medium))
            Text("Your pipeline needs to run at least once with paired RHR + Zwift data")
                .font(.caption).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, minHeight: 90, alignment: .center)
    }

    // MARK: - Not ready (model building)

    @ViewBuilder
    private var notReadyContent: some View {
        Text(viewModel.summaryText.isEmpty
             ? "Keep logging — your personalised insights unlock after \(viewModel.minPairedDays) days with both Zwift activity and resting heart rate data"
             : viewModel.summaryText)
            .font(.subheadline)
            .fixedSize(horizontal: false, vertical: true)

        VStack(alignment: .leading, spacing: 4) {
            ProgressView(value: min(Double(viewModel.pairedDays) / Double(viewModel.minPairedDays), 1.0))
                .tint(.indigo)
            Text("\(viewModel.pairedDays) of \(viewModel.minPairedDays) paired days recorded")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    // MARK: - Ready (all 4 sections)

    @ViewBuilder
    private var readyContent: some View {
        // 1. Training load
        insightSection(
            icon: "figure.run",
            color: .indigo,
            title: "Training Load"
        ) {
            AnyView(trainingLoadSection)
        }

        Divider()

        // 2. RHR 7-day trend
        if !viewModel.rhrTrendText.isEmpty {
            insightSection(
                icon: "heart.fill",
                color: .red,
                title: "Resting Heart Rate Trend"
            ) {
                AnyView(
                    Text(viewModel.rhrTrendText)
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                )
            }
            Divider()
        }

        // 3. RHR vs Zwift correlation
        if viewModel.correlationRhrTsb != nil || !viewModel.correlationText.isEmpty {
            insightSection(
                icon: "arrow.triangle.2.circlepath",
                color: .purple,
                title: "Training–Recovery Correlation"
            ) {
                AnyView(correlationSection)
            }
        }
    }

    // MARK: - Training load section

    @ViewBuilder
    private var trainingLoadSection: some View {
        statusBadge

        HStack(spacing: 12) {
            metricPill(label: "ATL", value: viewModel.atl, color: .orange)
            metricPill(label: "CTL", value: viewModel.ctl, color: .blue)
            tsbPill
        }

        if !viewModel.trainingLoadText.isEmpty {
            Text(viewModel.trainingLoadText)
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Correlation section

    @ViewBuilder
    private var correlationSection: some View {
        if let r = viewModel.correlationRhrTsb {
            HStack(spacing: 6) {
                Text(String(format: "r = %.2f", r))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.purple)
                Text("·")
                    .foregroundStyle(.secondary)
                Text("\(correlationStrength(r)) correlation")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }

        if !viewModel.correlationText.isEmpty {
            Text(viewModel.correlationText)
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Section wrapper

    private func insightSection(icon: String, color: Color, title: String, @ViewBuilder content: () -> AnyView) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: icon)
                .font(.caption.weight(.semibold))
                .foregroundStyle(color)
            content()
        }
    }

    // MARK: - Shared sub-views

    private var confidenceBadge: some View {
        let (label, color) = confidenceStyle(viewModel.dataConfidence)
        return Text(label)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(color.opacity(0.15), in: Capsule())
            .foregroundStyle(color)
    }

    private var statusBadge: some View {
        let (label, color) = statusStyle(viewModel.trainingStatus)
        return Text(label)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(color.opacity(0.15), in: Capsule())
            .foregroundStyle(color)
    }

    private func metricPill(label: String, value: Double, color: Color) -> some View {
        VStack(spacing: 2) {
            Text(label).font(.caption2).foregroundStyle(.secondary)
            Text(String(format: "%.0f", value))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(color)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
    }

    private var tsbPill: some View {
        let color = tsbColor(viewModel.tsb)
        return VStack(spacing: 2) {
            Text("TSB").font(.caption2).foregroundStyle(.secondary)
            Text(String(format: "%.0f", viewModel.tsb))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(color)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
    }

    // MARK: - Helpers

    private func statusStyle(_ status: String) -> (String, Color) {
        switch status {
        case "fresh":      return ("Fresh",      .green)
        case "optimal":    return ("Optimal",    .blue)
        case "tired":      return ("Tired",      .orange)
        case "very_tired": return ("Very Tired", .red)
        default:           return (status,       .secondary)
        }
    }

    private func confidenceStyle(_ conf: String) -> (String, Color) {
        switch conf {
        case "high":   return ("High confidence", .green)
        case "medium": return ("Med confidence",  .orange)
        case "low":    return ("Low confidence",  .red)
        default:       return (conf,              .secondary)
        }
    }

    private func correlationStrength(_ r: Double) -> String {
        let a = abs(r)
        if a >= 0.6 { return "strong" }
        if a >= 0.3 { return "moderate" }
        return "weak"
    }

    private func tsbColor(_ tsb: Double) -> Color {
        switch tsb {
        case 10...:   return .green
        case 0..<10:  return .blue
        case -20..<0: return .orange
        default:      return .red
        }
    }
}
