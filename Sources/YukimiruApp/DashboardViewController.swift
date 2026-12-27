import UIKit

@MainActor
final class DashboardViewController: UIViewController {
    var onSourceChanged: ((ReadingSource, DemoMode) -> Void)?
    var onShowDataSources: (() -> Void)?

    private let api: YukimiruAPI
    private let calibration: CalibrationStore
    private var source: ReadingSource
    private var demoMode: DemoMode = .sample
    private var isSample: Bool { source == .simulation && demoMode == .sample }
    private var isReplay: Bool { source == .simulation && !isSample }

    private let sourcePicker = SourcePickerView()
    private let scroll = UIScrollView()
    private let content = UIStackView()
    private let refreshControl = UIRefreshControl()
    private let dateLabel = DashboardContent.label("", style: .footnote, color: AppTheme.secondaryText)
    private let progress = UIActivityIndicatorView(style: .medium)
    private let loadingLabel = DashboardContent.label("データを読み込んでいます…", style: .footnote, color: AppTheme.secondaryText)
    private let failureTitle = DashboardContent.heading("データを取得できませんでした。", style: .subheadline)
    private let failureDescription = DashboardContent.label("", style: .footnote, color: AppTheme.secondaryText)
    private let loadingRow = UIStackView()
    private let failureBanner = UIStackView()
    private let roof = RoofSceneView(frame: .zero)
    private let roofFacts = UIStackView()
    private let previousReading = DashboardContent.label("前回の計測値です。", style: .caption2, color: AppTheme.secondaryText)
    private let roofDetails = DashboardContent.label("", style: .footnote, color: AppTheme.secondaryText)
    private let recommendationCaveat = DashboardContent.label("", style: .footnote, color: AppTheme.secondaryText)
    private let outlook = SnowOutlookView()
    private let recommendation = SnowRemovalRecommendationView()
    private let sensorReadings = DashboardSensorReadingsView()

    private var dashboard: Dashboard?
    private var dashboardFailed = false
    private var dashboardReceivedAt: ContinuousClock.Instant?
    private var dashboardTask: Task<Void, Never>?
    private var queuedDashboardRefresh = false
    private var lastEventAt: ContinuousClock.Instant?
    private var eventsTask: Task<Void, Never>?
    private var fallbackTask: Task<Void, Never>?
    private var weather: WeatherForecast?
    private var weatherTask: Task<Void, Never>?
    private var weatherRefreshTask: Task<Void, Never>?
    private var recommendationTask: Task<Void, Never>?
    private var needsRecommendation = true
    private var isOnScreen = false
    private var isRunning = false
    private var generation: UInt64 = 0

    private let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ja_JP")
        formatter.timeZone = TimeZone(identifier: "Asia/Tokyo")
        formatter.dateFormat = "yyyy/M/d H:mm"
        return formatter
    }()

    init(api: YukimiruAPI, source: ReadingSource, calibration: CalibrationStore) {
        self.api = api
        self.source = source
        self.calibration = calibration
        super.init(nibName: nil, bundle: nil)
        title = "概要"
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = AppTheme.surface
        setUpLayout()
        observeAppActivity()
        configureSelection()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        isOnScreen = true
        renderDashboard()
        startUpdates()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        isOnScreen = false
        stopUpdates()
    }

    func setSource(_ newSource: ReadingSource, demoMode newMode: DemoMode) {
        guard source != newSource || demoMode != newMode else { return }
        stopUpdates()
        source = newSource
        demoMode = newMode
        dashboard = nil
        dashboardReceivedAt = nil
        dashboardFailed = false
        needsRecommendation = true
        guard isViewLoaded else { return }
        configureSelection()
        scroll.setContentOffset(.zero, animated: false)
        startUpdates()
    }

    private func setUpLayout() {
        sourcePicker.translatesAutoresizingMaskIntoConstraints = false
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.accessibilityIdentifier = "overview.scroll"
        scroll.alwaysBounceVertical = true
        scroll.keyboardDismissMode = .interactive
        scroll.refreshControl = refreshControl
        refreshControl.tintColor = AppTheme.accent
        refreshControl.addTarget(self, action: #selector(refreshPulled), for: .valueChanged)
        view.addSubview(sourcePicker)
        view.addSubview(scroll)
        scroll.addSubview(content)

        content.translatesAutoresizingMaskIntoConstraints = false
        content.axis = .vertical
        content.spacing = 12
        content.isLayoutMarginsRelativeArrangement = true
        content.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 16, leading: 16, bottom: 28, trailing: 16)

        let safeArea = view.safeAreaLayoutGuide
        let contentGuide = scroll.contentLayoutGuide
        let scrollBottom = scroll.bottomAnchor.constraint(equalTo: safeArea.bottomAnchor)
        scrollBottom.priority = .defaultHigh
        NSLayoutConstraint.activate([
            sourcePicker.topAnchor.constraint(equalTo: safeArea.topAnchor),
            sourcePicker.leadingAnchor.constraint(equalTo: safeArea.leadingAnchor),
            sourcePicker.trailingAnchor.constraint(equalTo: safeArea.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: sourcePicker.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: safeArea.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: safeArea.trailingAnchor),
            scroll.bottomAnchor.constraint(lessThanOrEqualTo: view.keyboardLayoutGuide.topAnchor),
            scrollBottom,
            content.leadingAnchor.constraint(equalTo: contentGuide.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: contentGuide.trailingAnchor),
            content.topAnchor.constraint(equalTo: contentGuide.topAnchor),
            content.bottomAnchor.constraint(equalTo: contentGuide.bottomAnchor),
            content.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
            roof.heightAnchor.constraint(equalToConstant: 300),
        ])

        let heading = DashboardContent.heading("屋根雪のようす", style: .title2)
        let header = UIStackView(arrangedSubviews: [heading, dateLabel])
        header.axis = .vertical
        header.spacing = 4
        content.addArrangedSubview(header)
        setUpStatus()
        content.addArrangedSubview(roof)
        roofFacts.spacing = 12
        let roofSummary = UIStackView(arrangedSubviews: [roofFacts, previousReading, roofDetails, recommendationCaveat])
        roofSummary.axis = .vertical
        roofSummary.spacing = 12
        content.addArrangedSubview(roofSummary)
        content.setCustomSpacing(26, after: roofSummary)
        content.addArrangedSubview(outlook)
        content.setCustomSpacing(26, after: outlook)
        content.addArrangedSubview(recommendation)
        content.setCustomSpacing(26, after: recommendation)
        content.addArrangedSubview(sensorReadings)

        sourcePicker.onChange = { [weak self] source, mode in
            self?.setSource(source, demoMode: mode)
            self?.onSourceChanged?(source, mode)
        }
        outlook.onShowDataSources = { [weak self] in self?.onShowDataSources?() }
        recommendation.onRequest = { [weak self] threshold in self?.loadRecommendation(threshold: threshold) }
    }

    private func setUpStatus() {
        loadingRow.alignment = .center
        loadingRow.spacing = 8
        progress.color = AppTheme.accent
        progress.isAccessibilityElement = false
        loadingRow.addArrangedSubview(progress)
        loadingRow.addArrangedSubview(loadingLabel)
        content.addArrangedSubview(loadingRow)

        let retry = UIButton(type: .system)
        var retryStyle = UIButton.Configuration.tinted()
        retryStyle.title = "再試行"
        retryStyle.baseForegroundColor = AppTheme.accent
        retryStyle.cornerStyle = .medium
        retry.configuration = retryStyle
        let retryHeight = retry.heightAnchor.constraint(greaterThanOrEqualToConstant: 44)
        retryHeight.priority = .defaultHigh
        retryHeight.isActive = true
        retry.addTarget(self, action: #selector(refreshPulled), for: .touchUpInside)
        failureBanner.axis = .vertical
        failureBanner.spacing = 6
        failureBanner.isLayoutMarginsRelativeArrangement = true
        failureBanner.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12)
        failureBanner.backgroundColor = UIColor.systemRed.withAlphaComponent(0.08)
        failureBanner.layer.cornerRadius = 8
        failureTitle.textColor = .systemRed
        failureBanner.addArrangedSubview(failureTitle)
        failureBanner.addArrangedSubview(failureDescription)
        failureBanner.addArrangedSubview(DashboardContent.leading(retry))
        content.addArrangedSubview(failureBanner)
    }

    private func observeAppActivity() {
        NotificationCenter.default.addObserver(
            self, selector: #selector(startUpdates), name: UIApplication.didBecomeActiveNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(stopUpdates), name: UIApplication.didEnterBackgroundNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(renderDashboard), name: UIContentSizeCategory.didChangeNotification, object: nil)
    }

    private func configureSelection() {
        sourcePicker.setSelection(source: source, demoMode: demoMode)
        recommendation.configure(source: source, sample: isSample)
        recommendation.update(recommendation: nil)
        if isSample {
            dashboard = DemoData.sessionDashboard
            outlook.update(forecast: DemoData.weather(now: DemoData.sessionDate), now: DemoData.sessionDate)
        } else {
            outlook.update(forecast: weather)
        }
        renderDashboard()
    }

    @objc private func startUpdates() {
        guard isOnScreen, !isRunning, UIApplication.shared.applicationState == .active else { return }
        isRunning = true
        if !isSample {
            loadDashboard()
            startReadingUpdates()
            loadWeather()
        }
        if needsRecommendation { loadRecommendation(threshold: recommendation.threshold) }
    }

    @objc private func stopUpdates() {
        isRunning = false
        generation &+= 1
        queuedDashboardRefresh = false
        lastEventAt = nil
        dashboardTask?.cancel()
        dashboardTask = nil
        eventsTask?.cancel()
        eventsTask = nil
        fallbackTask?.cancel()
        fallbackTask = nil
        weatherTask?.cancel()
        weatherTask = nil
        weatherRefreshTask?.cancel()
        weatherRefreshTask = nil
        recommendationTask?.cancel()
        recommendationTask = nil
        refreshControl.endRefreshing()
    }

    @objc private func refreshPulled() {
        guard isRunning else {
            refreshControl.endRefreshing()
            return
        }
        if !isSample {
            loadDashboard()
            loadWeather()
        }
        loadRecommendation(threshold: recommendation.threshold)
        endManualRefreshIfIdle()
    }

    private func loadDashboard() {
        guard isRunning, !isSample else { return }
        guard dashboardTask == nil else {
            queuedDashboardRefresh = true
            return
        }
        let generation = self.generation
        dashboardTask = Task { [weak self, api, source] in
            do {
                let data = try await api.dashboard(source: source)
                self?.finishDashboard(data, generation: generation)
            } catch {
                if !Task.isCancelled { self?.finishDashboard(nil, generation: generation) }
            }
        }
    }

    private func finishDashboard(_ data: Dashboard?, generation: UInt64) {
        guard generation == self.generation else { return }
        dashboardTask = nil
        dashboardFailed = data == nil
        if let data {
            dashboard = data
            dashboardReceivedAt = .now
        }
        renderDashboard()
        if queuedDashboardRefresh {
            queuedDashboardRefresh = false
            loadDashboard()
        }
        endManualRefreshIfIdle()
    }

    private func startReadingUpdates() {
        let generation = self.generation
        eventsTask = Task { [weak self, api, source] in
            var delay = 3
            while !Task.isCancelled {
                do {
                    for try await _ in api.events(source: source) {
                        delay = 3
                        self?.receivedEvent(generation: generation)
                    }
                } catch {
                    guard !Task.isCancelled else { return }
                }
                self?.streamEnded(generation: generation)
                do {
                    try await Task.sleep(for: .seconds(delay))
                } catch {
                    return
                }
                delay = min(delay * 2, 30)
            }
        }
        fallbackTask = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .seconds(30))
                } catch {
                    return
                }
                self?.fallbackTick(generation: generation)
            }
        }
    }

    private func receivedEvent(generation: UInt64) {
        guard generation == self.generation else { return }
        lastEventAt = .now
        loadDashboard()
    }

    private func streamEnded(generation: UInt64) {
        guard generation == self.generation else { return }
        lastEventAt = nil
    }

    private func fallbackTick(generation: UInt64) {
        guard generation == self.generation else { return }
        outlook.refreshLiveClock()
        let streamIsFresh = lastEventAt.map { $0.duration(to: .now) <= .seconds(90) } ?? false
        if dashboardFailed || !streamIsFresh {
            loadDashboard()
        }
        if !dashboardFailed, isStale, let dashboard, !dashboard.stale {
            renderDashboard()
        }
    }

    private func loadWeather() {
        guard isRunning, !isSample, weatherTask == nil else { return }
        weatherRefreshTask?.cancel()
        weatherRefreshTask = nil
        let generation = self.generation
        weatherTask = Task { [weak self, api] in
            do {
                let result = try await api.weather()
                self?.finishWeather(result, generation: generation)
            } catch {
                if !Task.isCancelled { self?.finishWeather(nil, generation: generation) }
            }
        }
    }

    private func finishWeather(_ result: WeatherForecast?, generation: UInt64) {
        guard generation == self.generation else { return }
        weatherTask = nil
        if let result { weather = result }
        outlook.update(forecast: weather, failed: result == nil)
        let retryDelay = result?.status == .fresh ? 30 * 60 : 60
        weatherRefreshTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(retryDelay))
            } catch {
                return
            }
            guard let self, self.generation == generation else { return }
            self.weatherRefreshTask = nil
            self.loadWeather()
        }
        endManualRefreshIfIdle()
    }

    private func loadRecommendation(threshold: Double) {
        guard isRunning, !isReplay else { return }
        recommendationTask?.cancel()
        needsRecommendation = true
        recommendation.update(recommendation: nil)
        let generation = self.generation
        recommendationTask = Task { [weak self, api, source] in
            do {
                let result = try await api.snowRemovalRecommendation(source: source, thresholdKg: threshold)
                guard !Task.isCancelled else { return }
                self?.finishRecommendation(result, generation: generation)
            } catch {
                if !Task.isCancelled { self?.finishRecommendation(nil, generation: generation) }
            }
        }
    }

    private func finishRecommendation(_ value: SnowRemovalRecommendation?, generation: UInt64) {
        guard generation == self.generation else { return }
        recommendationTask = nil
        needsRecommendation = value == nil
        recommendation.update(recommendation: value, failed: value == nil)
        endManualRefreshIfIdle()
    }

    private func endManualRefreshIfIdle() {
        if dashboardTask == nil && weatherTask == nil && recommendationTask == nil {
            refreshControl.endRefreshing()
        }
    }

    private var isStale: Bool {
        guard let dashboard else { return false }
        if dashboard.stale { return true }
        guard !isSample, let latest = dashboard.latest, let receivedAt = dashboardReceivedAt else { return false }
        if let serverTime = dashboard.serverTime {
            return receivedAt.duration(to: .now) > .seconds(max(0, 600 - serverTime.timeIntervalSince(latest.observedAt)))
        }
        return receivedAt.duration(to: .now) > .seconds(600)
    }

    @objc private func renderDashboard() {
        let latestTime = dashboard?.latest?.observedAt
        let loading = dashboard == nil && !dashboardFailed
        let formattedTime = latestTime.map { dateFormatter.string(from: $0) }
        dateLabel.text = "\(isSample ? "サンプル日時" : "最終計測") \(formattedTime ?? (loading ? "—" : "未取得"))"
        loadingRow.isHidden = !loading
        if loading { progress.startAnimating() } else { progress.stopAnimating() }
        failureBanner.isHidden = !dashboardFailed
        failureDescription.text = dashboard == nil ? "通信環境やサーバーをご確認ください。" : "前回取得したデータを表示しています。"

        let previous = dashboard?.latest != nil && (isStale || dashboardFailed)
        renderRoof(loading: loading, outdated: isStale || dashboardFailed)
        previousReading.isHidden = !previous
        sensorReadings.isHidden = dashboard == nil && dashboardFailed
        if !sensorReadings.isHidden {
            sensorReadings.update(
                dashboard: dashboard, source: source, sample: isSample, showingPreviousReading: previous, calibration: calibration)
        }
    }

    private func renderRoof(loading: Bool, outdated: Bool) {
        let reference =
            isSample
            ? SnowDepthCalibration(
                deviceID: DemoData.deviceID,
                source: .simulation,
                referenceDistanceCm: DemoData.roofReferenceDistanceCM,
                calibratedAt: Date(timeIntervalSince1970: 946_684_800)
            )
            : calibration.roofCalibration(for: source)
        let depth = SnowDepthResult.estimate(dashboard: dashboard, calibration: reference, disconnected: outdated)
        roof.update(snowDepth: depth.depthCm)
        let strings = roofDepthStrings(depth)
        let removal = DashboardContent.status(isSample && depth.depthCm != nil ? "除雪推奨" : "判定不可", color: AppTheme.warning)
        let removalFact = UIStackView(arrangedSubviews: [
            DashboardContent.label("除雪の必要性", style: .caption1, color: AppTheme.secondaryText),
            DashboardContent.leading(removal),
        ])
        removalFact.axis = .vertical
        removalFact.spacing = 4
        removalFact.isAccessibilityElement = true
        removalFact.accessibilityLabel = "除雪の必要性、\(removal.text ?? "判定不可")"
        removalFact.accessibilityTraits = .staticText

        DashboardContent.clear(roofFacts)
        let stacked = traitCollection.preferredContentSizeCategory >= .extraExtraLarge
        roofFacts.axis = stacked ? .vertical : .horizontal
        roofFacts.alignment = stacked ? .fill : .center
        roofFacts.distribution = stacked ? .fill : .equalSpacing
        let weatherAndDepth = UIStackView()
        weatherAndDepth.axis = roofFacts.axis
        weatherAndDepth.alignment = roofFacts.alignment
        weatherAndDepth.spacing = 12
        if dashboard != nil || !dashboardFailed {
            weatherAndDepth.addArrangedSubview(DashboardContent.weather(dashboard: dashboard, demo: isSample, stacked: stacked))
        }
        weatherAndDepth.addArrangedSubview(
            DashboardContent.measurement(
                "積雪深", value: loading ? "―" : strings.label, unit: depth.depthCm == nil ? nil : "cm", prominent: true))
        roofFacts.addArrangedSubview(weatherAndDepth)
        roofFacts.addArrangedSubview(removalFact)
        var depthDetail = strings.detail
        if depth.status == .outOfRange, let distance = depth.distanceCm, let reference,
            SensorCatalog.formatted(distance, digits: 2) == SensorCatalog.formatted(reference.referenceDistanceCm, digits: 2)
        {
            depthDetail = depthDetail.map { $0 + "差は0.01 cm未満です。" }
        }
        roofDetails.text = loading ? nil : depthDetail
        roofDetails.isHidden = roofDetails.text == nil
        let calibratedLoads = source == .measured && LoadCellID.allCases.allSatisfy { calibration.loadCellCalibration(for: $0) != nil }
        recommendationCaveat.text =
            calibratedLoads
            ? "荷重から除雪の必要性を判定する基準は設定されていません。"
            : "荷重センサーが未校正のため、除雪の必要性は判定できません。"
        recommendationCaveat.isHidden = isSample
    }

    private func roofDepthStrings(_ depth: SnowDepthResult) -> (label: String, detail: String?) {
        switch depth.status {
        case .available:
            (SensorCatalog.formatted(depth.depthCm, digits: 2), nil)
        case .unconfigured:
            ("未校正", "無積雪時の基準距離を設定してください。")
        case .awaitingReading:
            ("計測待ち", "設定後の計測から反映します。")
        case .stale:
            ("更新なし", "新しい計測値の取得を待っています。")
        case .outOfRange:
            ("要確認", "計測距離が無積雪時の基準距離を超えています。")
        case .unavailable:
            ("未取得", "有効な超音波距離を取得できませんでした。")
        }
    }
}
