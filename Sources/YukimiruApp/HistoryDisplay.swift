import Foundation

struct HistoryDisplay {
    static let pageSize = 25

    let points: [HistoryPoint]
    let records: [HistoryRecord]
    let total: Int
    let valid: Int
    let filtered: Int
    let page: Int
    let latestAt: Date?
    let serverTime: Date
    let isPartial: Bool

    var pages: Int {
        max(1, filtered / Self.pageSize + (filtered.isMultiple(of: Self.pageSize) ? 0 : 1))
    }

    var limits: ClosedRange<Double>? {
        var min = Double.infinity
        var max = -Double.infinity
        for point in points {
            guard let value = point.value, value.isFinite else { continue }
            min = Swift.min(min, value)
            max = Swift.max(max, value)
        }
        return min <= max ? min...max : nil
    }

    init(
        bounded snapshot: HistoryViewSnapshot,
        rawFilter: SensorState?,
        calibration: LoadCellCalibration?
    ) {
        points = snapshot.buckets.flatMap(\.points).map { point in
            guard let calibration else { return point }
            return HistoryPoint(date: point.date, value: calibration.loadKg(for: point.value), breakBefore: point.breakBefore)
        }
        records = snapshot.records.map { calibrated($0, using: calibration) }
        total = snapshot.buckets.reduce(0) { $0 + $1.count }
        valid = snapshot.buckets.reduce(0) { $0 + $1.valid }
        filtered =
            rawFilter.map { filter in
                snapshot.buckets.reduce(0) { $0 + ($1.states[filter.rawValue] ?? 0) }
            } ?? total
        page = snapshot.page
        latestAt = snapshot.latestAt
        serverTime = snapshot.serverTime
        isPartial = false
    }

    init(
        local snapshot: HistoryLegacySnapshot,
        metric: SensorMetric,
        demo: Bool,
        selection: HistorySelection,
        calibration: LoadCellCalibration?,
        page: Int
    ) {
        let sorted = snapshot.samples
            .filter { HistoryDate.contains($0.observedAt, startDay: selection.startDay, endDay: selection.endDay) }
            .sorted { $0.observedAt < $1.observedAt }
        let all = sorted.map { sample in
            calibrated(
                HistoryRecord(
                    date: sample.observedAt, value: metric.value(in: sample),
                    state: metric.state(in: sample, demo: demo),
                    error: sample.readings[metric.sensorID]?.error), using: calibration)
        }
        let filtered = all.reversed().filter { selection.state == nil || $0.state == selection.state }
        let currentPage = min(page, max(0, (filtered.count - 1) / Self.pageSize))
        records = Array(filtered.dropFirst(currentPage * Self.pageSize).prefix(Self.pageSize))
        points = all.map { HistoryPoint(date: $0.date, value: $0.value) }
        total = all.count
        valid = all.reduce(0) { $0 + ($1.value == nil ? 0 : 1) }
        self.filtered = filtered.count
        self.page = currentPage
        latestAt = snapshot.latestAt
        serverTime = snapshot.serverTime
        isPartial = snapshot.isPartial
    }
}

private func calibrated(_ record: HistoryRecord, using calibration: LoadCellCalibration?) -> HistoryRecord {
    guard let calibration, record.state.showsValue else { return record }
    let value = calibration.loadKg(for: record.value)
    return HistoryRecord(date: record.date, value: value, state: value == nil ? .missing : .ok, error: record.error)
}
