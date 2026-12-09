import UIKit

/// The visible grip is small. Its whole 44-point row between the tools tracks
/// a flick, even when a finger crosses into the keys or leaves the keyboard.
final class PhoneFlickBar: UIControl {
    enum Action { case up, down, left, right, center }
    var onAction: ((Action) -> Void)?
    private let grip = UIView()
    private let title = UILabel()
    var caption: String = "" {
        didSet {
            guard caption != oldValue else { return }
            title.text = caption
            setNeedsLayout()
        }
    }
    private var start: CGPoint?
    override init(frame: CGRect) {
        super.init(frame: frame)
        isAccessibilityElement = true
        accessibilityIdentifier = "phone-flick-bar"
        accessibilityLabel = "キーボードの切り替え"
        accessibilityHint = "上下に動かすと配列が変わります。左右で片手用に寄せ、タップで中央に戻します"
        accessibilityTraits = [.adjustable, .button]
        accessibilityCustomActions = [("左に寄せる", Action.left), ("右に寄せる", .right), ("中央に戻す", .center)].map { title, action in
            UIAccessibilityCustomAction(name: title) { [weak self] _ in self?.onAction?(action); return true }
        }
        grip.isUserInteractionEnabled = false
        grip.backgroundColor = KeyboardPalette.secondaryInk
        grip.layer.cornerRadius = 2.5
        addSubview(grip)
        title.font = .systemFont(ofSize: 11, weight: .semibold)
        title.textColor = KeyboardPalette.secondaryInk
        title.adjustsFontSizeToFitWidth = true
        title.minimumScaleFactor = 0.8
        title.textAlignment = .center
        title.isUserInteractionEnabled = false
        addSubview(title)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layoutSubviews() {
        super.layoutSubviews()
        grip.bounds = CGRect(x: 0, y: 0, width: min(54, bounds.width), height: 5)
        grip.center = CGPoint(x: bounds.midX, y: bounds.midY - (caption.isEmpty ? 0 : 7))
        title.frame = CGRect(x: 0, y: bounds.midY - 2, width: bounds.width, height: 18)
    }
    override func accessibilityIncrement() { onAction?(.up) }
    override func accessibilityDecrement() { onAction?(.down) }
    override func accessibilityActivate() -> Bool { onAction?(.center); return true }
    override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        beginFlick(at: touch.location(in: self))
    }

    // Only touches originating in this control can change the layout. The
    // candidate scroller is a separate sibling, never an alternate hit target.
    func beginFlick(at localPoint: CGPoint) -> Bool {
        resetGrip()
        guard isEnabled, bounds.contains(localPoint) else { return false }
        start = convert(localPoint, to: window)
        grip.backgroundColor = KeyboardPalette.enter
        return true
    }
    override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        track(at: touch.location(in: window), ended: false)
        return true
    }
    override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
        if let touch { track(at: touch.location(in: window), ended: true) }
        resetGrip()
    }
    override func cancelTracking(with event: UIEvent?) { resetGrip() }
    private func resetGrip() {
        start = nil
        grip.backgroundColor = KeyboardPalette.secondaryInk
        grip.transform = .identity
    }
    func track(at here: CGPoint, ended: Bool) {
        guard let start else { return }
        let dx = here.x - start.x, dy = here.y - start.y
        let distance = max(abs(dx), abs(dy))
        grip.transform = CGAffineTransform(translationX: dx * 0.25, y: dy * 0.25)
        // Commit once, before iOS can cancel tracking at the top edge.
        guard distance >= 12 else {
            if ended && distance < 6 { onAction?(.center) }
            return
        }
        resetGrip()
        if abs(dy) > abs(dx) { onAction?(dy < 0 ? .up : .down) }
        else { onAction?(dx < 0 ? .left : .right) }
    }
}

/// Observe contact without taking a touch away from a key, the globe or a menu.
final class PhoneKeyFeedback: UIGestureRecognizer {
    var pulse: (() -> Void)?
    var handleMicrophone: ((UIView) -> Bool)?
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if var item = touches.first?.view {
            if handleMicrophone?(item) == true { state = .failed; return }
            while !(item is UIControl) && item.superview != nil && item !== view { item = item.superview! }
            if let key = item as? UIControl, key.isEnabled, !(key is PhoneFlickBar) { pulse?() }
        }
        state = .failed
    }
}
