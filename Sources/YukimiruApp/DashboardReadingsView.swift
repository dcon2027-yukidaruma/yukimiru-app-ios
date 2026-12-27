import UIKit

@MainActor
final class DashboardHighlightsView: UIStackView {
    private let readings = UIStackView()
    private let previousLabel = DashboardContent.label("前回の計測値です。", style: .caption2, color: AppTheme.secondaryText)

    override init(frame: CGRect) {
        super.init(frame: frame)
        axis = .vertical
        spacing = 10
        readings.distribution = .fillEqually
        readings.spacing = 10
        addArrangedSubview(DashboardContent.rule())
        addArrangedSubview(readings)
        addArrangedSubview(previousLabel)
        addArrangedSubview(DashboardContent.rule())
    }

    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(dashboard: Dashboard?, sample: Bool, showingPreviousReading: Bool) {
        DashboardContent.clear(readings)
        readings.axis = traitCollection.preferredContentSizeCategory.isAccessibilityCategory ? .vertical : .horizontal
        previousLabel.isHidden = !showingPreviousReading
        for metric in SensorCatalog.highlights {
            let state = dashboard.map { SensorCatalog.sensorState($0, sensorID: metric.sensorID, demo: sample) }
            let value = state?.showsValue == true ? metric.value(in: dashboard?.latest) : nil
            readings.addArrangedSubview(
                DashboardContent.measurement(
                    metric.label, value: metric.formatted(value), unit: value == nil ? nil : metric.unit, prominent: true
                ))
        }
    }
}

@MainActor
final class DashboardSensorReadingsView: UIStackView {
    private let title = DashboardContent.heading("現在の計測値", style: .title3)
    private let empty = DashboardContent.label(
        "まだ計測データがありません。Raspberry Piまたはエミュレーターからデータを送信してください。",
        style: .footnote,
        color: AppTheme.secondaryText
    )
    private let stale = DashboardContent.leading(DashboardContent.status("更新なし・要確認", color: AppTheme.warning))
    private let sensors = UIStackView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        axis = .vertical
        spacing = 10
        sensors.axis = .vertical
        sensors.spacing = 13
        let subtitle = DashboardContent.label("全7系統の計測値と状態", style: .footnote, color: AppTheme.secondaryText)
        addArrangedSubview(title)
        addArrangedSubview(subtitle)
        addArrangedSubview(stale)
        addArrangedSubview(empty)
        addArrangedSubview(sensors)
    }

    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(
        dashboard: Dashboard?, source: ReadingSource, sample: Bool, showingPreviousReading: Bool,
        calibration: CalibrationStore
    ) {
        stale.isHidden = !showingPreviousReading
        empty.isHidden = dashboard == nil || dashboard?.latest != nil
        DashboardContent.clear(sensors)
        let definitions = SensorCatalog.sensors(for: source, demo: sample)
        let columns = traitCollection.preferredContentSizeCategory.isAccessibilityCategory ? 1 : 2
        for start in stride(from: 0, to: definitions.count, by: columns) {
            let end = min(start + columns, definitions.count)
            let row = UIStackView(
                arrangedSubviews: definitions[start..<end].map { sensor in
                    let loadCalibration =
                        source == .measured
                        ? LoadCellID(rawValue: sensor.id).flatMap { calibration.loadCellCalibration(for: $0) }
                        : nil
                    return sensorCard(sensor, dashboard: dashboard, sample: sample, calibration: loadCalibration)
                })
            row.distribution = .fillEqually
            row.alignment = .top
            row.spacing = 14
            if end - start < columns { row.addArrangedSubview(UIView()) }
            sensors.addArrangedSubview(row)
        }
    }

    private func sensorCard(
        _ sensor: SensorDefinition, dashboard: Dashboard?, sample: Bool, calibration: LoadCellCalibration?
    ) -> UIView {
        let card = UIStackView()
        card.axis = .vertical
        card.spacing = 7
        let rawState = dashboard.map { SensorCatalog.sensorState($0, sensorID: sensor.id, demo: sample) }
        let counts = rawState?.showsValue == true ? sensor.metrics.first?.value(in: dashboard?.latest) : nil
        let load = calibration?.loadKg(for: counts)
        let loadCapacity = LoadCellID(rawValue: sensor.id)?.capacity
        let isOutOfRange: Bool
        if let load, let loadCapacity {
            isOutOfRange = load < 0 || load > loadCapacity
        } else {
            isOutOfRange = false
        }
        let displayState = calibration == nil ? rawState : rawState.map { LoadCellCalibration.displayState($0, loadKg: load) }

        card.addArrangedSubview(DashboardContent.rule())
        card.addArrangedSubview(DashboardContent.heading(sensor.name, style: .subheadline))
        if isOutOfRange {
            card.addArrangedSubview(DashboardContent.leading(DashboardContent.status("範囲外", color: AppTheme.warning)))
        } else if let displayState {
            card.addArrangedSubview(DashboardContent.leading(DashboardContent.status(displayState.title, color: color(for: displayState))))
        }

        if calibration != nil {
            let value = SensorCatalog.formatted(load, digits: 2)
            card.addArrangedSubview(DashboardContent.measurement("荷重", value: value, unit: load == nil ? nil : "kg"))
            if isOutOfRange {
                card.addArrangedSubview(DashboardContent.label("定格範囲外の換算値です。", style: .caption2, color: AppTheme.warning))
            }
        } else {
            for metric in sensor.metrics {
                let value = rawState?.showsValue == true ? metric.value(in: dashboard?.latest) : nil
                card.addArrangedSubview(
                    DashboardContent.measurement(
                        metric.label, value: metric.formatted(value), unit: value == nil ? nil : metric.unit
                    ))
            }
        }
        if let error = dashboard?.latest?.readings[sensor.id]?.error, !error.isEmpty {
            card.addArrangedSubview(
                DashboardContent.label(
                    SensorCatalog.errorMessage(error, sensorID: sensor.id), style: .caption2, color: .systemRed
                ))
        }
        if let note = sensor.note, !sample, calibration == nil {
            card.addArrangedSubview(DashboardContent.label(note, style: .caption2, color: AppTheme.secondaryText))
        }
        return card
    }

    private func color(for state: SensorState) -> UIColor {
        switch state {
        case .ok: AppTheme.accent
        case .notConnected, .uncalibrated: AppTheme.warning
        case .readError: .systemRed
        case .missing: AppTheme.secondaryText
        }
    }
}

@MainActor
private final class DashboardStatusLabel: UILabel {
    private let padding = UIEdgeInsets(top: 4, left: 8, bottom: 4, right: 8)

    override var intrinsicContentSize: CGSize {
        let size = super.intrinsicContentSize
        return CGSize(width: size.width + padding.left + padding.right, height: size.height + padding.top + padding.bottom)
    }

    override func drawText(in rect: CGRect) {
        super.drawText(in: rect.inset(by: padding))
    }
}

@MainActor
enum DashboardContent {
    static func label(_ text: String, style: UIFont.TextStyle, color: UIColor = AppTheme.label) -> UILabel {
        let view = UILabel()
        view.text = text
        view.font = UIFont.preferredFont(forTextStyle: style)
        view.textColor = color
        view.adjustsFontForContentSizeCategory = true
        view.numberOfLines = 0
        return view
    }

    static func heading(_ text: String, style: UIFont.TextStyle) -> UILabel {
        let view = label(text, style: style)
        let preferred = UIFontDescriptor.preferredFontDescriptor(withTextStyle: style)
        let descriptor = preferred.withSymbolicTraits(.traitBold) ?? preferred
        view.font = UIFont(descriptor: descriptor, size: 0)
        view.accessibilityTraits.insert(.header)
        return view
    }

    static func status(_ text: String, color: UIColor) -> UILabel {
        let view = DashboardStatusLabel()
        view.text = text
        view.font = UIFont.preferredFont(forTextStyle: .caption1)
        view.adjustsFontForContentSizeCategory = true
        view.textColor = color
        view.backgroundColor = color.withAlphaComponent(0.12)
        view.layer.cornerRadius = 5
        view.layer.masksToBounds = true
        return view
    }

    static func measurement(_ title: String, value: String, unit: String?, prominent: Bool = false) -> UIView {
        let descriptor = UIFontDescriptor.preferredFontDescriptor(withTextStyle: prominent ? .title2 : .title3)
        let numberFont = UIFont.monospacedDigitSystemFont(ofSize: descriptor.pointSize, weight: prominent ? .semibold : .regular)
        let unitFont = UIFont.preferredFont(forTextStyle: prominent ? .caption1 : .caption2)
        let display = NSMutableAttributedString(string: value, attributes: [.font: numberFont, .foregroundColor: AppTheme.label])
        if let unit {
            display.append(NSAttributedString(string: " \(unit)", attributes: [.font: unitFont, .foregroundColor: AppTheme.secondaryText]))
        }
        let number = label("", style: .title2)
        number.attributedText = display
        let view = UIStackView(arrangedSubviews: [label(title, style: .caption1, color: AppTheme.secondaryText), number])
        view.axis = .vertical
        view.spacing = 2
        view.isAccessibilityElement = true
        view.accessibilityLabel = "\(title)、\(value == "―" ? "未取得" : [value, unit].compactMap { $0 }.joined(separator: " "))"
        view.accessibilityTraits = .staticText
        return view
    }

    static func leading(_ view: UIView) -> UIView {
        let row = UIStackView(arrangedSubviews: [view, UIView()])
        view.setContentHuggingPriority(.required, for: .horizontal)
        return row
    }

    static func rule() -> UIView {
        let view = UIView()
        view.backgroundColor = AppTheme.border
        view.heightAnchor.constraint(equalToConstant: 1).isActive = true
        return view
    }

    static func clear(_ stack: UIStackView) {
        for view in stack.arrangedSubviews { view.removeFromSuperview() }
    }
}
