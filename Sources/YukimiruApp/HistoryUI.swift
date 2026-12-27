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
        let columns = stack([date, value, status], axis: expanded ? .vertical : .horizontal,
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
final class HistoryDatePickerController: UIViewController {
    private let picker = UIDatePicker()
    private let initial: Date
    private let onChoose: (Date?) -> Void

    init(title: String, initial: Date, onChoose: @escaping (Date?) -> Void) {
        self.initial = initial
        self.onChoose = onChoose
        super.init(nibName: nil, bundle: nil)
        self.title = title
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = AppTheme.surface
        navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .cancel, primaryAction: UIAction { [weak self] _ in
            self?.dismiss(animated: true)
        })
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "決定", primaryAction: UIAction { [weak self] _ in
            guard let self else { return }
            finish(HistoryDate.calendar.startOfDay(for: picker.date))
        })

        picker.datePickerMode = .date
        picker.preferredDatePickerStyle = .inline
        picker.locale = Locale(identifier: "ja_JP")
        picker.calendar = HistoryDate.calendar
        picker.timeZone = HistoryDate.timeZone
        picker.date = initial
        picker.tintColor = AppTheme.accent

        let clear = HistoryUI.button("指定なし")
        clear.addAction(UIAction { [weak self] _ in self?.finish(nil) }, for: .touchUpInside)
        let zone = HistoryUI.label("日本標準時（JST）", style: .footnote, color: AppTheme.secondaryText)
        let content = HistoryUI.stack([zone, picker, clear], axis: .vertical, alignment: .center, spacing: 12)
        let scroll = UIScrollView()
        content.translatesAutoresizingMaskIntoConstraints = false
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        scroll.addSubview(content)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            content.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 14),
            content.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -20),
            content.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            content.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
            picker.widthAnchor.constraint(lessThanOrEqualTo: content.widthAnchor, constant: -16),
        ])
    }

    private func finish(_ date: Date?) {
        dismiss(animated: true)
        onChoose(date)
    }
}
