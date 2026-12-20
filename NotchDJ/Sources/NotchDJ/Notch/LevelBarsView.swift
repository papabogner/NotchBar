// Based on NotchBar (https://github.com/srisanthosh/NotchBar), GPLv3.
// Original copyright remains with the NotchBar authors. Notch DJ changes are under the same license.
import AppKit
import SwiftUI
// Color → NSColor for the Core Animation bars.

/// Three Core Animation bars for the closed notch. SwiftUI does no per-frame work; CA drives
/// the motion. Off when Reduce Motion or Low Power Mode is on, or when `animated` is false.
struct LevelBarsView: NSViewRepresentable {
    var animated: Bool
    var tint: Color = .white

    func makeNSView(context: Context) -> LevelBarsNSView {
        LevelBarsNSView()
    }

    func updateNSView(_ view: LevelBarsNSView, context: Context) {
        view.setTint(NSColor(tint))
        view.setAnimated(animated)
    }
}

final class LevelBarsNSView: NSView {
    private let bars = [CALayer(), CALayer(), CALayer()]
    private let heights: [CGFloat] = [0.45, 1.0, 0.7]
    private var running = false
    private var tint = NSColor.white.withAlphaComponent(0.78)

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = .clear
        for (index, bar) in bars.enumerated() {
            bar.backgroundColor = tint.cgColor
            bar.cornerRadius = 1.2
            bar.anchorPoint = CGPoint(x: 0.5, y: 0)
            layer?.addSublayer(bar)
            bar.setValue(heights[index], forKey: "baseHeight")
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        let width: CGFloat = 2.5
        let gap: CGFloat = 2
        let total = width * 3 + gap * 2
        var x = (bounds.width - total) / 2
        let maxHeight = max(8, bounds.height - 4)
        for (index, bar) in bars.enumerated() {
            let height = maxHeight * heights[index]
            bar.bounds = CGRect(x: 0, y: 0, width: width, height: height)
            bar.position = CGPoint(x: x + width / 2, y: (bounds.height - maxHeight) / 2)
            x += width + gap
        }
        if running { restartAnimations() }
    }

    func setTint(_ color: NSColor) {
        tint = color.withAlphaComponent(0.85)
        bars.forEach { $0.backgroundColor = tint.cgColor }
    }

    func setAnimated(_ on: Bool) {
        let allow = on && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            && !ProcessInfo.processInfo.isLowPowerModeEnabled
        if allow == running { return }
        running = allow
        if allow {
            restartAnimations()
        } else {
            bars.forEach { $0.removeAllAnimations() }
            bars.forEach { $0.transform = CATransform3DIdentity }
        }
    }

    private func restartAnimations() {
        for (index, bar) in bars.enumerated() {
            bar.removeAllAnimations()
            let animation = CABasicAnimation(keyPath: "transform.scale.y")
            animation.fromValue = 0.35
            animation.toValue = 1.0
            animation.duration = 0.28 + Double(index) * 0.09
            animation.autoreverses = true
            animation.repeatCount = .infinity
            animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            if #available(macOS 12.0, *) {
                animation.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 20)
            }
            bar.add(animation, forKey: "pulse")
        }
    }
}
