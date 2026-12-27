import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: windowScene)
        window.tintColor = AppTheme.accent
        window.rootViewController = YukimiruTabBarController()
        window.makeKeyAndVisible()
        self.window = window
    }
}

final class YukimiruTabBarController: UITabBarController {
    private enum Tab: Int {
        case overview, history, settings
    }

    private static let tourPreference = "yukimiru-first-visit-tour-v1"
    private let dashboard: DashboardViewController
    private let history: HistoryViewController
    private let settings: SettingsViewController

    init() {
        let api = YukimiruAPI()
        let calibration = CalibrationStore()
        dashboard = DashboardViewController(api: api, source: .measured, calibration: calibration)
        history = HistoryViewController(api: api, source: .measured)
        settings = SettingsViewController(api: api, calibration: calibration)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        let appearance = UITabBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = AppTheme.surface
        tabBar.standardAppearance = appearance
        tabBar.scrollEdgeAppearance = appearance
        tabBar.tintColor = AppTheme.accent

        viewControllers = [
            navigation(for: dashboard, label: "概要", icon: "house", selectedIcon: "house.fill"),
            navigation(for: history, label: "履歴", icon: "chart.line.uptrend.xyaxis", selectedIcon: "chart.xyaxis.line"),
            navigation(for: settings, label: "設定", icon: "gearshape", selectedIcon: "gearshape.fill")
        ]
        dashboard.onSourceChanged = { [weak self] source, mode in self?.setSource(source, demoMode: mode) }
        history.onSourceChanged = { [weak self] source, mode in self?.setSource(source, demoMode: mode) }
        dashboard.onShowDataSources = { [weak self] in
            guard let self else { return }
            selectedIndex = Tab.settings.rawValue
            settings.showDataSources()
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !UserDefaults.standard.bool(forKey: Self.tourPreference) else { return }
        UserDefaults.standard.set(true, forKey: Self.tourPreference)
        showTour()
    }

    private func setSource(_ source: ReadingSource, demoMode: DemoMode) {
        dashboard.setSource(source, demoMode: demoMode)
        history.setSource(source, demoMode: demoMode)
    }

    private func navigation(
        for controller: UIViewController,
        label: String,
        icon: String,
        selectedIcon: String
    ) -> UINavigationController {
        controller.navigationItem.titleView = brandView()
        controller.navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: "使い方",
            image: nil,
            primaryAction: UIAction { [weak self] _ in self?.showTour() }
        )

        let navigation = UINavigationController(rootViewController: controller)
        navigation.tabBarItem = UITabBarItem(
            title: label,
            image: UIImage(systemName: icon),
            selectedImage: UIImage(systemName: selectedIcon)
        )
        let appearance = UINavigationBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = AppTheme.surface
        navigation.navigationBar.standardAppearance = appearance
        navigation.navigationBar.scrollEdgeAppearance = appearance
        return navigation
    }

    private func brandView() -> UIView {
        let icon = UIImageView(image: UIImage(systemName: "snowflake"))
        icon.preferredSymbolConfiguration = .init(textStyle: .headline)
        icon.contentMode = .scaleAspectFit
        icon.tintColor = AppTheme.accent

        let name = UILabel()
        name.text = "ユキミル"
        name.textColor = AppTheme.accent
        name.font = .preferredFont(forTextStyle: .headline)
        name.adjustsFontForContentSizeCategory = true

        let brand = UIStackView(arrangedSubviews: [icon, name])
        brand.alignment = .center
        brand.spacing = 6
        brand.isAccessibilityElement = true
        brand.accessibilityLabel = "ユキミル"
        brand.accessibilityTraits = .header
        return brand
    }

    private func showTour() {
        guard presentedViewController == nil else { return }
        let tour = TutorialViewController()
        tour.sheetPresentationController?.detents = [.medium(), .large()]
        tour.sheetPresentationController?.prefersGrabberVisible = true
        present(tour, animated: true)
    }
}
