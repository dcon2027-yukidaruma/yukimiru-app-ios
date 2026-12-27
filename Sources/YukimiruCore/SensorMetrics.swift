import Foundation

public extension SensorState {
    var title: String {
        switch self {
        case .ok: "正常"
        case .uncalibrated: "未校正"
        case .notConnected: "未接続"
        case .readError: "取得エラー"
        case .missing: "欠測"
        }
    }

    var showsValue: Bool {
        self == .ok || self == .uncalibrated
    }
}

public struct SensorMetric: Hashable, Identifiable, Sendable {
    public let sensorID: String
    public let sensorName: String
    public let key: String
    public let label: String
    public let unit: String
    public let digits: Int
    public let range: ClosedRange<Double>

    public var id: String { "\(sensorID):\(key)" }
    public var title: String { "\(sensorName) / \(label)" }

    public func value(in sample: Sample?) -> Double? {
        guard let reading = sample?.readings[sensorID],
            reading.status == "ok" || reading.status == "uncalibrated",
            let values = reading.values
        else { return nil }

        let json = key.split(separator: ".").reduce(Optional(JSONValue.object(values))) { value, key in
            value?[String(key)]
        }
        guard let value = json?.number, range.contains(value),
            digits > 0 || value.rounded(.towardZero) == value
        else { return nil }
        return value
    }

    public func formatted(_ value: Double?) -> String {
        SensorCatalog.formatted(value, digits: digits)
    }

    public func state(in sample: Sample, demo: Bool = false) -> SensorState {
        switch sample.readings[sensorID]?.status {
        case nil, "missing": return .missing
        case "disconnected", "not_connected": return .notConnected
        case "ok", "uncalibrated":
            guard value(in: sample) != nil else { return .missing }
            let requiresCalibration = SensorCatalog.calibrationRequired.contains(sensorID)
            if sample.readings[sensorID]?.status == "uncalibrated" || (!demo && requiresCalibration) {
                return .uncalibrated
            }
            return .ok
        default: return .readError
        }
    }
}

public struct SensorDefinition: Identifiable, Sendable {
    public let id: String
    public let name: String
    public let model: String
    public let note: String?
    public let metrics: [SensorMetric]

    fileprivate init(
        id: String,
        name: String,
        model: String,
        note: String? = nil,
        metrics: [(key: String, label: String, unit: String, digits: Int, range: ClosedRange<Double>)]
    ) {
        self.id = id
        self.name = name
        self.model = model
        self.note = note
        self.metrics = metrics.map { metric in
            SensorMetric(
                sensorID: id, sensorName: name, key: metric.key, label: metric.label,
                unit: metric.unit, digits: metric.digits, range: metric.range)
        }
    }
}

public enum SensorCatalog {
    fileprivate static let calibrationRequired: Set<String> = ["hx711_10kg", "hx711_5kg", "hc_sr04", "uart", "ads1115"]

    private static let distanceNote = "測定した距離です。積雪深の算出には基準距離の校正が必要です。"
    private static let am2302 = SensorDefinition(
        id: "am2302", name: "気温・湿度", model: "AM2302",
        metrics: [("temperature_c", "気温", "℃", 1, -40...80), ("humidity_percent", "湿度", "%", 1, 0...100)]
    )
    private static let hcSR04 = SensorDefinition(
        id: "hc_sr04", name: "超音波距離", model: "HC-SR04", note: distanceNote,
        metrics: [("distance_cm", "距離", "cm", 2, 2...400)]
    )

    static let roofDistance = SensorMetric(
        sensorID: "hc_sr04", sensorName: "超音波距離", key: "distance_cm",
        label: "超音波距離", unit: "cm", digits: 2, range: 2...400)
    public static let highlights = am2302.metrics + [roofDistance]

    private static let standardSensors = definitions(demo: false)
    private static let demoSensors = definitions(demo: true)

    public static func sensors(for source: ReadingSource, demo: Bool = false) -> [SensorDefinition] {
        source == .simulation && demo ? demoSensors : standardSensors
    }

    public static func metrics(for source: ReadingSource, demo: Bool = false) -> [SensorMetric] {
        sensors(for: source, demo: demo).flatMap(\.metrics)
    }

    public static func sensorState(_ dashboard: Dashboard?, sensorID: String, demo: Bool = false) -> SensorState {
        guard let dashboard, let sample = dashboard.latest, sample.readings[sensorID] != nil,
            let sensor = sensors(for: dashboard.source, demo: demo).first(where: { $0.id == sensorID }),
            let reported = dashboard.sensorStates[sensorID]
        else { return .missing }

        if reported.showsValue && !sensor.metrics.contains(where: { $0.value(in: sample) != nil }) {
            return .missing
        }
        return reported
    }

    public static func formatted(_ value: Double?, digits: Int = 1) -> String {
        guard let value, value.isFinite else { return "―" }
        return value.formatted(.number.precision(.fractionLength(0...digits)).locale(Locale(identifier: "ja_JP")))
    }

    public static func errorMessage(_ error: String, sensorID: String) -> String {
        guard sensorID == "uart" else { return error }
        if error.hasPrefix("no complete SEN0598 frame") {
            return "センサーから正常な応答がありません。"
        }
        if error == "SEN0598 frame header mismatch" || error == "SEN0598 checksum mismatch" {
            return "センサーから受信したデータに異常があります。"
        }
        if error.hasPrefix("SEN0598 distance out of range") {
            return "測定距離がセンサーの測定範囲外です。"
        }
        if error == "UART disconnected" {
            return "センサーと通信できません。"
        }
        return "センサーの計測値を取得できませんでした。"
    }

    private static func definitions(demo: Bool) -> [SensorDefinition] {
        let countRange = LoadCellCalibration.countsRange
        let metricCountRange = Double(countRange.lowerBound)...Double(countRange.upperBound)
        return [
            am2302,
            SensorDefinition(
                id: "ds18b20", name: "防水温度", model: "DS18B20",
                metrics: [("temperature_c", "温度", "℃", 1, -55...125)]), hcSR04,
        ]
            + LoadCellID.allCases.map { loadCell in
                SensorDefinition(
                    id: loadCell.rawValue,
                    name: loadCell.title,
                    model: "HX711",
                    note: demo ? nil : "未校正の生データ（counts）です。",
                    metrics: demo
                        ? [("load_kg", "荷重", "kg", 2, 0...loadCell.capacity)] : [("counts", "生データ", "counts", 0, metricCountRange)]
                )
            }
            + [
                SensorDefinition(
                    id: "uart", name: "水中超音波距離", model: "SEN0598", note: distanceNote,
                    metrics: [("distance_mm", "距離", "mm", 0, 20...3000)]),
                SensorDefinition(
                    id: "ads1115", name: "曲げ・反射センサー", model: "ADS1115", note: "電圧の生データです。",
                    metrics: [
                        ("bend_1.volts", "曲げ1", "V", 3, -4.096...4.096),
                        ("bend_2.volts", "曲げ2", "V", 3, -4.096...4.096),
                        ("rpr_220.volts", "反射", "V", 3, -4.096...4.096),
                    ]),
            ]
    }
}
