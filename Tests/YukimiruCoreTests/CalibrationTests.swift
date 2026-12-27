import Foundation
import XCTest
@testable import YukimiruCore

final class CalibrationTests: XCTestCase {
    private let observedAt = Date(timeIntervalSince1970: 1_800_000_000)

    func testMeasurementClockUsesFreshServerTimeWithoutRewindingForDelayedResponses() {
        var clock = MeasurementClock()
        let localBeforeReading = Date.now
        XCTAssertGreaterThanOrEqual(clock.now, localBeforeReading)

        let reference = localBeforeReading.addingTimeInterval(3600)
        clock.record(serverTime: reference)
        let first = clock.now
        XCTAssertGreaterThanOrEqual(first, reference)
        clock.record(serverTime: reference - 60)
        clock.record(serverTime: nil)
        XCTAssertGreaterThanOrEqual(clock.now, first)

        clock.record(serverTime: reference + 60)
        XCTAssertGreaterThanOrEqual(clock.now, reference + 60)
    }

    func testRoofEstimateUsesLatestValidMatchingMeasurement() throws {
        let dashboard = makeDashboard()
        let settings = try XCTUnwrap(SnowDepthCalibration(source: .measured, referenceDistanceCm: 150, calibratedAt: observedAt))
        XCTAssertEqual(
            SnowDepthResult.estimate(dashboard: dashboard, calibration: settings),
            SnowDepthResult(status: .available, depthCm: 24.99, distanceCm: 125.01))
        XCTAssertEqual(SnowDepthResult.estimate(dashboard: dashboard, calibration: settings, disconnected: true).status, .stale)
        XCTAssertEqual(SnowDepthResult.estimate(dashboard: makeDashboard(stale: true), calibration: settings).status, .stale)
        XCTAssertEqual(SnowDepthResult.estimate(dashboard: makeDashboard(distance: 151), calibration: settings).status, .outOfRange)
        XCTAssertEqual(SnowDepthResult.estimate(dashboard: makeDashboard(distance: 401), calibration: settings).status, .unavailable)
        XCTAssertEqual(SnowDepthResult.estimate(dashboard: makeDashboard(source: .simulation), calibration: settings).status, .unconfigured)
        XCTAssertEqual(
            SnowDepthResult.estimate(dashboard: makeDashboard(serverTime: observedAt - 1), calibration: settings).status, .unavailable)
    }

    func testRoofConfigurationRequiresNewMeasurementAndValidDistance() throws {
        XCTAssertNil(SnowDepthCalibration(source: .measured, referenceDistanceCm: 2))
        XCTAssertNil(SnowDepthCalibration(source: .measured, referenceDistanceCm: 400.01))
        XCTAssertNil(SnowDepthCalibration(source: .measured, referenceDistanceCm: .nan))
        let settings = try XCTUnwrap(SnowDepthCalibration(source: .measured, referenceDistanceCm: 400, calibratedAt: observedAt + 1))
        let dashboard = makeDashboard(serverTime: observedAt + 2)
        XCTAssertEqual(SnowDepthResult.estimate(dashboard: dashboard, calibration: settings).status, .awaitingReading)
        XCTAssertEqual(SnowDepthResult.estimate(dashboard: makeDashboard(), calibration: settings).status, .unconfigured)
    }

    func testRoofUsesConfiguredStateWhenThereIsNoMeasurement() throws {
        let empty = Dashboard(deviceID: "roof-01", source: .measured, latest: nil, stale: false, sensorStates: [:])
        let settings = try XCTUnwrap(
            SnowDepthCalibration(
                source: .measured, referenceDistanceCm: 150, calibratedAt: observedAt
            ))
        XCTAssertEqual(SnowDepthResult.estimate(dashboard: empty, calibration: nil).status, .unconfigured)
        XCTAssertEqual(SnowDepthResult.estimate(dashboard: empty, calibration: settings).status, .unavailable)
        XCTAssertEqual(SnowDepthResult.estimate(dashboard: nil, calibration: settings).status, .unavailable)
        XCTAssertNil(SnowDepthCalibration(deviceID: "roof/01", source: .measured, referenceDistanceCm: 150))
    }

    func testLoadCellSupportsNegativeSlopeAndRejectsInvalidCalibration() throws {
        XCTAssertNil(LoadCellCalibration(sensorID: .hx7115kg, zeroCounts: 8_388_607, loadedCounts: 1, referenceKg: 1))
        XCTAssertNil(LoadCellCalibration(sensorID: .hx7115kg, zeroCounts: 10, loadedCounts: 10, referenceKg: 1))
        XCTAssertNil(LoadCellCalibration(sensorID: .hx7115kg, zeroCounts: 10, loadedCounts: -10, referenceKg: 5.01))
        let settings = try XCTUnwrap(LoadCellCalibration(sensorID: .hx7115kg, zeroCounts: 1100, loadedCounts: 600, referenceKg: 5))
        XCTAssertEqual(settings.loadKg(for: 850), 2.5)
        XCTAssertEqual(settings.loadKg(for: 1200), -1)
        XCTAssertNil(settings.loadKg(for: 800.1))
        XCTAssertNil(settings.loadKg(for: .infinity))
        XCTAssertNil(settings.loadKg(for: -8_388_609))
    }

    func testLiveLoadCellCaptureRequiresFreshValidMeasuredCounts() {
        XCTAssertEqual(
            LoadCellCalibration.currentReading(
                dashboard: makeDashboard(), sensor: .hx71110kg,
                disconnected: false, now: observedAt + 600)?.counts, -200)
        XCTAssertNil(
            LoadCellCalibration.currentReading(
                dashboard: makeDashboard(), sensor: .hx71110kg,
                disconnected: false, now: observedAt + 601))
        XCTAssertNil(
            LoadCellCalibration.currentReading(
                dashboard: makeDashboard(counts: -8_388_608), sensor: .hx71110kg,
                disconnected: false, now: observedAt))
        XCTAssertNil(
            LoadCellCalibration.currentReading(
                dashboard: makeDashboard(source: .simulation), sensor: .hx71110kg,
                disconnected: false, now: observedAt))
    }

    func testCalibratedLoadPreservesFailureStatesAndDisplaysAZeroLoad() throws {
        let calibration = try XCTUnwrap(
            LoadCellCalibration(
                sensorID: .hx71110kg, zeroCounts: -400, loadedCounts: 200, referenceKg: 6
            ))
        let zero = calibration.loadKg(for: -400)
        XCTAssertEqual(zero, 0)
        XCTAssertEqual(LoadCellCalibration.displayState(.uncalibrated, loadKg: zero), .ok)
        XCTAssertEqual(LoadCellCalibration.displayState(.ok, loadKg: nil), .missing)
        XCTAssertEqual(LoadCellCalibration.displayState(.readError, loadKg: zero), .readError)
    }

    func testCalibrationStoreIsolatesSourcesDevicesAndLoadCells() throws {
        let suite = "Yukimiru.CalibrationTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = CalibrationStore(defaults: defaults)
        let measured = try XCTUnwrap(SnowDepthCalibration(source: .measured, referenceDistanceCm: 115, calibratedAt: observedAt))
        let simulation = try XCTUnwrap(SnowDepthCalibration(source: .simulation, referenceDistanceCm: 125, calibratedAt: observedAt))
        store.setRoofCalibration(measured, for: .measured)
        store.setRoofCalibration(simulation, for: .simulation)
        store.setRoofCalibration(nil, for: .simulation)
        XCTAssertEqual(store.roofCalibration(for: .measured), measured)
        XCTAssertNil(store.roofCalibration(for: .simulation))
        XCTAssertNil(CalibrationStore(defaults: defaults, deviceID: "roof-02").roofCalibration(for: .measured))

        let five = try XCTUnwrap(LoadCellCalibration(sensorID: .hx7115kg, zeroCounts: 100, loadedCounts: 200, referenceKg: 2))
        store.setLoadCellCalibration(five, for: .hx7115kg)
        XCTAssertEqual(store.loadCellCalibration(for: .hx7115kg), five)
        XCTAssertNil(store.loadCellCalibration(for: .hx71110kg))
        store.setLoadCellCalibration(nil, for: .hx7115kg)
        XCTAssertNil(store.loadCellCalibration(for: .hx7115kg))
    }

    func testCalibrationStoreRejectsInvalidSavedCalibrationAndCrossSlotWrites() throws {
        let suite = "Yukimiru.CalibrationTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = CalibrationStore(defaults: defaults)
        let validRoof = try XCTUnwrap(SnowDepthCalibration(source: .measured, referenceDistanceCm: 150))
        let validLoadCell = try XCTUnwrap(
            LoadCellCalibration(
                sensorID: .hx71110kg, zeroCounts: 10, loadedCounts: 20, referenceKg: 2
            ))
        store.setRoofCalibration(validRoof, for: .simulation)
        store.setLoadCellCalibration(validLoadCell, for: .hx7115kg)
        XCTAssertNil(store.roofCalibration(for: .simulation))
        XCTAssertNil(store.loadCellCalibration(for: .hx7115kg))

        let invalidRoof = Data(#"{"deviceID":"roof-01","source":"measured","referenceDistanceCm":2,"calibratedAt":0}"#.utf8)
        let invalidLoadCell = Data(
            #"{"deviceID":"roof-01","sensorID":"hx711_10kg","zeroCounts":20,"loadedCounts":20,"referenceKg":2,"calibratedAt":0}"#.utf8)
        defaults.set(invalidRoof, forKey: "yukimiru.snow-depth.v1.roof-01.measured")
        defaults.set(invalidLoadCell, forKey: "yukimiru.load-cell.v1.roof-01.measured.hx711_10kg")
        XCTAssertNil(store.roofCalibration(for: .measured))
        XCTAssertNil(store.loadCellCalibration(for: .hx71110kg))
    }

    func testMetricsRejectInvalidValuesAndKeepDemoUnitsSeparate() throws {
        let metric = try XCTUnwrap(SensorCatalog.metrics(for: .measured).first { $0.id == "ads1115:bend_1.volts" })
        XCTAssertEqual(metric.value(in: makeDashboard(volts: .number(0.625)).latest), 0.625)
        XCTAssertNil(metric.value(in: makeDashboard(volts: .string("0.625")).latest))
        XCTAssertNil(metric.value(in: makeDashboard(volts: .number(4.2)).latest))
        XCTAssertEqual(SensorCatalog.sensorState(makeDashboard(volts: .number(4.2)), sensorID: "ads1115"), .missing)
        XCTAssertEqual(SensorCatalog.metrics(for: .simulation, demo: true).first { $0.sensorID == "hx711_10kg" }?.unit, "kg")
        XCTAssertEqual(SensorCatalog.metrics(for: .simulation).first { $0.sensorID == "hx711_10kg" }?.unit, "counts")
    }

    private func makeDashboard(
        source: ReadingSource = .measured, distance: Double = 125.01, counts: Double = -200,
        volts: JSONValue = .number(1.25), stale: Bool = false, serverTime: Date? = nil
    ) -> Dashboard {
        let sample = Sample(
            deviceID: "roof-01", observedAt: observedAt, source: source,
            readings: [
                "hc_sr04": Reading(status: "ok", values: ["distance_cm": .number(distance)]),
                "hx711_10kg": Reading(status: "uncalibrated", values: ["counts": .number(counts)]),
                "ads1115": Reading(status: "ok", values: ["bend_1": .object(["volts": volts])]),
            ])
        return Dashboard(
            deviceID: "roof-01", source: source, latest: sample, stale: stale,
            serverTime: serverTime ?? observedAt,
            sensorStates: ["hc_sr04": .uncalibrated, "hx711_10kg": .uncalibrated, "ads1115": .uncalibrated])
    }
}
