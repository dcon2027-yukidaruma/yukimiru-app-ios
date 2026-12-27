import Foundation

public enum HistoryDate {
    public static let timeZone = TimeZone(identifier: "Asia/Tokyo") ?? .gmt

    public static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }

    private static let dayFormatter = formatter("yyyy-MM-dd", locale: "en_US_POSIX")
    private static let pickerFormatter = formatter("yyyy/MM/dd（EEE）")
    private static let recordFormatter = formatter("yyyy/MM/dd HH:mm:ss")
    private static let httpFormatter: DateFormatter = {
        let result = formatter("EEE, dd MMM yyyy HH:mm:ss zzz", locale: "en_US_POSIX")
        result.timeZone = .gmt
        return result
    }()

    public static func day(_ date: Date) -> String {
        dayFormatter.string(from: date)
    }

    public static func pickerLabel(_ date: Date) -> String {
        pickerFormatter.string(from: date)
    }

    public static func timestamp(_ date: Date) -> String {
        recordFormatter.string(from: date)
    }

    public static func contains(_ date: Date, startDay: String?, endDay: String?) -> Bool {
        guard startDay != nil || endDay != nil else { return true }
        let day = day(date)
        return (startDay.map { $0 <= day } ?? true) && (endDay.map { day <= $0 } ?? true)
    }

    fileprivate static func serverTime(from response: HTTPURLResponse) -> Date? {
        if let value = response.value(forHTTPHeaderField: "X-Server-Time"),
            let date = (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(value))
                ?? (try? Date.ISO8601FormatStyle().parse(value))
        {
            return date
        }
        return response.value(forHTTPHeaderField: "Date").flatMap { httpFormatter.date(from: $0) }
    }

    private static func formatter(_ format: String, locale: String = "ja_JP") -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: locale)
        formatter.calendar = calendar
        formatter.dateFormat = format
        formatter.timeZone = timeZone
        return formatter
    }
}

public struct HistorySelection: Equatable, Sendable {
    public var metricID: String
    public var startDay: String?
    public var endDay: String?
    public var state: SensorState?

    public init(metricID: String, startDay: String? = nil, endDay: String? = nil, state: SensorState? = nil) {
        self.metricID = metricID
        self.startDay = startDay
        self.endDay = endDay
        self.state = state
    }

    public var isValid: Bool {
        guard let startDay, let endDay else { return true }
        return startDay <= endDay
    }

    fileprivate var queryItems: [URLQueryItem] {
        var query = [
            URLQueryItem(name: "metric", value: metricID),
            URLQueryItem(name: "state", value: state?.rawValue ?? "all"),
        ]
        if let startDay { query.append(URLQueryItem(name: "start", value: startDay)) }
        if let endDay { query.append(URLQueryItem(name: "end", value: endDay)) }
        return query
    }
}

public struct HistoryPoint: Decodable, Sendable {
    public let date: Date
    public let value: Double?
    public let breakBefore: Bool

    public init(date: Date, value: Double?, breakBefore: Bool = false) {
        self.date = date
        self.value = value
        self.breakBefore = breakBefore
    }

    private enum CodingKeys: String, CodingKey {
        case date, value
        case breakBefore = "break_before"
    }

    public init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        date = try fields.decode(Date.self, forKey: .date)
        value = try fields.decodeIfPresent(Double.self, forKey: .value)
        breakBefore = try fields.decodeIfPresent(Bool.self, forKey: .breakBefore) ?? false
    }
}

public struct HistoryRecord: Decodable, Sendable {
    public let date: Date
    public let value: Double?
    public let state: SensorState
    public let error: String?

    // Keep the exact timestamp for server snapshot queries, including sub-millisecond precision.
    fileprivate let wireDate: String?

    public init(date: Date, value: Double?, state: SensorState, error: String? = nil) {
        self.date = date
        self.value = value
        self.state = state
        self.error = error
        wireDate = nil
    }

    private enum CodingKeys: String, CodingKey {
        case date, value, state, error
    }

    public init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        date = try fields.decode(Date.self, forKey: .date)
        value = try fields.decodeIfPresent(Double.self, forKey: .value)
        state = try fields.decode(SensorState.self, forKey: .state)
        error = try fields.decodeIfPresent(String.self, forKey: .error)
        wireDate = try fields.decode(String.self, forKey: .date)
    }
}

public struct HistoryBucket: Decodable, Sendable {
    public let start: Int64
    public let count: Int
    public let valid: Int
    public let states: [String: Int]
    public let points: [HistoryPoint]
}

public struct HistoryViewSnapshot: Sendable {
    public let revision: String
    public let serverTime: Date
    public let step: Int64
    public let anchor: String?
    public let latestAt: Date?
    public let buckets: [HistoryBucket]
    public let records: [HistoryRecord]
    public let page: Int

    public func replacingRecords(from page: HistoryViewPage) -> HistoryViewSnapshot {
        HistoryViewSnapshot(
            revision: revision, serverTime: page.serverTime, step: step,
            anchor: anchor, latestAt: page.latestAt, buckets: buckets,
            records: page.records, page: page.page
        )
    }

    public func updatingFreshness(from check: HistoryViewCheck) -> HistoryViewSnapshot {
        HistoryViewSnapshot(
            revision: revision, serverTime: check.serverTime, step: step,
            anchor: anchor, latestAt: check.latestAt, buckets: buckets,
            records: records, page: page
        )
    }
}

public struct HistoryViewPage: Sendable {
    public let revision: String
    public let serverTime: Date
    public let latestAt: Date?
    public let records: [HistoryRecord]
    public let page: Int
}

public struct HistoryViewCheck: Decodable, Sendable {
    public let revision: String
    public let serverTime: Date
    public let latestAt: Date?

    private enum CodingKeys: String, CodingKey {
        case revision
        case serverTime = "server_time"
        case latestAt = "latest_at"
    }
}

public struct HistoryLegacySnapshot: Sendable {
    public let samples: [Sample]
    public let latestAt: Date?
    public let serverTime: Date
    public let isPartial: Bool
}

private struct HistoryViewResponse: Decodable {
    let revision: String
    let serverTime: Date
    let unchanged: Bool?
    let reset: Bool?
    let step: Int64?
    let anchor: String?
    let latestAt: Date?
    let buckets: [HistoryBucket]?
    let records: [HistoryRecord]?
    let recordDates: [String]?
    let page: Int?

    enum CodingKeys: String, CodingKey {
        case revision, unchanged, reset, step, anchor, buckets, records, page
        case serverTime = "server_time"
        case latestAt = "latest_at"
        case recordDates = "record_dates"
    }

    func validBuckets(_ buckets: [HistoryBucket]) -> Bool {
        buckets.count <= 256
            && buckets.allSatisfy { bucket in
                guard bucket.start >= 0, bucket.count >= 0, (0...bucket.count).contains(bucket.valid),
                    bucket.points.count <= 4
                else { return false }

                var remaining = bucket.count
                for (state, count) in bucket.states {
                    guard SensorState(rawValue: state) != nil, (0...remaining).contains(count) else { return false }
                    remaining -= count
                }
                return remaining == 0
            }
    }
}

private struct LegacyHistoryPage: Decodable {
    let samples: [Sample]
    let next: String?
    let latest: Sample?
}

extension YukimiruAPI {
    public func historyView(
        source: ReadingSource,
        selection: HistorySelection,
        previous: HistoryViewSnapshot? = nil
    ) async throws -> HistoryViewSnapshot {
        guard selection.isValid else { throw YukimiruAPIError.invalidRequest }
        var query = queryItems(for: source) + selection.queryItems
        if let previous {
            query += [
                URLQueryItem(name: "since", value: previous.revision),
                URLQueryItem(name: "step", value: String(previous.step)),
                URLQueryItem(name: "known", value: previous.records.compactMap(\.wireDate).joined(separator: ",")),
            ]
        }

        let response: HistoryViewResponse = try await get("/api/v1/history/view", query: query)
        guard UInt64(response.revision) != nil else { throw YukimiruAPIError.invalidData }

        if response.unchanged == true, let previous {
            guard response.revision == previous.revision else { throw YukimiruAPIError.invalidData }
            return previous.updatingFreshness(
                from: HistoryViewCheck(
                    revision: response.revision, serverTime: response.serverTime, latestAt: previous.latestAt
                ))
        }

        guard let reset = response.reset, reset || previous != nil,
            let step = response.step, step > 0,
            let buckets = response.buckets, response.validBuckets(buckets),
            let records = response.records, records.count <= 25, response.page == 0
        else { throw YukimiruAPIError.invalidData }

        var bucketsByStart: [Int64: HistoryBucket] = [:]
        if !reset, let previous {
            for bucket in previous.buckets { bucketsByStart[bucket.start] = bucket }
        }
        for bucket in buckets {
            bucketsByStart[bucket.start] = bucket.count > 0 ? bucket : nil
        }
        var total = 0
        for bucket in bucketsByStart.values {
            guard bucket.count <= Int.max - total else { throw YukimiruAPIError.invalidData }
            total += bucket.count
        }

        var updatedRecords = records
        if let dates = response.recordDates {
            guard dates.count <= 25, let previous else { throw YukimiruAPIError.invalidData }
            var known: [String: HistoryRecord] = [:]
            for record in previous.records + records {
                if let date = record.wireDate { known[date] = record }
            }
            updatedRecords = try dates.map { date in
                guard let record = known[date] else { throw YukimiruAPIError.invalidData }
                return record
            }
        }

        return HistoryViewSnapshot(
            revision: response.revision, serverTime: response.serverTime, step: step,
            anchor: response.anchor, latestAt: response.latestAt,
            buckets: bucketsByStart.values.sorted { $0.start < $1.start }, records: updatedRecords, page: 0
        )
    }

    public func historyPage(
        source: ReadingSource,
        selection: HistorySelection,
        page: Int,
        snapshot: HistoryViewSnapshot
    ) async throws -> HistoryViewPage {
        guard selection.isValid, page >= 0 else { throw YukimiruAPIError.invalidRequest }
        var query =
            queryItems(for: source) + selection.queryItems + [
                URLQueryItem(name: "mode", value: "page"),
                URLQueryItem(name: "page", value: String(page)),
                URLQueryItem(name: "snapshot", value: snapshot.revision),
            ]
        if let anchor = snapshot.anchor { query.append(URLQueryItem(name: "anchor", value: anchor)) }
        let response: HistoryViewResponse = try await get("/api/v1/history/view", query: query)
        guard UInt64(response.revision) != nil, let records = response.records,
            records.count <= 25, response.page == page
        else { throw YukimiruAPIError.invalidData }
        return HistoryViewPage(
            revision: response.revision, serverTime: response.serverTime,
            latestAt: response.latestAt, records: records, page: page
        )
    }

    public func historyCheck(
        source: ReadingSource,
        selection: HistorySelection
    ) async throws -> HistoryViewCheck {
        guard selection.isValid else { throw YukimiruAPIError.invalidRequest }
        let query = queryItems(for: source) + selection.queryItems + [URLQueryItem(name: "mode", value: "check")]
        let response: HistoryViewCheck = try await get("/api/v1/history/view", query: query)
        guard UInt64(response.revision) != nil else { throw YukimiruAPIError.invalidData }
        return response
    }

    public func legacyHistory(
        source: ReadingSource,
        selection: HistorySelection,
        onFirstPage: (@Sendable (HistoryLegacySnapshot) async -> Void)? = nil
    ) async throws -> HistoryLegacySnapshot {
        guard selection.isValid else { throw YukimiruAPIError.invalidRequest }
        var query = queryItems(for: source)
        for item in selection.queryItems where item.name == "start" || item.name == "end" {
            query.append(item)
        }
        var samples: [Sample] = []
        var latestAt: Date?
        var serverTime: Date = .now
        var cursors = Set<String>()
        var cursor: String?

        repeat {
            try Task.checkCancellation()
            var pageQuery = query
            if let cursor { pageQuery.append(URLQueryItem(name: "cursor", value: cursor)) }

            let page: LegacyHistoryPage
            let response: HTTPURLResponse
            do {
                (page, response) = try await getWithResponse("/api/v1/history", query: pageQuery)
            } catch YukimiruAPIError.httpStatus(404) where cursor == nil {
                let result: Dashboard = try await get("/api/v1/dashboard", query: queryItems(for: source))
                guard result.source == source, result.deviceID == deviceID,
                    result.latest.map({ $0.source == source && $0.deviceID == deviceID }) ?? true,
                    result.history.allSatisfy({ $0.source == source && $0.deviceID == deviceID })
                else { throw YukimiruAPIError.invalidData }
                return HistoryLegacySnapshot(
                    samples: result.history, latestAt: result.latest?.observedAt,
                    serverTime: result.serverTime ?? .now, isPartial: false
                )
            }
            guard page.samples.allSatisfy({ $0.source == source && $0.deviceID == deviceID }),
                page.latest.map({ $0.source == source && $0.deviceID == deviceID }) ?? true
            else { throw YukimiruAPIError.invalidData }
            if cursor == nil {
                latestAt = page.latest?.observedAt
                serverTime = HistoryDate.serverTime(from: response) ?? .now
            }
            samples += page.samples
            if let next = page.next {
                guard !page.samples.isEmpty, cursors.insert(next).inserted else {
                    throw YukimiruAPIError.invalidData
                }
            }
            if cursor == nil, page.next != nil, let onFirstPage {
                await onFirstPage(
                    HistoryLegacySnapshot(
                        samples: samples, latestAt: latestAt, serverTime: serverTime, isPartial: true
                    ))
            }
            cursor = page.next
        } while cursor != nil

        return HistoryLegacySnapshot(
            samples: samples, latestAt: latestAt, serverTime: serverTime, isPartial: false
        )
    }
}
