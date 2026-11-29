// Based on NotchBar (https://github.com/srisanthosh/NotchBar), GPLv3.
// Original copyright remains with the NotchBar authors. Notch DJ changes are under the same license.
import SwiftUI

/// Silhouette of the notch or island. Radii animate between collapsed and expanded.
struct NotchShape: Shape {
    enum Kind: Equatable, Sendable {
        /// Classic: concave flares where it meets the top of the screen.
        case attached
        /// Island / expanded continuous: fully rounded rectangle.
        case floating
    }

    var kind: Kind
    var topRadius: CGFloat
    var bottomRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(topRadius, bottomRadius) }
        set { topRadius = newValue.first; bottomRadius = newValue.second }
    }

    func path(in r: CGRect) -> Path {
        switch kind {
        case .floating:
            let radius = min(bottomRadius, topRadius, r.height / 2, r.width / 2)
            return Path(roundedRect: r, cornerRadius: radius, style: .continuous)
        case .attached:
            let t = topRadius
            let b = min(bottomRadius, r.height / 2, max(0, (r.width - 2 * t) / 2))
            var p = Path()
            p.move(to: CGPoint(x: r.minX, y: r.minY))
            p.addQuadCurve(to: CGPoint(x: r.minX + t, y: r.minY + t), control: CGPoint(x: r.minX + t, y: r.minY))
            p.addLine(to: CGPoint(x: r.minX + t, y: r.maxY - b))
            p.addQuadCurve(to: CGPoint(x: r.minX + t + b, y: r.maxY), control: CGPoint(x: r.minX + t, y: r.maxY))
            p.addLine(to: CGPoint(x: r.maxX - t - b, y: r.maxY))
            p.addQuadCurve(to: CGPoint(x: r.maxX - t, y: r.maxY - b), control: CGPoint(x: r.maxX - t, y: r.maxY))
            p.addLine(to: CGPoint(x: r.maxX - t, y: r.minY + t))
            p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY), control: CGPoint(x: r.maxX - t, y: r.minY))
            p.closeSubpath()
            return p
        }
    }
}
