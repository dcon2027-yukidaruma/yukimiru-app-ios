import Foundation
import XCTest
@testable import YukimiruCore

final class DemoDataTests: XCTestCase {
    func testSampleDashboardShowsACalibratedDayOfAccumulatingSnow() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let dashboard = DemoData.dashboard(now: now)
        let first = try XCTUnwrap(dashboard.history.first)
        let latest = try XCTUnwrap(dashboard.latest)

        XCTAssertEqual(dashboard.deviceID, DemoData.deviceID)
        XCTAssertEqual(dashboard.source, .simulation)
        XCTAssertEqual(dashboard.serverTime, now)
        XCTAssertFalse(dashboard.stale)
        XCTAssertEqual(dashboard.history.count, 49)
        XCTAssertEqual(dashboard.sensorStates.count, 7)
        XCTAssertTrue(dashboard.sensorStates.values.allSatisfy { $0 == .ok })
        XCTAssertEqual(first.observedAt, now.addingTimeInterval(-86_400))
        XCTAssertEqual(latest.observedAt, now)

        guard case let .number(firstDistance) = first.readings["hc_sr04"]?.values?["distance_cm"],
              case let .number(latestDistance) = latest.readings["hc_sr04"]?.values?["distance_cm"],
              case let .number(load) = latest.readings["hx711_10kg"]?.values?["load_kg"]
        else { return XCTFail("Sample dashboard is missing calibrated readings") }
        XCTAssertEqual(DemoData.roofReferenceDistanceCM - firstDistance, 24)
        XCTAssertEqual(DemoData.roofReferenceDistanceCM - latestDistance, 48)
        XCTAssertEqual(load, 4.8)
    }

    func testSampleForecastUsesJapaneseDatesAndSpansMidnight() throws {
        let now = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-27T14:30:00Z"))
        let forecast = DemoData.weather(now: now)
        let lastNearTermTime = try XCTUnwrap(forecast.hours.last?.time)
        let firstLaterTime = try XCTUnwrap(forecast.laterHours.first?.time)

        XCTAssertEqual(forecast.status, .fresh)
        XCTAssertEqual(forecast.days.count, 7)
        XCTAssertEqual(forecast.days.first?.date, "2026-12-27")
        XCTAssertEqual(forecast.days[1].date, "2026-12-28")
        XCTAssertEqual(forecast.days.first?.snowfallCm, 1.2)
        XCTAssertEqual(forecast.days[1].snowfallCm, 2.4)
        XCTAssertEqual(forecast.days[3].snowfallCm, 4.8)
        XCTAssertEqual(forecast.days[5].snowfallCm, 4)
        XCTAssertEqual(forecast.hours.count, 24)
        XCTAssertEqual(forecast.hours.first?.time, now.addingTimeInterval(1_800))
        XCTAssertEqual(forecast.hours.prefix(4).map(\.snowfallCm), [1.2, 1.2, 1.2, 0])
        XCTAssertEqual(firstLaterTime.timeIntervalSince(lastNearTermTime), 3_600)

        let outlook = WeatherOutlook(forecast: forecast, now: now, range: .next24Hours)
        let nextSnow = try XCTUnwrap(outlook.nextSnow)
        let window = try XCTUnwrap(outlook.windows.first)
        XCTAssertEqual(try XCTUnwrap(nextSnow.snowfall), 3.6, accuracy: 0.0001)
        XCTAssertEqual(window.localDate, "2026-12-28")
        XCTAssertEqual(window.start.timeIntervalSince(now), 34_200)
        XCTAssertEqual(window.end.timeIntervalSince(window.start), 21_600)
    }

    func testSampleDashboardAndForecastUseTheSameSessionClock() {
        XCTAssertEqual(DemoData.sessionDashboard.latest?.observedAt, DemoData.sessionDate)
        XCTAssertEqual(DemoData.sessionDashboard.serverTime, DemoData.sessionDate)
        XCTAssertEqual(DemoMode.sample.title, "サンプルデータ")
        XCTAssertEqual(DemoMode.playback.title, "再生データ")
    }
}
