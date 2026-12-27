import Foundation

public struct WeatherOutlook: Sendable {
    public enum Range: Sendable {
        case next24Hours
        case next7Days
    }

    public struct SnowPeriod: Sendable {
        public let start: Date
        public let end: Date
        public let snowfall: Double?
    }

    public struct RemovalWindow: Sendable {
        public let start: Date
        public var end: Date
        public let localDate: String
    }

    public struct Day: Sendable {
        public enum Status: String, Sendable {
            case waitingForUpdate = "更新待ち"
            case candidate = "候補あり"
            case dailyCandidate = "日別候補"
            case none = "候補なし"
            case unknown = "不明"
            case needsReview = "要確認"
        }

        public let forecast: WeatherDay
        public let windows: [RemovalWindow]
        public let status: Status

        public var isCandidate: Bool {
            status == .candidate || status == .dailyCandidate
        }
    }

    public let hourlyTotal: SnowPeriod?
    public let dailyTotal: Double?
    public let periods: [SnowPeriod]
    public let nextSnow: SnowPeriod?
    public let nextSnowDay: WeatherDay?
    public let continues: Bool
    public let incomplete: Bool
    public let snowUncertain: Bool
    public let windows: [RemovalWindow]
    public let days: [Day]

    public var nextDay: Day? {
        days.first { $0.status == .dailyCandidate }
    }

    private static let hour: TimeInterval = 3_600
    private static let daylightStartHour = 9
    private static let daylightEndHour = 15

    public static var japanCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 9 * 3_600)!
        return calendar
    }

    public init(forecast: WeatherForecast, now: Date, range: Range) {
        let planningHours = (forecast.hours + forecast.laterHours).filter { $0.time > now }
        let hours = range == .next24Hours ? Array(planningHours.prefix(24)) : planningHours
        let today = Self.localDate(now)
        let forecastDays = range == .next7Days ? forecast.days.filter { $0.date >= today } : []
        let firstSnowIndex = hours.firstIndex { ($0.snowfallCm ?? 0) > 0 }
        let firstSnow = firstSnowIndex.flatMap { index in
            Self.period(hours.dropFirst(index).prefix { ($0.snowfallCm ?? 0) > 0 })
        }

        // Day-only responses can identify a later fair-weather day but cannot identify when snow stops.
        let lastHourlyEnd = hours.last?.time
        let firstSnowDay =
            firstSnow == nil
            ? forecastDays.first { day in
                guard (day.snowfallCm ?? 0) > 0 else { return false }
                guard let lastHourlyEnd else { return true }
                return day.date > today && Self.dayExtendsPastHourlyCoverage(day.date, lastHourlyEnd)
            } : nil
        let snowEnd =
            firstSnow?.end
            ?? firstSnowDay.flatMap {
                Self.localTime($0.date, hour: 0)?.addingTimeInterval(24 * Self.hour)
            }

        let missingSnowBeforeForecast = hours.prefix(firstSnowIndex ?? hours.count)
            .contains { $0.snowfallCm == nil }
        let missingDailyForecast =
            firstSnow == nil
            && forecastDays.contains { day in
                let isBeforeFirstSnowDay = firstSnowDay.map { day.date < $0.date } ?? true
                return isBeforeFirstSnowDay && day.snowfallCm == nil && Self.dayExtendsPastHourlyCoverage(day.date, lastHourlyEnd)
            }
        let candidateWindows = Self.removalWindows(
            hours: hours, now: now, snowEnd: snowEnd, status: forecast.status
        )

        hourlyTotal = Self.period(hours[...])
        dailyTotal = Self.total(forecastDays.map(\.snowfallCm))
        periods =
            range == .next24Hours
            ? stride(from: 0, to: hours.count, by: 3).compactMap {
                Self.period(hours[$0..<min($0 + 3, hours.count)])
            }
            : []
        nextSnow = firstSnow
        nextSnowDay = firstSnowDay
        continues =
            firstSnow.map { period in
                planningHours.contains {
                    $0.time == period.end.addingTimeInterval(Self.hour) && ($0.snowfallCm ?? 0) > 0
                }
            } ?? false
        incomplete = hours.contains { $0.snowfallCm == nil }
        snowUncertain = missingSnowBeforeForecast || missingDailyForecast || (hours.isEmpty && forecastDays.isEmpty)
        windows = candidateWindows
        days = forecastDays.map { day in
            Self.outlook(
                for: day, windows: candidateWindows.filter { $0.localDate == day.date },
                hours: hours, now: now, today: today, snowEnd: snowEnd, status: forecast.status)
        }
    }

    public static func localDate(_ date: Date) -> String {
        let parts = japanCalendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    public static func localTime(_ date: String, hour: Int) -> Date? {
        let parts = date.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return japanCalendar.date(
            from: DateComponents(
                year: parts[0], month: parts[1], day: parts[2], hour: hour
            ))
    }

    private enum Condition {
        case calm
        case outside
        case unknown
    }

    private static func condition(code: Int?, snowfall: Double?, probability: Double?, gust: Double?) -> Condition {
        guard let code, let snowfall, let probability, let gust else { return .unknown }
        // Match the Web forecast's weather filters for planning.
        return code <= 3 && snowfall == 0 && probability <= 20 && gust < 5 ? .calm : .outside
    }

    private static func condition(_ hour: WeatherHour) -> Condition {
        condition(
            code: hour.weatherCode, snowfall: hour.snowfallCm,
            probability: hour.precipitationProbabilityPercent, gust: hour.windGustMS)
    }

    private static func total(_ values: [Double?]) -> Double? {
        guard !values.isEmpty else { return nil }
        let measurements = values.compactMap { $0 }
        return measurements.count == values.count ? measurements.reduce(0, +) : nil
    }

    private static func period(_ hours: ArraySlice<WeatherHour>) -> SnowPeriod? {
        guard let first = hours.first, let last = hours.last else { return nil }
        return SnowPeriod(
            start: first.time.addingTimeInterval(-hour), end: last.time,
            snowfall: total(hours.map(\.snowfallCm)))
    }

    private static func dayExtendsPastHourlyCoverage(_ day: String, _ lastHourlyEnd: Date?) -> Bool {
        guard let lastHourlyEnd else { return true }
        return localTime(day, hour: 23).map { $0 > lastHourlyEnd } ?? false
    }

    private static func removalWindows(
        hours: [WeatherHour], now: Date, snowEnd: Date?, status: WeatherStatus
    ) -> [RemovalWindow] {
        guard status == .fresh, let snowEnd else { return [] }
        var windows: [RemovalWindow] = []
        for forecastHour in hours {
            let start = forecastHour.time.addingTimeInterval(-hour)
            let localHour = japanCalendar.component(.hour, from: start)
            guard start >= snowEnd, start >= now,
                (daylightStartHour..<daylightEndHour).contains(localHour),
                condition(forecastHour) == .calm
            else { continue }
            if let previous = windows.indices.last, windows[previous].end == start {
                windows[previous].end = forecastHour.time
            } else {
                windows.append(
                    RemovalWindow(
                        start: start, end: forecastHour.time,
                        localDate: localDate(start)))
            }
        }
        return windows
    }

    private static func outlook(
        for day: WeatherDay, windows: [RemovalWindow], hours: [WeatherHour], now: Date,
        today: String, snowEnd: Date?, status: WeatherStatus
    ) -> Day {
        let result: Day.Status
        if status != .fresh {
            result = .waitingForUpdate
        } else if !windows.isEmpty {
            result = .candidate
        } else if let daylightStart = localTime(day.date, hour: daylightStartHour),
            let daylightEnd = localTime(day.date, hour: daylightEndHour)
        {
            let nextHour = Date(timeIntervalSince1970: ceil(now.timeIntervalSince1970 / hour) * hour)
            let remainingStart = max(daylightStart, nextHour)
            let daylightHours = hours.filter { $0.time > remainingStart && $0.time <= daylightEnd }
            if Double(daylightHours.count) == max(0, daylightEnd.timeIntervalSince(remainingStart) / hour) {
                result = daylightHours.contains { condition($0) == .unknown } ? .unknown : .none
            } else {
                let dailyCondition = condition(
                    code: day.weatherCode, snowfall: day.snowfallCm,
                    probability: day.precipitationProbabilityPercent,
                    gust: day.windGustMaxMS)
                if day.date > today, let snowEnd, daylightStart >= snowEnd, dailyCondition == .calm {
                    result = .dailyCandidate
                } else {
                    result = dailyCondition == .unknown ? .unknown : .needsReview
                }
            }
        } else {
            result = .unknown
        }
        return Day(forecast: day, windows: windows, status: result)
    }
}
