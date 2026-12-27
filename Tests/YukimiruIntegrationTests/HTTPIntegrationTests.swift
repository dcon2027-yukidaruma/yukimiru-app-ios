import Foundation
import Testing
@testable import YukimiruCore

struct HTTPIntegrationTests {
    @Test(.timeLimit(.minutes(1)))
    func eventsDispatchOneCompleteRefreshOverHTTP() async throws {
        let fixture = try await LoopbackHTTPFixture.start { request in
            guard request.url.path == "/api/v1/events",
                request.query == ["device_id": "roof-02", "source": "simulation"],
                request.headers["accept"] == "text/event-stream"
            else {
                return .init(body: "Unexpected event subscription", status: 400)
            }
            let oversized = String(repeating: "x", count: 4_100)
            return .init(
                body: "\u{FEFF}: heartbeat\r\n\r\ndata: \(oversized)\n\ndata: refresh\n\ndata: refresh",
                contentType: "text/event-stream; charset=utf-8"
            )
        }

        try await fixture.withClient { api in
            var refreshes = 0
            for try await _ in api.events(source: .simulation) { refreshes += 1 }
            #expect(refreshes == 1)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func eventsRejectAnHTTPResponseThatIsNotAStream() async throws {
        let fixture = try await LoopbackHTTPFixture.start { _ in
            .init(body: #"{ "message": "maintenance" }"#)
        }
        await fixture.withClient { api in
            await #expect(throws: YukimiruAPIError.invalidResponse) {
                for try await _ in api.events(source: .measured) {}
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func legacyHistoryFollowsCursorAndKeepsFirstPageClock() async throws {
        let fixture = try await LoopbackHTTPFixture.start { request in
            guard request.url.path == "/api/v1/history" else { return .init(body: "Wrong endpoint", status: 400) }
            var query = ["device_id": "roof-02", "source": "measured", "start": "2026-12-21", "end": "2026-12-21"]
            if request.query == query {
                return .init(
                    body: IntegrationFixture.legacyPage(timestamp: IntegrationFixture.latest, next: "next+page=="),
                    headers: ["X-Server-Time": "2026-12-21T00:01:00.123456Z"]
                )
            }
            query["cursor"] = "next+page=="
            if request.query == query {
                return .init(
                    body: IntegrationFixture.legacyPage(timestamp: "2026-12-20T15:05:00Z", next: nil),
                    headers: ["X-Server-Time": "2026-12-21T00:30:00Z"]
                )
            }
            return .init(body: "Unexpected legacy history request", status: 400)
        }

        try await fixture.withClient { api in
            let starter = LegacyFirstPage()
            let selection = HistorySelection(metricID: "am2302:temperature_c", startDay: "2026-12-21", endDay: "2026-12-21", state: .ok)
            let result = try await api.legacyHistory(source: .measured, selection: selection) { await starter.append($0) }
            let partials = await starter.snapshots
            let partial = try #require(partials.first)
            #expect(partials.count == 1)
            #expect(partial.isPartial)
            #expect(!result.isPartial)
            #expect(result.samples.count == 2)
            #expect(partial.samples == Array(result.samples.prefix(1)))
            #expect(result.latestAt == result.samples.first?.observedAt)
            #expect(result.serverTime == partial.serverTime)
            let expectedClock = try Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse("2026-12-21T00:01:00.123456Z")
            #expect(result.serverTime == expectedClock)
            let first = try #require(result.samples.last)
            #expect(HistoryDate.timestamp(first.observedAt) == "2026/12/21 00:05:00")
            #expect(HistoryDate.pickerLabel(first.observedAt) == "2026/12/21（月）")
            #expect(HistoryDate.contains(first.observedAt, startDay: "2026-12-21", endDay: "2026-12-21"))
            #expect(!HistoryDate.contains(first.observedAt, startDay: nil, endDay: "2026-12-20"))
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func legacyUsesUnboundedDashboardWhenHistoryEndpointIsUnavailable() async throws {
        let fixture = try await LoopbackHTTPFixture.start { request in
            let query = ["device_id": "roof-02", "source": "measured"]
            switch (request.url.path, request.query) {
            case ("/api/v1/history", query):
                return .init(body: "Old server", status: 404)
            case ("/api/v1/dashboard", query):
                let dashboard = ContractFixture.dashboard.replacingOccurrences(
                    of: #""history":[]"#,
                    with: #""history":[\#(IntegrationFixture.sample(timestamp: IntegrationFixture.latest))]"#
                )
                return .init(body: dashboard)
            default:
                return .init(body: "Unexpected fallback request", status: 400)
            }
        }

        try await fixture.withClient { api in
            let snapshot = try await api.legacyHistory(source: .measured, selection: .init(metricID: "am2302:temperature_c"))
            #expect(!snapshot.isPartial)
            #expect(snapshot.samples.count == 1)
            #expect(snapshot.samples.first?.readings["am2302"]?.values?["temperature_c"]?.number == -2)
            #expect(snapshot.latestAt != nil)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func legacyRejectsRepeatingCursorBeforeItCanLoop() async throws {
        let fixture = try await LoopbackHTTPFixture.start { request in
            guard request.url.path == "/api/v1/history" else { return .init(body: "Wrong endpoint", status: 400) }
            return .init(body: IntegrationFixture.legacyPage(timestamp: IntegrationFixture.latest, next: "repeated"))
        }
        await fixture.withClient { api in
            await #expect(throws: YukimiruAPIError.invalidData) {
                try await api.legacyHistory(source: .measured, selection: .init(metricID: "am2302:temperature_c"))
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func legacyReadsHTTPDateWhenServerClockHeaderIsAbsent() async throws {
        let fixture = try await LoopbackHTTPFixture.start { _ in
            .init(
                body: IntegrationFixture.legacyPage(timestamp: IntegrationFixture.latest, next: nil),
                headers: ["Date": "Mon, 21 Dec 2026 00:05:00 GMT"]
            )
        }
        try await fixture.withClient { api in
            let snapshot = try await api.legacyHistory(source: .measured, selection: .init(metricID: "am2302:temperature_c"))
            let expectedClock = try Date.ISO8601FormatStyle().parse("2026-12-21T00:05:00Z")
            #expect(snapshot.serverTime == expectedClock)
        }
    }
}

private actor LegacyFirstPage {
    private(set) var snapshots: [HistoryLegacySnapshot] = []
    func append(_ snapshot: HistoryLegacySnapshot) { snapshots.append(snapshot) }
}

private enum IntegrationFixture {
    static let latest = "2026-12-20T15:10:00Z"

    static func sample(timestamp: String) -> String {
        #"""
        {
          "device_id":"roof-02","observed_at":"\#(timestamp)","source":"measured",
          "readings":{"am2302":{"status":"ok","values":{"temperature_c":-2,"humidity":76}}}
        }
        """#
    }

    static func legacyPage(timestamp: String, next: String?) -> String {
        let cursor = next.map { "\"\($0)\"" } ?? "null"
        return #"""
            {
              "samples":[\#(sample(timestamp: timestamp))],
              "latest":\#(sample(timestamp: latest)),"next":\#(cursor)
            }
            """#
    }
}
