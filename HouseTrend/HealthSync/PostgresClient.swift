import Foundation

// MARK: - Postgres (PostgREST) Client
//
// Replaces DatabricksClient. Talks to a Supabase project (Postgres + an
// auto-generated PostgREST REST API) over plain HTTPS/JSON — the same way
// SocialManager talks to the AWS social API. No SQL strings built by hand, no new
// Xcode/SPM dependency.
//
// Note: this targets Supabase's gateway, which serves PostgREST under a `/rest/v1`
// prefix. If this ever points at a vanilla self-hosted PostgREST instance instead
// (no Supabase gateway in front), that prefix would need to come out, since plain
// PostgREST serves tables at the root path.
//
// Authorization: pass the signed-in user's Supabase session access token
// (SupabaseAuthManager.accessToken) so Postgres's auth.uid() resolves to the real,
// verified user — the RLS policies in supabase_schema.sql require this to read or
// write anything. Falling back to the anon key (no accessToken) is only for the
// pre-sign-in/exchange-failed case; those requests now correctly get rejected by
// RLS rather than silently trusting a client-supplied user_id.

struct PostgresClientError: Error {
    let message: String
}

class PostgresClient {

    private let baseURL: String
    private let anonKey: String
    private let accessToken: String?

    init(baseURL: String = Config.supabaseURL, anonKey: String = Config.supabaseAnonKey, accessToken: String? = nil) {
        self.baseURL = baseURL
        self.anonKey = anonKey
        self.accessToken = accessToken
    }

    private func makeRequest(path: String, method: String) throws -> URLRequest {
        guard let url = URL(string: "\(baseURL)/rest/v1/\(path)") else {
            throw URLError(.badURL)
        }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue(anonKey, forHTTPHeaderField: "apikey")
        let bearer = (accessToken?.isEmpty == false) ? accessToken! : anonKey
        req.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.timeoutInterval = 30
        return req
    }

    /// Inserts a row, updating it in place if `onConflict` columns already match
    /// an existing row (Postgres `INSERT ... ON CONFLICT DO UPDATE` via PostgREST's
    /// merge-duplicates upsert support).
    func upsert(table: String, onConflict: String, values: [String: Any]) async throws {
        var req = try makeRequest(path: "\(table)?on_conflict=\(onConflict)", method: "POST")
        req.setValue("resolution=merge-duplicates,return=minimal", forHTTPHeaderField: "Prefer")
        req.httpBody = try JSONSerialization.data(withJSONObject: values)

        let (data, response) = try await URLSession.shared.data(for: req)
        try Self.checkResponse(response, data: data)
    }

    /// Upserts many rows in a single request (PostgREST accepts a JSON array body
    /// for bulk insert/upsert). Use this instead of calling `upsert` in a loop —
    /// syncing e.g. 30 days of a metric should be one request, not 30.
    func upsertMany(table: String, onConflict: String, rows: [[String: Any]]) async throws {
        guard !rows.isEmpty else { return }
        var req = try makeRequest(path: "\(table)?on_conflict=\(onConflict)", method: "POST")
        req.setValue("resolution=merge-duplicates,return=minimal", forHTTPHeaderField: "Prefer")
        req.httpBody = try JSONSerialization.data(withJSONObject: rows)

        let (data, response) = try await URLSession.shared.data(for: req)
        try Self.checkResponse(response, data: data)
    }

    /// Plain insert, no upsert semantics (e.g. append-only raw uploads).
    func insert(table: String, values: [String: Any]) async throws {
        var req = try makeRequest(path: table, method: "POST")
        req.setValue("return=minimal", forHTTPHeaderField: "Prefer")
        req.httpBody = try JSONSerialization.data(withJSONObject: values)

        let (data, response) = try await URLSession.shared.data(for: req)
        try Self.checkResponse(response, data: data)
    }

    /// Reads rows matching the given PostgREST filter expressions, e.g.
    /// `["user_id=eq.\(userId)", "computed_at=eq.\(today)"]`.
    func select(table: String, filters: [String] = [], order: String? = nil) async throws -> [[String: Any]] {
        var query = filters
        if let order { query.append("order=\(order)") }
        let path = query.isEmpty ? table : "\(table)?\(query.joined(separator: "&"))"

        let req = try makeRequest(path: path, method: "GET")
        let (data, response) = try await URLSession.shared.data(for: req)
        try Self.checkResponse(response, data: data)

        guard let rows = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            throw PostgresClientError(message: "Unexpected response shape from \(table)")
        }
        return rows
    }

    /// Deletes rows matching the given PostgREST filter expressions, e.g.
    /// `["activity_id=eq.\(id)"]`.
    func delete(table: String, filters: [String]) async throws {
        let path = filters.isEmpty ? table : "\(table)?\(filters.joined(separator: "&"))"
        let req = try makeRequest(path: path, method: "DELETE")
        let (data, response) = try await URLSession.shared.data(for: req)
        try Self.checkResponse(response, data: data)
    }

    private static func checkResponse(_ response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw PostgresClientError(message: "Postgres request failed (\((response as? HTTPURLResponse)?.statusCode ?? -1)): \(body)")
        }
    }
}
