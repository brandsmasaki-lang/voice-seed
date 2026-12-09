import UIKit

@MainActor final class KanaFlickKey: UIControl {
    private let values: [String]
    private let legend: String
    private let detail: String
    private let phoneStyle: Bool
    private let label = UILabel()
    private let hint = UILabel()
    var showsPopup = false
    var flickDistance: Double = 14
    private var popup: UILabel?
    private let corner = UILabel()
    var cornerText = "" {
        didSet {
            corner.text = cornerText
            corner.font = .systemFont(ofSize: 9, weight: .semibold)
            corner.textColor = KeyboardPalette.secondaryInk
            label.font = .systemFont(ofSize: 20, weight: .semibold)
            addSubview(corner)
            setNeedsLayout()
        }
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        corner.sizeToFit()
        corner.frame.origin = CGPoint(x: bounds.width - corner.bounds.width - 3, y: 0)
        label.transform = CGAffineTransform(translationX: 0, y: cornerText.isEmpty ? 0 : 3)
    }
    private func showPopup() {
        guard showsPopup, let window else { return }
        let rect = convert(bounds, to: window)
        let width = max(46, min(68, rect.width + 8))
        let bubble = UILabel(frame: CGRect(x: min(max(2, rect.midX - width / 2), window.bounds.width - width - 2),
                                           y: max(0, rect.minY - 45), width: width, height: 44))
        bubble.layer.cornerRadius = 9
        bubble.layer.masksToBounds = true
        bubble.backgroundColor = phoneStyle ? KeyboardPalette.enter : .label
        bubble.textColor = phoneStyle ? KeyboardPalette.onEnter : .systemBackground
        bubble.font = .boldSystemFont(ofSize: 29)
        bubble.textAlignment = .center
        bubble.text = values[0]
        bubble.isUserInteractionEnabled = false
        bubble.isAccessibilityElement = false
        window.addSubview(bubble)
        popup = bubble
    }
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { popup?.removeFromSuperview(); popup = nil }
    }
    private var origin = CGPoint.zero
    private var selectedIndex = 0
    var onInput: (([String], Int) -> Void)?

    init(values: [String], legend: String? = nil, detail: String? = nil, phoneStyle: Bool = false) {
        precondition((1...5).contains(values.count))
        self.phoneStyle = phoneStyle
        self.values = values
        self.legend = legend ?? values[0]
        self.detail = detail ?? values.dropFirst().joined(separator: " ")
        super.init(frame: .zero)
        backgroundColor = KeyboardPalette.paper
        layer.cornerRadius = 7
        label.text = self.legend; label.font = .systemFont(ofSize: self.legend.count > 3 ? 18 : 24, weight: .medium)
        label.textAlignment = .center; label.textColor = KeyboardPalette.ink
        hint.text = self.detail
        hint.font = .systemFont(ofSize: detail == nil ? 8 : 11); hint.textAlignment = .center; hint.textColor = KeyboardPalette.secondaryInk
        if phoneStyle {
            label.font = .systemFont(ofSize: 25, weight: .medium)
            label.adjustsFontSizeToFitWidth = true
            label.minimumScaleFactor = 0.56
            hint.font = .systemFont(ofSize: 10)
            hint.adjustsFontSizeToFitWidth = true
            hint.minimumScaleFactor = 0.75
            hint.isHidden = self.detail.isEmpty
        }
        let stack = UIStackView(arrangedSubviews: [label, hint]); stack.axis = .vertical; stack.spacing = 0
        stack.isUserInteractionEnabled = false; stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([stack.centerXAnchor.constraint(equalTo: centerXAnchor), stack.centerYAnchor.constraint(equalTo: centerYAnchor), stack.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, constant: -4)])
        accessibilityLabel = values[0] + (values.count > 1 ? "、連打またはフリックで" + values.dropFirst().joined(separator: "、") : "")
        isAccessibilityElement = true
        accessibilityTraits = .keyboardKey
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
    // Key-local coordinates change when the host adjusts its input view.
    private func screenPoint(_ touch: UITouch) -> CGPoint {
        guard let window = touch.window, let scene = window.windowScene else { return touch.location(in: nil) }
        return window.convert(touch.location(in: window), to: scene.screen.coordinateSpace)
    }
    override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        origin = screenPoint(touch); selectedIndex = 0; showPopup()
        backgroundColor = KeyboardPalette.control
        return true
    }
    override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        let next = index(at: screenPoint(touch))
        if next != selectedIndex && next != 0 { sendActions(for: .valueChanged) }
        selectedIndex = next
        popup?.text = values[next]
        label.text = selectedIndex == 0 ? legend : values[selectedIndex]; hint.text = selectedIndex == 0 ? detail : ""
        return true
    }
    override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
        if let touch { selectedIndex = index(at: screenPoint(touch)) }
        onInput?(values, selectedIndex); reset()
    }
    override func cancelTracking(with event: UIEvent?) { reset() }
    override func accessibilityActivate() -> Bool { onInput?(values, 0); return true }
    private func index(at point: CGPoint) -> Int {
        let direction = KanaLayout.index(dx: point.x - origin.x, dy: point.y - origin.y, threshold: flickDistance)
        return values.indices.contains(direction) ? direction : 0
    }
    private func reset() {
        popup?.removeFromSuperview(); popup = nil
        label.text = legend; hint.text = detail
        backgroundColor = KeyboardPalette.paper
    }
}
