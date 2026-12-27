import UIKit

final class TutorialViewController: UIViewController {
    private struct Step {
        let title: String
        let icon: String
        let description: String
    }

    private static let steps: [Step] = [
        .init(
            title: "概要",
            icon: "house",
            description: "屋根雪の3D表示や最新の計測値、降雪・除雪の見通しを確認できます。上部のタブで実測とデモ・再生を切り替えられます。"
        ),
        .init(
            title: "履歴",
            icon: "chart.line.uptrend.xyaxis",
            description: "項目や期間を選んで、過去の計測値の推移をグラフや一覧で確認できます。"
        ),
        .init(
            title: "設定",
            icon: "gearshape",
            description: "積雪深を推定するための、雪がないときの基準距離を設定できます。荷重センサーの校正やデータの出典も確認できます。"
        )
    ]

    private let heading = UILabel()
    private let descriptionLabel = UILabel()
    private let icon = UIImageView()
    private let progress = UIPageControl()
    private let nextButton = UIButton(type: .system)
    private var index = 0

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = AppTheme.surface

        icon.preferredSymbolConfiguration = .init(pointSize: 24, weight: .medium)
        icon.tintColor = AppTheme.accent
        icon.contentMode = .center
        icon.isAccessibilityElement = false
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: 44),
            icon.heightAnchor.constraint(equalToConstant: 44)
        ])

        heading.font = .preferredFont(forTextStyle: .title2)
        heading.textColor = AppTheme.label
        heading.accessibilityTraits = .header
        heading.adjustsFontForContentSizeCategory = true
        heading.numberOfLines = 0

        let header = UIStackView(arrangedSubviews: [icon, heading])
        header.alignment = .center
        header.spacing = 8

        descriptionLabel.font = .preferredFont(forTextStyle: .body)
        descriptionLabel.textColor = AppTheme.secondaryText
        descriptionLabel.adjustsFontForContentSizeCategory = true
        descriptionLabel.numberOfLines = 0

        progress.numberOfPages = Self.steps.count
        progress.currentPageIndicatorTintColor = AppTheme.accent
        progress.pageIndicatorTintColor = AppTheme.border
        progress.accessibilityLabel = "使い方のページ"
        progress.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            index = progress.currentPage
            updateStep()
        }, for: .valueChanged)

        progress.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        let pagination = UIStackView(arrangedSubviews: [progress])
        pagination.axis = .vertical
        pagination.alignment = .center

        var nextConfiguration = UIButton.Configuration.filled()
        nextConfiguration.baseBackgroundColor = AppTheme.accent
        nextConfiguration.baseForegroundColor = AppTheme.surface
        nextButton.configuration = nextConfiguration
        nextButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        nextButton.addAction(UIAction { [weak self] _ in self?.advance() }, for: .touchUpInside)

        let close = UIButton(type: .system)
        close.configuration = .plain()
        close.configuration?.title = "閉じる"
        close.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        close.addAction(UIAction { [weak self] _ in self?.dismiss(animated: true) }, for: .touchUpInside)

        let actions = UIStackView(arrangedSubviews: [close, nextButton])
        actions.distribution = .fillEqually
        actions.spacing = 12

        let elements = UIStackView(arrangedSubviews: [header, descriptionLabel, pagination, actions])
        elements.axis = .vertical
        elements.spacing = 12

        let scroll = UIScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        elements.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        scroll.addSubview(elements)
        let safeArea = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: safeArea.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: safeArea.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: safeArea.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: safeArea.bottomAnchor),
            elements.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: 24),
            elements.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -24),
            elements.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 18),
            elements.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -16),
            elements.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -48)
        ])
        updateStep()
    }

    private func advance() {
        guard index + 1 < Self.steps.count else {
            dismiss(animated: true)
            return
        }
        index += 1
        updateStep()
        UIAccessibility.post(notification: .layoutChanged, argument: heading)
    }

    private func updateStep() {
        let step = Self.steps[index]
        icon.image = UIImage(systemName: step.icon)
        heading.text = step.title
        descriptionLabel.text = step.description
        progress.currentPage = index
        nextButton.configuration?.title = index + 1 == Self.steps.count ? "完了" : "次へ"
    }
}
