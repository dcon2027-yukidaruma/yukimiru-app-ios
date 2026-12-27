import UIKit

final class TutorialViewController: UIViewController {
    private struct Feature {
        let title: String
        let icon: String
        let detail: String
    }

    private static let features: [Feature] = [
        .init(
            title: "屋根のようす",
            icon: "NavigationOverview",
            detail: "屋根をドラッグで回転、ピンチで拡大・縮小できます。実測とデモ・再生は上部のタブで切り替えられます。"
        ),
        .init(
            title: "計測の履歴",
            icon: "NavigationHistory",
            detail: "項目や期間を選ぶと、気温などの推移をグラフと一覧で確認できます。"
        ),
        .init(
            title: "設定",
            icon: "NavigationSettings",
            detail: "雪がないときの基準距離を設定すると、屋根の積雪深を推定できます。"
        ),
    ]

    private let onContinue: () -> Void

    init(onContinue: @escaping () -> Void) {
        self.onContinue = onContinue
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = AppTheme.surface
        view.accessibilityViewIsModal = true

        let heading = label("ユキミルへようこそ", style: .largeTitle)
        if let bold = heading.font.fontDescriptor.withSymbolicTraits(.traitBold) {
            heading.font = UIFont(descriptor: bold, size: 0)
        }
        heading.textAlignment = .center
        heading.accessibilityTraits.insert(.header)

        let subtitle = label("屋根の積雪と、降雪・除雪の見通しを確認できます。", style: .body, color: AppTheme.secondaryText)
        subtitle.textAlignment = .center

        let brand = mark("BrandSnowflake", size: 48, padding: 18)
        let introduction = UIStackView(arrangedSubviews: [brand, heading, subtitle])
        introduction.axis = .vertical
        introduction.alignment = .center
        introduction.spacing = 12
        introduction.setCustomSpacing(18, after: brand)
        heading.widthAnchor.constraint(lessThanOrEqualTo: introduction.widthAnchor).isActive = true
        subtitle.widthAnchor.constraint(lessThanOrEqualTo: introduction.widthAnchor).isActive = true

        let features = UIStackView(arrangedSubviews: Self.features.map(featureRow))
        features.axis = .vertical
        features.spacing = 18
        features.isLayoutMarginsRelativeArrangement = true
        features.directionalLayoutMargins = .init(top: 18, leading: 14, bottom: 18, trailing: 14)
        features.backgroundColor = AppTheme.groupedBackground
        features.layer.cornerRadius = 20
        features.layer.cornerCurve = .continuous

        let content = UIStackView(arrangedSubviews: [introduction, features])
        content.axis = .vertical
        content.spacing = 24

        var configuration = UIButton.Configuration.filled()
        configuration.title = "続ける"
        configuration.titleLineBreakMode = .byWordWrapping
        configuration.baseBackgroundColor = AppTheme.accent
        configuration.baseForegroundColor = AppTheme.accentForeground
        configuration.cornerStyle = .large
        configuration.contentInsets = .init(top: 12, leading: 20, bottom: 12, trailing: 20)
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = UIFont.preferredFont(forTextStyle: .headline)
            return attributes
        }
        let button = UIButton(configuration: configuration)
        button.accessibilityIdentifier = "welcome.continue"
        button.titleLabel?.adjustsFontForContentSizeCategory = true
        button.addAction(UIAction { [weak self] _ in self?.onContinue() }, for: .touchUpInside)

        let scroll = UIScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        content.translatesAutoresizingMaskIntoConstraints = false
        button.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        scroll.addSubview(content)
        view.addSubview(button)

        let safe = view.safeAreaLayoutGuide
        let contentWidth = content.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -48)
        contentWidth.priority = .defaultHigh
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: safe.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: button.topAnchor, constant: -8),
            scroll.contentLayoutGuide.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
            content.centerXAnchor.constraint(equalTo: scroll.contentLayoutGuide.centerXAnchor),
            content.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 28),
            content.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -24),
            content.widthAnchor.constraint(lessThanOrEqualTo: scroll.frameLayoutGuide.widthAnchor, constant: -48),
            content.widthAnchor.constraint(lessThanOrEqualToConstant: 480),
            contentWidth,
            button.centerXAnchor.constraint(equalTo: safe.centerXAnchor),
            button.widthAnchor.constraint(equalTo: content.widthAnchor),
            button.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -16),
            button.heightAnchor.constraint(greaterThanOrEqualToConstant: 54),
        ])
    }

    private func featureRow(_ feature: Feature) -> UIView {
        let title = label(feature.title, style: .headline)
        title.accessibilityTraits.insert(.header)
        let text = UIStackView(arrangedSubviews: [title, label(feature.detail, style: .subheadline, color: AppTheme.secondaryText)])
        text.axis = .vertical
        text.spacing = 4

        let row = UIStackView(arrangedSubviews: [mark(feature.icon, size: 21, padding: 9), text])
        row.alignment = .top
        row.spacing = 12
        return row
    }

    private func label(_ text: String, style: UIFont.TextStyle, color: UIColor = AppTheme.label) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = .preferredFont(forTextStyle: style)
        label.textColor = color
        label.adjustsFontForContentSizeCategory = true
        label.numberOfLines = 0
        return label
    }

    private func mark(_ name: String, size: CGFloat, padding: CGFloat) -> UIView {
        let background = UIView()
        background.backgroundColor = AppTheme.brandAccent.withAlphaComponent(0.12)
        background.layer.cornerRadius = padding + 4
        background.layer.cornerCurve = .continuous
        background.isAccessibilityElement = false

        let image = UIImageView(image: UIImage(named: name))
        image.tintColor = AppTheme.brandAccent
        image.contentMode = .scaleAspectFit
        image.translatesAutoresizingMaskIntoConstraints = false
        image.isAccessibilityElement = false
        background.addSubview(image)
        NSLayoutConstraint.activate([
            background.widthAnchor.constraint(equalToConstant: size + 2 * padding),
            background.heightAnchor.constraint(equalTo: background.widthAnchor),
            image.centerXAnchor.constraint(equalTo: background.centerXAnchor),
            image.centerYAnchor.constraint(equalTo: background.centerYAnchor),
            image.widthAnchor.constraint(equalToConstant: size),
            image.heightAnchor.constraint(equalTo: image.widthAnchor),
        ])
        return background
    }
}
