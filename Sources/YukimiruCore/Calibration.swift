import Foundation

private func isDeviceID(_ value: String) -> Bool {
    let bytes = value.utf8
    return (1...64).contains(bytes.count)
        && bytes.allSatisfy { byte in
            switch byte {
            case 45, 46, 95, 48...57, 65...90, 97...122: true
            default: false
            }
        }
}

public struct MeasurementClock: Sendable {
    private var serverOrigin: Date?

    public init() {}

    public mutating func record(serverTime: Date?) {
        guard let serverTime, serverTime.timeIntervalSinceReferenceDate.isFinite else { return }
        let origin = serverTime.addingTimeInterval(-ProcessInfo.processInfo.systemUptime)
        if serverOrigin.map({ origin > $0 }) ?? true {
            serverOrigin = origin
        }
    }

    public var now: Date {
        serverOrigin?.addingTimeInterval(ProcessInfo.processInfo.systemUptime) ?? .now
    }
}

public struct SnowDepthCalibration: Codable, Equatable, Sendable {
    public static let minimumExclusiveCm = 2.0
    public static let maximumCm = 400.0

    public let deviceID: String
    public let source: ReadingSource
    public let referenceDistanceCm: Double
    public let calibratedAt: Date

    public init?(deviceID: String = "roof-01", source: ReadingSource, referenceDistanceCm: Double, calibratedAt: Date = .now) {
        guard isDeviceID(deviceID), referenceDistanceCm > Self.minimumExclusiveCm,
            referenceDistanceCm <= Self.maximumCm, calibratedAt.timeIntervalSinceReferenceDate.isFinite
        else { return nil }
        self.deviceID = deviceID
        self.source = source
        self.referenceDistanceCm = referenceDistanceCm
        self.calibratedAt = calibratedAt
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard
            let calibration = try Self(
                deviceID: container.decode(String.self, forKey: .deviceID),
                source: container.decode(ReadingSource.self, forKey: .source),
                referenceDistanceCm: container.decode(Double.self, forKey: .referenceDistanceCm),
                calibratedAt: container.decode(Date.self, forKey: .calibratedAt)
            )
        else {
            throw DecodingError.dataCorrupted(
                .init(codingPath: container.codingPath, debugDescription: "Invalid roof distance calibration."))
        }
        self = calibration
    }
}

public struct SnowDepthResult: Equatable, Sendable {
    public enum Status: String, Sendable {
        case available
        case unconfigured
        case unavailable
        case stale
        case outOfRange = "out_of_range"
        case awaitingReading = "awaiting_reading"
    }

    public let status: Status
    public let depthCm: Double?
    public let distanceCm: Double?

    public init(status: Status, depthCm: Double? = nil, distanceCm: Double? = nil) {
        self.status = status
        self.depthCm = depthCm
        self.distanceCm = distanceCm
    }

    public static func estimate(
        dashboard: Dashboard?, calibration: SnowDepthCalibration?, disconnected: Bool = false
    ) -> SnowDepthResult {
        guard let dashboard else { return .init(status: .unavailable) }
        let settings = calibration.flatMap { record in
            record.deviceID == dashboard.deviceID && record.source == dashboard.source ? record : nil
        }
        guard let latest = dashboard.latest else {
            return .init(status: settings == nil ? .unconfigured : .unavailable)
        }
        guard latest.deviceID == dashboard.deviceID, latest.source == dashboard.source,
            latest.observedAt.timeIntervalSinceReferenceDate.isFinite,
            dashboard.serverTime.map({ latest.observedAt <= $0 }) ?? true
        else {
            return .init(status: .unavailable)
        }
        guard !disconnected, !dashboard.stale else { return .init(status: .stale) }

        let state = SensorCatalog.sensorState(dashboard, sensorID: "hc_sr04")
        let distance = state.showsValue ? SensorCatalog.roofDistance.value(in: latest) : nil
        guard let settings, dashboard.serverTime.map({ settings.calibratedAt <= $0 }) ?? true else {
            return .init(status: .unconfigured, distanceCm: distance)
        }
        guard latest.observedAt >= settings.calibratedAt else {
            return .init(status: .awaitingReading, distanceCm: distance)
        }
        guard let distance else { return .init(status: .unavailable) }
        let depth = settings.referenceDistanceCm - distance
        guard depth >= 0 else { return .init(status: .outOfRange, distanceCm: distance) }
        return .init(status: .available, depthCm: (depth * 100).rounded() / 100, distanceCm: distance)
    }
}

public enum LoadCellID: String, Codable, CaseIterable, Sendable {
    case hx71110kg = "hx711_10kg"
    case hx7115kg = "hx711_5kg"

    public var capacity: Double {
        switch self {
        case .hx71110kg: 10
        case .hx7115kg: 5
        }
    }

    public var title: String {
        "ロードセル（\(Int(capacity))kg用）"
    }
}

public struct LoadCellReading: Equatable, Sendable {
    public let counts: Int
    public let observedAt: Date
}

public struct LoadCellCalibration: Codable, Equatable, Sendable {
    public static let countsRange = -8_388_608...8_388_607

    public let deviceID: String
    public let sensorID: LoadCellID
    public let zeroCounts: Int
    public let loadedCounts: Int
    public let referenceKg: Double
    public let calibratedAt: Date

    public init?(
        deviceID: String = "roof-01", sensorID: LoadCellID, zeroCounts: Int,
        loadedCounts: Int, referenceKg: Double, calibratedAt: Date = .now
    ) {
        guard isDeviceID(deviceID), Self.isCalibrationCounts(zeroCounts), Self.isCalibrationCounts(loadedCounts),
            zeroCounts != loadedCounts, referenceKg > 0, referenceKg <= sensorID.capacity,
            calibratedAt.timeIntervalSinceReferenceDate.isFinite
        else { return nil }
        self.deviceID = deviceID
        self.sensorID = sensorID
        self.zeroCounts = zeroCounts
        self.loadedCounts = loadedCounts
        self.referenceKg = referenceKg
        self.calibratedAt = calibratedAt
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard
            let calibration = try Self(
                deviceID: container.decode(String.self, forKey: .deviceID),
                sensorID: container.decode(LoadCellID.self, forKey: .sensorID),
                zeroCounts: container.decode(Int.self, forKey: .zeroCounts),
                loadedCounts: container.decode(Int.self, forKey: .loadedCounts),
                referenceKg: container.decode(Double.self, forKey: .referenceKg),
                calibratedAt: container.decode(Date.self, forKey: .calibratedAt)
            )
        else {
            throw DecodingError.dataCorrupted(.init(codingPath: container.codingPath, debugDescription: "Invalid load cell calibration."))
        }
        self = calibration
    }

    public static func isCalibrationCounts(_ counts: Int) -> Bool {
        counts > countsRange.lowerBound && counts < countsRange.upperBound
    }

    public func loadKg(for counts: Double?) -> Double? {
        guard let counts, let wholeCounts = Int(exactly: counts), Self.countsRange.contains(wholeCounts) else { return nil }
        let load = Double(wholeCounts - zeroCounts) * referenceKg / Double(loadedCounts - zeroCounts)
        let rounded = (load * 100).rounded() / 100
        return rounded == 0 ? 0 : rounded
    }

    public static func displayState(_ state: SensorState, loadKg: Double?) -> SensorState {
        guard state.showsValue else { return state }
        return loadKg == nil ? .missing : .ok
    }

    public static func currentReading(
        dashboard: Dashboard?, sensor: LoadCellID, disconnected: Bool, now: Date = .now
    ) -> LoadCellReading? {
        guard let dashboard, let sample = dashboard.latest,
            dashboard.source == .measured, dashboard.deviceID == "roof-01",
            sample.source == .measured, sample.deviceID == dashboard.deviceID,
            !disconnected, !dashboard.stale,
            (0...600).contains(now.timeIntervalSince(sample.observedAt)),
            SensorCatalog.sensorState(dashboard, sensorID: sensor.rawValue).showsValue,
            let value = SensorCatalog.metrics(for: .measured).first(where: { $0.sensorID == sensor.rawValue && $0.key == "counts" })?.value(
                in: sample),
            let counts = Int(exactly: value), isCalibrationCounts(counts)
        else { return nil }
        return LoadCellReading(counts: counts, observedAt: sample.observedAt)
    }
}

public struct CalibrationStore {
    private let defaults: UserDefaults
    private let deviceID: String

    public init(defaults: UserDefaults = .standard, deviceID: String = "roof-01") {
        self.defaults = defaults
        self.deviceID = deviceID
    }

    public func roofCalibration(for source: ReadingSource) -> SnowDepthCalibration? {
        let stored: SnowDepthCalibration? = load(roofKey(source))
        guard stored?.source == source && stored?.deviceID == deviceID else { return nil }
        return stored
    }

    public func setRoofCalibration(_ calibration: SnowDepthCalibration?, for source: ReadingSource) {
        if let calibration, calibration.source != source || calibration.deviceID != deviceID { return }
        save(calibration, key: roofKey(source))
    }

    public func loadCellCalibration(for sensor: LoadCellID) -> LoadCellCalibration? {
        let stored: LoadCellCalibration? = load(loadCellKey(sensor))
        guard stored?.sensorID == sensor && stored?.deviceID == deviceID else { return nil }
        return stored
    }

    public func setLoadCellCalibration(_ calibration: LoadCellCalibration?, for sensor: LoadCellID) {
        if let calibration, calibration.sensorID != sensor || calibration.deviceID != deviceID { return }
        save(calibration, key: loadCellKey(sensor))
    }

    private func roofKey(_ source: ReadingSource) -> String {
        "yukimiru.snow-depth.v1.\(deviceID).\(source.rawValue)"
    }

    private func loadCellKey(_ sensor: LoadCellID) -> String {
        "yukimiru.load-cell.v1.\(deviceID).measured.\(sensor.rawValue)"
    }

    private func load<Value: Decodable>(_ key: String) -> Value? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(Value.self, from: data)
    }

    private func save<Value: Encodable>(_ value: Value?, key: String) {
        if let value {
            guard let data = try? JSONEncoder().encode(value) else { return }
            defaults.set(data, forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
    }
}
