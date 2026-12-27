import Foundation
import Testing
@testable import YukimiruCore

struct APIContractTests {
    @Test func dashboardUsesSelectedDeviceAndSourceWithoutBulkHistory() async throws {
        let api = contractAPI("dashboard.test")
        let dashboard = try await api.dashboard(source: .measured)

        #expect(dashboard.deviceID == "roof-02")
        #expect(dashboard.source == .measured)
        #expect(dashboard.history.isEmpty)
        #expect(dashboard.sensorStates["ads1115"] == .uncalibrated)
        #expect(dashboard.sensorStates["uart"] == .notConnected)
        let latest = try #require(dashboard.latest)
        #expect(latest.readings["ads1115"]?.values?["rpr_220"]?["volts"]?.number == 0.815)
        #expect(latest.readings["ads1115"]?.values?["rpr_220"]?["valid"]?.number == nil)
        #expect(latest.readings["uart"]?.error == "UART disconnected")
        #expect(latest.readings["uart"]?.values == nil)
        #expect(latest.readings["uart"] == Reading(status: "disconnected", error: "UART disconnected"))
        #expect(latest.readings["ads1115"]?.values?["details"] == .array([.string("rpr_220"), .null, .bool(true)]))
        #expect(
            dashboard.candidates == [
                Candidate(
                    date: "2026-12-21", status: "unavailable", reason: "校正が必要です。",
                    source: "none", uncertainty: "高い"
                )
            ])
    }

    @Test func dashboardRejectsMismatchedSourceOrDevice() async {
        await #expect(throws: YukimiruAPIError.invalidData) {
            try await contractAPI("wrong-source.test").dashboard(source: .measured)
        }
        await #expect(throws: YukimiruAPIError.invalidData) {
            try await contractAPI("wrong-device.test").dashboard(source: .measured)
        }
    }

    @Test func decoderAcceptsRFC3339OffsetsAndPreservesMicroseconds() throws {
        let data = Data(
            #"""
            [
              "2026-12-21T01:00:00Z",
              "2026-12-21T10:00:00+09:00",
              "2026-12-21T01:00:00.123456Z",
              "2026-12-21T10:00:00.123457+09:00"
            ]
            """#.utf8)
        let dates = try YukimiruAPI.decoder().decode([Date].self, from: data)

        #expect(dates[0] == dates[1])
        #expect(abs(dates[2].timeIntervalSince(dates[0]) - 0.123456) < 0.0000002)
        #expect(dates[3] > dates[2])
    }

    @Test func dashboardStalenessUsesTheServerClockAndExplicitStaleFlag() throws {
        let body = ContractFixture.dashboard.replacingOccurrences(
            of: "2026-12-21T01:00:00.123456Z", with: "2026-12-21T01:00:00Z"
        )
        let boundary = body.replacingOccurrences(
            of: "2026-12-21T01:01:00Z", with: "2026-12-21T01:10:00Z"
        )
        let outdated = boundary.replacingOccurrences(
            of: "2026-12-21T01:10:00Z", with: "2026-12-21T01:10:01Z"
        )
        let reportedStale = body.replacingOccurrences(of: #""stale":false"#, with: #""stale":true"#)
        let legacy = body.replacingOccurrences(of: #""server_time":"2026-12-21T01:01:00Z","#, with: "")
        func decode(_ body: String) throws -> Dashboard {
            try YukimiruAPI.decoder().decode(Dashboard.self, from: Data(body.utf8))
        }

        #expect(try !decode(boundary).stale)
        #expect(try decode(outdated).stale)
        #expect(try decode(reportedStale).stale)
        #expect(try !decode(legacy).stale)
        #expect(try decode(ContractFixture.emptyDashboard).stale)
    }

    @Test func weatherKeepsMissingValuesAndSupportsDayOnlyResponses() async throws {
        let dayOnly = try await contractAPI("weather-day-only.test").weather()

        #expect(dayOnly.location == "新潟県長岡市周辺")
        #expect(dayOnly.days.count == 1)
        #expect(dayOnly.days.first?.weatherCode == nil)
        #expect(dayOnly.days.first?.snowfallCm == nil)
        #expect(dayOnly.current == nil)
        #expect(dayOnly.hours.isEmpty)
        #expect(dayOnly.laterHours.isEmpty)

        let hourly = try await contractAPI("weather-hourly.test").weather()
        let expected = WeatherForecast(
            status: .fresh, location: "新潟県長岡市周辺",
            fetchedAt: Date(timeIntervalSince1970: 1_797_814_800),
            days: [WeatherDay(date: "2026-12-21")],
            current: WeatherCurrent(
                time: Date(timeIntervalSince1970: 1_797_814_800), weatherCode: 73, windSpeedMS: 2.5
            ),
            hours: [
                WeatherHour(
                    time: Date(timeIntervalSince1970: 1_797_818_400), weatherCode: 73, snowfallCm: 1.2,
                    precipitationProbabilityPercent: 75
                )
            ],
            laterHours: [
                WeatherHour(
                    time: Date(timeIntervalSince1970: 1_797_904_800), weatherCode: 2, temperatureC: 2.4, snowfallCm: 0,
                    precipitationProbabilityPercent: 15, windGustMS: 3.6
                )
            ]
        )
        #expect(hourly == expected)
    }

    @Test(arguments: ["weather-untrusted.test", "weather-wrong-provider.test", "weather-empty-location.test"])
    func weatherRejectsResponsesOutsideItsContract(_ host: String) async {
        await #expect(throws: YukimiruAPIError.invalidData) {
            try await contractAPI(host).weather()
        }
    }

    @Test func recommendationSendsThresholdAndKeepsSimulationBoundToReplay() async throws {
        let recommendation = try await contractAPI("recommendation.test")
            .snowRemovalRecommendation(source: .simulation, thresholdKg: 2.75)

        #expect(recommendation.status == .candidate)
        #expect(recommendation.candidate?.beforeLimit == true)
        #expect(recommendation.candidate?.score == 0.52)
        #expect(recommendation.latest?.snowMassKg == 0.823)
        #expect(recommendation.latest?.probeTemperatureC == nil)

        await #expect(throws: YukimiruAPIError.invalidData) {
            try await contractAPI("unsafe-recommendation.test")
                .snowRemovalRecommendation(source: .measured)
        }
    }

    @Test func recommendationKeepsReferenceWindowsSeparateFromActionableSlots() async throws {
        let reference = try await contractAPI("reference-window.test").snowRemovalRecommendation(source: .simulation)
        #expect(reference.status == .notReached)
        #expect(reference.candidate == nil)
        #expect(reference.slots.isEmpty)
        let window = try #require(reference.weatherReference)
        #expect(window.end.timeIntervalSince(window.start) == 3_600)

        await #expect(throws: YukimiruAPIError.invalidData) {
            try await contractAPI("invalid-window.test").snowRemovalRecommendation(source: .simulation)
        }
        await #expect(throws: YukimiruAPIError.invalidRequest) {
            try await contractAPI("invalid-window.test").snowRemovalRecommendation(source: .simulation, thresholdKg: 0)
        }
    }

    @Test func historyUsesJSTFiltersAndKeepsExactTimesAcrossPagesAndUpdates() async throws {
        let api = contractAPI("history.test")
        let selection = HistorySelection(
            metricID: "am2302:temperature_c", startDay: "2026-12-21", endDay: "2026-12-22", state: .ok
        )
        let initial = try await api.historyView(source: .simulation, selection: selection)
        let bucket = try #require(initial.buckets.first)
        let first = try #require(initial.records.first)

        #expect(initial.revision == "42")
        #expect(initial.page == 0)
        #expect(HistoryDate.day(first.date) == selection.startDay)
        #expect(bucket.count == 2)
        #expect(bucket.states["missing"] == 1)
        #expect(bucket.points.first?.value == nil)
        #expect(bucket.points.last?.breakBefore == true)

        let page = try await api.historyPage(source: .simulation, selection: selection, page: 1, snapshot: initial)

        #expect(page.page == 1)
        #expect(page.records.first?.value == -1.2)
        #expect(initial.replacingRecords(from: page).buckets.first?.count == 2)

        let updated = try await api.historyView(source: .simulation, selection: selection, previous: initial)
        let newest = try #require(updated.records.first)

        #expect(updated.revision == "43")
        #expect(updated.records.count == 2)
        #expect(newest.date > first.date)
        #expect(updated.records.last?.date == first.date)
        #expect(updated.buckets.map(\.start) == [1797778920])

        let check = try await api.historyCheck(source: .simulation, selection: selection)
        let refreshed = initial.replacingRecords(from: page).updatingFreshness(from: check)
        #expect(check.revision == "43")
        #expect(refreshed.page == 1)
        #expect(refreshed.serverTime > initial.serverTime)
        #expect(refreshed.latestAt == newest.date)
        #expect(refreshed.records.first?.value == -1.2)

        let unchanged = try await api.historyView(source: .simulation, selection: selection, previous: updated)
        #expect(unchanged.records.map(\.date) == updated.records.map(\.date))
        #expect(unchanged.serverTime > updated.serverTime)
    }

    @Test func historyRejectsReversedDateRangesAndInvalidBucketCounts() async {
        let reversed = HistorySelection(metricID: "am2302:temperature_c", startDay: "2026-12-22", endDay: "2026-12-21")
        let api = contractAPI("history-invalid-bucket.test")
        await #expect(throws: YukimiruAPIError.invalidRequest) {
            try await api.historyView(source: .measured, selection: reversed)
        }
        await #expect(throws: YukimiruAPIError.invalidData) {
            try await api.historyView(source: .measured, selection: .init(metricID: "am2302:temperature_c"))
        }
    }

    @Test func successfulHTTPWithInvalidJSONFailsDecoding() async {
        await #expect(throws: YukimiruAPIError.invalidData) {
            try await contractAPI("malformed.test").dashboard(source: .measured)
        }
    }

    @Test func nonSuccessHTTPStatusIsReportedBeforeJSONDecoding() async {
        do {
            _ = try await contractAPI("failure.test").dashboard(source: .measured)
            Issue.record("Expected the 503 response to fail")
        } catch YukimiruAPIError.httpStatus(let status) {
            #expect(status == 503)
        } catch {
            Issue.record("Expected an HTTP error but got \(error)")
        }
    }

    @Test func eventParserEmitsOnlyCompleteRefreshEvents() {
        var parser = RefreshEventParser()

        func refreshCount(_ chunk: String) -> Int {
            chunk.utf8.reduce(into: 0) { count, byte in
                if parser.consume(byte: byte) { count += 1 }
            }
        }

        #expect(refreshCount("\u{FEFF}data: refresh\r\n") == 0)
        #expect(refreshCount("\r\n: heartbeat\n\n") == 1)
        #expect(refreshCount("data: ignored\n\ndata: refresh\ndata: other\n\n") == 0)
        #expect(refreshCount("event: alert\rdata: refresh\r\r") == 0)
        #expect(refreshCount("event: message\rdata:refresh\r\rdata: refresh") == 1)
        #expect(refreshCount("\n\n\n") == 1)
    }
}

private func contractAPI(_ host: String) -> YukimiruAPI {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [ContractURLProtocol.self]
    return YukimiruAPI(
        baseURL: URL(string: "https://\(host)")!,
        deviceID: "roof-02",
        session: URLSession(configuration: configuration)
    )
}

private final class ContractURLProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url, let client else { return }
        let fixture = ContractFixture.response(to: request)
        let response = HTTPURLResponse(
            url: url,
            statusCode: fixture.status,
            httpVersion: nil,
            headerFields: ["Content-Type": "application/json"]
        )!
        client.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client.urlProtocol(self, didLoad: Data(fixture.body.utf8))
        client.urlProtocolDidFinishLoading(self)
    }
}

enum ContractFixture {
    static func response(to request: URLRequest) -> (status: Int, body: String) {
        guard request.httpMethod == "GET",
            let url = request.url,
            let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        else { return (400, "Unexpected request") }

        let query = components.queryItems ?? []
        func matches(_ expected: [String: String]) -> Bool {
            query.count == expected.count
                && expected.allSatisfy { name, value in
                    query.contains(URLQueryItem(name: name, value: value))
                }
        }

        let measured = ["device_id": "roof-02", "source": "measured", "history": "0"]
        let history = [
            "device_id": "roof-02", "source": "simulation", "metric": "am2302:temperature_c",
            "start": "2026-12-21", "end": "2026-12-22", "state": "ok",
        ]
        func matchesHistory(_ additional: [String: String] = [:]) -> Bool {
            matches(history.merging(additional) { _, new in new })
        }
        switch (components.host, components.path) {
        case ("dashboard.test", "/api/v1/dashboard") where matches(measured):
            return (200, dashboard)
        case ("wrong-source.test", "/api/v1/dashboard"):
            return (200, dashboard.replacingOccurrences(of: #""source":"measured""#, with: #""source":"simulation""#))
        case ("wrong-device.test", "/api/v1/dashboard"):
            return (
                200,
                dashboard.replacingOccurrences(of: #""device_id":"roof-02","observed_at""#, with: #""device_id":"roof-03","observed_at""#)
            )
        case ("failure.test", "/api/v1/dashboard"):
            return (503, "<h1>Unavailable</h1>")
        case ("weather-day-only.test", "/api/v1/weather") where query.isEmpty:
            return (200, weather(daysOnly: true))
        case ("weather-hourly.test", "/api/v1/weather") where query.isEmpty:
            return (200, weather(daysOnly: false))
        case ("weather-untrusted.test", "/api/v1/weather"):
            return (200, weather(daysOnly: true).replacingOccurrences(of: "https://open-meteo.com/", with: "https://example.test/"))
        case ("weather-wrong-provider.test", "/api/v1/weather"):
            return (200, weather(daysOnly: true).replacingOccurrences(of: "Open-Meteo", with: "Unknown Weather Provider"))
        case ("weather-empty-location.test", "/api/v1/weather"):
            return (200, weather(daysOnly: true).replacingOccurrences(of: "新潟県長岡市周辺", with: " "))
        case ("recommendation.test", "/api/v1/snow-removal/recommendation")
        where matches(["device_id": "roof-02", "source": "simulation", "threshold_kg": "2.75"]):
            return (200, recommendation)
        case ("unsafe-recommendation.test", "/api/v1/snow-removal/recommendation"):
            return (200, recommendation.replacingOccurrences(of: #""source":"simulation""#, with: #""source":"measured""#))
        case ("reference-window.test", "/api/v1/snow-removal/recommendation"):
            return (200, referenceRecommendation)
        case ("invalid-window.test", "/api/v1/snow-removal/recommendation"):
            return (200, referenceRecommendation.replacingOccurrences(of: "14:00:00+09:00", with: "12:00:00+09:00"))
        case ("malformed.test", "/api/v1/dashboard"):
            return (200, "{")
        case ("history.test", "/api/v1/history/view") where matchesHistory():
            return (200, historyInitial)
        case ("history.test", "/api/v1/history/view")
        where matchesHistory([
            "mode": "page", "page": "1", "snapshot": "42", "anchor": "2026-12-20T15:00:00.123456Z",
        ]):
            return (200, historyPage)
        case ("history.test", "/api/v1/history/view")
        where matchesHistory([
            "since": "42", "step": "120", "known": "2026-12-20T15:00:00.123456Z",
        ]):
            return (200, historyDelta)
        case ("history.test", "/api/v1/history/view") where matchesHistory(["mode": "check"]):
            return (
                200,
                #"""
                {
                  "revision":"43","server_time":"2026-12-21T01:01:03Z","latest_at":"2026-12-20T15:02:00.123457Z"
                }
                """#
            )
        case ("history.test", "/api/v1/history/view")
        where matchesHistory([
            "since": "43", "step": "120", "known": "2026-12-20T15:02:00.123457Z,2026-12-20T15:00:00.123456Z",
        ]):
            return (200, #"{"revision":"43","server_time":"2026-12-21T01:01:04Z","unchanged":true}"#)
        case ("history-invalid-bucket.test", "/api/v1/history/view"):
            return (
                200, historyInitial.replacingOccurrences(of: #""states":{"missing":1,"ok":1}"#, with: #""states":{"missing":3,"ok":1}"#)
            )
        default:
            return (400, "Unexpected path or query")
        }
    }

    static let dashboard = #"""
        {
          "device_id":"roof-02",
          "source":"measured",
          "server_time":"2026-12-21T01:01:00Z",
          "latest":{
            "device_id":"roof-02","observed_at":"2026-12-21T01:00:00.123456Z",
            "source":"measured",
            "readings":{
              "ads1115":{
                "status":"uncalibrated",
                "values":{"rpr_220":{"volts":0.815,"valid":true},"details":["rpr_220",null,true]}
              },
              "uart":{"status":"disconnected","error":"UART disconnected"}
            }
          },
          "history":[],
          "stale":false,
          "sensor_states":{"ads1115":"uncalibrated","uart":"not_connected"},
          "candidates":[{
            "date":"2026-12-21","status":"unavailable","reason":"校正が必要です。",
            "source":"none","uncertainty":"高い"
          }]
        }
        """#

    static let emptyDashboard = #"""
        {
          "device_id":"roof-02","source":"measured","server_time":"2026-12-21T01:01:00Z",
          "latest":null,"history":[],"stale":false,"sensor_states":{},"candidates":[]
        }
        """#

    static let historyInitial = #"""
        {
          "revision":"42","server_time":"2026-12-21T01:01:00Z","reset":true,"step":120,
          "anchor":"2026-12-20T15:00:00.123456Z","latest_at":"2026-12-20T15:00:00.123456Z",
          "buckets":[{
            "start":1797778800,"count":2,"valid":1,"states":{"missing":1,"ok":1},
            "points":[
              {"date":"2026-12-20T15:00:00Z","value":null,"break_before":true},
              {"date":"2026-12-20T15:00:00.123456Z","value":-1.0,"break_before":true}
            ]
          }],
          "records":[{"date":"2026-12-20T15:00:00.123456Z","value":-1.0,"state":"ok"}],"page":0
        }
        """#

    static let historyPage = #"""
        {
          "revision":"42","server_time":"2026-12-21T01:01:01Z","latest_at":"2026-12-20T15:00:00.123456Z",
          "records":[{"date":"2026-12-20T15:00:00.123455Z","value":-1.2,"state":"ok"}],"page":1
        }
        """#

    static let historyDelta = #"""
        {
          "revision":"43","server_time":"2026-12-21T01:01:02Z","reset":false,"step":120,
          "anchor":"2026-12-20T15:02:00.123457Z","latest_at":"2026-12-20T15:02:00.123457Z",
          "buckets":[
            {"start":1797778800,"count":0,"valid":0,"states":{},"points":[]},
            {"start":1797778920,"count":1,"valid":1,"states":{"ok":1},"points":[
              {"date":"2026-12-20T15:02:00.123457Z","value":-0.9}
            ]}
          ],
          "records":[{"date":"2026-12-20T15:02:00.123457Z","value":-0.9,"state":"ok"}],
          "record_dates":["2026-12-20T15:02:00.123457Z","2026-12-20T15:00:00.123456Z"],"page":0
        }
        """#

    static func weather(daysOnly: Bool) -> String {
        let base = #"""
              "status":"fresh","location":"新潟県長岡市周辺","provider":"Open-Meteo",
              "source_url":"https://open-meteo.com/","fetched_at":"2026-12-21T01:00:00Z",
              "days":[{
                "date":"2026-12-21","weather_code":null,
                "temperature_min_c":null,"temperature_max_c":null,"snowfall_cm":null,
                "precipitation_probability_percent":null,"wind_gust_max_m_s":null
              }]
            """#
        guard !daysOnly else { return "{\(base)}" }
        let hourly = #"""
              "current":{
                "time":"2026-12-21T10:00:00+09:00","weather_code":73,
                "temperature_c":null,"wind_speed_m_s":2.5,"wind_gust_m_s":null
              },
              "hours":[{
                "time":"2026-12-21T11:00:00+09:00","weather_code":73,"temperature_c":null,
                "snowfall_cm":1.2,"precipitation_probability_percent":75,"wind_gust_m_s":null
              }],
              "later_hours":[{
                "time":"2026-12-22T11:00:00+09:00","weather_code":2,"temperature_c":2.4,
                "snowfall_cm":0,"precipitation_probability_percent":15,"wind_gust_m_s":3.6
              }]
            """#
        return "{\(base),\(hourly)}"
    }

    static let recommendation = #"""
        {
          "as_of":"2026-12-21T01:00:00.123456Z",
          "source":"simulation",
          "model_source":"simulation",
          "uncertainty":"unvalidated_on_real_snow",
          "status":"candidate",
          "reason":null,
          "candidate":{
            "start":"2026-12-21T13:00:00+09:00","end":"2026-12-21T14:00:00+09:00",
            "score":0.52,"before_limit":true,"gust":3.1,"precipitation":10
          },
          "weather_reference":null,
          "slots":[{
            "start":"2026-12-21T13:00:00+09:00","end":"2026-12-21T14:00:00+09:00",
            "score":0.52,"before_limit":true,"gust":3.1,"precipitation":10
          }],
          "latest":{
            "observed_at":"2026-12-21T01:00:00.123456Z","snow_mass_kg":0.823,
            "distance_cm":88.55,"probe_temperature_c":null,"air_temperature_c":-4.52,
            "humidity_percent":69.8
          }
        }
        """#

    static let referenceRecommendation = #"""
        {
          "source":"simulation","model_source":"simulation",
          "uncertainty":"unvalidated_on_real_snow","status":"not_reached",
          "weather_reference":{"start":"2026-12-21T13:00:00+09:00","end":"2026-12-21T14:00:00+09:00"},
          "slots":[]
        }
        """#
}
