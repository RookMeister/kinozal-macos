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

// A season still coming out: watched up to episode 10, the schedule goes on to 13.
let today = Date(timeIntervalSince1970: 1_800_000_000)
func day(_ offset: Double) -> Date { today.addingTimeInterval(offset * 86400) }
let airing = SeasonAiring(season: 2, lastEpisode: 13, lastDay: day(15))
expect(airing.continues(after: EpisodePlace(season: 2, episode: 10), now: today), true, "more episodes ahead")
expect(airing.continues(after: EpisodePlace(season: 2, episode: 13), now: today), false, "on the season's last episode")
expect(airing.continues(after: EpisodePlace(season: 3, episode: 1), now: today), false, "another season")
expect(airing.continues(after: EpisodePlace(season: 2, episode: 12), now: day(40)), true, "aired lately, still on its way")
expect(airing.continues(after: EpisodePlace(season: 2, episode: 12), now: day(50)), false, "aired long ago, never came")
expect(SeasonAiring(season: 2, lastEpisode: nil, lastDay: nil).continues(after: EpisodePlace(season: 2, episode: 1), now: today), false, "no schedule")

// «N сезон M серия».
expect(EpisodePlace("1 сезон 7 серия (Дубляж)"), EpisodePlace(season: 1, episode: 7), "a card's line")
expect(EpisodePlace("Дубляж"), nil, "a film's line")
expect(EpisodePlace(season: "(2 сезон)", episode: "05 серия"), EpisodePlace(season: 2, episode: 5), "a text for each")
expect(EpisodePlace(season: 1, episode: 12) < EpisodePlace(season: 2, episode: 1), true, "a later season comes after")
expect(EpisodePlace(season: 2, episode: 3) < EpisodePlace(season: 2, episode: 10), true, "by number, not by letters")

// Bookmark folders that are the «Буду смотреть» list.
for name in ["Буду смотреть", "  буду   смотреть ", "Посмотреть", "Хочу посмотреть", "Смотреть позже", "На потом", "Watch later"] {
    expect(PlannedFolder.matches(name), true, "planned: \(name)")
}
for name in ["Не буду смотреть", "Посмотрел", "Уже посмотрел", "Любимое", "Аниме", "Пересмотреть", "Смотрю"] {
    expect(PlannedFolder.matches(name), false, "not planned: \(name)")
}

print(failures == 0 ? "✓ \(checks) checks passed" : "\(failures) of \(checks) checks failed")
exit(failures == 0 ? 0 : 1)
