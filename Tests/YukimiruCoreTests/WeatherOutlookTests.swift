import Foundation
import XCTest
@testable import YukimiruCore

final class WeatherOutlookTests: XCTestCase {
    func testHoursGroupIntoThreeHourBarsAndRemainUnknownWhenSnowAmountIsMissing() throws {
        let now = try jst("2026-12-27", hour: 8)
        let forecast = WeatherForecast(
            status: .fresh, location: "長岡市", days: [],
            hours: [
                hour(now, offset: 1, snowfall: nil), hour(now, offset: 2, snowfall: 1.2),
                hour(now, offset: 3, snowfall: 0), hour(now, offset: 4, snowfall: 0),
            ]
        )
        let outlook = WeatherOutlook(forecast: forecast, now: now, range: .next24Hours)

        XCTAssertEqual(outlook.periods.count, 2)
        XCTAssertNil(outlook.hourlyTotal?.snowfall)
        XCTAssertNil(outlook.periods[0].snowfall)
        XCTAssertEqual(outlook.periods[1].snowfall, 0)
        XCTAssertEqual(outlook.nextSnow?.snowfall, 1.2)
        XCTAssertTrue(outlook.snowUncertain)
        XCTAssertTrue(outlook.incomplete)
        XCTAssertEqual(outlook.windows.count, 1)
        XCTAssertEqual(outlook.windows.first?.start, try jst("2026-12-27", hour: 10))
        XCTAssertEqual(outlook.windows.first?.end, try jst("2026-12-27", hour: 12))
    }

    func testDailyOnlyForecastWaitsForLaterDayAfterSnow() throws {
        let now = try jst("2026-12-27", hour: 4)
        let forecast = WeatherForecast(
            status: .fresh, location: "長岡市",
            days: [
                day("2026-12-27", snowfall: 0), day("2026-12-28", snowfall: 2.5),
                day("2026-12-29", snowfall: 0), day("2026-12-30", snowfall: nil),
            ]
        )
        let outlook = WeatherOutlook(forecast: forecast, now: now, range: .next7Days)

        XCTAssertNil(outlook.hourlyTotal)
        XCTAssertNil(outlook.dailyTotal)
        XCTAssertNil(outlook.nextSnow)
        XCTAssertEqual(outlook.nextSnowDay?.date, "2026-12-28")
        XCTAssertFalse(outlook.snowUncertain)
        XCTAssertEqual(outlook.nextDay?.forecast.date, "2026-12-29")
        XCTAssertEqual(outlook.days.map(\.status), [.needsReview, .needsReview, .dailyCandidate, .unknown])
    }

    func testStaleForecastKeepsSnowButSuppressesCandidates() throws {
        let now = try jst("2026-12-27", hour: 8)
        let forecast = WeatherForecast(
            status: .stale, location: "長岡市",
            days: [day("2026-12-27", snowfall: 1), day("2026-12-28", snowfall: 0)],
            hours: [hour(now, offset: 1, snowfall: 1), hour(now, offset: 2, snowfall: 0)]
        )
        let outlook = WeatherOutlook(forecast: forecast, now: now, range: .next7Days)

        XCTAssertEqual(outlook.dailyTotal, 1)
        XCTAssertEqual(outlook.nextSnow?.snowfall, 1)
        XCTAssertTrue(outlook.windows.isEmpty)
        XCTAssertNil(outlook.nextDay)
        XCTAssertEqual(outlook.days.map(\.status), [.waitingForUpdate, .waitingForUpdate])
    }

    func testFirstSnowContinuationPast24HourBoundaryIsReported() throws {
        let now = try jst("2026-12-27", hour: 9)
        let hours = (1...24).map { hour(now, offset: $0, snowfall: $0 == 24 ? 1 : 0) }
        let forecast = WeatherForecast(
            status: .fresh, location: "長岡市", days: [], hours: hours,
            laterHours: [hour(now, offset: 25, snowfall: 1.5)]
        )
        let outlook = WeatherOutlook(forecast: forecast, now: now, range: .next24Hours)

        XCTAssertEqual(outlook.periods.count, 8)
        XCTAssertEqual(outlook.hourlyTotal?.snowfall, 1)
        XCTAssertTrue(outlook.continues)
        XCTAssertTrue(outlook.windows.isEmpty)
    }

    func testCompleteDaylightForecastDistinguishesCalmUnsafeAndUncertainHours() throws {
        let now = try jst("2026-12-27", hour: 7)
        let daylightStart = try jst("2026-12-27", hour: 9)
        let daylightEnd = try jst("2026-12-27", hour: 15)

        let cases: [(gust: Double?, status: WeatherOutlook.Day.Status)] = [
            (4.9, .candidate),
            (5, .none),
            (nil, .unknown),
        ]
        for (gust, status) in cases {
            let daylight = (1...6).map { offset in
                WeatherHour(
                    time: daylightStart.addingTimeInterval(Double(offset) * 3600), weatherCode: 3,
                    snowfallCm: 0, precipitationProbabilityPercent: 20, windGustMS: gust)
            }
            let forecast = WeatherForecast(
                status: .fresh, location: "長岡市",
                days: [day("2026-12-26", snowfall: 1.5), day("2026-12-27", snowfall: 1)],
                hours: [hour(now, offset: 1, snowfall: 1)] + daylight
            )
            let outlook = WeatherOutlook(forecast: forecast, now: now, range: .next7Days)
            XCTAssertEqual(outlook.days.map(\.status), [status])
            XCTAssertEqual(outlook.dailyTotal, 1, "Yesterday's snowfall must not be included")
            XCTAssertEqual(outlook.days.first?.isCandidate, status == .candidate)
            if status == .candidate {
                XCTAssertEqual(outlook.windows.count, 1)
                XCTAssertEqual(outlook.windows.first?.start, daylightStart)
                XCTAssertEqual(outlook.windows.first?.end, daylightEnd)
            } else {
                XCTAssertTrue(outlook.windows.isEmpty)
            }
        }
    }

    private func jst(_ date: String, hour: Int) throws -> Date {
        try XCTUnwrap(WeatherOutlook.localTime(date, hour: hour))
    }

    private func hour(_ anchor: Date, offset: Int, snowfall: Double?) -> WeatherHour {
        let snow = (snowfall ?? 0) > 0
        return WeatherHour(
            time: anchor.addingTimeInterval(Double(offset) * 3_600), weatherCode: snow ? 73 : 2,
            snowfallCm: snowfall, precipitationProbabilityPercent: snow ? 80 : 10, windGustMS: 2
        )
    }

    private func day(_ date: String, snowfall: Double?) -> WeatherDay {
        WeatherDay(
            date: date, weatherCode: snowfall == 0 ? 2 : 73, snowfallCm: snowfall,
            precipitationProbabilityPercent: 10, windGustMaxMS: 2)
    }
}
