import UIKit

/// The button owns the hit area. Only its contents move, never the toolbar.
final class PhoneRecordingMeter: UIView {
    private let stop = UIView()
    private let bars = (0..<12).map { _ in UIView() }
    private var samples = [CGFloat](repeating: 0, count: 6)
    private var request: UUID?

    init() {
        super.init(frame: .zero)
        isHidden = true
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        stop.backgroundColor = .white
        stop.layer.cornerRadius = 4
        addSubview(stop)
        for bar in bars {
            bar.backgroundColor = .white
            bar.layer.cornerRadius = 2
            addSubview(bar)
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    func display(level: Double?, requestID: UUID?) {
        guard let level else {
            if !isHidden { isHidden = true; request = nil }
            return
        }
        let reset = isHidden || request != requestID
        if reset {
            samples = Array(repeating: 0, count: samples.count)
            request = requestID
            isHidden = false
        }
        // Display gain only. Keep the original PCM and recognition thresholds intact.
        let strength = min(1, max(0, (level - 0.06) * 1.55))
        samples.removeLast()
        samples.insert(CGFloat(strength), at: 0)
        if reset || UIAccessibility.isReduceMotionEnabled {
            positionBars()
        } else {
            UIView.animate(withDuration: 0.085, delay: 0,
                           options: [.allowUserInteraction, .beginFromCurrentState, .curveEaseOut]) {
                self.positionBars()
            }
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        stop.frame = CGRect(x: bounds.midX - 9, y: bounds.midY - 9, width: 18, height: 18)
        positionBars()
    }

    private func positionBars() {
        for (i, sample) in samples.enumerated() {
            let offset = 17 + CGFloat(i) * 7
            // At full level leave 5 pt above and below the bars in the 36 pt capsule.
            let height = 4 + sample * (22 - CGFloat(i) * 2)
            for side in 0...1 {
                let bar = bars[2 * i + side]
                bar.isHidden = offset + 8 > bounds.midX
                let x = bounds.midX + (side == 0 ? -offset : offset)
                bar.frame = CGRect(x: x - 2, y: bounds.midY - height / 2, width: 4, height: height)
            }
        }
    }
}
