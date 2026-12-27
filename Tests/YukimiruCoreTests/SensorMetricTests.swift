import Foundation
import XCTest
@testable import YukimiruCore

final class SensorMetricTests: XCTestCase {
    func testDistanceRejectsFractionalAndOutOfRangeMeasurements() throws {
        let distance = try XCTUnwrap(SensorCatalog.metrics(for: .measured).first { $0.id == "uart:distance_mm" })
        XCTAssertEqual(distance.value(in: distanceSample(status: "ok", value: 20)), 20)
        XCTAssertEqual(distance.value(in: distanceSample(status: "ok", value: 3000)), 3000)
        XCTAssertNil(distance.value(in: distanceSample(status: "ok", value: 20.5)))
        XCTAssertNil(distance.value(in: distanceSample(status: "ok", value: 19)))
        XCTAssertNil(distance.value(in: distanceSample(status: "read_error", value: 20)))
        XCTAssertNil(distance.value(in: nil))

        XCTAssertEqual(distance.formatted(1234), "1,234")
        XCTAssertEqual(distance.formatted(nil), "―")
        XCTAssertEqual(distance.formatted(.infinity), "―")
    }

    func testHistoryDistinguishesMissingDisconnectedUncalibratedAndFailedSensors() throws {
        let distance = try XCTUnwrap(SensorCatalog.metrics(for: .measured).first { $0.id == "uart:distance_mm" })
        let cases: [(status: String?, value: Double?, state: SensorState)] = [
            (nil, nil, .missing),
            ("missing", 250, .missing),
            ("disconnected", 250, .notConnected),
            ("not_connected", nil, .notConnected),
            ("read_error", 250, .readError),
            ("ok", nil, .missing),
            ("ok", 250, .uncalibrated),
            ("uncalibrated", 250, .uncalibrated),
        ]
        for item in cases {
            let sample = distanceSample(status: item.status, value: item.value)
            XCTAssertEqual(distance.state(in: sample), item.state, "Unexpected history state for \(item.status ?? "absent")")
        }
        XCTAssertEqual(distance.state(in: distanceSample(status: "ok", value: 250), demo: true), .ok)
        XCTAssertEqual(distance.state(in: distanceSample(status: "uncalibrated", value: 250), demo: true), .uncalibrated)
    }

    func testDashboardKeepsReportedFailuresAndSuppressesInvalidSuccessValues() {
        let sample = distanceSample(status: "ok", value: 19)
        let reportedOK = Dashboard(
            deviceID: "roof-01", source: .measured, latest: sample, stale: false,
            sensorStates: ["uart": .ok])
        let reportedFailure = Dashboard(
            deviceID: "roof-01", source: .measured, latest: sample, stale: false,
            sensorStates: ["uart": .notConnected])
        XCTAssertEqual(SensorCatalog.sensorState(reportedOK, sensorID: "uart"), .missing)
        XCTAssertEqual(SensorCatalog.sensorState(reportedFailure, sensorID: "uart"), .notConnected)
        XCTAssertEqual(SensorCatalog.sensorState(reportedOK, sensorID: "ds18b20"), .missing)
        XCTAssertEqual(SensorCatalog.sensorState(nil, sensorID: "uart"), .missing)
    }

    func testSensorDiagnosticsUseReadableStatusesAndUARTMessages() {
        XCTAssertEqual(SensorState.allCases.map(\.title), ["正常", "未校正", "未接続", "取得エラー", "欠測"])
        XCTAssertEqual(SensorState.allCases.filter(\.showsValue), [.ok, .uncalibrated])

        let cases = [
            ("no complete SEN0598 frame after retry", "センサーから正常な応答がありません。"),
            ("SEN0598 frame header mismatch", "センサーから受信したデータに異常があります。"),
            ("SEN0598 checksum mismatch", "センサーから受信したデータに異常があります。"),
            ("SEN0598 distance out of range: 19", "測定距離がセンサーの測定範囲外です。"),
            ("UART disconnected", "センサーと通信できません。"),
            ("unknown UART error", "センサーの計測値を取得できませんでした。"),
        ]
        for (error, message) in cases {
            XCTAssertEqual(SensorCatalog.errorMessage(error, sensorID: "uart"), message)
        }
        XCTAssertEqual(SensorCatalog.errorMessage("timeout", sensorID: "ds18b20"), "timeout")
    }

    private func distanceSample(status: String?, value: Double?) -> Sample {
        let readings: [String: Reading] =
            status.map { status in
                ["uart": Reading(status: status, values: value.map { ["distance_mm": .number($0)] })]
            } ?? [:]
        return Sample(
            deviceID: "roof-01", observedAt: Date(timeIntervalSince1970: 1_800_000_000),
            source: .measured, readings: readings
        )
    }
}
