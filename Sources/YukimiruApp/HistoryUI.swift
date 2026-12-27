import UIKit

@MainActor
enum HistoryUI {
    static func label(_ text: String? = nil, style: UIFont.TextStyle = .body, color: UIColor = AppTheme.label) -> UILabel {
        let label = UILabel()
        label.text = text
        label.textColor = color
        label.font = .preferredFont(forTextStyle: style)
        label.adjustsFontForContentSizeCategory = true
        label.numberOfLines = 0
        return label
    }

    static func heading(_ text: String, style: UIFont.TextStyle) -> UILabel {
        let label = label(text, style: style)
        let descriptor = label.font.fontDescriptor
        if let bold = descriptor.withSymbolicTraits(.traitBold) {
            label.font = UIFont(descriptor: bold, size: 0)
        }
        label.accessibilityTraits.insert(.header)
        return label
    }

    static func button(
        _ title: String,
        icon: String? = nil,
        iconPlacement: NSDirectionalRectEdge = .trailing
    ) -> UIButton {
        var configuration = UIButton.Configuration.plain()
        configuration.title = title
        configuration.image = icon.flatMap { UIImage(systemName: $0) }
        configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(textStyle: .caption1)
        configuration.imagePlacement = iconPlacement
        configuration.imagePadding = 7
        configuration.titleLineBreakMode = .byWordWrapping
        configuration.baseForegroundColor = AppTheme.label
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 10, bottom: 8, trailing: 10)
        configuration.background.backgroundColor = AppTheme.surface
        configuration.background.strokeColor = AppTheme.border
        configuration.background.strokeWidth = 1
        configuration.background.cornerRadius = 8
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var text = incoming
            text.font = UIFont.preferredFont(forTextStyle: .subheadline)
            return text
        }
        let button = UIButton(configuration: configuration)
        button.contentHorizontalAlignment = .leading
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        return button
    }

    static func menuButton(_ title: String) -> UIButton {
        let button = button(title, icon: "chevron.down")
        button.configuration?.indicator = .none
        button.contentHorizontalAlignment = .fill
        button.showsMenuAsPrimaryAction = true
        return button
    }

    static func setTitle(_ title: String, for button: UIButton) {
        var configuration = button.configuration
        configuration?.title = title
        button.configuration = configuration
    }

    static func rule() -> UIView {
        let line = UIView()
        line.backgroundColor = AppTheme.border
        line.heightAnchor.constraint(equalToConstant: 1).isActive = true
        return line
    }

    static func field(_ title: String, button: UIButton) -> UIView {
        let caption = label(title, style: .footnote, color: AppTheme.secondaryText)
        caption.isAccessibilityElement = false
        button.accessibilityLabel = title
        return stack([caption, button], axis: .vertical, spacing: 5)
    }

    static func dateRow(_ title: String, button: UIButton) -> UIStackView {
        let caption = label(title, style: .subheadline, color: AppTheme.secondaryText)
        caption.isAccessibilityElement = false
        caption.setContentHuggingPriority(.required, for: .horizontal)
        button.accessibilityLabel = title
        button.contentHorizontalAlignment = .center
        let row = stack([caption, button], axis: .horizontal, alignment: .center, spacing: 12)
        button.widthAnchor.constraint(greaterThanOrEqualTo: row.widthAnchor, multiplier: 0.60).isActive = true
        return row
    }

    static func updateDateButton(_ button: UIButton, date: Date?, expanded: Bool) {
        let title = date.map(HistoryDate.pickerLabel) ?? "指定なし"
        var configuration = button.configuration
        configuration?.title = title
        configuration?.image = UIImage(systemName: expanded ? "chevron.up" : "calendar")
        configuration?.baseForegroundColor = expanded ? AppTheme.surface : AppTheme.label
        configuration?.background.backgroundColor = expanded ? AppTheme.accent : AppTheme.groupedBackground
        configuration?.background.strokeColor = expanded ? AppTheme.accent : AppTheme.border
        button.configuration = configuration
        button.accessibilityValue = title
        button.accessibilityHint = expanded ? "カレンダーを閉じます" : "カレンダーを開きます"
        if expanded {
            button.accessibilityTraits.insert(.selected)
        } else {
            button.accessibilityTraits.remove(.selected)
        }
    }

    static func stack(
        _ views: [UIView],
        axis: NSLayoutConstraint.Axis,
        alignment: UIStackView.Alignment = .fill,
        spacing: CGFloat = 8
    ) -> UIStackView {
        let stack = UIStackView(arrangedSubviews: views)
        stack.axis = axis
        stack.spacing = spacing
        stack.alignment = alignment
        return stack
    }

    static func clear(_ stack: UIStackView) {
        for view in stack.arrangedSubviews { view.removeFromSuperview() }
    }

    static func stat(_ title: String, value: String, unit: String) -> UIView {
        let caption = label(title, style: .footnote, color: AppTheme.secondaryText)
        let number = label(value + (unit.isEmpty ? "" : " " + unit), style: .title3)
        number.font = .monospacedDigitSystemFont(ofSize: number.font.pointSize, weight: .regular)
        let view = stack([rule(), caption, number], axis: .vertical, spacing: 4)
        view.isAccessibilityElement = true
        view.accessibilityTraits = .staticText
        view.accessibilityLabel = title
        view.accessibilityValue = number.text
        return view
    }

    static func tableHeader(unit: String) -> UIView {
        tableRow(
            date: label("計測日時", style: .footnote, color: AppTheme.secondaryText),
            value: label("値（\(unit)）", style: .footnote, color: AppTheme.secondaryText),
            status: label("取得状態", style: .footnote, color: AppTheme.secondaryText),
            alternate: false,
            expanded: false
        )
    }

    static func record(_ record: HistoryRecord, metric: SensorMetric, alternate: Bool, expanded: Bool) -> UIView {
        let time = HistoryDate.timestamp(record.date)
        let value = metric.formatted(record.value)
        let displayValue = expanded && record.value != nil ? "\(value) \(metric.unit)" : value
        let dateLabel = label(time, style: .footnote)
        dateLabel.font = .monospacedDigitSystemFont(ofSize: dateLabel.font.pointSize, weight: .regular)
        let valueLabel = label(displayValue, style: .footnote)
        valueLabel.font = .monospacedDigitSystemFont(ofSize: valueLabel.font.pointSize, weight: .regular)
        let color: UIColor
        switch record.state {
        case .ok: color = AppTheme.accent
        case .uncalibrated, .notConnected: color = AppTheme.warning
        case .readError: color = .systemRed
        case .missing: color = AppTheme.secondaryText
        }
        let badge = label(record.state.title, style: .caption1, color: color)
        badge.numberOfLines = 1
        let status = stack([badge], axis: .vertical, alignment: .leading, spacing: 4)
        let errorMessage = record.error.map { SensorCatalog.errorMessage($0, sensorID: metric.sensorID) }
        if let errorMessage, !errorMessage.isEmpty {
            status.addArrangedSubview(label(errorMessage, style: .caption1, color: AppTheme.secondaryText))
        }

        let row = tableRow(date: dateLabel, value: valueLabel, status: status, alternate: alternate, expanded: expanded)
        row.isAccessibilityElement = true
        row.accessibilityTraits = .staticText
        let spokenValue = record.value == nil ? "値なし" : "\(value) \(metric.unit)"
        row.accessibilityLabel = [time, spokenValue, record.state.title, errorMessage].compactMap { $0 }.joined(separator: "、")
        return row
    }

    private static func tableRow(date: UILabel, value: UILabel, status: UIView, alternate: Bool, expanded: Bool) -> UIView {
        let columns = stack(
            [date, value, status], axis: expanded ? .vertical : .horizontal,
            alignment: expanded ? .fill : .top, spacing: 8)
        columns.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 10, leading: 6, bottom: 10, trailing: 6)
        columns.isLayoutMarginsRelativeArrangement = true
        if !expanded {
            NSLayoutConstraint.activate([
                date.widthAnchor.constraint(equalTo: columns.widthAnchor, multiplier: 0.39),
                value.widthAnchor.constraint(equalTo: columns.widthAnchor, multiplier: 0.23),
            ])
        }
        if alternate { columns.backgroundColor = AppTheme.groupedBackground }
        return stack([rule(), columns], axis: .vertical, spacing: 0)
    }
}

@MainActor
final class HistoryInlineCalendar: UIStackView {
    var onChoose: ((Date?) -> Void)?

    private let calendarView = UICalendarView()
    private let selection = UICalendarSelectionSingleDate(delegate: nil)
    private let clear = HistoryUI.button("指定なし")
    private let apply = HistoryUI.button("決定")
    private let calendar: Calendar = {
        var calendar = HistoryDate.calendar
        calendar.locale = Locale(identifier: "ja_JP")
        calendar.firstWeekday = 1
        return calendar
    }()

    override init(frame: CGRect) {
        super.init(frame: frame)
        axis = .vertical
        spacing = 8
        isLayoutMarginsRelativeArrangement = true
        directionalLayoutMargins = NSDirectionalEdgeInsets(top: 4, leading: 0, bottom: 8, trailing: 0)

        calendarView.calendar = calendar
        calendarView.locale = Locale(identifier: "ja_JP")
        calendarView.timeZone = HistoryDate.timeZone
        calendarView.tintColor = AppTheme.accent
        calendarView.selectionBehavior = selection
        calendarView.accessibilityIdentifier = "history.date.calendar"
        let defaultHeight = calendarView.heightAnchor.constraint(equalToConstant: 324)
        defaultHeight.priority = .fittingSizeLevel
        defaultHeight.isActive = true
        addArrangedSubview(calendarView)

        let zone = HistoryUI.label("日本標準時（JST）", style: .footnote, color: AppTheme.secondaryText)
        addArrangedSubview(zone)

        clear.accessibilityIdentifier = "history.date.clear"
        apply.accessibilityIdentifier = "history.date.apply"
        var applyStyle = apply.configuration
        applyStyle?.baseForegroundColor = AppTheme.surface
        applyStyle?.background.backgroundColor = AppTheme.accent
        applyStyle?.background.strokeColor = AppTheme.accent
        apply.configuration = applyStyle
        clear.contentHorizontalAlignment = .center
        apply.contentHorizontalAlignment = .center
        clear.addAction(UIAction { [weak self] _ in self?.onChoose?(nil) }, for: .touchUpInside)
        apply.addAction(
            UIAction { [weak self] _ in
                guard let self, let selected = selection.selectedDate, let date = calendar.date(from: selected) else { return }
                onChoose?(calendar.startOfDay(for: date))
            }, for: .touchUpInside)
        let actions = HistoryUI.stack([clear, apply], axis: .horizontal)
        actions.distribution = .fillEqually
        addArrangedSubview(actions)
    }

    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func show(date: Date) {
        let components = calendar.dateComponents([.calendar, .timeZone, .year, .month, .day], from: date)
        calendarView.setVisibleDateComponents(components, animated: false)
        selection.setSelected(components, animated: false)
    }
}
