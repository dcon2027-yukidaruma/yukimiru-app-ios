import UIKit

@MainActor
final class SnowOutlookView: UIView {
    var onShowDataSources: (() -> Void)?

    private let forecastDescription = ForecastStyle.label(style: .footnote, color: AppTheme.secondaryText)
    private let sourceButton = UIButton(type: .system)
    private let rangeControl = UISegmentedControl(items: ["24時間", "7日間"])
    private let content = ForecastStyle.stack(spacing: 12)
    private var forecast: WeatherForecast?
    private var now = Date.now
    private var failed = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        let stack = ForecastStyle.stack(spacing: 12)
        stack.addArrangedSubview(ForecastStyle.heading("降雪・除雪の見通し"))

        sourceButton.setTitle("出典", for: .normal)
        sourceButton.titleLabel?.font = .preferredFont(forTextStyle: .footnote)
        sourceButton.titleLabel?.adjustsFontForContentSizeCategory = true
        sourceButton.tintColor = AppTheme.accent
        sourceButton.accessibilityLabel = "気象データの出典"
        sourceButton.addAction(UIAction { [weak self] _ in self?.onShowDataSources?() }, for: .touchUpInside)
        sourceButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        sourceButton.setContentHuggingPriority(.required, for: .horizontal)
        let description = ForecastStyle.stack(spacing: 10, axis: .horizontal)
        description.addArrangedSubview(forecastDescription)
        description.addArrangedSubview(sourceButton)
        stack.addArrangedSubview(description)

        rangeControl.selectedSegmentIndex = 0
        rangeControl.accessibilityLabel = "降雪予測の表示期間"
        rangeControl.addTarget(self, action: #selector(rangeChanged), for: .valueChanged)
        stack.addArrangedSubview(rangeControl)
        stack.addArrangedSubview(content)
        ForecastStyle.pin(stack, to: self)
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (view: Self, _: UITraitCollection) in
            view.render()
        }
        update(forecast: nil)
    }

    required init?(coder: NSCoder) { nil }

    func update(forecast: WeatherForecast?, now: Date = .now, failed: Bool = false) {
        self.forecast = forecast
        self.now = now
        self.failed = failed
        render()
    }

    func refreshLiveClock(now: Date = .now) {
        guard let forecast, !failed, forecast.status != .unavailable,
            forecast.provider != "サンプルデータ", abs(now.timeIntervalSince(self.now)) >= 60
        else { return }
        update(forecast: forecast, now: now)
    }

    @objc private func rangeChanged() {
        render()
    }

    private func render() {
        ForecastStyle.clear(content)
        let region = forecast?.location ?? "新潟県長岡市周辺"
        let basis =
            forecast?.provider == "サンプルデータ"
            ? "サンプルの気象予報をもとにした目安"
            : "気象予報をもとにした目安"
        forecastDescription.text = "\(region) · \(basis)"

        if failed || forecast?.status == .unavailable {
            content.addArrangedSubview(ForecastStyle.message("降雪予測・除雪候補を取得できませんでした。自動で再試行します。"))
            return
        }
        guard let forecast else {
            content.addArrangedSubview(ForecastStyle.loading("降雪・除雪の見通しを読み込んでいます…"))
            return
        }
        let range: WeatherOutlook.Range = rangeControl.selectedSegmentIndex == 0 ? .next24Hours : .next7Days
        let stale = forecast.status == .stale
        if stale {
            content.addArrangedSubview(ForecastStyle.label("前回取得した予報", style: .footnote, color: AppTheme.warning))
        }
        let outlook = WeatherOutlook(forecast: forecast, now: now, range: range)
        content.addArrangedSubview(summary(outlook, range: range, stale: stale))
        if range == .next24Hours {
            content.addArrangedSubview(hourlyChart(outlook))
        } else {
            content.addArrangedSubview(dailyChart(outlook))
        }
    }

    private func summary(_ outlook: WeatherOutlook, range: WeatherOutlook.Range, stale: Bool) -> UIView {
        let total = range == .next24Hours ? outlook.hourlyTotal?.snowfall : outlook.dailyTotal
        let totalMetric = metric(
            "予想降雪量", value: "\(ForecastStyle.snowAmount(total)) cm",
            valueStyle: .title2, valueColor: ForecastStyle.snowInk)
        let firstLabel = outlook.snowUncertain ? "確認できる降雪予想" : "最初の降雪予想"
        let firstSnow: UIView
        if let period = outlook.nextSnow {
            firstSnow = metric(
                firstLabel,
                value: ForecastStyle.period(period.start, period.end) + (outlook.continues ? " 以降も降雪" : ""),
                detail: "\(ForecastStyle.snowAmount(period.snowfall)) cm")
        } else if let day = outlook.nextSnowDay {
            firstSnow = metric(
                firstLabel, value: ForecastStyle.date(day.date),
                detail: "\(ForecastStyle.snowAmount(day.snowfallCm)) cm")
        } else {
            firstSnow = metric(firstLabel, value: outlook.snowUncertain ? "不明" : "降雪なし")
        }

        let candidate: UIView
        if stale {
            candidate = metric("次の除雪候補", value: "更新待ち")
        } else if let window = outlook.windows.first {
            candidate = metric(
                "次の除雪候補", value: ForecastStyle.period(window.start, window.end),
                valueColor: AppTheme.accent)
        } else if let day = outlook.nextDay {
            candidate = metric(
                "次の除雪候補", value: ForecastStyle.date(day.forecast.date),
                valueColor: AppTheme.accent, detail: "時間帯未確定")
        } else {
            candidate = metric("次の除雪候補", value: outlook.snowUncertain ? "不明" : "候補なし")
        }

        let metrics = ForecastStyle.stack(
            spacing: 16, axis: traitCollection.preferredContentSizeCategory.isAccessibilityCategory ? .vertical : .horizontal
        )
        metrics.alignment = .top
        metrics.distribution = .fillEqually
        metrics.addArrangedSubview(totalMetric)
        metrics.addArrangedSubview(firstSnow)
        let summary = ForecastStyle.stack(spacing: 10)
        summary.addArrangedSubview(metrics)
        summary.addArrangedSubview(ForecastStyle.line())
        summary.addArrangedSubview(candidate)
        return summary
    }

    private func metric(
        _ title: String, value: String, valueStyle: UIFont.TextStyle = .subheadline,
        valueColor: UIColor = AppTheme.label, detail: String? = nil
    ) -> UIView {
        let stack = ForecastStyle.stack(spacing: 3)
        stack.addArrangedSubview(ForecastStyle.label(title, style: .caption1, color: AppTheme.secondaryText))
        stack.addArrangedSubview(ForecastStyle.label(value, style: valueStyle, weight: .semibold, color: valueColor))
        if let detail {
            stack.addArrangedSubview(ForecastStyle.label(detail, style: .caption1, color: AppTheme.secondaryText))
        }
        return stack
    }

    private func hourlyChart(_ outlook: WeatherOutlook) -> UIView {
        guard !outlook.periods.isEmpty else {
            return ForecastStyle.message("時間別の降雪予測を取得できませんでした。")
        }
        let chart = ForecastStyle.stack(spacing: 6)
        chart.addArrangedSubview(
            ForecastStyle.label(
                "3時間ごとの予想降雪量（cm）", style: .caption1,
                color: AppTheme.secondaryText))
        let maximum = max(1, outlook.periods.compactMap(\.snowfall).max() ?? 0)
        if traitCollection.preferredContentSizeCategory.isAccessibilityCategory {
            for period in outlook.periods {
                let description = "\(ForecastStyle.period(period.start, period.end))　\(ForecastStyle.snowAmount(period.snowfall)) cm"
                chart.addArrangedSubview(ForecastStyle.label(description, style: .footnote))
            }
        } else {
            let bars = ForecastStyle.stack(spacing: 3, axis: .horizontal)
            bars.distribution = .fillEqually
            for period in outlook.periods {
                let column = ForecastStyle.stack(spacing: 3)
                let quantity = ForecastStyle.label(ForecastStyle.snowAmount(period.snowfall), style: .caption1, weight: .semibold)
                quantity.textAlignment = .center
                quantity.numberOfLines = 1
                quantity.adjustsFontSizeToFitWidth = true
                quantity.minimumScaleFactor = 0.7
                column.addArrangedSubview(quantity)
                let bar = ForecastBar(value: period.snowfall, maximum: maximum, vertical: true)
                bar.heightAnchor.constraint(equalToConstant: 55).isActive = true
                column.addArrangedSubview(bar)
                let day = ForecastStyle.label(
                    ForecastStyle.shortDate.string(from: period.start),
                    style: .caption2, color: AppTheme.secondaryText)
                day.textAlignment = .center
                column.addArrangedSubview(day)
                let hour = ForecastStyle.label(ForecastStyle.hour.string(from: period.start), style: .caption2)
                hour.textAlignment = .center
                column.addArrangedSubview(hour)
                column.isAccessibilityElement = true
                let accessibleAmount = period.snowfall.map { "\(ForecastStyle.snowAmount($0)) cm" } ?? "欠測"
                column.accessibilityLabel = "\(ForecastStyle.period(period.start, period.end))、\(accessibleAmount)"
                bars.addArrangedSubview(column)
            }
            chart.addArrangedSubview(bars)
        }
        if outlook.incomplete {
            chart.addArrangedSubview(
                ForecastStyle.label(
                    "一部の時間帯が欠測しています。", style: .caption1,
                    color: AppTheme.secondaryText))
        }
        return chart
    }

    private func dailyChart(_ outlook: WeatherOutlook) -> UIView {
        guard !outlook.days.isEmpty else {
            return ForecastStyle.message("日別の降雪予測を取得できませんでした。")
        }
        let rows = ForecastStyle.stack(spacing: 7)
        let accessibilityLayout = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        if !accessibilityLayout {
            rows.addArrangedSubview(
                dailyRow(
                    date: ForecastStyle.label("日付", style: .caption1, color: AppTheme.secondaryText),
                    amount: ForecastStyle.label("予想降雪量", style: .caption1, color: AppTheme.secondaryText),
                    status: ForecastStyle.label("除雪候補", style: .caption1, color: AppTheme.secondaryText)
                ))
        }
        let maximum = max(1, outlook.days.compactMap { $0.forecast.snowfallCm }.max() ?? 0)
        for day in outlook.days {
            rows.addArrangedSubview(ForecastStyle.line())
            let date = ForecastStyle.date(day.forecast.date)
            let snowfall = ForecastStyle.snowAmount(day.forecast.snowfallCm)
            let windows = day.windows.map { ForecastStyle.period($0.start, $0.end, showDate: false) }
            let caption = windows.isEmpty ? day.status.rawValue : windows.joined(separator: "\n")
            let color = day.isCandidate ? AppTheme.accent : AppTheme.secondaryText
            if accessibilityLayout {
                rows.addArrangedSubview(metric(date, value: "\(snowfall) cm", detail: caption))
                continue
            }
            let amount = ForecastStyle.stack(spacing: 5, axis: .horizontal)
            amount.alignment = .center
            let bar = ForecastBar(value: day.forecast.snowfallCm, maximum: maximum, vertical: false)
            bar.heightAnchor.constraint(equalToConstant: 9).isActive = true
            amount.addArrangedSubview(bar)
            let value = ForecastStyle.label("\(snowfall) cm", style: .footnote, weight: .semibold)
            value.setContentHuggingPriority(.required, for: .horizontal)
            amount.addArrangedSubview(value)
            let row = dailyRow(
                date: ForecastStyle.label(date, style: .footnote), amount: amount,
                status: ForecastStyle.label(caption, style: .caption1, color: color)
            )
            row.isAccessibilityElement = true
            let accessibleAmount = day.forecast.snowfallCm == nil ? "予想降雪量 欠測" : "予想降雪量 \(snowfall) cm"
            row.accessibilityLabel = "\(date)、\(accessibleAmount)、除雪候補 \(caption)"
            rows.addArrangedSubview(row)
        }
        return rows
    }

    private func dailyRow(date: UILabel, amount: UIView, status: UILabel) -> UIView {
        let row = ForecastStyle.stack(spacing: 8, axis: .horizontal)
        row.alignment = .center
        row.addArrangedSubview(date)
        row.addArrangedSubview(amount)
        row.addArrangedSubview(status)
        date.widthAnchor.constraint(equalTo: row.widthAnchor, multiplier: 0.24).isActive = true
        status.widthAnchor.constraint(equalTo: row.widthAnchor, multiplier: 0.24).isActive = true
        status.textAlignment = .center
        return row
    }
}

@MainActor
final class SnowRemovalRecommendationView: UIView {
    var onRequest: ((Double) -> Void)?
    private(set) var threshold = YukimiruAPI.defaultThresholdKg

    private var source = ReadingSource.measured
    private var sample = false
    private var replay: Bool { source == .simulation && !sample }

    private let subtitle = ForecastStyle.label(style: .footnote, color: AppTheme.secondaryText)
    private let field = UITextField(frame: .zero)
    private let editor = ForecastStyle.stack(spacing: 6)
    private let editorRow = ForecastStyle.stack(spacing: 8, axis: .horizontal)
    private let validation = ForecastStyle.label(style: .footnote, color: .systemRed)
    private let result = ForecastStyle.stack(spacing: 8)
    private let resultPanel = UIView()
    private let details = ForecastStyle.stack(spacing: 12)

    override init(frame: CGRect) {
        super.init(frame: frame)
        let stack = ForecastStyle.stack(spacing: 10)
        stack.addArrangedSubview(ForecastStyle.heading("除雪日時の提案（DL試作）"))
        stack.addArrangedSubview(subtitle)
        stack.addArrangedSubview(
            ForecastStyle.label(
                "実雪での精度は未検証", style: .footnote,
                weight: .semibold, color: AppTheme.warning))

        let fieldTitle = "受け板の積雪質量の目安（kg）"
        editor.addArrangedSubview(ForecastStyle.label(fieldTitle, style: .subheadline))
        field.accessibilityLabel = fieldTitle
        field.accessibilityIdentifier = "snow-recommendation-threshold"
        field.font = .preferredFont(forTextStyle: .body)
        field.adjustsFontForContentSizeCategory = true
        field.borderStyle = .roundedRect
        field.keyboardType = .decimalPad
        field.clearButtonMode = .whileEditing
        field.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        field.text = Self.formatThreshold(threshold)
        field.addAction(UIAction { [weak self] _ in self?.validation.isHidden = true }, for: .editingChanged)
        let toolbar = UIToolbar()
        toolbar.sizeToFit()
        let apply = UIBarButtonItem(title: "目安を適用", style: .plain, target: self, action: #selector(applyThreshold))
        toolbar.items = [UIBarButtonItem(systemItem: .flexibleSpace), apply]
        field.inputAccessoryView = toolbar

        let applyButton = ForecastStyle.button("目安を適用", style: .tinted()) { [weak self] in self?.applyThreshold() }
        editorRow.addArrangedSubview(field)
        editorRow.addArrangedSubview(applyButton)
        editor.addArrangedSubview(editorRow)
        validation.isHidden = true
        editor.addArrangedSubview(validation)
        stack.addArrangedSubview(editor)

        resultPanel.backgroundColor = AppTheme.groupedBackground
        resultPanel.layer.cornerRadius = 8
        ForecastStyle.pin(result, to: resultPanel, inset: 12)
        stack.addArrangedSubview(resultPanel)
        stack.addArrangedSubview(details)
        ForecastStyle.pin(stack, to: self)
        updateEditorLayout()
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (view: Self, _: UITraitCollection) in
            view.updateEditorLayout()
        }
        updateContext()
        update(recommendation: nil)
    }

    required init?(coder: NSCoder) { nil }

    func configure(source: ReadingSource, sample: Bool) {
        guard self.source != source || self.sample != sample else { return }
        let changedSource = self.source != source
        self.source = source
        self.sample = sample
        if changedSource || replay {
            threshold = YukimiruAPI.defaultThresholdKg
            field.text = Self.formatThreshold(threshold)
        }
        validation.isHidden = true
        updateContext()
        update(recommendation: nil)
    }

    func update(recommendation: SnowRemovalRecommendation?, failed: Bool = false) {
        ForecastStyle.clear(result)
        ForecastStyle.clear(details)
        if replay {
            result.addArrangedSubview(ForecastStyle.message("再生データでは除雪日時の提案を利用できません。"))
        } else if failed {
            result.addArrangedSubview(ForecastStyle.message("除雪日時の提案を取得できませんでした。"))
            result.addArrangedSubview(
                ForecastStyle.button("再試行", style: .bordered()) { [weak self] in
                    guard let self else { return }
                    request(threshold)
                })
        } else if let recommendation {
            render(recommendation)
        } else {
            result.addArrangedSubview(ForecastStyle.loading("除雪日時の提案を読み込んでいます…"))
        }
    }

    private func updateEditorLayout() {
        editorRow.axis = traitCollection.preferredContentSizeCategory.isAccessibilityCategory ? .vertical : .horizontal
    }

    private func updateContext() {
        let mode = sample ? "推薦用の合成データ" : (replay ? "再生データ" : "実測データ")
        subtitle.text = "\(mode) · 基準時刻から72時間 · 日本時間"
        editor.isHidden = source != .simulation || replay
    }

    @objc private func applyThreshold() {
        let input = field.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let normalized = input.applyingTransform(.fullwidthToHalfwidth, reverse: false) ?? input
        let decimalSeparator = Locale.current.decimalSeparator ?? "."
        let decimalPoint = normalized.replacingOccurrences(of: decimalSeparator, with: ".")
        guard let number = Double(decimalPoint), (0.01...15).contains(number),
            abs(number * 100 - (number * 100).rounded()) < 0.000_001
        else {
            validation.text = "0.01〜15 kgの範囲で小数第2位まで入力してください。"
            validation.isHidden = false
            return
        }
        validation.isHidden = true
        field.resignFirstResponder()
        request(number)
    }

    private func request(_ threshold: Double) {
        self.threshold = threshold
        update(recommendation: nil)
        onRequest?(threshold)
    }

    private func render(_ recommendation: SnowRemovalRecommendation) {
        result.addArrangedSubview(ForecastStyle.label(summary(recommendation), style: .subheadline))
        if let candidate = recommendation.candidate {
            result.addArrangedSubview(
                ForecastStyle.label(
                    ForecastStyle.period(candidate.start, candidate.end), style: .title3,
                    weight: .bold, color: AppTheme.accent
                ))
        }
        if let reference = recommendation.weatherReference {
            result.addArrangedSubview(
                ForecastStyle.label(
                    "天候の参考枠　\(ForecastStyle.period(reference.start, reference.end))", style: .footnote
                ))
        }
        if recommendation.status != .unavailable {
            let appliedThreshold = Self.formatThreshold(threshold)
            result.addArrangedSubview(
                ForecastStyle.label(
                    "適用した目安 \(appliedThreshold) kg", style: .footnote,
                    color: AppTheme.secondaryText))
        }
        if !recommendation.slots.isEmpty {
            details.addArrangedSubview(slots(recommendation))
        }
        if let latest = recommendation.latest {
            details.addArrangedSubview(reading(latest))
        }
    }

    private func summary(_ recommendation: SnowRemovalRecommendation) -> String {
        switch recommendation.status {
        case .candidate: return "除雪の候補日時"
        case .notReached: return "72時間以内に目安へ達しない見込みです。"
        case .alreadyReached: return "最新の積雪質量がすでに目安に達しています。"
        case .noSlot: return "目安に達する前に完了できる候補枠がありません。"
        case .unavailable:
            switch recommendation.reason {
            case "missing_or_invalid_reading": return "必要な計測値に欠測または異常があります。"
            case "uncalibrated_mass": return "積雪質量の計測に使うロードセルが未校正です。"
            case "unvalidated_on_real_snow": return "実雪での精度検証が完了するまで提案を保留します。"
            case "invalid_reading_interval": return "計測間隔が推論に必要な範囲から外れています。"
            case "stale_readings": return "直近の計測値が古いため提案を保留しています。"
            case "stale_forecast": return "取得済みの気象予報が古いため提案を保留しています。"
            case "missing_or_invalid_forecast": return "72時間分の有効な気象予報がそろっていません。"
            case "future_forecast": return "予報の取得時刻を確認できません。"
            case "service_unavailable": return "推論サービスに接続できませんでした。"
            default: return "必要な入力を確認できないため、提案を保留しています。"
            }
        }
    }

    private func slots(_ recommendation: SnowRemovalRecommendation) -> UIView {
        let stack = ForecastStyle.stack(spacing: 6)
        stack.addArrangedSubview(ForecastStyle.heading("時間帯ごとの推奨度", style: .subheadline))
        if let asOf = recommendation.asOf {
            stack.addArrangedSubview(
                ForecastStyle.label(
                    "サンプルの基準時刻 \(ForecastStyle.timestamp.string(from: asOf)) JST",
                    style: .caption1, color: AppTheme.secondaryText
                ))
        }
        for slot in recommendation.slots {
            let time = ForecastStyle.period(slot.start, slot.end)
            let score = slot.score.formatted(.number.precision(.fractionLength(2)))
            let note = slot.beforeLimit ? "目安到達前" : "枠の終了までに目安到達の見込み"
            let item = ForecastStyle.stack(spacing: 3)
            item.addArrangedSubview(ForecastStyle.label("\(time)　\(score)", style: .subheadline, weight: .medium))
            item.addArrangedSubview(ForecastStyle.label(note, style: .caption1, color: AppTheme.secondaryText))
            item.isAccessibilityElement = true
            item.accessibilityLabel = "\(time)、推奨度 \(score)、\(note)"
            stack.addArrangedSubview(ForecastStyle.line())
            stack.addArrangedSubview(item)
        }
        let disclaimer = "合成データで学習したモデルの推奨度（0〜1）です。実際の除雪作業の安全性は現地で確認してください。"
        stack.addArrangedSubview(ForecastStyle.label(disclaimer, style: .footnote, color: AppTheme.secondaryText))
        return stack
    }

    private func reading(_ latest: RecommendationReading) -> UIView {
        let stack = ForecastStyle.stack(spacing: 5)
        stack.addArrangedSubview(ForecastStyle.heading("最新の入力値", style: .subheadline))
        stack.addArrangedSubview(
            ForecastStyle.label(
                "\(ForecastStyle.timestamp.string(from: latest.observedAt)) JST",
                style: .caption1, color: AppTheme.secondaryText))
        let rows = [
            ("積雪の質量", latest.snowMassKg, "kg", 3),
            ("距離", latest.distanceCm, "cm", 1),
            ("プローブ温度", latest.probeTemperatureC, "℃", 1),
            ("気温", latest.airTemperatureC, "℃", 1),
            ("湿度", latest.humidityPercent, "%RH", 1),
        ]
        let metrics = rows.map { title, reading, unit, digits in
            let value = reading.map { "\(ForecastStyle.amount($0, digits: digits)) \(unit)" } ?? "未取得"
            let metric = ForecastStyle.stack(spacing: 4)
            metric.addArrangedSubview(ForecastStyle.line())
            metric.addArrangedSubview(ForecastStyle.label(title, style: .caption1, color: AppTheme.secondaryText))

            let amount = ForecastStyle.label(value, style: .subheadline)
            amount.font = UIFontMetrics(forTextStyle: .subheadline)
                .scaledFont(for: .monospacedDigitSystemFont(ofSize: 15, weight: .medium))
            metric.addArrangedSubview(amount)
            metric.isAccessibilityElement = true
            metric.accessibilityTraits = .staticText
            metric.accessibilityLabel = title
            metric.accessibilityValue = value
            return metric
        }
        let grid = ForecastStyle.stack(spacing: 8)
        let arrangeMetrics: (UIStackView) -> Void = { grid in
            ForecastStyle.clear(grid)
            let columns = grid.traitCollection.preferredContentSizeCategory.isAccessibilityCategory ? 1 : 3
            for start in stride(from: 0, to: metrics.count, by: columns) {
                let row = ForecastStyle.stack(spacing: 8, axis: .horizontal)
                row.distribution = .fillEqually
                row.alignment = .top
                let end = min(start + columns, metrics.count)
                metrics[start..<end].forEach(row.addArrangedSubview)
                for _ in end..<(start + columns) {
                    row.addArrangedSubview(UIView())
                }
                grid.addArrangedSubview(row)
            }
        }
        arrangeMetrics(grid)
        grid.registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (view: UIStackView, _: UITraitCollection) in
            arrangeMetrics(view)
        }
        stack.addArrangedSubview(grid)
        return stack
    }

    private static func formatThreshold(_ threshold: Double) -> String {
        threshold.formatted(.number.precision(.fractionLength(2)))
    }
}

@MainActor
private enum ForecastStyle {
    static let snowInk = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.65, green: 0.83, blue: 0.98, alpha: 1)
            : UIColor(red: 0.10, green: 0.39, blue: 0.60, alpha: 1)
    }
    static let snowFill = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.46, green: 0.71, blue: 0.88, alpha: 1)
            : UIColor(red: 0.27, green: 0.52, blue: 0.70, alpha: 1)
    }

    static let shortDate = formatter("M/d")
    static let fullDate = formatter("M/d（E）")
    static let clock = formatter("HH:mm")
    static let hour = formatter("HH時")
    static let timestamp = formatter("M/d HH:mm:ss")

    static func label(
        _ text: String? = nil, style: UIFont.TextStyle, weight: UIFont.Weight? = nil,
        color: UIColor = AppTheme.label
    ) -> UILabel {
        let label = UILabel()
        label.text = text
        label.textColor = color
        label.numberOfLines = 0
        let preferred = UIFont.preferredFont(forTextStyle: style, compatibleWith: UITraitCollection(preferredContentSizeCategory: .large))
        if let weight {
            label.font = UIFontMetrics(forTextStyle: style).scaledFont(for: .systemFont(ofSize: preferred.pointSize, weight: weight))
        } else {
            label.font = .preferredFont(forTextStyle: style)
        }
        label.adjustsFontForContentSizeCategory = true
        return label
    }

    static func heading(_ title: String, style: UIFont.TextStyle = .headline) -> UILabel {
        let label = label(title, style: style, weight: .bold)
        label.accessibilityTraits.insert(.header)
        return label
    }

    static func stack(spacing: CGFloat, axis: NSLayoutConstraint.Axis = .vertical) -> UIStackView {
        let stack = UIStackView()
        stack.axis = axis
        stack.spacing = spacing
        return stack
    }

    static func clear(_ stack: UIStackView) {
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
    }

    static func pin(_ child: UIView, to parent: UIView, inset: CGFloat = 0) {
        parent.addSubview(child)
        child.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            child.topAnchor.constraint(equalTo: parent.topAnchor, constant: inset),
            child.leadingAnchor.constraint(equalTo: parent.leadingAnchor, constant: inset),
            child.trailingAnchor.constraint(equalTo: parent.trailingAnchor, constant: -inset),
            child.bottomAnchor.constraint(equalTo: parent.bottomAnchor, constant: -inset),
        ])
    }

    static func message(_ text: String) -> UILabel {
        label(text, style: .footnote, color: AppTheme.secondaryText)
    }

    static func loading(_ text: String) -> UIView {
        let loading = stack(spacing: 8, axis: .horizontal)
        loading.alignment = .center
        let indicator = UIActivityIndicatorView(style: .medium)
        indicator.startAnimating()
        indicator.setContentHuggingPriority(.required, for: .horizontal)
        loading.addArrangedSubview(indicator)
        loading.addArrangedSubview(message(text))
        return loading
    }

    static func button(_ title: String, style: UIButton.Configuration, handler: @escaping () -> Void) -> UIButton {
        var configuration = style
        configuration.title = title
        configuration.baseForegroundColor = AppTheme.accent
        configuration.cornerStyle = .medium
        let button = UIButton(configuration: configuration, primaryAction: UIAction { _ in handler() })
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        button.setContentHuggingPriority(.required, for: .horizontal)
        return button
    }

    static func line() -> UIView {
        let view = UIView()
        view.backgroundColor = AppTheme.border
        view.heightAnchor.constraint(equalToConstant: 1).isActive = true
        return view
    }

    static func amount(_ value: Double?, digits: Int = 1) -> String {
        guard let value else { return "―" }
        return value.formatted(.number.locale(Locale(identifier: "ja_JP")).precision(.fractionLength(0...digits)))
    }

    static func snowAmount(_ value: Double?) -> String {
        if let value, value > 0, value < 0.1 { return "<0.1" }
        return amount(value)
    }

    static func date(_ value: String) -> String {
        WeatherOutlook.localTime(value, hour: 0).map { fullDate.string(from: $0) } ?? value
    }

    static func period(_ start: Date, _ end: Date, showDate: Bool = true) -> String {
        let startDate = shortDate.string(from: start)
        let endDate = shortDate.string(from: end)
        let starts = showDate ? "\(startDate) \(clock.string(from: start))" : clock.string(from: start)
        let ends = startDate == endDate ? clock.string(from: end) : "\(endDate) \(clock.string(from: end))"
        return "\(starts)〜\(ends)"
    }

    private static func formatter(_ pattern: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ja_JP")
        formatter.calendar = WeatherOutlook.japanCalendar
        formatter.timeZone = WeatherOutlook.japanCalendar.timeZone
        formatter.dateFormat = pattern
        return formatter
    }
}

@MainActor
private final class ForecastBar: UIView {
    private let value: Double?
    private let maximum: Double
    private let vertical: Bool

    init(value: Double?, maximum: Double, vertical: Bool) {
        self.value = value
        self.maximum = maximum
        self.vertical = vertical
        super.init(frame: .zero)
        isOpaque = false
        isAccessibilityElement = false
        contentMode = .redraw
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: Self, _: UITraitCollection) in
            view.setNeedsDisplay()
        }
    }

    required init?(coder: NSCoder) { nil }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        let track = vertical ? rect : rect.insetBy(dx: 0, dy: 0.5)
        if !vertical {
            AppTheme.groupedBackground.setFill()
            UIBezierPath(roundedRect: track, cornerRadius: 3).fill()
        }
        if let value {
            let ratio = min(max(value / maximum, 0), 1)
            let size =
                vertical
                ? CGSize(width: track.width * 0.64, height: track.height * ratio)
                : CGSize(width: track.width * ratio, height: track.height)
            if size.width > 0, size.height > 0 {
                let x = vertical ? track.midX - size.width / 2 : track.minX
                let y = vertical ? track.maxY - size.height : track.minY
                ForecastStyle.snowFill.setFill()
                UIBezierPath(
                    roundedRect: CGRect(origin: CGPoint(x: x, y: y), size: size),
                    cornerRadius: 2
                ).fill()
            }
        } else {
            context.saveGState()
            context.clip(to: track)
            context.setStrokeColor(AppTheme.border.cgColor)
            context.setLineWidth(1)
            for x in stride(from: track.minX - track.height, through: track.maxX, by: 6) {
                context.move(to: CGPoint(x: x, y: track.maxY))
                context.addLine(to: CGPoint(x: x + track.height, y: track.minY))
            }
            context.strokePath()
            context.restoreGState()
        }
        if vertical {
            AppTheme.border.setFill()
            UIBezierPath(rect: CGRect(x: track.minX, y: track.maxY - 1, width: track.width, height: 1)).fill()
        }
    }
}
