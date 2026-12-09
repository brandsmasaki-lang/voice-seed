import UIKit

/// The host only exposes character offsets, not the geometry of wrapped lines.
@MainActor final class PhoneCursorPad: UIView {
    private let move: (Int) -> Void
    private let surface = UIView()
    private var horizontal = false
    private var consumed: CGFloat = 0
    private let stride: CGFloat = 14

    init(move: @escaping (Int) -> Void, space: @escaping () -> Void, enter: @escaping () -> Void) {
        self.move = move
        super.init(frame: .zero)
        accessibilityIdentifier = "phone-cursor-pad"
        semanticContentAttribute = .forceLeftToRight

        surface.backgroundColor = KeyboardPalette.control
        surface.layer.cornerRadius = 9
        surface.layer.cornerCurve = .continuous
        surface.clipsToBounds = true
        surface.accessibilityIdentifier = "phone-cursor-surface"
        let pan = UIPanGestureRecognizer(target: self, action: #selector(drag(_:)))
        pan.maximumNumberOfTouches = 1
        surface.addGestureRecognizer(pan)

        let arrows = UIStackView(arrangedSubviews: [-1, 1].map { offset in
            let button = UIButton(type: .system)
            let image = offset < 0 ? "chevron.left" : "chevron.right"
            button.setImage(UIImage(systemName: image, withConfiguration:
                UIImage.SymbolConfiguration(pointSize: 18, weight: .semibold)), for: .normal)
            button.tintColor = KeyboardPalette.secondaryInk
            button.accessibilityLabel = offset < 0 ? "カーソルを左に1文字" : "カーソルを右に1文字"
            button.accessibilityHint = "左右に指を滑らせると、続けて移動します"
            button.addAction(UIAction { _ in move(offset) }, for: .touchUpInside)
            return button
        })
        arrows.semanticContentAttribute = .forceLeftToRight
        arrows.distribution = .fillEqually
        pin(arrows, to: surface)

        let spaceKey = Self.key("空白", action: space)
        let enterKey = Self.key("改行", action: enter)
        enterKey.backgroundColor = KeyboardPalette.enter
        enterKey.setTitleColor(KeyboardPalette.onEnter, for: .normal)
        let controls = UIStackView(arrangedSubviews: [spaceKey, enterKey])
        controls.distribution = .fillEqually
        controls.spacing = 4
        controls.semanticContentAttribute = .forceLeftToRight
        let column = UIStackView(arrangedSubviews: [surface, controls])
        column.axis = .vertical
        column.spacing = 4
        pin(column, to: self)
        let preferred = controls.heightAnchor.constraint(equalTo: heightAnchor, multiplier: 0.25, constant: -3)
        preferred.priority = .defaultHigh
        let minimum = controls.heightAnchor.constraint(greaterThanOrEqualToConstant: 36)
        minimum.priority = UILayoutPriority(751)
        NSLayoutConstraint.activate([preferred, minimum])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    private static func key(_ title: String, action: @escaping () -> Void) -> UIButton {
        let button = UIButton(type: .system)
        button.setTitle(title, for: .normal)
        button.setTitleColor(KeyboardPalette.ink, for: .normal)
        button.titleLabel?.font = .systemFont(ofSize: 17, weight: .medium)
        button.titleLabel?.adjustsFontSizeToFitWidth = true
        button.backgroundColor = KeyboardPalette.paper
        button.layer.cornerRadius = 7
        button.accessibilityTraits.insert(.keyboardKey)
        button.addAction(UIAction { _ in action() }, for: .touchUpInside)
        return button
    }

    private func pin(_ view: UIView, to host: UIView) {
        host.addSubview(view)
        view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            view.trailingAnchor.constraint(equalTo: host.trailingAnchor),
            view.topAnchor.constraint(equalTo: host.topAnchor),
            view.bottomAnchor.constraint(equalTo: host.bottomAnchor)
        ])
    }

    @objc private func drag(_ pan: UIPanGestureRecognizer) {
        let delta = pan.translation(in: surface)
        switch pan.state {
        case .began:
            horizontal = abs(delta.x) > abs(delta.y)
            consumed = 0
        case .changed, .ended:
            break
        default:
            horizontal = false
            return
        }
        guard horizontal else { return }
        // Keep the sub-character remainder; an immediate reversal won't jitter.
        while abs(delta.x - consumed) >= stride {
            let direction = delta.x > consumed ? 1 : -1
            consumed += CGFloat(direction) * stride
            move(direction)
        }
    }
}
