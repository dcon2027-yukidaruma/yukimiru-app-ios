import UIKit

@MainActor
final class HistoryViewController: UIViewController {
    var onSourceChanged: ((ReadingSource, DemoMode) -> Void)?

    private enum Operation {
        case reload
        case refresh
        case page(Int)
    }

    private enum DateField {
        case start
        case end
    }

    private let api: YukimiruAPI
    private let calibrationStore: CalibrationStore
    private var source: ReadingSource
    private var demoMode: DemoMode = .sample
    private var startDate: Date?
    private var endDate: Date?
    private var activeDateField: DateField?
    private var metricID: String?
    private var stateFilter: SensorState?
    private var activeCalibration: LoadCellCalibration?
    private var historyView: HistoryViewSnapshot?
    private var legacyHistory: HistoryLegacySnapshot?
    private var legacySources: Set<ReadingSource> = []
    private var display: HistoryDisplay?
    private var latestKnown: Date?
    private var pendingUpdates = false
    private var failedOperation: Operation?
    private var loadingPage = false
    private var visible = false
    private var requestID = UUID()
    private var loadTask: Task<Void, Never>?
    private var pollTask: Task<Void, Never>?
    private var eventTask: Task<Void, Never>?
    private var lastFetch = Date.distantPast
    private var lastEvent = Date.distantPast

    private let sourcePicker = SourcePickerView()
    private let scroll = UIScrollView()
    private let refreshControl = UIRefreshControl()
    private let content = UIStackView()
    private let dates = UIStackView()
    private let status = HistoryUI.label(style: .footnote, color: AppTheme.secondaryText)
    private let progress = UIActivityIndicatorView(style: .medium)
    private let retry = HistoryUI.button("再試行")
    private let metricButton = HistoryUI.menuButton("計測項目")
    private let startButton = HistoryUI.button("指定なし")
    private let endButton = HistoryUI.button("指定なし")
    private lazy var startDateRow = HistoryUI.dateRow("開始日", button: startButton)
    private lazy var endDateRow = HistoryUI.dateRow("終了日", button: endButton)
    private lazy var dateCalendar: HistoryInlineCalendar = {
        let calendar = HistoryInlineCalendar()
        calendar.onChoose = { [weak self] date in
            self?.applyDate(date)
        }
        return calendar
    }()
    private let clearDates = HistoryUI.button("期間を解除")
    private let calibrationNote = HistoryUI.label(
        "校正前の記録を含め、現在の校正設定で荷重に換算しています。定格範囲外の値も表示します。",
        style: .footnote, color: AppTheme.secondaryText
    )
    private let chartSection = UIStackView()
    private let summaries = UIStackView()
    private let chart = HistoryChartView()
    private let chartTitle = HistoryUI.label(style: .subheadline)
    private let chartUnit = HistoryUI.label(style: .footnote, color: AppTheme.secondaryText)
    private let timeAxis = UIStackView()
    private let chartFirst = HistoryUI.label(style: .caption1, color: AppTheme.secondaryText)
    private let chartLast = HistoryUI.label(style: .caption1, color: AppTheme.secondaryText)
    private let emptyChart = HistoryUI.label(
        "表示できる履歴がありません。", style: .footnote, color: AppTheme.secondaryText
    )
    private let recordsSection = UIStackView()
    private let recordsHeading = HistoryUI.heading("記録の一覧", style: .title3)
    private let stateRow = UIStackView()
    private let stateControls = UIStackView()
    private let stateButton = HistoryUI.menuButton("すべて")
    private let recordTable = UIStackView()
    private let pager = UIStackView()
    private let previousPage = HistoryUI.button("前へ", icon: "chevron.left", iconPlacement: .leading)
    private let nextPage = HistoryUI.button("次へ", icon: "chevron.right")
    private let pagesButton = HistoryUI.menuButton("ページ")
    private let recordCount = HistoryUI.label(style: .footnote, color: AppTheme.secondaryText)
    private let showLatest = HistoryUI.button("最新の記録を反映して先頭へ")

    init(api: YukimiruAPI, source: ReadingSource, calibration: CalibrationStore) {
        self.api = api
        self.source = source
        self.calibrationStore = calibration
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setSource(_ source: ReadingSource, demoMode: DemoMode) {
        guard self.source != source || self.demoMode != demoMode else { return }
        self.source = source
        self.demoMode = demoMode
        guard isViewLoaded else { return }
        sourcePicker.setSelection(source: source, demoMode: demoMode)
        stopUpdates()
        metricID = nil
        stateFilter = nil
        startDate = nil
        endDate = nil
        latestKnown = nil
        setCalendar(for: nil)
        resetSelection()
        if visible { startUpdates() }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        configureLayout()
        configureActions()
        sourcePicker.enableSourceSwipe(in: view, alongside: scroll, excluding: [dates, chart])
        updateFilters()
        render()
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self, UITraitUserInterfaceStyle.self]) {
            (controller: HistoryViewController, _) in
            controller.updateAppearance()
            controller.renderData()
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(foregroundRefresh), name: UIApplication.didBecomeActiveNotification, object: nil
        )
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        visible = true
        let saved = calibration(for: selectedMetric)
        if saved != activeCalibration {
            resetSelection()
        } else if display == nil {
            fetch(.reload)
        } else if !isDemo {
            fetch(.refresh)
        }
        startUpdates()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        visible = false
        setCalendar(for: nil)
        stopUpdates()
    }

    private var isDemo: Bool { source == .simulation && demoMode == .sample }

    private var availableMetrics: [SensorMetric] { SensorCatalog.metrics(for: source, demo: isDemo) }

    private var selectedMetric: SensorMetric {
        let metrics = availableMetrics
        return metrics.first(where: { $0.id == metricID }) ?? metrics[0]
    }

    private var selection: HistorySelection {
        HistorySelection(
            metricID: selectedMetric.id, startDay: startDate.map(HistoryDate.day),
            endDay: endDate.map(HistoryDate.day), state: stateFilter)
    }

    private var serverSelection: HistorySelection {
        var selected = selection
        if activeCalibration != nil {
            if selected.state == .ok {
                selected.state = .uncalibrated
            } else if selected.state == .uncalibrated {
                selected.state = .ok
            }
        }
        return selected
    }

    private func calibration(for metric: SensorMetric) -> LoadCellCalibration? {
        guard source == .measured, metric.key == "counts", let id = LoadCellID(rawValue: metric.sensorID) else {
            return nil
        }
        return calibrationStore.loadCellCalibration(for: id)
    }

    private func displayMetric(for metric: SensorMetric) -> SensorMetric {
        guard calibration(for: metric) != nil else { return metric }
        return SensorCatalog.metrics(for: .simulation, demo: true).first {
            $0.sensorID == metric.sensorID && $0.key == "load_kg"
        } ?? metric
    }

    private func configureLayout() {
        view.backgroundColor = AppTheme.surface
        sourcePicker.translatesAutoresizingMaskIntoConstraints = false
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.accessibilityIdentifier = "history.scroll"
        scroll.alwaysBounceVertical = true
        scroll.refreshControl = refreshControl
        content.translatesAutoresizingMaskIntoConstraints = false
        content.axis = .vertical
        content.spacing = 14
        content.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 20, leading: 20, bottom: 28, trailing: 20)
        content.isLayoutMarginsRelativeArrangement = true
        view.addSubview(sourcePicker)
        view.addSubview(scroll)
        scroll.addSubview(content)
        NSLayoutConstraint.activate([
            sourcePicker.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            sourcePicker.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            sourcePicker.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: sourcePicker.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            content.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            content.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            content.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            content.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
        ])

        let heading = HistoryUI.heading("計測の履歴", style: .title2)
        content.addArrangedSubview(heading)
        content.addArrangedSubview(HistoryUI.stack([progress, status], axis: .horizontal, alignment: .center))
        content.addArrangedSubview(HistoryUI.stack([retry], axis: .vertical, alignment: .leading))

        let trend = HistoryUI.heading("計測値の推移", style: .title3)
        content.addArrangedSubview(trend)
        content.setCustomSpacing(5, after: trend)
        content.addArrangedSubview(HistoryUI.field("グラフの項目", button: metricButton))

        dates.axis = .vertical
        dates.spacing = 8
        dates.addArrangedSubview(startDateRow)
        dates.addArrangedSubview(endDateRow)
        content.addArrangedSubview(dates)
        content.addArrangedSubview(HistoryUI.stack([clearDates], axis: .vertical, alignment: .leading))
        content.addArrangedSubview(calibrationNote)

        let chartHeader = HistoryUI.stack([chartTitle, chartUnit], axis: .horizontal, alignment: .firstBaseline)
        chartUnit.setContentHuggingPriority(.required, for: .horizontal)
        chartUnit.setContentCompressionResistancePriority(.required, for: .horizontal)
        chartLast.textAlignment = .right
        timeAxis.distribution = .fillEqually
        timeAxis.spacing = 8
        timeAxis.addArrangedSubview(chartFirst)
        timeAxis.addArrangedSubview(chartLast)
        chartFirst.isAccessibilityElement = false
        chartLast.isAccessibilityElement = false
        chartSection.axis = .vertical
        chartSection.spacing = 10
        for element in [summaries, HistoryUI.rule(), chartHeader, chart, timeAxis, emptyChart, HistoryUI.rule()] {
            chartSection.addArrangedSubview(element)
        }
        summaries.axis = .vertical
        summaries.spacing = 10
        content.addArrangedSubview(chartSection)
        content.setCustomSpacing(28, after: chartSection)

        stateRow.spacing = 10
        recordsHeading.setContentHuggingPriority(.defaultLow, for: .horizontal)
        stateRow.addArrangedSubview(recordsHeading)
        let stateCaption = HistoryUI.label("状態", style: .footnote, color: AppTheme.secondaryText)
        stateCaption.isAccessibilityElement = false
        stateCaption.numberOfLines = 1
        for control in [stateCaption, stateButton] as [UIView] {
            control.setContentHuggingPriority(.defaultHigh, for: .horizontal)
            control.setContentCompressionResistancePriority(.required, for: .horizontal)
        }
        stateButton.configuration?.titleLineBreakMode = .byTruncatingTail
        stateControls.spacing = 8
        stateControls.addArrangedSubview(stateCaption)
        stateControls.addArrangedSubview(stateButton)
        stateRow.addArrangedSubview(stateControls)
        recordTable.axis = .vertical
        recordTable.spacing = 0
        let controls = HistoryUI.stack([previousPage, pagesButton, nextPage], axis: .horizontal, alignment: .center)
        controls.distribution = .fillEqually
        recordCount.textAlignment = .center
        pager.axis = .vertical
        pager.spacing = 8
        pager.addArrangedSubview(controls)
        pager.addArrangedSubview(recordCount)
        recordsSection.axis = .vertical
        recordsSection.spacing = 12
        for item in [stateRow, recordTable, pager, HistoryUI.stack([showLatest], axis: .vertical, alignment: .center)] {
            recordsSection.addArrangedSubview(item)
        }
        content.addArrangedSubview(recordsSection)
        updateAppearance()
    }

    private func configureActions() {
        sourcePicker.setSelection(source: source, demoMode: demoMode)
        sourcePicker.onChange = { [weak self] source, mode in
            self?.setSource(source, demoMode: mode)
            self?.onSourceChanged?(source, mode)
        }
        refreshControl.addTarget(self, action: #selector(refresh), for: .valueChanged)
        retry.addAction(
            UIAction { [weak self] _ in
                guard let self else { return }
                fetch(failedOperation ?? .refresh)
            }, for: .touchUpInside)
        stateButton.accessibilityLabel = "取得状態"
        pagesButton.accessibilityLabel = "ページを選択"
        startButton.addAction(UIAction { [weak self] _ in self?.toggleCalendar(for: .start) }, for: .touchUpInside)
        endButton.addAction(UIAction { [weak self] _ in self?.toggleCalendar(for: .end) }, for: .touchUpInside)
        clearDates.addAction(
            UIAction { [weak self] _ in
                self?.startDate = nil
                self?.endDate = nil
                self?.setCalendar(for: nil)
                self?.resetSelection()
            }, for: .touchUpInside)
        previousPage.addAction(
            UIAction { [weak self] _ in
                guard let self, let display else { return }
                openPage(display.page - 1)
            }, for: .touchUpInside)
        nextPage.addAction(
            UIAction { [weak self] _ in
                guard let self, let display else { return }
                openPage(display.page + 1)
            }, for: .touchUpInside)
        showLatest.addAction(
            UIAction { [weak self] _ in
                self?.fetch(.reload)
                self?.scrollToRecords()
            }, for: .touchUpInside)
    }

    private func updateAppearance() {
        let textSize = traitCollection.preferredContentSizeCategory
        let expanded = textSize.isAccessibilityCategory
        for row in [startDateRow, endDateRow] {
            row.axis = expanded ? .vertical : .horizontal
            row.alignment = expanded ? .fill : .center
        }
        let stackedState = textSize >= .extraExtraLarge
        stateRow.axis = stackedState ? .vertical : .horizontal
        stateRow.alignment = stackedState ? .fill : .firstBaseline
        stateControls.axis = expanded ? .vertical : .horizontal
        stateControls.alignment = expanded ? .fill : .center
        stateButton.setContentCompressionResistancePriority(expanded ? .defaultHigh : .required, for: .horizontal)
        timeAxis.axis = expanded ? .vertical : .horizontal
        chartLast.textAlignment = expanded ? .left : .right
    }

    private func updateFilters() {
        activeCalibration = calibration(for: selectedMetric)
        HistoryUI.setTitle(displayMetric(for: selectedMetric).title, for: metricButton)
        metricButton.accessibilityValue = displayMetric(for: selectedMetric).title
        metricButton.menu = UIMenu(
            children: availableMetrics.map { metric in
                UIAction(title: displayMetric(for: metric).title, state: metric.id == selectedMetric.id ? .on : .off) {
                    [weak self] _ in
                    self?.metricID = metric.id
                    self?.resetSelection(reuseLegacy: true)
                }
            })
        stateButton.menu = UIMenu(
            children: ([nil] + SensorState.allCases.map(Optional.some)).map { state in
                UIAction(title: state?.title ?? "すべて", state: state == stateFilter ? .on : .off) { [weak self] _ in
                    self?.stateFilter = state
                    self?.resetSelection(reuseLegacy: true)
                }
            })
        HistoryUI.setTitle(stateFilter?.title ?? "すべて", for: stateButton)
        stateButton.accessibilityValue = stateFilter?.title ?? "すべて"
        updateDateButtons()
        clearDates.superview?.isHidden = startDate == nil && endDate == nil
        calibrationNote.isHidden = activeCalibration == nil
    }

    private func updateDateButtons() {
        HistoryUI.updateDateButton(startButton, date: startDate, expanded: activeDateField == .start)
        HistoryUI.updateDateButton(endButton, date: endDate, expanded: activeDateField == .end)
    }

    private func toggleCalendar(for field: DateField) {
        setCalendar(for: activeDateField == field ? nil : field)
        revealDateRow(field)
    }

    private func setCalendar(for field: DateField?) {
        guard activeDateField != field else { return }
        dateCalendar.removeFromSuperview()
        activeDateField = field
        updateDateButtons()
        if let field {
            let date = field == .start ? startDate : endDate
            dateCalendar.show(date: date ?? latestKnown ?? .now)
            dates.insertArrangedSubview(dateCalendar, at: field == .start ? 1 : 2)
        }
    }

    private func applyDate(_ date: Date?) {
        guard let field = activeDateField else { return }
        switch field {
        case .start: startDate = date
        case .end: endDate = date
        }
        setCalendar(for: nil)
        resetSelection()
        revealDateRow(field)
    }

    private func revealDateRow(_ field: DateField) {
        view.layoutIfNeeded()
        let button = field == .start ? startButton : endButton
        let row = field == .start ? startDateRow : endDateRow
        var visibleArea = row.convert(row.bounds, to: scroll).insetBy(dx: 0, dy: -4)
        if activeDateField == field {
            visibleArea.size.height += 84
        }
        scroll.scrollRectToVisible(visibleArea, animated: false)
        UIAccessibility.post(notification: .layoutChanged, argument: button)
    }

    private func resetSelection(reuseLegacy: Bool = false) {
        let cached = reuseLegacy && legacyHistory?.isPartial == false ? legacyHistory : nil
        cancelLoad()
        historyView = nil
        legacyHistory = nil
        display = nil
        pendingUpdates = false
        failedOperation = nil
        updateFilters()
        render()
        if let cached {
            showLocal(cached, page: 0)
        } else if visible {
            fetch(.reload)
        }
    }

    @objc private func refresh() { fetch(.refresh) }

    @objc private func foregroundRefresh() {
        guard visible, !isDemo else { return }
        fetch(.refresh)
    }

    private func startUpdates() {
        guard !isDemo, pollTask == nil, eventTask == nil else { return }
        let source = self.source
        let api = self.api
        lastEvent = .distantPast
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(30)) } catch { return }
                guard let self else { return }
                let interval: TimeInterval = Date.now.timeIntervalSince(lastEvent) < 90 ? 54 : 26
                if Date.now.timeIntervalSince(lastFetch) >= interval { fetch(.refresh) }
            }
        }
        eventTask = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    for try await _ in api.events(source: source) {
                        guard !Task.isCancelled, let self else { return }
                        lastEvent = .now
                        if Date.now.timeIntervalSince(lastFetch) > 5 { fetch(.refresh) }
                    }
                } catch {
                    guard !Task.isCancelled else { return }
                }
                do { try await Task.sleep(for: .seconds(5)) } catch { return }
            }
        }
    }

    private func stopUpdates() {
        pollTask?.cancel()
        eventTask?.cancel()
        pollTask = nil
        eventTask = nil
        cancelLoad()
    }

    private func cancelLoad() {
        loadTask?.cancel()
        loadTask = nil
        loadingPage = false
        requestID = UUID()
        refreshControl.endRefreshing()
    }

    private func openPage(_ page: Int) {
        guard let display, (0..<display.pages).contains(page), page != display.page else { return }
        if let legacyHistory {
            showLocal(legacyHistory, page: page)
            scrollToRecords()
        } else {
            fetch(.page(page))
        }
    }

    private func fetch(_ operation: Operation) {
        guard selection.isValid else {
            refreshControl.endRefreshing()
            return
        }
        if case .refresh = operation, loadTask != nil { return }
        if isDemo {
            let demo = DemoData.sessionDashboard
            showLocal(
                HistoryLegacySnapshot(
                    samples: demo.history, latestAt: demo.latest?.observedAt,
                    serverTime: demo.serverTime ?? .now, isPartial: false), page: 0)
            refreshControl.endRefreshing()
            return
        }
        loadTask?.cancel()
        let id = UUID()
        requestID = id
        lastFetch = .now
        loadingPage = if case .page = operation { true } else { false }
        loadTask = Task { [weak self] in await self?.load(operation, id: id) }
        renderStatus()
        updatePager()
    }

    private func load(_ operation: Operation, id: UUID) async {
        let source = self.source
        let selection = serverSelection
        defer {
            if requestID == id {
                loadTask = nil
                loadingPage = false
                refreshControl.endRefreshing()
                renderStatus()
                updatePager()
            }
        }
        do {
            if legacySources.contains(source) {
                try await loadLegacy(source: source, selection: selection, id: id)
                return
            }
            switch operation {
            case .page(let page):
                guard let historyView else { return }
                let result = try await api.historyPage(source: source, selection: selection, page: page, snapshot: historyView)
                guard accepts(id) else { return }
                if result.revision != historyView.revision { pendingUpdates = true }
                showBounded(historyView.replacingRecords(from: result))
                scrollToRecords()
            case .refresh where (historyView?.page ?? 0) > 0 || pendingUpdates:
                guard let historyView else { return }
                let check = try await api.historyCheck(source: source, selection: selection)
                guard accepts(id) else { return }
                if check.revision != historyView.revision { pendingUpdates = true }
                showBounded(historyView.updatingFreshness(from: check))
            default:
                let previous: HistoryViewSnapshot? = if case .refresh = operation { historyView } else { nil }
                let result = try await api.historyView(source: source, selection: selection, previous: previous)
                guard accepts(id) else { return }
                pendingUpdates = false
                showBounded(result)
            }
        } catch YukimiruAPIError.httpStatus(404) where historyView == nil && !legacySources.contains(source) && accepts(id) {
            legacySources.insert(source)
            do {
                try await loadLegacy(source: source, selection: selection, id: id)
            } catch  where accepts(id) {
                failedOperation = operation
            } catch {
                return
            }
        } catch  where accepts(id) {
            failedOperation = operation
        } catch {
            return
        }
    }

    private func loadLegacy(source: ReadingSource, selection: HistorySelection, id: UUID) async throws {
        let result = try await api.legacyHistory(source: source, selection: selection) { [weak self] firstPage in
            await self?.showFirstLegacyPage(firstPage, id: id)
        }
        guard accepts(id) else { return }
        showLocal(result, page: display?.page ?? 0)
    }

    private func showFirstLegacyPage(_ snapshot: HistoryLegacySnapshot, id: UUID) {
        guard accepts(id), display == nil else { return }
        showLocal(snapshot, page: 0)
    }

    private func accepts(_ id: UUID) -> Bool { requestID == id && !Task.isCancelled }

    private func showBounded(_ snapshot: HistoryViewSnapshot) {
        historyView = snapshot
        display = HistoryDisplay(bounded: snapshot, rawFilter: serverSelection.state, calibration: activeCalibration)
        latestKnown = snapshot.latestAt ?? latestKnown
        failedOperation = nil
        render()
    }

    private func showLocal(_ snapshot: HistoryLegacySnapshot, page: Int) {
        legacyHistory = snapshot
        display = HistoryDisplay(
            local: snapshot, metric: selectedMetric, demo: isDemo, selection: selection,
            calibration: activeCalibration, page: page)
        latestKnown = snapshot.latestAt ?? latestKnown
        failedOperation = nil
        render()
    }

    private func render() {
        renderStatus()
        renderData()
    }

    private func renderStatus() {
        let text: String?
        let color: UIColor
        if !selection.isValid {
            text = "開始日は終了日以前に設定してください。"
            color = AppTheme.warning
        } else if failedOperation != nil {
            if display?.isPartial == true {
                text = "残りの履歴を取得できませんでした。取得できた記録のみ表示しています。"
            } else {
                text =
                    display == nil
                    ? "データを取得できませんでした。通信環境やサーバーをご確認ください。"
                    : "データを取得できませんでした。前回取得したデータを表示しています。"
            }
            color = AppTheme.warning
        } else if (display == nil && loadTask != nil) || display?.isPartial == true {
            text = "選択した期間の履歴を読み込んでいます…"
            color = AppTheme.secondaryText
        } else if !isDemo, let display, display.latestAt.map({ display.serverTime.timeIntervalSince($0) > 600 }) ?? true {
            text = "最新データの取得状況を確認してください。"
            color = AppTheme.warning
        } else {
            text = nil
            color = AppTheme.secondaryText
        }
        status.text = text
        status.textColor = color
        status.superview?.isHidden = text == nil
        retry.superview?.isHidden = failedOperation == nil || loadTask != nil
        if loadTask != nil && (display == nil || display?.isPartial == true) {
            progress.startAnimating()
        } else {
            progress.stopAnimating()
        }
    }

    private func renderData() {
        chartSection.isHidden = display == nil
        recordsSection.isHidden = display == nil
        guard let display else { return }
        let metric = displayMetric(for: selectedMetric)
        let limits = display.limits
        let hasGraph = limits != nil
        chartTitle.text = metric.title
        chartUnit.text = metric.unit
        chart.update(points: display.points, metric: metric, limits: limits)
        chart.isHidden = !hasGraph
        emptyChart.isHidden = hasGraph
        timeAxis.isHidden = !hasGraph
        chartFirst.text = display.points.first.map { HistoryDate.timestamp($0.date) }
        chartLast.text = display.points.last.map { HistoryDate.timestamp($0.date) }
        if display.points.first?.date == display.points.last?.date { chartLast.text = nil }

        let statistics = [
            ("有効な計測値", display.valid.formatted(), "件"),
            ("取得できなかった計測値", (display.total - display.valid).formatted(), "件"),
            ("最小値", metric.formatted(limits?.lowerBound), hasGraph ? metric.unit : ""),
            ("最大値", metric.formatted(limits?.upperBound), hasGraph ? metric.unit : ""),
        ]
        HistoryUI.clear(summaries)
        let textSize = traitCollection.preferredContentSizeCategory
        let expanded = textSize.isAccessibilityCategory
        for group in stride(from: 0, to: statistics.count, by: expanded ? 1 : 2) {
            let items = statistics[group..<min(statistics.count, group + (expanded ? 1 : 2))]
            let row = HistoryUI.stack(items.map { HistoryUI.stat($0.0, value: $0.1, unit: $0.2) }, axis: .horizontal)
            row.distribution = .fillEqually
            summaries.addArrangedSubview(row)
        }

        HistoryUI.clear(recordTable)
        if display.records.isEmpty {
            recordTable.addArrangedSubview(
                HistoryUI.label(
                    "該当する記録がありません。", style: .footnote, color: AppTheme.secondaryText
                ))
        } else {
            let stackedRecords = textSize >= .extraExtraLarge
            if !stackedRecords { recordTable.addArrangedSubview(HistoryUI.tableHeader(unit: metric.unit)) }
            for (index, record) in display.records.enumerated() {
                recordTable.addArrangedSubview(
                    HistoryUI.record(
                        record, metric: metric, alternate: index.isMultiple(of: 2),
                        expanded: stackedRecords))
            }
            recordTable.addArrangedSubview(HistoryUI.rule())
        }
        updatePager()
    }

    private func updatePager() {
        showLatest.superview?.isHidden = !pendingUpdates
        guard let display else { return }
        pager.isHidden = display.filtered == 0
        let controls = previousPage.superview
        controls?.isHidden = display.pages <= 1
        previousPage.isEnabled = display.page > 0 && loadTask == nil
        nextPage.isEnabled = display.page + 1 < display.pages && loadTask == nil
        pagesButton.isEnabled = loadTask == nil
        HistoryUI.setTitle(String(display.page + 1), for: pagesButton)
        pagesButton.accessibilityValue = "\(display.pages)ページ中\(display.page + 1)ページ目"
        let range = display.page * HistoryDisplay.pageSize
        recordCount.text =
            loadingPage
            ? "記録を読み込んでいます…"
            : "\(range + 1)–\(range + display.records.count) / \(display.filtered)件"
        let current = min(display.page, display.pages - 1)
        let nearby = max(0, current - 2)...min(display.pages - 1, current + 2)
        let choices = Set([0, display.pages - 1] + Array(nearby))
        pagesButton.menu = UIMenu(
            children: choices.sorted().map { page in
                UIAction(title: "\(page + 1)ページ目", state: page == display.page ? .on : .off) { [weak self] _ in
                    self?.openPage(page)
                }
            })
    }

    private func scrollToRecords() {
        view.layoutIfNeeded()
        let frame = recordsHeading.convert(recordsHeading.bounds, to: scroll)
        let furthest = max(0, scroll.contentSize.height - scroll.bounds.height)
        scroll.setContentOffset(CGPoint(x: 0, y: min(furthest, max(0, frame.minY - 10))), animated: true)
        UIAccessibility.post(notification: .layoutChanged, argument: recordsHeading)
    }
}
