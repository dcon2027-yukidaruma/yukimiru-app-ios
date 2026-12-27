import Foundation

public enum DemoMode: String, CaseIterable, Sendable {
    case sample
    case playback

    public var title: String {
        switch self {
        case .sample: "サンプルデータ"
        case .playback: "再生データ"
        }
    }
}

public enum DemoData {
    public static let deviceID = "demo-roof"
    public static let roofReferenceDistanceCM = 150.0
    public static let sessionDate = Date()
    public static let sessionDashboard = dashboard(now: sessionDate)

    private static let hour: TimeInterval = 3_600
    private static let day: TimeInterval = 24 * hour
    private static let jstOffset: TimeInterval = 9 * hour

    public static func dashboard(now: Date = .now) -> Dashboard {
        let history = (0...48).map { index in
            let step = Double(index)
            let depth = 24 + step / 2
            return Sample(
                deviceID: deviceID,
                observedAt: now.addingTimeInterval(-Double(48 - index) * hour / 2),
                source: .simulation,
                readings: [
                    "am2302": Reading(
                        status: "ok",
                        values: [
                            "temperature_c": .number(-2 + sin(step / 5) * 2),
                            "humidity_percent": .number(82 + cos(step / 6) * 5),
                        ]),
                    "ds18b20": Reading(
                        status: "ok",
                        values: [
                            "temperature_c": .number(-1.8 + sin(step / 7))
                        ]),
                    "hc_sr04": Reading(
                        status: "ok",
                        values: [
                            "distance_cm": .number(roofReferenceDistanceCM - depth)
                        ]),
                    "hx711_10kg": Reading(
                        status: "ok",
                        values: [
                            "load_kg": .number((depth * 10).rounded() / 100)
                        ]),
                    "hx711_5kg": Reading(
                        status: "ok",
                        values: [
                            "load_kg": .number((depth * 5).rounded() / 100)
                        ]),
                    "uart": Reading(
                        status: "ok",
                        values: [
                            "distance_mm": .number(1_200 - step * 5)
                        ]),
                    "ads1115": Reading(
                        status: "ok",
                        values: [
                            "bend_1": .object(["volts": .number(1.25 + step * 0.008)]),
                            "bend_2": .object(["volts": .number(1.08 + step * 0.006)]),
                            "rpr_220": .object(["volts": .number(2.1 + step * 0.009)]),
                        ]),
                ]
            )
        }
        let sensorStates = history.last?.readings.mapValues { _ in SensorState.ok } ?? [:]
        return Dashboard(
            deviceID: deviceID,
            source: .simulation,
            latest: history.last,
            history: history,
            stale: false,
            serverTime: now,
            sensorStates: sensorStates
        )
    }

    public static func weather(now: Date = .now) -> WeatherForecast {
        let currentTime = now.timeIntervalSince1970
        let firstHour = floor(currentTime / hour) * hour
        let today = floor((currentTime + jstOffset) / day) * day - jstOffset
        let dateFormat = Date.ISO8601FormatStyle(
            dateSeparator: .dash,
            timeZone: TimeZone(secondsFromGMT: Int(jstOffset)) ?? .gmt
        ).year().month().day()
        var futureHours: [WeatherHour] = []
        var days: [WeatherDay] = []

        for dayIndex in 0..<7 {
            let start = today + Double(dayIndex) * day
            var dailySnowfall = 0.0
            var snowyHourCount = 0
            for hourIndex in 0..<24 {
                let time = start + Double(hourIndex) * hour
                let snow = snowfall(dayIndex: dayIndex, hourIndex: hourIndex, time: time, firstHour: firstHour)
                let snowy = snow > 0
                dailySnowfall += snow
                if snowy { snowyHourCount += 1 }

                let end = time + hour
                guard end > currentTime else { continue }
                futureHours.append(
                    WeatherHour(
                        time: Date(timeIntervalSince1970: end),
                        weatherCode: snowy ? 73 : 2,
                        temperatureC: snowy ? -2 : 1,
                        snowfallCm: snow,
                        precipitationProbabilityPercent: snowy ? 85 : 10,
                        windGustMS: snowy ? 6.2 : 3.4
                    ))
            }

            let snowy = snowyHourCount > 0
            days.append(
                WeatherDay(
                    date: Date(timeIntervalSince1970: start).formatted(dateFormat),
                    weatherCode: snowy ? 73 : 2,
                    temperatureMinC: snowy ? -2 : 1,
                    temperatureMaxC: snowyHourCount == 24 ? -2 : 1,
                    snowfallCm: (dailySnowfall * 10).rounded() / 10,
                    precipitationProbabilityPercent: snowy ? 85 : 10,
                    windGustMaxMS: snowy ? 6.2 : 3.4
                ))
        }

        return WeatherForecast(
            status: .fresh,
            location: "新潟県長岡市周辺",
            provider: "サンプルデータ",
            days: days,
            hours: Array(futureHours.prefix(24)),
            laterHours: Array(futureHours.dropFirst(24))
        )
    }

    private static func snowfall(
        dayIndex: Int,
        hourIndex: Int,
        time: TimeInterval,
        firstHour: TimeInterval
    ) -> Double {
        if time >= firstHour && time < firstHour + 3 * hour { return 1.2 }
        if dayIndex == 3 && hourIndex < 6 { return 0.8 }
        if dayIndex == 5 && (6..<10).contains(hourIndex) { return 1 }
        return 0
    }
}
