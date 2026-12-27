import UIKit

final class SourcePickerView: UIView, UIGestureRecognizerDelegate {
    var onChange: ((ReadingSource, DemoMode) -> Void)?

    private let sampleDetails = UIStackView()
    private let demoButton = UIButton(type: .system)
    private let measuredButton = UIButton(type: .system)
    private let modeButton = UIButton(type: .system)
    private let sampleNote = UILabel()
    private let demoUnderline = UIView()
    private let measuredUnderline = UIView()

    private var source: ReadingSource = .measured
    private var demoMode: DemoMode = .sample
    private weak var scrollPan: UIPanGestureRecognizer?
    private var swipeExclusions: [UIView] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = AppTheme.surface

        let columns = UIStackView(arrangedSubviews: [
            makeTab(title: "デモ・再生", button: demoButton, underline: demoUnderline, source: .simulation),
            makeTab(title: "実測", button: measuredButton, underline: measuredUnderline, source: .measured),
        ])
        columns.distribution = .fillEqually

        let separator = UIView()
        separator.backgroundColor = AppTheme.border
        separator.heightAnchor.constraint(equalToConstant: 1 / max(traitCollection.displayScale, 1)).isActive = true

        let displayLabel = UILabel()
        displayLabel.text = "表示データ"
        displayLabel.font = .preferredFont(forTextStyle: .subheadline)
        displayLabel.adjustsFontForContentSizeCategory = true
        displayLabel.textColor = AppTheme.label
        displayLabel.numberOfLines = 0

        var modeConfiguration = UIButton.Configuration.gray()
        modeConfiguration.image = UIImage(systemName: "chevron.down")
        modeConfiguration.preferredSymbolConfigurationForImage = .init(textStyle: .caption1)
        modeConfiguration.imagePlacement = .trailing
        modeConfiguration.indicator = .none
        modeConfiguration.imagePadding = 8
        modeConfiguration.baseForegroundColor = AppTheme.label
        modeButton.configuration = modeConfiguration
        modeButton.showsMenuAsPrimaryAction = true
        modeButton.accessibilityLabel = "表示データ"
        let modeHeight = modeButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44)
        modeHeight.priority = .init(999)
        modeHeight.isActive = true

        let modeRow = UIStackView(arrangedSubviews: [displayLabel, modeButton, UIView()])
        modeRow.alignment = .center
        modeRow.spacing = 10
        displayLabel.setContentHuggingPriority(.required, for: .horizontal)
        modeButton.setContentHuggingPriority(.required, for: .horizontal)

        sampleNote.text = "校正済みを想定した架空の計測データと気象予報です。"
        sampleNote.font = .preferredFont(forTextStyle: .footnote)
        sampleNote.adjustsFontForContentSizeCategory = true
        sampleNote.textColor = AppTheme.secondaryText
        sampleNote.numberOfLines = 0

        sampleDetails.axis = .vertical
        sampleDetails.spacing = 5
        sampleDetails.isLayoutMarginsRelativeArrangement = true
        sampleDetails.directionalLayoutMargins = .init(top: 8, leading: 16, bottom: 8, trailing: 16)
        sampleDetails.addArrangedSubview(modeRow)
        sampleDetails.addArrangedSubview(sampleNote)

        let layout = UIStackView(arrangedSubviews: [columns, separator, sampleDetails])
        layout.axis = .vertical
        layout.translatesAutoresizingMaskIntoConstraints = false
        addSubview(layout)
        NSLayoutConstraint.activate([
            layout.leadingAnchor.constraint(equalTo: leadingAnchor),
            layout.trailingAnchor.constraint(equalTo: trailingAnchor),
            layout.topAnchor.constraint(equalTo: topAnchor),
            layout.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        setSelection(source: source, demoMode: demoMode)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func enableSourceSwipe(in view: UIView, alongside scrollView: UIScrollView, excluding views: [UIView]) {
        scrollPan = scrollView.panGestureRecognizer
        swipeExclusions = views
        let pan = UIPanGestureRecognizer(target: self, action: #selector(handleSourceSwipe(_:)))
        pan.maximumNumberOfTouches = 1
        pan.delegate = self
        view.addGestureRecognizer(pan)
    }

    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let pan = gestureRecognizer as? UIPanGestureRecognizer, pan.delegate === self else {
            return super.gestureRecognizerShouldBegin(gestureRecognizer)
        }
        return swipeDestination(for: pan.velocity(in: pan.view)) != nil
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard let hitView = touch.view else { return true }
        return !swipeExclusions.contains { hitView.isDescendant(of: $0) }
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        otherGestureRecognizer === scrollPan
    }

    @objc private func handleSourceSwipe(_ pan: UIPanGestureRecognizer) {
        guard pan.state == .ended else { return }
        let movement = pan.translation(in: pan.view)
        guard abs(movement.x) >= 44, let destination = swipeDestination(for: movement) else { return }
        select(source: destination, demoMode: demoMode)
    }

    private func swipeDestination(for movement: CGPoint) -> ReadingSource? {
        guard abs(movement.x) > abs(movement.y) * 1.5 else { return nil }
        let leftToRight = effectiveUserInterfaceLayoutDirection == .leftToRight
        let target: ReadingSource = (movement.x < 0) == leftToRight ? .measured : .simulation
        return target == source ? nil : target
    }

    func setSelection(source: ReadingSource, demoMode: DemoMode) {
        self.source = source
        self.demoMode = demoMode
        update(button: demoButton, underline: demoUnderline, selected: source == .simulation)
        update(button: measuredButton, underline: measuredUnderline, selected: source == .measured)
        sampleDetails.isHidden = source != .simulation
        sampleNote.isHidden = demoMode != .sample
        modeButton.configuration?.title = demoMode.title
        modeButton.accessibilityValue = demoMode.title
        modeButton.menu = UIMenu(
            children: DemoMode.allCases.map { mode in
                UIAction(title: mode.title, state: mode == demoMode ? .on : .off) { [weak self] _ in
                    self?.select(source: .simulation, demoMode: mode)
                }
            })
    }

    private func makeTab(title: String, button: UIButton, underline: UIView, source: ReadingSource) -> UIView {
        let container = UIView()
        var configuration = UIButton.Configuration.plain()
        configuration.title = title
        configuration.contentInsets = .init(top: 10, leading: 4, bottom: 10, trailing: 4)
        button.configuration = configuration
        button.titleLabel?.adjustsFontForContentSizeCategory = true
        button.addAction(
            UIAction { [weak self] _ in
                guard let self else { return }
                select(source: source, demoMode: demoMode)
            }, for: .touchUpInside)
        underline.backgroundColor = AppTheme.accent
        underline.isUserInteractionEnabled = false
        for item in [button, underline] {
            item.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(item)
        }
        NSLayoutConstraint.activate([
            button.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            button.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            button.topAnchor.constraint(equalTo: container.topAnchor),
            button.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
            underline.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            underline.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            underline.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            underline.heightAnchor.constraint(equalToConstant: 3),
        ])
        return container
    }

    private func update(button: UIButton, underline: UIView, selected: Bool) {
        button.configuration?.baseForegroundColor = selected ? AppTheme.accent : AppTheme.secondaryText
        button.configuration?.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var updated = attributes
            let weight: UIFont.Weight = selected ? .semibold : .regular
            updated.font = UIFontMetrics(forTextStyle: .subheadline)
                .scaledFont(for: .systemFont(ofSize: 15, weight: weight))
            return updated
        }
        underline.isHidden = !selected
        button.accessibilityTraits = selected ? [.button, .selected] : .button
    }

    private func select(source: ReadingSource, demoMode: DemoMode) {
        guard source != self.source || demoMode != self.demoMode else { return }
        setSelection(source: source, demoMode: demoMode)
        onChange?(source, demoMode)
    }
}
