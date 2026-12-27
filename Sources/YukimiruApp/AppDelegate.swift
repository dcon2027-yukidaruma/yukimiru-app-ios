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
        #if DEBUG && targetEnvironment(simulator)
            window.rootViewController = UITestEnvironment.makeRootController() ?? YukimiruTabBarController()
        #else
            window.rootViewController = YukimiruTabBarController()
        #endif
        window.makeKeyAndVisible()
        self.window = window
    }
}

final class YukimiruTabBarController: UITabBarController, UINavigationControllerDelegate {
    private enum Tab: Int {
        case overview, history, settings
    }

    private static let tourPreference = "yukimiru-first-visit-tour-v1"
    private let preferences: UserDefaults
    private let dashboard: DashboardViewController
    private let history: HistoryViewController
    private let settings: SettingsViewController

    init(api: YukimiruAPI = YukimiruAPI(), preferences: UserDefaults = .standard) {
        self.preferences = preferences
        let calibration = CalibrationStore(defaults: preferences, deviceID: api.deviceID)
        dashboard = DashboardViewController(api: api, source: .measured, calibration: calibration)
        history = HistoryViewController(api: api, source: .measured, calibration: calibration)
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
        tabBar.tintColor = AppTheme.brandAccent

        viewControllers = [
            navigation(for: dashboard, label: "概要", icon: "NavigationOverview"),
            navigation(for: history, label: "履歴", icon: "NavigationHistory"),
            navigation(for: settings, label: "設定", icon: "NavigationSettings"),
        ]
        dashboard.onSourceChanged = { [weak self] source, mode in self?.setSource(source, demoMode: mode) }
        history.onSourceChanged = { [weak self] source, mode in self?.setSource(source, demoMode: mode) }
        dashboard.onShowDataSources = { [weak self] in
            guard let self else { return }
            settings.showDataSources()
            selectedIndex = Tab.settings.rawValue
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !preferences.bool(forKey: Self.tourPreference), presentedViewController == nil else { return }

        let tour = TutorialViewController { [weak self] in
            guard let self, !preferences.bool(forKey: Self.tourPreference) else { return }
            preferences.set(true, forKey: Self.tourPreference)
            dismiss(animated: true)
        }
        tour.modalPresentationStyle = .pageSheet
        tour.isModalInPresentation = true
        tour.sheetPresentationController?.detents = [.large()]
        present(tour, animated: true)
    }

    func navigationController(
        _ navigationController: UINavigationController,
        willShow viewController: UIViewController,
        animated: Bool
    ) {
        let isRoot = navigationController.viewControllers.first === viewController
        navigationController.setNavigationBarHidden(isRoot, animated: animated)
    }

    private func setSource(_ source: ReadingSource, demoMode: DemoMode) {
        dashboard.setSource(source, demoMode: demoMode)
        history.setSource(source, demoMode: demoMode)
    }

    private func navigation(
        for controller: UIViewController,
        label: String,
        icon: String
    ) -> UINavigationController {
        let navigation = UINavigationController(rootViewController: controller)
        navigation.delegate = self
        navigation.setNavigationBarHidden(true, animated: false)
        navigation.tabBarItem = UITabBarItem(title: label, image: UIImage(named: icon), selectedImage: nil)
        let appearance = UINavigationBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = AppTheme.surface
        navigation.navigationBar.standardAppearance = appearance
        navigation.navigationBar.scrollEdgeAppearance = appearance
        return navigation
    }
}
