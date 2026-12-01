import Combine
import SwiftUI

// MARK: - Insights ViewModel

@MainActor
class InsightsViewModel: ObservableObject {
    // data_summary row
    @Published var modelReady: Bool = false
    @Published var dataConfidence: String = ""
    @Published var pairedDays: Int = 0
    @Published var summaryText: String = ""

    // training_load row
    @Published var atl: Double = 0
    @Published var ctl: Double = 0
    @Published var tsb: Double = 0
    @Published var trainingStatus: String = ""
    @Published var trainingLoadText: String = ""

    // rhr_7d_trend row
    @Published var rhrTrendText: String = ""

    // rhr_vs_zwift_correlation row
    @Published var correlationRhrTsb: Double? = nil
    @Published var correlationText: String = ""

    @Published var isLoading: Bool = false
    @Published var errorMessage: String? = nil

    let minPairedDays = 10

    var userId: String = ""

    var hasData: Bool {
        !trainingStatus.isEmpty || !summaryText.isEmpty || !trainingLoadText.isEmpty
    }

    private var todayKey: String {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
        return "insightsCache_\(userId.isEmpty ? "default" : userId)_\(f.string(from: Date()))"
    }

    // MARK: - Cache

    struct CachedInsights: Codable {
        let modelReady: Bool
        let dataConfidence: String
        let pairedDays: Int
        let summaryText: String
        let atl: Double
        let ctl: Double
        let tsb: Double
        let trainingStatus: String
        let trainingLoadText: String
        let rhrTrendText: String
        let correlationRhrTsb: Double?
        let correlationText: String
    }

    func loadFromCache() {
        guard let data = UserDefaults.standard.data(forKey: todayKey),
              let c = try? JSONDecoder().decode(CachedInsights.self, from: data)
        else { return }
        apply(c)
    }

    func clearTodayCache() {
        UserDefaults.standard.removeObject(forKey: todayKey)
    }

    // MARK: - Fetch

    func fetch(supabaseAuth: SupabaseAuthManager) async {
        guard !userId.isEmpty else {
            print("[Insights] Skipping fetch — userId not set")
            return
        }
        guard !supabaseAuth.userId.isEmpty else {
            print("[Insights] Skipping fetch — Supabase session not ready")
            return
        }
        guard UserDefaults.standard.data(forKey: todayKey) == nil else {
            print("[Insights] Using cached insights for \(userId)")
            return
        }

        isLoading = true
        defer { isLoading = false }
        errorMessage = nil

        print("[Insights] Fetching for user: \(userId)")

        let today = { () -> String in
            let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
            return f.string(from: Date())
        }()

        do {
            let rows = try await PostgresClient(accessToken: supabaseAuth.accessToken).select(
                table: "ml_insights",
                filters: ["user_id=eq.\(supabaseAuth.userId)", "computed_at=eq.\(today)"],
                order: "insight_type"
            )
            print("[Insights] Query result rows: \(rows.count)")
            print("[Insights] First row: \(rows.first ?? [:])")
            guard !rows.isEmpty else { return }
            parseAndSave(rows)
        } catch {
            print("[Insights] Fetch error: \(error)")
            errorMessage = "Could not load insights"
        }
    }

    // MARK: - Parse

    private func parseAndSave(_ rows: [[String: Any]]) {
        var atlV: Double = 0, ctlV: Double = 0
        var ready = false, conf = "", sumText = "", loadText = ""
        var paired = 0
        var trendText = "", corrText = ""
        var corr: Double? = nil

        for row in rows {
            let text = row["insight_text"] as? String ?? ""
            switch row["insight_type"] as? String ?? "" {
            case "data_summary":
                ready   = boolVal(row["model_ready"])
                conf    = row["data_confidence"] as? String ?? ""
                paired  = intVal(row["paired_days"])
                sumText = text
            case "training_load":
                atlV     = dblVal(row["atl"])
                ctlV     = dblVal(row["ctl"])
                loadText = text
            case "rhr_7d_trend":
                trendText = text
            case "rhr_vs_zwift_correlation":
                corr     = optDbl(row["metric_value"])
                corrText = text
            default: break
            }
        }

        let tsbV = ctlV - atlV
        let cache = CachedInsights(
            modelReady:        ready,
            dataConfidence:    conf,
            pairedDays:        paired,
            summaryText:       sumText,
            atl:               atlV,
            ctl:               ctlV,
            tsb:               tsbV,
            trainingStatus:    statusLabel(tsb: tsbV),
            trainingLoadText:  loadText,
            rhrTrendText:      trendText,
            correlationRhrTsb: corr,
            correlationText:   corrText
        )
        apply(cache)
        if let data = try? JSONEncoder().encode(cache) {
            UserDefaults.standard.set(data, forKey: todayKey)
        }
    }

    private func apply(_ c: CachedInsights) {
        modelReady        = c.modelReady
        dataConfidence    = c.dataConfidence
        pairedDays        = c.pairedDays
        summaryText       = c.summaryText
        atl               = c.atl
        ctl               = c.ctl
        tsb               = c.tsb
        trainingStatus    = c.trainingStatus
        trainingLoadText  = c.trainingLoadText
        rhrTrendText      = c.rhrTrendText
        correlationRhrTsb = c.correlationRhrTsb
        correlationText   = c.correlationText
    }

    private func statusLabel(tsb: Double) -> String {
        switch tsb {
        case 10...:   return "fresh"
        case 0..<10:  return "optimal"
        case -20..<0: return "tired"
        default:      return "very_tired"
        }
    }

    // MARK: - Type-safe JSON helpers (PostgREST returns strings or numerics)

    private func dblVal(_ v: Any?) -> Double {
        if let d = v as? Double   { return d }
        if let s = v as? String   { return Double(s) ?? 0 }
        if let n = v as? NSNumber { return n.doubleValue }
        return 0
    }

    private func optDbl(_ v: Any?) -> Double? {
        if let d = v as? Double   { return d }
        if let s = v as? String   { return Double(s) }
        if let n = v as? NSNumber { return n.doubleValue }
        return nil
    }

    private func intVal(_ v: Any?) -> Int {
        if let i = v as? Int      { return i }
        if let d = v as? Double   { return Int(d) }
        if let s = v as? String   { return Int(s) ?? 0 }
        if let n = v as? NSNumber { return n.intValue }
        return 0
    }

    private func boolVal(_ v: Any?) -> Bool {
        if let b = v as? Bool     { return b }
        if let s = v as? String   { return s.lowercased() == "true" }
        if let n = v as? NSNumber { return n.boolValue }
        return false
    }
}
