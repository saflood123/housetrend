import Foundation

enum Config {
    /// Base URL of the Supabase project that replaced Databricks as the health-data
    /// backing store. Fill in after creating the project and running
    /// HealthSync/supabase_schema.sql against it (Supabase SQL editor).
    static let supabaseURL     = "https://jgokrdcduiqdxcnsbcdb.supabase.co"
    /// Supabase publishable key (newer replacement for the legacy JWT-based anon
    /// key). Safe to ship in the client when paired with row-level security
    /// policies on the tables it can reach.
    static let supabaseAnonKey = "sb_publishable_SKuXoc09J5HmG_ZpuOpYYg_WO7rDmFG"
    static let socialAPI       = "https://k4eqmrpxzd.execute-api.us-east-1.amazonaws.com"
}
