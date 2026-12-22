import Foundation

// MARK: - Date helpers (local tz for the user's clock, UTC for the API)

enum UsageDates {
    /// Local-timezone ISO calendar — "today" / "this week" follow the user's clock.
    static let localCal: Calendar = {
        var c = Calendar(identifier: .iso8601)
        return c
    }()

    /// Gateway API takes YYYY-MM-DD in UTC.
    static let apiDateFmt: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = TimeZone(identifier: "UTC")
        return f
    }()

    /// "yyyy-MM-dd" in the user's local time zone.
    static let localDayFmt: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    /// Local ISO week containing `now`: Monday 00:00 ... Sunday 00:00.
    static func weekRange(now: Date = Date(), cal: Calendar = localCal) -> (Date, Date) {
        let start = cal.date(from: cal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: now)) ?? now
        let end = cal.date(byAdding: .day, value: 6, to: start) ?? now
        return (start, end)
    }

    /// UTC YYYY-MM-DD query window covering [start, end].
    /// `end` is a midnight (start of the last day); it's padded to end-of-day so the
    /// final partial UTC day is included. Server-side totals may then include up to
    /// one extra UTC day's worth of boundary hours (the API only buckets by UTC day).
    static func apiWindow(start: Date, end: Date) -> (start: String, end: String) {
        (apiDateFmt.string(from: start), apiDateFmt.string(from: end.addingTimeInterval(86_399)))
    }
}

struct DailyMetrics: Codable {
    let spend: Double
    let prompt_tokens: Int
    let completion_tokens: Int
    let total_tokens: Int
    let api_requests: Int
}

struct ModelMetrics: Codable {
    let metrics: DailyMetrics
}

struct Breakdown: Codable {
    let models: [String: ModelMetrics]?
}

struct DailyActivity: Codable, Identifiable {
    var id: String { date }
    let date: String
    let metrics: DailyMetrics
    let breakdown: Breakdown?
}

struct ActivityMetadata: Codable {
    let total_spend: Double
    let total_api_requests: Int?
}

struct ActivityResponse: Codable {
    let results: [DailyActivity]
    let metadata: ActivityMetadata?
}

// MARK: - Budget (from /user/info)

struct UserInfoPayload: Codable {
    let max_budget: Double?
    let spend: Double
    let budget_duration: String?
    let budget_reset_at: String?
}

struct UserInfoResponse: Codable {
    let user_id: String?
    let user_info: UserInfoPayload
}


extension JSONDecoder {
    static var iso: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }
}

// MARK: - Spend log (from /spend/logs/v2)

struct SpendLogMetadata: Codable {
    let status: String?
    let error_information: SpendLogError?
    let usage_object: SpendLogUsage?
}

struct SpendLogError: Codable {
    let error_type: String?
    let error_message: String?
    let error_code: String?
}

struct SpendLogUsage: Codable {
    let total_tokens: Int?
    let prompt_tokens: Int?
    let completion_tokens: Int?
    let cache_read_input_tokens: Int?
}

struct SpendLogEntry: Codable {
    let request_id: String?
    let model: String?
    let spend: Double?
    let total_tokens: Int?
    let prompt_tokens: Int?
    let completion_tokens: Int?
    let startTime: String?
    let endTime: String?
    let metadata: SpendLogMetadata?
}

struct SpendLogResponse: Codable {
    let data: [SpendLogEntry]?
    let total: Int?
}

// MARK: - Telemetry (computed client-side from spend logs)

struct ModelLatency: Identifiable {
    var id: String { model }
    let model: String
    let count: Int
    let p50: Double
    let p95: Double
}

struct Telemetry {
    var sampleSize: Int = 0
    var totalInRange: Int = 0                 // total logs in date range, may exceed sampleSize
    var wasCapped: Bool = false               // true if totalInRange > sampleSize
    var latencyByModel: [ModelLatency] = []   // top 5 by request count
    var totalRequests: Int = 0
    var errorCount: Int = 0
    var errorRate: Double = 0                 // 0.0 - 1.0
    var topFailingModel: (name: String, count: Int)?
    var cacheHitRate: Double = 0              // 0.0 - 1.0
    var cacheTokensSaved: Int = 0
}
