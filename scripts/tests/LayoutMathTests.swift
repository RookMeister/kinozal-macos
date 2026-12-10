// Checks LayoutMath (VideoLib/Core/LayoutMath.swift) on its own: `scripts/tests/run.sh`.

import CoreGraphics
import Foundation

var failures = 0
var checks = 0

func expect<T: Equatable>(_ got: T, _ want: T, _ what: String, line: Int = #line) {
    checks += 1
    if got != want {
        failures += 1
        print("✗ \(what) (line \(line)): got \(got), want \(want)")
    }
}

// Banner height: 16:9 of the page's width, never under the minimum.
expect(LayoutMath.heroHeight(offered: 880, page: 880, minimum: 500), 500, "narrow page: the minimum")
expect(LayoutMath.heroHeight(offered: 1220, page: 1220, minimum: 500), 686, "wide page: 9/16, rounded")
expect(LayoutMath.heroHeight(offered: 1600, page: 0, minimum: 440), 900, "no page width: from the width offered")
expect(LayoutMath.heroHeight(offered: 700, page: 1220, minimum: 500), 686, "the page's width wins over a narrower offer")

// Season titles.
expect(LayoutMath.seasonTitle("2"), "Сезон 2", "numbered")
expect(LayoutMath.seasonTitle(" 10 "), "Сезон 10", "trimmed")
expect(LayoutMath.seasonTitle("Спецвыпуски"), "Спецвыпуски", "named")
expect(LayoutMath.seasonTitle(""), "", "empty")

// A banner's frame on screen (window content at x 100, y 50, 1000×800; SwiftUI's y runs down).
let content = CGRect(x: 100, y: 50, width: 1000, height: 800)
expect(LayoutMath.screenRect(CGRect(x: 220, y: 0, width: 780, height: 440), content: content),
       CGRect(x: 320, y: 410, width: 780, height: 440), "banner at the top")
expect(LayoutMath.screenRect(CGRect(x: 220, y: -200, width: 780, height: 440), content: content),
       CGRect(x: 320, y: 610, width: 780, height: 240), "scrolled half away: only what's in the window")
expect(LayoutMath.screenRect(CGRect(x: 220, y: -500, width: 780, height: 440), content: content), nil, "scrolled out")
expect(LayoutMath.screenRect(.zero, content: content), nil, "not measured yet")

// Window frame on reopening.
let screen = CGRect(x: 0, y: 0, width: 1512, height: 944)
let smallest = CGSize(width: 1100, height: 680)
expect(LayoutMath.restoredFrame(CGRect(x: 0, y: 135, width: 1420, height: 734), minSize: smallest, screens: [screen], main: screen),
       CGRect(x: 0, y: 135, width: 1420, height: 734), "on screen: as it was")
expect(LayoutMath.restoredFrame(CGRect(x: 0, y: 0, width: 900, height: 700), minSize: smallest, screens: [screen], main: screen),
       nil, "smaller than allowed: left to the default")
expect(LayoutMath.restoredFrame(CGRect(x: 3000, y: 0, width: 2000, height: 1200), minSize: smallest, screens: [screen], main: screen),
       CGRect(x: 0, y: 0, width: 1512, height: 944), "display gone: centred on the main one, no bigger than it")
expect(LayoutMath.restoredFrame(CGRect(x: 3000, y: 100, width: 1200, height: 800), minSize: smallest, screens: [screen], main: screen),
       CGRect(x: 156, y: 72, width: 1200, height: 800), "display gone: same size, centred")

print(failures == 0 ? "✓ \(checks) checks passed" : "\(failures) of \(checks) checks failed")
exit(failures == 0 ? 0 : 1)
