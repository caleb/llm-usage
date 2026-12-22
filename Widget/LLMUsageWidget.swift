import WidgetKit
import SwiftUI

// MARK: - Models (mirror of app's response shape)

struct DailyMetrics: Codable {
    let spend: Double
    let prompt_tokens: Int
    let completion_tokens: Int
    let total_tokens: Int
    let api_requests: Int
}

struct DailyActivity: Codable {
    let date: String
    let metrics: DailyMetrics
}

struct ActivityResponse: Codable {
    let results: [DailyActivity]
}

struct WidgetLog: Codable {
    let spend: Double?
    let startTime: String?
}

struct WidgetLogsResponse: Codable {
    let data: [WidgetLog]?
}

// MARK: - Timeline

struct UsageEntry: TimelineEntry {
    let date: Date
    var todaySpend: Double
    var weekSpend: Double
    var weekTokens: Int
    var weekRequests: Int
    var lastError: String?
}

struct UsageProvider: TimelineProvider {
    private static let utcDay: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = TimeZone(identifier: "UTC")
        return f
    }()

    func placeholder(in context: Context) -> UsageEntry {
        UsageEntry(date: .now, todaySpend: 0, weekSpend: 0, weekTokens: 0, weekRequests: 0, lastError: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping (UsageEntry) -> Void) {
        completion(loadEntry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<UsageEntry>) -> Void) {
        let entry = loadEntry()
        // Refresh every 30 min (WidgetKit rate-limits aggressive refreshes)
        let next = Calendar.current.date(byAdding: .minute, value: 30, to: .now) ?? .now
        completion(Timeline(entries: [entry], policy: .after(next)))
    }

    private func loadEntry() -> UsageEntry {
        let keyPath = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".llm-usage-key")
        guard let key = try? String(contentsOf: keyPath, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty else {
            return UsageEntry(date: .now, todaySpend: 0, weekSpend: 0,
                              weekTokens: 0, weekRequests: 0,
                              lastError: "no key at ~/.llm-usage-key")
        }
        let cal = Calendar(identifier: .iso8601) // local tz
        let now = Date()
        let weekStart = cal.date(from: cal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: now)) ?? now
        let start = Self.utcDay.string(from: weekStart)
        let end = Self.utcDay.string(from: now)

        // Gateway URL: read from ~/.llm-usage-config — no default, user must configure.
        let configPath = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".llm-usage-config")
        guard let storedRaw = try? String(contentsOf: configPath, encoding: .utf8) else {
            return UsageEntry(date: .now, todaySpend: 0, weekSpend: 0,
                              weekTokens: 0, weekRequests: 0,
                              lastError: "no ~/.llm-usage-config")
        }
        let baseURL = storedRaw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !baseURL.isEmpty, URL(string: baseURL) != nil else {
            return UsageEntry(date: .now, todaySpend: 0, weekSpend: 0,
                              weekTokens: 0, weekRequests: 0,
                              lastError: "invalid ~/.llm-usage-config")
        }

        return Self.fetchEntry(baseURL: baseURL, key: key,
                               start: start, end: end, now: now, cal: cal)
    }

    /// Week totals from /user/daily/activity + today's spend from /spend/logs/v2
    /// (per-request timestamps grouped by the user's local day — the activity
    /// endpoint only buckets by UTC day).
    private static func fetchEntry(baseURL: String, key: String,
                                   start: String, end: String, now: Date, cal: Calendar) -> UsageEntry {
        var entry = UsageEntry(date: .now, todaySpend: 0, weekSpend: 0,
                               weekTokens: 0, weekRequests: 0, lastError: nil)

        func get(_ path: String, _ items: [URLQueryItem], _ decode: (Data) -> Void) {
            var comps = URLComponents(string: "\(baseURL)\(path)")!
            comps.queryItems = items
            var req = URLRequest(url: comps.url!)
            req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            req.timeoutInterval = 8
            req.cachePolicy = .reloadIgnoringLocalCacheData
            let sema = DispatchSemaphore(value: 0)
            var data: Data?
            URLSession.shared.dataTask(with: req) { d, _, _ in
                data = d
                sema.signal()
            }.resume()
            guard sema.wait(timeout: .now() + 10) == .success, let data else {
                entry.lastError = "fetch failed"
                return
            }
            decode(data)
        }

        let weekItems = [URLQueryItem(name: "start_date", value: start),
                         URLQueryItem(name: "end_date", value: end)]
        get("/user/daily/activity", weekItems) { data in
            guard let decoded = try? JSONDecoder().decode(ActivityResponse.self, from: data) else {
                entry.lastError = "decode failed"
                return
            }
            entry.weekSpend = decoded.results.reduce(0) { $0 + $1.metrics.spend }
            entry.weekTokens = decoded.results.reduce(0) { $0 + $1.metrics.total_tokens }
            entry.weekRequests = decoded.results.reduce(0) { $0 + $1.metrics.api_requests }
        }

        // Page (newest-first) until the oldest log precedes the local day start,
        // so "Today" is complete even on >1000-request days.
        // shortcut: 20 pages = 20k logs; today is partial beyond that.
        let localDay = DateFormatter()
        localDay.dateFormat = "yyyy-MM-dd" // user's local tz
        let todayKey = localDay.string(from: now)
        let dayStart = cal.startOfDay(for: now)
        var page = 1
        var done = false
        while !done && page <= 20 {
            var count = 0
            let todayItems = [URLQueryItem(name: "start_date", value: utcDay.string(from: dayStart)),
                              URLQueryItem(name: "end_date", value: utcDay.string(from: now)),
                              URLQueryItem(name: "page", value: "\(page)"),
                              URLQueryItem(name: "page_size", value: "1000")]
            get("/spend/logs/v2", todayItems) { data in
                guard let decoded = try? JSONDecoder().decode(WidgetLogsResponse.self, from: data) else { return }
                let logs = decoded.data ?? []
                count = logs.count
                for log in logs {
                    guard let s = log.startTime, let d = Self.logDate(s),
                          localDay.string(from: d) == todayKey else { continue }
                    entry.todaySpend += log.spend ?? 0
                }
                if let s = logs.last?.startTime, let d = Self.logDate(s) {
                    done = d < dayStart
                }
            }
            done = done || count < 1000
            page += 1
        }

        return entry
    }

    private static func logDate(_ s: String) -> Date? {
        let frac = ISO8601DateFormatter()
        frac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        return frac.date(from: s) ?? plain.date(from: s)
    }
}

// MARK: - View

struct UsageWidgetView: View {
    let entry: UsageEntry
    @Environment(\.widgetFamily) var family

    var body: some View {
        switch family {
        case .systemSmall: small
        case .systemMedium: medium
        default: medium
        }
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label("LLM", systemImage: "sparkles").font(.caption2).foregroundStyle(.secondary)
            Text(String(format: "$%.2f", entry.weekSpend))
                .font(.title2.weight(.semibold)).monospacedDigit()
            Text("week")
                .font(.caption2).foregroundStyle(.secondary)
            Spacer()
            Text(String(format: "$%.2f", entry.todaySpend))
                .font(.callout).monospacedDigit().foregroundStyle(.secondary)
            Text("today").font(.caption2).foregroundStyle(.tertiary)
        }
        .containerBackground(.fill.tertiary, for: .widget)
    }

    private var medium: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Label("LLM Usage", systemImage: "sparkles")
                    .font(.caption).foregroundStyle(.secondary)
                Text(String(format: "$%.2f", entry.weekSpend))
                    .font(.title.weight(.semibold)).monospacedDigit()
                Text("this week").font(.caption2).foregroundStyle(.secondary)
            }
            Divider()
            VStack(alignment: .leading, spacing: 6) {
                row("Today", value: String(format: "$%.2f", entry.todaySpend))
                row("Tokens", value: formatTokens(entry.weekTokens))
                row("Requests", value: "\(entry.weekRequests)")
            }
            Spacer()
        }
        .containerBackground(.fill.tertiary, for: .widget)
    }

    private func row(_ label: String, value: String) -> some View {
        HStack {
            Text(label).foregroundStyle(.secondary)
            Spacer()
            Text(value).monospacedDigit()
        }
        .font(.caption)
    }

    private func formatTokens(_ n: Int) -> String {
        if n >= 1_000_000 { return String(format: "%.1fM", Double(n) / 1_000_000) }
        if n >= 1_000 { return String(format: "%.1fK", Double(n) / 1_000) }
        return "\(n)"
    }
}

// MARK: - Widget

struct UsageWidgetBundle: WidgetBundle {
    var body: some Widget {
        LLMUsageWidget()
    }
}

struct LLMUsageWidget: Widget {
    let kind = "LLMUsageWidget"
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: UsageProvider()) { entry in
            UsageWidgetView(entry: entry)
        }
        .configurationDisplayName("LLM Usage")
        .description("Multipllier LLM gateway spend (week + today).")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}