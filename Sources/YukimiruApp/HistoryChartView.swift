import UIKit

@MainActor
final class HistoryChartView: UIView {
    private var points: [HistoryPoint] = []
    private var limits: ClosedRange<Double>?
    private var digits = 1

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        contentMode = .redraw
        isAccessibilityElement = true
        accessibilityTraits = .image
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self, UITraitUserInterfaceStyle.self]) {
            (view: HistoryChartView, _) in view.setNeedsDisplay()
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.noIntrinsicMetric, height: 204)
    }

    func update(points: [HistoryPoint], metric: SensorMetric, limits: ClosedRange<Double>?) {
        self.points = points
        self.digits = metric.digits
        self.limits = limits
        accessibilityLabel = "\(metric.title)の計測値グラフ"
        if let limits, let first = points.first, let last = points.last {
            let period = "\(HistoryDate.timestamp(first.date))から\(HistoryDate.timestamp(last.date))まで"
            let minimum = "\(metric.formatted(limits.lowerBound))\(metric.unit)"
            let maximum = "\(metric.formatted(limits.upperBound))\(metric.unit)"
            accessibilityValue = "\(period)、最小\(minimum)、最大\(maximum)。欠測で線が途切れます。"
        } else {
            accessibilityValue = nil
        }
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext(), let limits,
            let first = points.first?.date, let last = points.last?.date
        else { return }

        let attributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.preferredFont(forTextStyle: .caption1),
            .foregroundColor: AppTheme.secondaryText,
        ]
        let minLabel = NSAttributedString(string: SensorCatalog.formatted(limits.lowerBound, digits: digits), attributes: attributes)
        let maxLabel = NSAttributedString(string: SensorCatalog.formatted(limits.upperBound, digits: digits), attributes: attributes)
        let verticalMargin = max(18, ceil(maxLabel.size().height / 2) + 5)
        let plotLeft = min(ceil(max(minLabel.size().width, maxLabel.size().width)) + 11, bounds.width * 0.55)
        let plot = CGRect(
            x: plotLeft + 4, y: verticalMargin,
            width: bounds.width - plotLeft - 9, height: bounds.height - 2 * verticalMargin)
        guard plot.width > 0, plot.height > 0 else { return }

        let flat = limits.lowerBound == limits.upperBound
        let gridRows = flat ? [plot.midY] : [plot.minY, plot.maxY]
        context.setLineWidth(1 / max(1, traitCollection.displayScale))
        context.setStrokeColor(AppTheme.border.resolvedColor(with: traitCollection).cgColor)
        for y in gridRows {
            context.move(to: CGPoint(x: plot.minX, y: y))
            context.addLine(to: CGPoint(x: plot.maxX, y: y))
        }
        context.strokePath()

        func drawLabel(_ label: NSAttributedString, at y: CGFloat) {
            let height = label.size().height
            label.draw(
                with: CGRect(x: 0, y: y - height / 2, width: plotLeft, height: height),
                options: [.truncatesLastVisibleLine, .usesLineFragmentOrigin], context: nil)
        }
        drawLabel(maxLabel, at: flat ? plot.midY : plot.minY)
        if !flat { drawLabel(minLabel, at: plot.maxY) }

        let line = CGMutablePath()
        let dots = CGMutablePath()
        let radius: CGFloat = points.count > 100 ? 1.5 : 3.5
        let timeRange = last.timeIntervalSince(first)
        let depth = limits.upperBound - limits.lowerBound
        var connected = false
        for point in points {
            guard let value = point.value, value.isFinite else {
                connected = false
                continue
            }
            let time = timeRange > 0 ? point.date.timeIntervalSince(first) / timeRange : 0.5
            let scale = flat ? 0.5 : (value - limits.lowerBound) / depth
            let position = CGPoint(x: plot.minX + time * plot.width, y: plot.maxY - scale * plot.height)
            if connected && !point.breakBefore {
                line.addLine(to: position)
            } else {
                line.move(to: position)
            }
            dots.addEllipse(
                in: CGRect(
                    x: position.x - radius, y: position.y - radius,
                    width: radius * 2, height: radius * 2))
            connected = true
        }

        let color = AppTheme.accent.resolvedColor(with: traitCollection).cgColor
        context.setStrokeColor(color)
        context.setLineWidth(2.5)
        context.setLineJoin(.round)
        context.addPath(line)
        context.strokePath()
        context.setFillColor(color)
        context.addPath(dots)
        context.fillPath()
    }
}
