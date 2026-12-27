import UIKit

final class SettingsViewController: UIViewController {
    private let api: YukimiruAPI
    private let calibration: CalibrationStore
    private let scrollView = UIScrollView()
    private let refreshControl = UIRefreshControl()
    private let content = UIStackView()
    private var roofForms: [RoofDepthSettingsForm] = []
    private var loadCellForms: [LoadCellSettingsForm] = []
    private var updateTask: Task<Void, Never>?

    init(api: YukimiruAPI, calibration: CalibrationStore) {
        self.api = api
        self.calibration = calibration
        super.init(nibName: nil, bundle: nil)
        title = "設定"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = AppTheme.surface
        view.tintColor = AppTheme.accent

        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.accessibilityIdentifier = "settings.scroll"
        scrollView.keyboardDismissMode = .interactive
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.refreshControl = refreshControl
        refreshControl.addTarget(self, action: #selector(startMeasuredUpdates), for: .valueChanged)
        view.addSubview(scrollView)

        content.axis = .vertical
        content.spacing = 28
        content.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(content)
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),
            content.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: 20),
            content.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -24),
            content.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor),
            content.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor),
        ])
        content.isLayoutMarginsRelativeArrangement = true
        content.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16)

        let title = SettingsUI.heading("設定", size: .largeTitle)
        content.addArrangedSubview(title)
        content.setCustomSpacing(20, after: title)

        let roof = SettingsUI.section(
            "積雪深の設定",
            explanation: "鉛直下向きに固定したHC-SR04から、雪のない屋根面までの距離を入力します。この端末に保存され、保存後の計測から反映します。デモ・再生の設定は再生データに適用されます。サンプルデータでは専用の基準距離を使用します。"
        )
        roofForms = ReadingSource.allCases.map { source in
            let form = RoofDepthSettingsForm(source: source, store: calibration)
            roof.addArrangedSubview(form)
            return form
        }
        content.addArrangedSubview(roof)

        let load = SettingsUI.section(
            "ロードセルの校正（実測）",
            explanation: "各センサーの無荷重時と既知の重りを載せた時の値を取り込み、重りの質量を入力します。重りを載せた後は計測日時の更新を待ってください。設定はこの端末に保存されます。"
        )
        loadCellForms = LoadCellID.allCases.map { sensor in
            let form = LoadCellSettingsForm(sensor: sensor, store: calibration)
            load.addArrangedSubview(form)
            return form
        }
        content.addArrangedSubview(load)

        content.addArrangedSubview(Self.makeAttribution(showHeading: true))
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        startMeasuredUpdates()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        updateTask?.cancel()
        refreshControl.endRefreshing()
    }

    func showDataSources() {
        guard let navigationController, navigationController.topViewController === self else { return }
        let page = DataSourcesViewController(content: Self.makeAttribution(showHeading: false))
        navigationController.pushViewController(page, animated: false)
    }

    private static func makeAttribution(showHeading: Bool) -> UIStackView {
        let attribution = UIStackView()
        attribution.axis = .vertical
        attribution.spacing = 16
        if showHeading { attribution.addArrangedSubview(SettingsUI.heading("データの出典")) }
        attribution.addArrangedSubview(attributionGroup("実測", "Raspberry Piに接続したセンサーから取得した測定値です。"))
        attribution.addArrangedSubview(
            attributionGroup(
                "デモ・再生",
                "校正済みの状態を想定したサンプルです。再生データを選ぶと、エミュレーターで生成したデータや再生した計測データを表示します。"
            ))
        attribution.addArrangedSubview(
            attributionGroup(
                "降雪・除雪の見通し",
                "Open-Meteoの長岡市周辺の予報を実測・再生データで利用し、降雪量と気象条件による除雪候補に加工しています。",
                links: [
                    ("Open-Meteo", "https://open-meteo.com/"),
                    ("気象データのライセンス（CC BY 4.0）", "https://creativecommons.org/licenses/by/4.0/"),
                    ("提供元データと利用条件", "https://open-meteo.com/en/license"),
                ]
            ))
        attribution.addArrangedSubview(
            attributionGroup(
                "除雪候補の目安",
                "降雪後の日中の穏やかな時間帯を抽出します。サンプルデータでは架空の降雪・気象条件を使用します。荷重や現地の安全性は判定に含まれません。",
                links: [("新潟県の除雪作業時の注意事項", "https://www.pref.niigata.lg.jp/site/chiikiseisaku/191025zikoboushi.html")]
            ))
        attribution.addArrangedSubview(attributionGroup("気象観測履歴", "未連携"))
        return attribution
    }

    private static func attributionGroup(_ title: String, _ description: String, links: [(String, String)] = []) -> UIStackView {
        let group = UIStackView(arrangedSubviews: [
            SettingsUI.heading(title, size: .headline),
            SettingsUI.label(description, size: .subheadline, color: AppTheme.secondaryText),
        ])
        group.axis = .vertical
        group.spacing = 4
        for (title, address) in links {
            guard let url = URL(string: address) else { continue }
            let link = SettingsUI.button(title, style: .plain) { UIApplication.shared.open(url) }
            link.contentHorizontalAlignment = .leading
            link.accessibilityTraits = .link
            group.addArrangedSubview(link)
        }
        return group
    }

    @objc private func startMeasuredUpdates() {
        updateTask?.cancel()
        let api = self.api
        updateTask = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    let dashboard = try await api.dashboard(source: .measured)
                    guard !Task.isCancelled else { break }
                    self?.updateForms(dashboard, disconnected: false)
                } catch {
                    guard !Task.isCancelled else { break }
                    self?.updateForms(nil, disconnected: true)
                }
                self?.refreshControl.endRefreshing()
                do {
                    try await Task.sleep(for: .seconds(15))
                } catch {
                    break
                }
            }
        }
    }

    private func updateForms(_ dashboard: Dashboard?, disconnected: Bool) {
        if let dashboard {
            for form in roofForms { form.syncClock(serverTime: dashboard.serverTime) }
        }
        for form in loadCellForms {
            form.update(dashboard: dashboard, disconnected: disconnected)
        }
    }
}

private final class DataSourcesViewController: UIViewController {
    private let content: UIStackView

    init(content: UIStackView) {
        self.content = content
        super.init(nibName: nil, bundle: nil)
        title = "データの出典"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = AppTheme.surface

        let scroll = UIScrollView()
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.translatesAutoresizingMaskIntoConstraints = false
        content.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        scroll.addSubview(content)

        let safeArea = view.safeAreaLayoutGuide
        let guide = scroll.contentLayoutGuide
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: safeArea.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: safeArea.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: safeArea.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: safeArea.bottomAnchor),
            content.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 16),
            content.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -16),
            content.topAnchor.constraint(equalTo: guide.topAnchor, constant: 20),
            content.bottomAnchor.constraint(equalTo: guide.bottomAnchor, constant: -24),
            content.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -32),
        ])
    }
}

@MainActor
private enum SettingsUI {
    enum ButtonStyle { case filled, outlined, plain }

    static func label(_ text: String = "", size: UIFont.TextStyle = .body, color: UIColor = AppTheme.label) -> UILabel {
        let label = UILabel()
        label.text = text
        label.textColor = color
        label.font = .preferredFont(forTextStyle: size)
        label.adjustsFontForContentSizeCategory = true
        label.numberOfLines = 0
        return label
    }

    static func heading(_ text: String, size: UIFont.TextStyle = .title2) -> UILabel {
        let result = label(text, size: size)
        result.font = UIFont.preferredFont(forTextStyle: size).addingTraits(.traitBold)
        result.accessibilityTraits.insert(.header)
        return result
    }

    static func section(_ title: String, explanation: String) -> UIStackView {
        let result = UIStackView(arrangedSubviews: [
            heading(title),
            label(explanation, size: .subheadline, color: AppTheme.secondaryText),
        ])
        result.axis = .vertical
        result.spacing = 12
        return result
    }

    static func button(_ title: String, style: ButtonStyle, action: @escaping () -> Void) -> UIButton {
        var configuration: UIButton.Configuration
        switch style {
        case .filled:
            configuration = .filled()
            configuration.baseBackgroundColor = AppTheme.accent
            configuration.baseForegroundColor = AppTheme.accentForeground
        case .outlined:
            configuration = .plain()
            configuration.background.strokeColor = AppTheme.border
            configuration.background.strokeWidth = 1
        case .plain:
            configuration = .plain()
        }
        configuration.cornerStyle = .medium
        configuration.title = title
        configuration.titleAlignment = .center
        configuration.titleLineBreakMode = .byWordWrapping
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12)
        let result = UIButton(configuration: configuration, primaryAction: UIAction { _ in action() })
        result.tintColor = AppTheme.accent
        result.titleLabel?.adjustsFontForContentSizeCategory = true
        result.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        return result
    }

    static func addField(
        _ title: String, to stack: UIStackView, identifier: String,
        keyboard: UIKeyboardType, form: SettingsForm
    ) -> UITextField {
        let caption = label(title, size: .subheadline)
        caption.isAccessibilityElement = false
        stack.addArrangedSubview(caption)
        stack.setCustomSpacing(4, after: caption)
        let field = UITextField()
        field.borderStyle = .roundedRect
        field.font = .preferredFont(forTextStyle: .body)
        field.adjustsFontForContentSizeCategory = true
        field.keyboardType = keyboard
        field.autocorrectionType = .no
        field.autocapitalizationType = .none
        field.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        field.accessibilityLabel = title
        field.accessibilityIdentifier = identifier
        field.inputAccessoryView = form.keyboardToolbar
        stack.addArrangedSubview(field)
        return field
    }

    static func number(from field: UITextField) -> String {
        let decimalSeparator = Locale.current.decimalSeparator ?? "."
        return (field.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: .widthInsensitive, locale: Locale(identifier: "ja_JP"))
            .replacingOccurrences(of: decimalSeparator, with: ".")
            .replacingOccurrences(of: "−", with: "-")
    }
}

private extension UIFont {
    func addingTraits(_ traits: UIFontDescriptor.SymbolicTraits) -> UIFont {
        guard let descriptor = fontDescriptor.withSymbolicTraits(fontDescriptor.symbolicTraits.union(traits)) else {
            return self
        }
        return UIFont(descriptor: descriptor, size: 0)
    }
}

private class SettingsForm: UIView {
    let rows = UIStackView()
    let feedback = SettingsUI.label(size: .subheadline, color: AppTheme.secondaryText)
    private(set) var clock = MeasurementClock()
    private let stateLabel = SettingsUI.label(size: .subheadline, color: AppTheme.secondaryText)
    lazy var keyboardToolbar: UIToolbar = {
        let toolbar = UIToolbar()
        toolbar.sizeToFit()
        toolbar.items = [
            UIBarButtonItem(systemItem: .flexibleSpace),
            UIBarButtonItem(title: "完了", primaryAction: UIAction { [weak self] _ in self?.endEditing(true) }),
        ]
        return toolbar
    }()

    init(title: String) {
        super.init(frame: .zero)
        backgroundColor = AppTheme.border
        clipsToBounds = true
        layer.cornerRadius = 8
        layer.cornerCurve = .continuous

        let panel = UIView()
        panel.backgroundColor = AppTheme.surface
        panel.translatesAutoresizingMaskIntoConstraints = false
        panel.layer.cornerRadius = 7
        panel.layer.cornerCurve = .continuous
        addSubview(panel)
        rows.axis = .vertical
        rows.spacing = 8
        rows.translatesAutoresizingMaskIntoConstraints = false
        panel.addSubview(rows)
        NSLayoutConstraint.activate([
            panel.topAnchor.constraint(equalTo: topAnchor, constant: 1),
            panel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 1),
            panel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -1),
            panel.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -1),
            rows.topAnchor.constraint(equalTo: panel.topAnchor, constant: 14),
            rows.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 14),
            rows.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -14),
            rows.bottomAnchor.constraint(equalTo: panel.bottomAnchor, constant: -14),
        ])

        let heading = SettingsUI.heading(title, size: .headline)
        let header = UIStackView(arrangedSubviews: [heading, stateLabel])
        header.alignment = .firstBaseline
        header.spacing = 8
        stateLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        rows.addArrangedSubview(header)
        rows.setCustomSpacing(12, after: header)
        setConfigured(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func setConfigured(_ configured: Bool) {
        stateLabel.text = configured ? "設定済み" : "未設定"
        stateLabel.textColor = configured ? AppTheme.accent : AppTheme.secondaryText
    }

    func syncClock(serverTime: Date?) {
        clock.record(serverTime: serverTime)
    }

    func addActions(save: UIButton, delete: UIButton) {
        let buttons = UIStackView(arrangedSubviews: [save, delete])
        buttons.distribution = .fillEqually
        buttons.spacing = 8
        rows.addArrangedSubview(buttons)
        rows.addArrangedSubview(feedback)
        showFeedback(nil)
    }

    func showFeedback(_ message: String?, isError: Bool = false, focus: UIView? = nil) {
        feedback.text = message
        feedback.textColor = isError ? .systemRed : AppTheme.secondaryText
        feedback.isHidden = message == nil
        if let field = focus as? UITextField {
            field.becomeFirstResponder()
        }
        if let message {
            UIAccessibility.post(notification: .announcement, argument: message)
        }
    }
}

private final class RoofDepthSettingsForm: SettingsForm {
    private let source: ReadingSource
    private let store: CalibrationStore
    private var distance: UITextField!
    private var confirmation: UIButton!
    private var deleteButton: UIButton!
    private var confirmed = false

    init(source: ReadingSource, store: CalibrationStore) {
        self.source = source
        self.store = store
        let identifier = "settings.roof.\(source.rawValue)"
        super.init(title: source.title)
        distance = SettingsUI.addField(
            "無積雪時の基準距離（cm）", to: rows, identifier: "\(identifier).distance",
            keyboard: .decimalPad, form: self
        )
        distance.addAction(UIAction { [weak self] _ in self?.showFeedback(nil) }, for: .editingChanged)
        let limits = "\(Self.minimumDistance)cmを超え、\(Self.maximumDistance)cm以下（小数可）"
        rows.addArrangedSubview(SettingsUI.label(limits, size: .footnote, color: AppTheme.secondaryText))

        confirmation = SettingsUI.button("センサーの向きと基準距離を確認済み", style: .plain) { [weak self] in
            guard let self else { return }
            confirmed.toggle()
            updateConfirmation()
            showFeedback(nil)
        }
        confirmation.contentHorizontalAlignment = .leading
        confirmation.accessibilityIdentifier = "\(identifier).confirmation"
        rows.addArrangedSubview(confirmation)

        let saveButton = SettingsUI.button("保存する", style: .filled) { [weak self] in self?.saveCalibration() }
        saveButton.accessibilityIdentifier = "\(identifier).save"
        deleteButton = SettingsUI.button("設定を削除", style: .outlined) { [weak self] in self?.deleteCalibration() }
        deleteButton.accessibilityIdentifier = "\(identifier).delete"
        addActions(save: saveButton, delete: deleteButton)
        loadForm()
    }

    private func loadForm() {
        let saved = store.roofCalibration(for: source)
        distance.text = saved?.referenceDistanceCm.formatted(.number.grouping(.never).precision(.fractionLength(0...12)))
        deleteButton.isHidden = saved == nil
        setConfigured(saved != nil)
        confirmed = false
        updateConfirmation()
    }

    private static let minimumDistance = Int(SnowDepthCalibration.minimumExclusiveCm)
    private static let maximumDistance = Int(SnowDepthCalibration.maximumCm)

    private func updateConfirmation() {
        var configuration = confirmation.configuration
        configuration?.image = UIImage(systemName: confirmed ? "checkmark.square.fill" : "square")
        configuration?.imagePadding = 8
        configuration?.titleAlignment = .leading
        configuration?.contentInsets.leading = 0
        confirmation.configuration = configuration
        confirmation.accessibilityValue = confirmed ? "確認済み" : "未確認"
        if confirmed {
            confirmation.accessibilityTraits.insert(.selected)
        } else {
            confirmation.accessibilityTraits.remove(.selected)
        }
    }

    private func saveCalibration() {
        guard let value = Double(SettingsUI.number(from: distance)), value.isFinite else {
            showFeedback("基準距離を数値で入力してください。", isError: true, focus: distance)
            return
        }
        guard value > SnowDepthCalibration.minimumExclusiveCm else {
            showFeedback("基準距離には\(Self.minimumDistance)cmを超える値を入力してください。", isError: true, focus: distance)
            return
        }
        guard value <= SnowDepthCalibration.maximumCm else {
            showFeedback("基準距離には\(Self.maximumDistance)cm以下の値を入力してください。", isError: true, focus: distance)
            return
        }
        guard confirmed else {
            endEditing(true)
            showFeedback("センサーの向き（鉛直下向き）と基準距離を確認し、チェックを入れてください。", isError: true)
            return
        }
        guard let saved = SnowDepthCalibration(source: source, referenceDistanceCm: value, calibratedAt: clock.now) else { return }
        store.setRoofCalibration(saved, for: source)
        endEditing(true)
        loadForm()
        showFeedback("設定を保存しました。次回計測から反映します。")
    }

    private func deleteCalibration() {
        store.setRoofCalibration(nil, for: source)
        loadForm()
        showFeedback("設定を削除しました。")
        distance.becomeFirstResponder()
    }
}

private final class LoadCellSettingsForm: SettingsForm {
    private let sensor: LoadCellID
    private let store: CalibrationStore
    private let currentValue = SettingsUI.label("現在値　取得待ち", size: .subheadline)
    private let convertedValue = SettingsUI.label(size: .subheadline, color: AppTheme.secondaryText)
    private let observationTime = SettingsUI.label(size: .footnote, color: AppTheme.secondaryText)
    private var zero: UITextField!
    private var weight: UITextField!
    private var loaded: UITextField!
    private var captureZero: UIButton!
    private var captureLoaded: UIButton!
    private var deleteButton: UIButton!
    private var zeroCapturedAt: Date?
    private var dashboard: Dashboard?
    private var disconnected = false

    init(sensor: LoadCellID, store: CalibrationStore) {
        self.sensor = sensor
        self.store = store
        let identifier = "settings.load.\(sensor.rawValue)"
        super.init(title: sensor.title)
        rows.addArrangedSubview(currentValue)
        rows.addArrangedSubview(convertedValue)
        rows.addArrangedSubview(observationTime)

        zero = SettingsUI.addField(
            "無荷重時の値（counts）", to: rows, identifier: "\(identifier).zero",
            keyboard: .numbersAndPunctuation, form: self
        )
        captureZero = SettingsUI.button("無荷重時の値を取得", style: .outlined) { [weak self] in self?.capture(.zero) }
        captureZero.accessibilityIdentifier = "\(identifier).captureZero"
        rows.addArrangedSubview(captureZero)

        weight = SettingsUI.addField(
            "重りの質量（kg）", to: rows, identifier: "\(identifier).weight", keyboard: .decimalPad, form: self
        )
        loaded = SettingsUI.addField(
            "荷重時の値（counts）", to: rows, identifier: "\(identifier).loaded",
            keyboard: .numbersAndPunctuation, form: self
        )
        captureLoaded = SettingsUI.button("荷重時の値を取得", style: .outlined) { [weak self] in self?.capture(.loaded) }
        captureLoaded.accessibilityIdentifier = "\(identifier).captureLoaded"
        rows.addArrangedSubview(captureLoaded)

        zero.addAction(
            UIAction { [weak self] _ in
                self?.zeroCapturedAt = nil
                self?.refreshCurrentReading()
            }, for: .editingChanged)
        for field in [zero, weight, loaded].compactMap({ $0 }) {
            field.addAction(UIAction { [weak self] _ in self?.showFeedback(nil) }, for: .editingChanged)
        }

        let saveButton = SettingsUI.button("校正を保存", style: .filled) { [weak self] in self?.saveCalibration() }
        saveButton.accessibilityIdentifier = "\(identifier).save"
        deleteButton = SettingsUI.button("校正を削除", style: .outlined) { [weak self] in self?.deleteCalibration() }
        deleteButton.accessibilityIdentifier = "\(identifier).delete"
        addActions(save: saveButton, delete: deleteButton)
        loadForm()
    }

    func update(dashboard: Dashboard?, disconnected: Bool) {
        self.dashboard = dashboard
        self.disconnected = disconnected
        if let dashboard { syncClock(serverTime: dashboard.serverTime) }
        refreshCurrentReading()
    }

    private func currentReading() -> LoadCellReading? {
        LoadCellCalibration.currentReading(dashboard: dashboard, sensor: sensor, disconnected: disconnected, now: clock.now)
    }

    private func canCaptureLoaded(_ observedAt: Date) -> Bool {
        guard let zeroCapturedAt else { return true }
        return observedAt > zeroCapturedAt
    }

    private func refreshCurrentReading() {
        guard let current = currentReading() else {
            currentValue.text = disconnected ? "現在値　取得できません" : "現在値　取得待ち"
            captureZero.isEnabled = false
            captureLoaded.isEnabled = false
            convertedValue.isHidden = true
            observationTime.isHidden = true
            return
        }
        currentValue.text = "現在値　\(current.counts.formatted()) counts"
        captureZero.isEnabled = true
        captureLoaded.isEnabled = canCaptureLoaded(current.observedAt)
        observationTime.text = Self.formatObservedAt(current.observedAt)
        observationTime.isHidden = false
        let calibration = store.loadCellCalibration(for: sensor)
        let kg = calibration?.loadKg(for: Double(current.counts))
        convertedValue.text = kg.map { "換算値　\($0.formatted(.number.precision(.fractionLength(0...2)))) kg" }
        convertedValue.isHidden = kg == nil
    }

    private static func formatObservedAt(_ date: Date) -> String {
        var style = Date.FormatStyle()
            .year().month(.twoDigits).day(.twoDigits)
            .hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).second(.twoDigits)
            .locale(Locale(identifier: "ja_JP"))
        style.timeZone = TimeZone(identifier: "Asia/Tokyo") ?? .gmt
        return "\(date.formatted(style)) JST"
    }

    private func loadForm() {
        let saved = store.loadCellCalibration(for: sensor)
        zero.text = saved.map { String($0.zeroCounts) }
        weight.text = saved?.referenceKg.formatted(.number.grouping(.never).precision(.fractionLength(0...12)))
        loaded.text = saved.map { String($0.loadedCounts) }
        zeroCapturedAt = nil
        deleteButton.isHidden = saved == nil
        setConfigured(saved != nil)
        refreshCurrentReading()
    }

    private enum Capture { case zero, loaded }

    private func capture(_ field: Capture) {
        guard let reading = currentReading(), field == .zero || canCaptureLoaded(reading.observedAt) else {
            refreshCurrentReading()
            showFeedback("新しい有効な計測値を取得するまでお待ちください。", isError: true)
            return
        }
        endEditing(true)
        switch field {
        case .zero:
            zero.text = String(reading.counts)
            loaded.text = nil
            zeroCapturedAt = reading.observedAt
            refreshCurrentReading()
            showFeedback("無荷重時の値を取り込みました。")
        case .loaded:
            loaded.text = String(reading.counts)
            showFeedback("荷重時の値を取り込みました。")
        }
    }

    private func saveCalibration() {
        guard let zeroCounts = Int(SettingsUI.number(from: zero)), LoadCellCalibration.isCalibrationCounts(zeroCounts) else {
            showFeedback("無荷重時の値に有効な整数（counts）を入力してください。", isError: true, focus: zero)
            return
        }
        guard let referenceKg = Double(SettingsUI.number(from: weight)), referenceKg > 0, referenceKg <= sensor.capacity else {
            showFeedback("重りの質量は0kgより大きく、\(Int(sensor.capacity))kg以下にしてください。", isError: true, focus: weight)
            return
        }
        guard let loadedCounts = Int(SettingsUI.number(from: loaded)), LoadCellCalibration.isCalibrationCounts(loadedCounts) else {
            showFeedback("荷重時の値に有効な整数（counts）を入力してください。", isError: true, focus: loaded)
            return
        }
        guard loadedCounts != zeroCounts else {
            showFeedback("無荷重時と荷重時で異なる計測値を入力してください。", isError: true, focus: loaded)
            return
        }
        guard
            let saved = LoadCellCalibration(
                sensorID: sensor, zeroCounts: zeroCounts, loadedCounts: loadedCounts,
                referenceKg: referenceKg, calibratedAt: clock.now
            )
        else { return }
        store.setLoadCellCalibration(saved, for: sensor)
        endEditing(true)
        loadForm()
        showFeedback("校正を保存しました。実測の荷重をkgで表示します。")
    }

    private func deleteCalibration() {
        store.setLoadCellCalibration(nil, for: sensor)
        loadForm()
        showFeedback("校正を削除しました。")
        zero.becomeFirstResponder()
    }
}
