import Defaults
import Dependencies
import SwiftUI

/// A grey stand-in for something on its way (text, a button, a picture), breathing softly until it comes.
struct KPSkeleton<S: Shape>: View {
    var width: CGFloat?
    var height: CGFloat
    var shape: S
    var fill: Color = KP.fg.opacity(0.09)

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // A phase animator keeps the breathing to the opacity alone: a repeating withAnimation started on appear can
        // catch the page's own movement (a push) and repeat that too.
        shape
            .fill(fill)
            .frame(width: width, height: height)
            .phaseAnimator(reduceMotion ? [1.0] : [1.0, 0.45]) { view, opacity in
                view.opacity(opacity)
            } animation: { _ in
                .easeInOut(duration: 0.9)
            }
    }
}

extension KPSkeleton where S == RoundedRectangle {
    init(width: CGFloat? = nil, height: CGFloat, radius: CGFloat? = nil, fill: Color = KP.fg.opacity(0.09)) {
        self.init(width: width, height: height, shape: RoundedRectangle(cornerRadius: radius ?? height / 2, style: .continuous), fill: fill)
    }
}
