import Metal
import SceneKit
import UIKit

/// An interactive illustration of the sensor's roof, independent of dashboard data loading.
final class RoofSceneView: UIView {
    private struct Orbit {
        static let target = SCNVector3(0, 2.5, 0)
        private static let initialRadius = hypot(hypot(Float(13), Float(16.4)), Float(7.9))
        private var azimuth = atan2(Float(13), Float(16.4))
        private var radius = Self.initialRadius
        private var inclination = acos(7.9 / Self.initialRadius)

        var position: SCNVector3 {
            let horizontal = radius * sin(inclination)
            return SCNVector3(horizontal * sin(azimuth), Self.target.y + radius * cos(inclination), horizontal * cos(azimuth))
        }

        mutating func rotate(horizontal: Float = 0, vertical: Float = 0) {
            azimuth = (azimuth + horizontal).truncatingRemainder(dividingBy: 2 * .pi)
            inclination = min(.pi / 2.08, max(0.22, inclination + vertical))
        }

        mutating func zoom(by multiplier: Float) {
            radius = min(32, max(11, radius * multiplier))
        }
    }

    private enum Direction: CaseIterable {
        case left, right, up, down

        var title: String {
            switch self {
            case .left: "左へ回転"
            case .right: "右へ回転"
            case .up: "上へ回転"
            case .down: "下へ回転"
            }
        }

        var icon: String {
            switch self {
            case .left: "arrow.left"
            case .right: "arrow.right"
            case .up: "arrow.up"
            case .down: "arrow.down"
            }
        }

        func rotate(_ orbit: inout Orbit) {
            switch self {
            case .left: orbit.rotate(horizontal: -.pi / 10)
            case .right: orbit.rotate(horizontal: .pi / 10)
            case .up: orbit.rotate(vertical: -.pi / 12)
            case .down: orbit.rotate(vertical: .pi / 12)
            }
        }
    }

    override class var layerClass: AnyClass { CAGradientLayer.self }

    private let sceneView = MTLCreateSystemDefaultDevice().map { _ in SCNView(frame: .zero) }
    private let snow = SCNNode()
    private let camera = SCNNode()
    private let toolbar = UIStackView()
    private var orbit = Orbit()
    private var snowDepth: Double?

    override init(frame: CGRect) {
        super.init(frame: frame)
        setUp()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setUp()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        updateAppearance()
    }

    /// Pass the calibrated depth in centimeters. A missing depth hides the snow mesh.
    func update(snowDepth depth: Double?) {
        let validDepth = depth.flatMap { (0...400).contains($0) ? $0 : nil }
        guard let sceneView, validDepth != snowDepth else { return }
        snowDepth = validDepth
        if let validDepth {
            let value = validDepth.formatted(.number.precision(.fractionLength(0...2)))
            sceneView.accessibilityValue = "積雪深 \(value) センチメートル"
            snow.geometry = validDepth > 0 ? RoofModel.makeSnow(depth: Float(validDepth / 100)) : nil
        } else {
            sceneView.accessibilityValue = "積雪深は未表示"
            snow.geometry = nil
        }
    }

    private func setUp() {
        clipsToBounds = true
        layer.cornerRadius = 8
        layer.borderWidth = 1
        let backdrop = layer as? CAGradientLayer
        backdrop?.type = .radial
        backdrop?.startPoint = CGPoint(x: 0.5, y: 0.45)
        backdrop?.endPoint = CGPoint(x: 1, y: 1)
        updateAppearance()
        if #available(iOS 17.0, *) {
            registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitAccessibilityContrast.self]) {
                (view: RoofSceneView, _: UITraitCollection) in view.updateAppearance()
            }
        }

        guard let sceneView else {
            let placeholder = UILabel()
            placeholder.text = "この環境では3D表示を利用できません。"
            placeholder.font = .preferredFont(forTextStyle: .subheadline)
            placeholder.adjustsFontForContentSizeCategory = true
            placeholder.textColor = .secondaryLabel
            placeholder.numberOfLines = 0
            placeholder.textAlignment = .center
            placeholder.translatesAutoresizingMaskIntoConstraints = false
            addSubview(placeholder)
            NSLayoutConstraint.activate([
                placeholder.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
                placeholder.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
                placeholder.centerYAnchor.constraint(equalTo: centerYAnchor),
            ])
            return
        }

        sceneView.translatesAutoresizingMaskIntoConstraints = false
        sceneView.isOpaque = false
        sceneView.backgroundColor = .clear
        sceneView.antialiasingMode = .multisampling4X
        sceneView.isAccessibilityElement = true
        sceneView.accessibilityTraits = .image
        sceneView.accessibilityLabel = "屋根雪の3Dモデル"
        sceneView.accessibilityValue = "積雪深は未表示"
        sceneView.accessibilityIdentifier = "roof.scene"
        addSubview(sceneView)
        NSLayoutConstraint.activate([
            sceneView.topAnchor.constraint(equalTo: topAnchor),
            sceneView.leadingAnchor.constraint(equalTo: leadingAnchor),
            sceneView.trailingAnchor.constraint(equalTo: trailingAnchor),
            sceneView.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])

        let scene = SCNScene()
        scene.background.contents = UIColor.clear
        scene.rootNode.addChildNode(RoofModel.makeHouse())
        scene.rootNode.addChildNode(snow)
        scene.rootNode.addChildNode(camera)
        scene.rootNode.addChildNode(light(.ambient, .white, intensity: 440))
        scene.rootNode.addChildNode(
            light(
                .directional, UIColor(red: 1, green: 0.97, blue: 0.91, alpha: 1),
                intensity: 735, position: SCNVector3(-9, 13, 8), castsShadow: true))
        scene.rootNode.addChildNode(
            light(
                .directional, UIColor(red: 0.82, green: 0.91, blue: 1, alpha: 1),
                intensity: 350, position: SCNVector3(8, 5, -11)))
        let optics = SCNCamera()
        optics.fieldOfView = 37
        optics.zNear = 0.1
        optics.zFar = 100
        camera.camera = optics
        setCameraPosition()
        sceneView.scene = scene
        sceneView.pointOfView = camera

        let pan = UIPanGestureRecognizer(target: self, action: #selector(panModel(_:)))
        pan.maximumNumberOfTouches = 1
        sceneView.addGestureRecognizer(pan)
        sceneView.addGestureRecognizer(UIPinchGestureRecognizer(target: self, action: #selector(zoomModel(_:))))
        setUpToolbar()
    }

    private func light(
        _ type: SCNLight.LightType, _ color: UIColor, intensity: CGFloat,
        position: SCNVector3 = SCNVector3Zero, castsShadow: Bool = false
    ) -> SCNNode {
        let light = SCNLight()
        light.type = type
        light.color = color
        light.intensity = intensity
        light.castsShadow = castsShadow
        if castsShadow {
            light.shadowColor = UIColor.black.withAlphaComponent(0.28)
            light.shadowRadius = 2
            light.shadowMapSize = CGSize(width: 512, height: 512)
            light.orthographicScale = 12
        }
        let node = SCNNode()
        node.light = light
        node.position = position
        if type == .directional { node.look(at: Orbit.target) }
        return node
    }

    private func setUpToolbar() {
        toolbar.translatesAutoresizingMaskIntoConstraints = false
        toolbar.isLayoutMarginsRelativeArrangement = true
        toolbar.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 2, leading: 2, bottom: 2, trailing: 2)
        toolbar.layer.cornerRadius = 6
        toolbar.layer.borderWidth = 1
        toolbar.backgroundColor = .secondarySystemGroupedBackground
        addSubview(toolbar)
        NSLayoutConstraint.activate([
            toolbar.centerXAnchor.constraint(equalTo: centerXAnchor),
            toolbar.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),
            toolbar.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 8),
            toolbar.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -8),
        ])

        let closer = cameraButton(icon: "plus", label: "拡大", identifier: "roof.camera.zoomIn") { $0.orbit.zoom(by: 0.86) }
        let farther = cameraButton(icon: "minus", label: "縮小", identifier: "roof.camera.zoomOut") { $0.orbit.zoom(by: 1 / 0.86) }
        let reset = cameraButton(icon: "arrow.counterclockwise", label: "視点を戻す", identifier: "roof.camera.reset") {
            $0.orbit = Orbit()
        }
        let view = cameraButton(icon: "chevron.down", label: "視点", identifier: "roof.camera.rotate")
        if var style = view.configuration {
            // Keep the button compact while following Dynamic Type through the configuration font.
            style.title = "視点"
            style.imagePlacement = .trailing
            style.indicator = .none
            style.imagePadding = 4
            style.preferredSymbolConfigurationForImage = .init(textStyle: .caption2)
            view.configuration = style
        }
        view.menu = UIMenu(
            title: "視点の回転",
            children: Direction.allCases.map { direction in
                UIAction(title: direction.title, image: UIImage(systemName: direction.icon)) { [weak self] _ in
                    guard let self else { return }
                    direction.rotate(&orbit)
                    setCameraPosition()
                }
            })
        view.showsMenuAsPrimaryAction = true
        [closer, farther, reset, view].forEach(toolbar.addArrangedSubview)
        updateAppearance()
    }

    private func cameraButton(
        icon: String, label: String, identifier: String,
        action: ((RoofSceneView) -> Void)? = nil
    ) -> UIButton {
        var style = UIButton.Configuration.plain()
        style.image = UIImage(systemName: icon)
        style.baseForegroundColor = .label
        style.contentInsets = NSDirectionalEdgeInsets(top: 7, leading: 8, bottom: 7, trailing: 8)
        let button = UIButton(configuration: style)
        button.accessibilityLabel = label
        button.accessibilityIdentifier = identifier
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        button.widthAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        if let action {
            button.addAction(
                UIAction { [weak self] _ in
                    guard let self else { return }
                    action(self)
                    setCameraPosition()
                }, for: .primaryActionTriggered)
        }
        return button
    }

    private func updateAppearance() {
        let dark = traitCollection.userInterfaceStyle == .dark
        let colors: [CGColor] =
            dark
            ? [
                UIColor(red: 0.20, green: 0.27, blue: 0.31, alpha: 1).cgColor,
                UIColor(red: 0.10, green: 0.16, blue: 0.20, alpha: 1).cgColor,
            ]
            : [
                UIColor(red: 0.96, green: 0.98, blue: 0.98, alpha: 1).cgColor,
                UIColor(red: 0.90, green: 0.94, blue: 0.95, alpha: 1).cgColor,
            ]
        (layer as? CAGradientLayer)?.colors = colors
        layer.borderColor = UIColor.separator.resolvedColor(with: traitCollection).cgColor
        toolbar.layer.borderColor = layer.borderColor
    }

    private func setCameraPosition() {
        camera.position = orbit.position
        // The web renderer keeps the up direction fixed in world space throughout the orbit.
        camera.look(at: Orbit.target, up: SCNVector3(0, 1, 0), localFront: SCNNode.localFront)
    }

    @objc private func panModel(_ gesture: UIPanGestureRecognizer) {
        guard gesture.state == .changed, bounds.height > 0 else { return }
        let delta = gesture.translation(in: self)
        let radiansPerPoint = 2 * Float.pi / Float(bounds.height)
        orbit.rotate(horizontal: -Float(delta.x) * radiansPerPoint, vertical: -Float(delta.y) * radiansPerPoint)
        gesture.setTranslation(.zero, in: self)
        setCameraPosition()
    }

    @objc private func zoomModel(_ gesture: UIPinchGestureRecognizer) {
        guard gesture.state == .changed, gesture.scale.isFinite, gesture.scale > 0 else { return }
        orbit.zoom(by: 1 / Float(gesture.scale))
        gesture.scale = 1
        setCameraPosition()
    }
}
